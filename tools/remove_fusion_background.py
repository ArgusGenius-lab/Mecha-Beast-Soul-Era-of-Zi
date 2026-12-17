#!/usr/bin/env python3
"""Remove the dark gradient background from fusion beast artwork.

The source art (assets/fusion_*.png, 512x512) sits on a dark blue/black
gradient with a coloured glow around the mech.  A global brightness
threshold cannot work: the mechs themselves contain near-black armour
(e.g. fusion_basalt_bastion) that is darker than parts of the glow.

Algorithm (PIL + numpy + stdlib only)
-------------------------------------
1. Trimap seeds
   * Background seeds: edge-connected flood fill from the image border
     through dark pixels only (max channel <= BG_SEED_MAX, neighbour
     colour step <= BG_SEED_STEP).  This is deliberately strict so the
     flood cannot leak through the rim light into dark armour.
   * Foreground seeds: bright saturated pixels, very bright pixels, or
     mid-bright pixels with strong local detail (5x5 max-min range),
     which is characteristic of armour panel lines / highlights.
2. Geodesic watershed: two Dijkstra passes (from FG seeds and from BG
   seeds) where entering a pixel costs 1 + colour_step/12 plus a
   brightness penalty (dark pixels are expensive for FG to claim,
   bright pixels expensive for BG).  Crossing the bright rim light is
   expensive, so dark armour enclosed by rim light is claimed by FG,
   while the smooth glow gradient outside is claimed by BG.
3. Alpha estimation
   * BG-claimed pixels keep a translucent "glow" alpha derived from
     brightness/saturation, so the halo fades instead of ending in a
     hard dark blob; definite background seeds are fully transparent.
   * FG-claimed pixels get alpha from the max of glow alpha, local
     detail ("solidity"), seed density, brightness, and *enclosedness*
     (BFS depth inside the FG region, ramped over 3..10 px).  The depth
     term is what keeps large dark armour plates fully opaque while
     the thin glow band hugging the silhouette stays translucent.
   * Tiny isolated FG islands (< 28 px, background speckles) are dropped.
   * Alpha is feathered (Gaussian blur r=0.8) and semi-transparent
     pixels are decontaminated by un-premultiplying against black
     (colour / max(alpha, 0.30)), which removes the dark fringe and
     turns the retained glow back into vivid translucent colour.

Images that already carry a real alpha channel (e.g.
assets/ai/fusion_twinfang_king.png, 2048x2048) keep their alpha; they
are only resized to 512x512 with premultiplied-alpha resampling so no
black fringe is introduced.

Usage
-----
    python3 tools/remove_fusion_background.py [--out DIR] [IMAGE ...]

With no IMAGE arguments it processes assets/fusion_*.png plus
assets/ai/fusion_twinfang_king.png into ../fusion-art-transparent/
(relative to the repo root's parent), keeping file names unchanged.
"""

import argparse
import heapq
import os
import sys
from collections import deque

import numpy as np
from PIL import Image, ImageFilter

# --- Tuned parameters (validated on steam_iron_beast / basalt_bastion /
#     crimson_lotus_phoenix composited on checkerboard, green and terrain) ---
BG_SEED_MAX = 44        # max channel for definite-background flood
BG_SEED_STEP = 20       # max per-channel neighbour step inside that flood
BG_SEED_RANGE = 24      # flood only through locally smooth pixels (5x5
                        # max-min range); armour texture acts as a barrier
                        # for near-black rock armour (obsidian/magma)
FG_SEED_MAX = 120       # bright+saturated foreground seed threshold
FG_SEED_SAT = 0.25
FG_SEED_BRIGHT = 180    # very bright = foreground regardless of saturation
FG_DETAIL_MAX = 75      # mid-bright + strong local detail = foreground seed
FG_DETAIL_RANGE = 85    # 5x5 (max-min) range needed for a detail seed
GRADIENT_DIV = 12.0     # Dijkstra cost: 1 + colour_step / GRADIENT_DIV
DEPTH_LO, DEPTH_HI = 3, 10   # enclosedness alpha ramp (px inside FG region)
MIN_ISLAND = 28         # drop isolated FG components smaller than this (px)
TARGET_SIZE = (512, 512)


def border_background(rgb):
    """Edge-connected flood through dark, smooth pixels (definite BG)."""
    a = rgb.astype(int)
    mx = a.max(axis=2)
    h, w = mx.shape
    mx_img = Image.fromarray(mx.astype(np.uint8))
    local_range = (
        np.array(mx_img.filter(ImageFilter.MaxFilter(5))).astype(float)
        - np.array(mx_img.filter(ImageFilter.MinFilter(5))).astype(float)
    )
    trav = ((mx <= BG_SEED_MAX) & (local_range <= BG_SEED_RANGE)).tolist()
    pixels = a.tolist()
    bg = [[False] * w for _ in range(h)]
    queue = deque()
    seeds = ([(0, x) for x in range(w)] + [(h - 1, x) for x in range(w)]
             + [(y, 0) for y in range(h)] + [(y, w - 1) for y in range(h)])
    for y, x in seeds:
        if trav[y][x] and not bg[y][x]:
            bg[y][x] = True
            queue.append((y, x))
    while queue:
        y, x = queue.popleft()
        cr, cg, cb = pixels[y][x]
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and trav[ny][nx] and not bg[ny][nx]:
                r, g, b = pixels[ny][nx]
                if max(abs(r - cr), abs(g - cg), abs(b - cb)) <= BG_SEED_STEP:
                    bg[ny][nx] = True
                    queue.append((ny, nx))
    return np.array(bg)


def geodesic_distance(rgb, seeds, mode):
    """Dijkstra distance from seeds; crossing colour edges is expensive.

    mode='fg' penalises claiming dark pixels, mode='bg' penalises
    claiming bright pixels.
    """
    a = rgb.astype(np.int16)
    mx = a.max(axis=2).astype(float)
    h, w = mx.shape
    diff_right = np.abs(a[:, 1:].astype(int) - a[:, :-1].astype(int)).max(axis=2)
    diff_down = np.abs(a[1:].astype(int) - a[:-1].astype(int)).max(axis=2)
    right = (1.0 + diff_right / GRADIENT_DIV).ravel().tolist()
    down = (1.0 + diff_down / GRADIENT_DIV).ravel().tolist()
    if mode == "fg":
        penalty = (np.maximum(0.0, 55.0 - mx) / 45.0).ravel().tolist()
    else:
        penalty = (np.maximum(0.0, mx - 50.0) / 28.0).ravel().tolist()
    rw = w - 1
    dist = [1e18] * (h * w)
    heap = []
    ys, xs = np.nonzero(seeds)
    for y, x in zip(ys.tolist(), xs.tolist()):
        i = y * w + x
        dist[i] = 0.0
        heap.append((0.0, i))
    heapq.heapify(heap)
    while heap:
        d, i = heapq.heappop(heap)
        if d > dist[i] + 1e-9:
            continue
        y, x = divmod(i, w)
        if x + 1 < w:
            j = i + 1
            nd = d + right[y * rw + x] + penalty[j]
            if nd < dist[j] - 1e-9:
                dist[j] = nd
                heapq.heappush(heap, (nd, j))
        if x > 0:
            j = i - 1
            nd = d + right[y * rw + x - 1] + penalty[j]
            if nd < dist[j] - 1e-9:
                dist[j] = nd
                heapq.heappush(heap, (nd, j))
        if y + 1 < h:
            j = i + w
            nd = d + down[y * w + x] + penalty[j]
            if nd < dist[j] - 1e-9:
                dist[j] = nd
                heapq.heappush(heap, (nd, j))
        if y > 0:
            j = i - w
            nd = d + down[(y - 1) * w + x] + penalty[j]
            if nd < dist[j] - 1e-9:
                dist[j] = nd
                heapq.heappush(heap, (nd, j))
    return np.array(dist).reshape(h, w)


def depth_inside(fg):
    """BFS distance (px) from the nearest non-FG pixel."""
    h, w = fg.shape
    dist = np.full((h, w), -1, np.int32)
    queue = deque()
    ys, xs = np.nonzero(~fg)
    for y, x in zip(ys.tolist(), xs.tolist()):
        dist[y, x] = 0
        queue.append((y, x))
    while queue:
        y, x = queue.popleft()
        d = dist[y, x] + 1
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and dist[ny][nx] < 0:
                dist[ny][nx] = d
                queue.append((ny, nx))
    return dist


def drop_small_islands(fg, alpha):
    """Zero the alpha of tiny isolated FG components (bg speckles)."""
    h, w = fg.shape
    seen = np.zeros((h, w), bool)
    fg_list = fg.tolist()
    for sy in range(h):
        for sx in range(w):
            if not fg_list[sy][sx] or seen[sy, sx]:
                continue
            component = []
            queue = deque([(sy, sx)])
            seen[sy, sx] = True
            while queue:
                y, x = queue.popleft()
                component.append((y, x))
                for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                    if (0 <= ny < h and 0 <= nx < w and fg_list[ny][nx]
                            and not seen[ny][nx]):
                        seen[ny][nx] = True
                        queue.append((ny, nx))
            if len(component) < MIN_ISLAND:
                for y, x in component:
                    alpha[y, x] = 0.0
    return alpha


def remove_background(rgb):
    """Return (rgb_out, alpha) with alpha as float array in [0, 1]."""
    a = rgb.astype(float)
    mx = a.max(axis=2)
    sat = (mx - a.min(axis=2)) / np.maximum(mx, 1.0)

    mx_img = Image.fromarray(mx.astype(np.uint8))
    local_range = (
        np.array(mx_img.filter(ImageFilter.MaxFilter(5))).astype(float)
        - np.array(mx_img.filter(ImageFilter.MinFilter(5))).astype(float)
    )
    range_smooth = np.array(
        Image.fromarray(np.clip(local_range, 0, 255).astype(np.uint8))
        .filter(ImageFilter.GaussianBlur(1.6))
    ).astype(float)

    fg_seed = (((mx >= FG_SEED_MAX) & (sat >= FG_SEED_SAT))
               | (mx >= FG_SEED_BRIGHT)
               | ((mx >= FG_DETAIL_MAX) & (local_range >= FG_DETAIL_RANGE)))
    bg_seed = border_background(rgb) & ~fg_seed

    fg = (geodesic_distance(rgb, fg_seed, "fg")
          <= geodesic_distance(rgb, bg_seed, "bg"))

    # Translucent glow retained outside the silhouette.
    glow = np.where(sat >= 0.35,
                    np.clip((mx - 48.0) / 150.0, 0.0, 0.85),
                    np.clip((mx - 52.0) / 190.0, 0.0, 0.40))
    seed_density = np.array(
        Image.fromarray((fg_seed * 255).astype(np.uint8))
        .filter(ImageFilter.BoxBlur(4))
    ).astype(float) / 255.0
    solidity = np.maximum(np.clip((range_smooth - 10.0) / 30.0, 0.0, 1.0),
                          np.clip((seed_density - 0.02) / 0.10, 0.0, 1.0))
    bright = np.clip((mx - 115.0) / 55.0, 0.0, 1.0)
    enclosed = np.clip((depth_inside(fg).astype(float) - DEPTH_LO)
                       / (DEPTH_HI - DEPTH_LO), 0.0, 1.0)
    fg_alpha = np.maximum(np.maximum(glow, solidity),
                          np.maximum(bright, enclosed))

    alpha = np.where(fg, fg_alpha, glow * 0.9)
    alpha[bg_seed] = 0.0
    alpha = drop_small_islands(fg, alpha)

    # Feather edges.
    alpha = np.array(
        Image.fromarray((alpha * 255).astype(np.uint8))
        .filter(ImageFilter.GaussianBlur(0.8))
    ).astype(float) / 255.0

    # Decontaminate: un-premultiply semi-transparent pixels against the
    # (near-)black background to remove the dark fringe.
    denom = np.maximum(alpha, 0.30)
    semi = ((alpha > 0.02) & (alpha < 0.98))[..., None]
    out = np.where(semi, np.clip(a / denom[..., None], 0, 255), a)
    return out.astype(np.uint8), alpha


def resize_rgba_premultiplied(img, size):
    """Resize an RGBA image without introducing a black fringe."""
    arr = np.array(img).astype(float)
    alpha = arr[..., 3:4] / 255.0
    premul = np.concatenate([arr[..., :3] * alpha, arr[..., 3:4]], axis=2)
    resized = np.array(
        Image.fromarray(np.clip(premul, 0, 255).astype(np.uint8))
        .resize(size, Image.LANCZOS)
    ).astype(float)
    out_alpha = resized[..., 3:4] / 255.0
    rgb = np.where(out_alpha > 0.004,
                   np.clip(resized[..., :3] / np.maximum(out_alpha, 0.004),
                           0, 255),
                   0.0)
    return Image.fromarray(
        np.concatenate([rgb, resized[..., 3:4]], axis=2).astype(np.uint8),
        "RGBA")


def process_file(src, dst):
    img = Image.open(src)
    if img.mode == "RGBA" and np.array(img)[..., 3].min() < 250:
        # Already cut out (e.g. fusion_twinfang_king): keep its alpha.
        out = resize_rgba_premultiplied(img, TARGET_SIZE)
        note = "kept existing alpha"
    else:
        rgb = np.array(img.convert("RGB"))
        if rgb.shape[:2] != TARGET_SIZE[::-1]:
            rgb = np.array(Image.fromarray(rgb).resize(TARGET_SIZE,
                                                        Image.LANCZOS))
        rgb_out, alpha = remove_background(rgb)
        out = Image.fromarray(
            np.dstack([rgb_out, (alpha * 255).astype(np.uint8)]), "RGBA")
        note = "background removed"
    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    out.save(dst, optimize=True)
    alpha = np.array(out)[..., 3].astype(float) / 255.0
    return {
        "file": os.path.basename(dst),
        "note": note,
        "transparent": float((alpha < 0.02).mean()),
        "semi": float(((alpha >= 0.02) & (alpha < 0.98)).mean()),
        "opaque": float((alpha >= 0.98).mean()),
    }


def main(argv=None):
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("images", nargs="*", help="input PNGs (default: all "
                        "assets/fusion_*.png + assets/ai/fusion_twinfang_king.png)")
    parser.add_argument("--out", default=os.path.join(
        os.path.dirname(repo), "fusion-art-transparent"),
        help="output directory")
    args = parser.parse_args(argv)

    images = args.images
    if not images:
        import glob
        images = sorted(glob.glob(os.path.join(repo, "assets", "fusion_*.png")))
        twinfang = os.path.join(repo, "assets", "ai", "fusion_twinfang_king.png")
        if os.path.exists(twinfang):
            images.append(twinfang)

    for src in images:
        dst = os.path.join(args.out, os.path.basename(src))
        stats = process_file(src, dst)
        print(f"{stats['file']}: {stats['note']}, "
              f"transparent={stats['transparent']:.1%} "
              f"semi={stats['semi']:.1%} opaque={stats['opaque']:.1%}",
              flush=True)
    print(f"{len(images)} image(s) -> {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
