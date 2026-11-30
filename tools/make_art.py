#!/usr/bin/env python3
"""Procedural art generator for 融合戰紀 (FuseTactics).

Writes tiles / icons / UI backgrounds / share images into assets/.
Usage:  python3 tools/make_art.py [tiles icons ui share sheet]   (default: all)
Idempotent: every run overwrites the same files deterministically.
"""
import math, os, re, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
A = os.path.join(ROOT, "assets")
K = 4  # supersample factor for 64-unit icon space (64 -> 256)

# ----------------------------------------------------------------------------
# colour / image helpers
# ----------------------------------------------------------------------------
def hx(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))

def mix(a, b, t):
    return tuple(int(round(a[i] * (1 - t) + b[i] * t)) for i in range(3))

def lit(c, t):
    return mix(c, (255, 255, 255), t)

def drk(c, t):
    return mix(c, (0, 0, 0), t)

def mkdir(p):
    os.makedirs(os.path.dirname(p), exist_ok=True)

def new(w, h=None):
    return Image.new("RGBA", (w, h or w), (0, 0, 0, 0))

def vgrad(w, h, c1, c2, a1=255, a2=255):
    t = np.linspace(0, 1, max(h, 1), dtype=np.float32)[:, None, None]
    c1 = np.array(list(c1) + [a1], np.float32)
    c2 = np.array(list(c2) + [a2], np.float32)
    arr = c1 * (1 - t) + c2 * t
    arr = np.broadcast_to(arr, (h, w, 4))
    return Image.fromarray(arr.astype(np.uint8), "RGBA")

def glow_layer(w, h, cx, cy, r, color, strength=1.0, power=2.0):
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2) / r
    a = np.clip(1 - d, 0, 1) ** power * strength * 255
    arr = np.zeros((h, w, 4), np.uint8)
    arr[..., 0], arr[..., 1], arr[..., 2] = color
    arr[..., 3] = np.clip(a, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, "RGBA")

def comp(img, layer, mask=None):
    """alpha-composite layer on img, optionally restricted by L mask."""
    if mask is not None:
        layer = layer.copy()
        layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
    img.alpha_composite(layer)

def solid(size, color, alpha=255):
    return Image.new("RGBA", size, tuple(color) + (alpha,))

def scaled_mask(mask, f):
    return mask.point(lambda v: int(v * f))

def add_glow(img, mask, color, radius, strength=1.0):
    g = mask.filter(ImageFilter.GaussianBlur(radius)).point(lambda v: min(255, int(v * strength)))
    layer = solid(img.size, color, 255)
    layer.putalpha(g)
    img.alpha_composite(layer)

def fill(img, mask, ctop, cbot, outline=None, ow=3, bevel=0.5, glow=None, glow_r=8, glow_s=1.0, bb=None):
    """Fill an L mask with vertical gradient, optional outline / bevel / outer glow."""
    W, H = img.size
    if glow is not None:
        add_glow(img, mask, glow, glow_r, glow_s)
    if outline is not None:
        om = mask.filter(ImageFilter.MaxFilter(2 * ow + 1))
        comp(img, solid(img.size, outline), om)
    bb = bb or mask.getbbox()
    if bb is None:
        return
    y0, y1 = bb[1], bb[3]
    g = new(W, H)
    strip = vgrad(W, max(1, y1 - y0), ctop, cbot)
    g.paste(strip, (0, y0))
    # extend colours above / below the bbox
    if y0 > 0:
        g.paste(solid((W, y0), ctop), (0, 0))
    if y1 < H:
        g.paste(solid((W, H - y1), cbot), (0, y1))
    comp(img, g, mask)
    if bevel:
        o = max(2, W // 80)
        hl = ImageChops.subtract(mask, ImageChops.offset(mask, o, o))
        sh = ImageChops.subtract(mask, ImageChops.offset(mask, -o, -o))
        comp(img, solid(img.size, (255, 255, 255), int(255 * bevel)), hl)
        comp(img, solid(img.size, (0, 0, 0), int(255 * bevel * 0.7)), sh)

def screen_add(base, layer, k=1.0):
    """additive blend of an RGBA layer onto an RGB float array (H,W,3)."""
    l = np.asarray(layer, np.float32)
    base += l[..., :3] * (l[..., 3:4] / 255.0) * k

def cr(pts, n=10, closed=True):
    P = list(pts)
    m = len(P)
    out = []
    rng = range(m) if closed else range(m - 1)
    for i in rng:
        p1 = P[i]
        p2 = P[(i + 1) % m]
        p0 = P[(i - 1) % m] if (closed or i > 0) else p1
        p3 = P[(i + 2) % m] if (closed or i + 2 < m) else p2
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            x = 0.5 * (2 * p1[0] + (-p0[0] + p2[0]) * t + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2 + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3)
            y = 0.5 * (2 * p1[1] + (-p0[1] + p2[1]) * t + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2 + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3)
            out.append((x, y))
    if not closed:
        out.append(P[-1])
    return out

def bez(p0, p1, p2, p3, n=24):
    out = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        out.append((u ** 3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t ** 3 * p3[0],
                    u ** 3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t ** 3 * p3[1]))
    return out

def arc(cx, cy, r, a0, a1, n=32):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]

def S(pts, k=K):
    return [(x * k, y * k) for x, y in pts]

def pline(d, pts, w, fill_=255):
    d.line(pts, fill=fill_, width=int(w), joint="curve")
    r = w / 2
    for p in (pts[0], pts[-1]):
        d.ellipse((p[0] - r, p[1] - r, p[0] + r, p[1] + r), fill=fill_)

def crescent(A_, c1, c2, B_, wmax, n=30):
    c = bez(A_, c1, c2, B_, n)
    L, R = [], []
    for i, (x, y) in enumerate(c):
        a = c[max(0, i - 1)]
        b = c[min(n, i + 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        l = math.hypot(dx, dy) or 1
        nx, ny = -dy / l, dx / l
        w = wmax * math.sin(math.pi * i / n) ** 0.8
        L.append((x + nx * w, y + ny * w))
        R.append((x - nx * w, y - ny * w))
    return L + R[::-1]

def mk(size=256):
    return Image.new("L", (size, size), 0)

def rot(img, deg, center=None):
    return img.rotate(deg, resample=Image.BICUBIC, center=center)

def save_png(img, path, optimize=True):
    mkdir(path)
    img.save(path, optimize=optimize)

# tileable value noise -----------------------------------------------------
def tnoise(n, cells, seed):
    rng = np.random.RandomState(seed)
    g = rng.rand(cells, cells).astype(np.float32)
    t = np.tile(g, (3, 3))
    im = Image.fromarray((t * 255).astype(np.uint8)).resize((3 * n, 3 * n), Image.BICUBIC)
    a = np.asarray(im, np.float32)[n:2 * n, n:2 * n] / 255.0
    return a

def fbm(n, seed, cells=(3, 6, 12), amps=(0.55, 0.3, 0.15)):
    v = sum(a * tnoise(n, c, seed + i * 17) for i, (c, a) in enumerate(zip(cells, amps)))
    v = (v - v.min()) / max(1e-6, (v.max() - v.min()))
    return v

def tex(n, c1, c2, seed, grain=5, cells=(3, 6, 12), amps=(0.55, 0.3, 0.15), gamma=1.0):
    v = fbm(n, seed, cells, amps) ** gamma
    c1 = np.array(c1, np.float32)
    c2 = np.array(c2, np.float32)
    arr = c1 * (1 - v[..., None]) + c2 * v[..., None]
    rng = np.random.RandomState(seed + 99)
    arr += rng.normal(0, grain, (n, n, 1)).astype(np.float32)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")

# ----------------------------------------------------------------------------
# TILES
# ----------------------------------------------------------------------------
T = 256

def wrapped(fn, cx, cy, r):
    for dx in (-T, 0, T):
        for dy in (-T, 0, T):
            if -r < cx + dx < T + r and -r < cy + dy < T + r:
                fn(cx + dx, cy + dy)

def finish_tile(img, sh=None):
    if sh is not None:
        sh = sh.filter(ImageFilter.GaussianBlur(5))
        comp(img, solid(img.size, (0, 0, 0), 140), sh)
    t = img.convert("RGBA").resize((64, 64), Image.LANCZOS)
    a = np.asarray(t, np.float32).copy()
    edge = np.zeros((64, 64), np.float32)
    edge[0, :] = edge[-1, :] = edge[:, 0] = edge[:, -1] = 1
    a[..., :3] *= (1 - 0.32 * edge[..., None])
    # very faint inner highlight line to help the bevel read
    a[1, 1:-1, :3] *= 1.0
    a[..., 3] = 255
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")

def tile_plain():
    rng = random.Random(11)
    img = tex(T, hx("7d7648"), hx("a09468"), 3, grain=5)
    # darker dry patches
    p = tnoise(T, 5, 41)
    a = np.asarray(img, np.float32)
    a[..., :3] *= (0.86 + 0.2 * p[..., None])
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(img, "RGBA")
    sh = mk(T)
    sd = ImageDraw.Draw(sh)
    # cracks
    for _ in range(4):
        x, y = rng.randint(0, T), rng.randint(0, T)
        pts = [(x, y)]
        ang = rng.uniform(0, 6.28)
        for _ in range(6):
            ang += rng.uniform(-0.7, 0.7)
            x += math.cos(ang) * rng.randint(14, 30)
            y += math.sin(ang) * rng.randint(14, 30)
            pts.append((x, y))
        for dx in (-T, 0, T):
            for dy in (-T, 0, T):
                d.line([(px + dx, py + dy) for px, py in pts], fill=(60, 54, 34, 120), width=3)
    # dry grass tufts
    for _ in range(14):
        x, y = rng.randint(0, T), rng.randint(0, T)
        for k in range(4):
            ang = -math.pi / 2 + rng.uniform(-0.6, 0.6)
            l = rng.randint(8, 16)
            for dx in (-T, 0, T):
                for dy in (-T, 0, T):
                    d.line([(x + dx + k * 2, y + dy), (x + dx + k * 2 + math.cos(ang) * l, y + dy + math.sin(ang) * l)],
                           fill=(168, 150, 82, 200), width=2)
    # pebbles
    def peb(cx, cy, rx, ry, col):
        sd.ellipse((cx - rx + 4, cy - ry + 5, cx + rx + 4, cy + ry + 5), fill=255)
    pebs = [(rng.randint(0, T), rng.randint(0, T), rng.randint(6, 14), 0) for _ in range(13)]
    for cx, cy, rx, _ in pebs:
        ry = int(rx * rng.uniform(0.65, 0.9))
        col = rng.choice([(138, 132, 118), (150, 140, 120), (118, 112, 100), (160, 150, 128)])
        wrapped(lambda x, y: peb(x, y, rx, ry, col), cx, cy, rx + 8)
        def draw(x, y, rx=rx, ry=ry, col=col):
            d.ellipse((x - rx, y - ry, x + rx, y + ry), fill=drk(col, 0.35) + (255,))
            d.ellipse((x - rx + 2, y - ry + 2, x + rx - 2, y + ry - 2), fill=col + (255,))
            d.ellipse((x - rx * 0.55 - 1, y - ry * 0.6 - 1, x + rx * 0.1, y + ry * 0.05), fill=lit(col, 0.3) + (255,))
        wrapped(draw, cx, cy, rx + 4)
    return finish_tile(img, sh)

def tile_forest():
    rng = random.Random(5)
    img = tex(T, hx("17331b"), hx("2b5a2a"), 7, grain=4)
    d = ImageDraw.Draw(img, "RGBA")
    # grass flecks
    for _ in range(60):
        x, y = rng.randint(0, T), rng.randint(0, T)
        d.line([(x, y), (x + rng.randint(-3, 3), y - rng.randint(5, 9))], fill=(70, 130, 60, 110), width=2)
    sh = mk(T)
    sd = ImageDraw.Draw(sh)
    trees = [(60, 70, 46), (172, 58, 38), (214, 150, 44), (118, 150, 40), (40, 210, 40), (150, 224, 34), (230, 30, 26)]
    def lobes(cx, cy, r):
        out = [(cx, cy, r * 0.65)]
        for k in range(6):
            a = k * math.pi / 3 + (cx % 7) * 0.2
            out.append((cx + math.cos(a) * r * 0.5, cy + math.sin(a) * r * 0.5, r * 0.55))
        return out
    for cx, cy, r in trees:
        def shadow(x, y, r=r):
            sd.ellipse((x - r + 8, y - r + 12, x + r + 8, y + r + 12), fill=255)
        wrapped(shadow, cx, cy, r + 14)
    comp(img, solid(img.size, (0, 0, 0), 0))
    sh_b = sh.filter(ImageFilter.GaussianBlur(6))
    comp(img, solid(img.size, (0, 6, 0), 150), sh_b)
    d = ImageDraw.Draw(img, "RGBA")
    for cx, cy, r in trees:
        def draw(x, y, r=r):
            L = lobes(x, y, r)
            for lx, ly, lr in L:
                d.ellipse((lx - lr, ly - lr, lx + lr, ly + lr), fill=(14, 52, 24, 255))
            for lx, ly, lr in L:
                d.ellipse((lx - lr * .86 - 2, ly - lr * .86 - 3, lx + lr * .86 - 2, ly + lr * .86 - 3), fill=(30, 98, 40, 255))
            for lx, ly, lr in L:
                d.ellipse((lx - lr * .55 - 4, ly - lr * .55 - 6, lx + lr * .5 - 4, ly + lr * .5 - 6), fill=(52, 136, 56, 255))
            for lx, ly, lr in L[1:]:
                d.ellipse((lx - lr * .28 - 6, ly - lr * .28 - 8, lx + lr * .25 - 6, ly + lr * .25 - 8), fill=(104, 180, 84, 200))
            for k in range(7):
                a = k * 0.9 + x
                d.ellipse((x + math.cos(a) * r * .6 - 2, y + math.sin(a) * r * .6 - 2, x + math.cos(a) * r * .6 + 2, y + math.sin(a) * r * .6 + 2), fill=(10, 36, 18, 160))
        wrapped(draw, cx, cy, r + 4)
    return finish_tile(img)

def tile_water():
    rng = random.Random(9)
    v = fbm(T, 21, (3, 6, 12), (0.5, 0.3, 0.2))
    y = np.linspace(0, 1, T, dtype=np.float32)[:, None]
    c1 = np.array(hx("1b5fae"), np.float32)
    c2 = np.array(hx("2f8fd8"), np.float32)
    k = (0.65 * v + 0.35 * np.sin(y * 6.28 * 2 + v * 4) * .5 + .175)
    arr = c1 * (1 - k[..., None]) + c2 * k[..., None]
    arr += np.random.RandomState(3).normal(0, 3, (T, T, 1))
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    hl = new(T)
    dk = new(T)
    hd = ImageDraw.Draw(hl)
    dd = ImageDraw.Draw(dk)
    for row in range(6):
        y0 = 22 + row * 42 + rng.randint(-6, 6)
        amp = rng.uniform(5, 9)
        k = rng.choice([1, 2])
        ph = rng.uniform(0, 6.28)
        pts = [(x, y0 + amp * math.sin(2 * math.pi * k * x / T + ph)) for x in range(0, T + 1, 4)]
        dd.line([(x, yy + 7) for x, yy in pts], fill=(10, 50, 110, 120), width=7)
        hd.line(pts, fill=(190, 232, 255, 230), width=4)
        hd.line([(x, yy - 3) for x, yy in pts], fill=(120, 190, 250, 120), width=2)
    # break the highlights up with tileable noise
    br = tnoise(T, 9, 77)
    mask = Image.fromarray((np.clip((br - 0.42) * 7, 0, 1) * 255).astype(np.uint8), "L")
    hl.putalpha(ImageChops.multiply(hl.getchannel("A"), mask))
    dk.putalpha(ImageChops.multiply(dk.getchannel("A"), mask.filter(ImageFilter.GaussianBlur(2))))
    dk = dk.filter(ImageFilter.GaussianBlur(3))
    img.alpha_composite(dk)
    img.alpha_composite(hl)
    d = ImageDraw.Draw(img, "RGBA")
    for _ in range(14):
        x, y = rng.randint(0, T), rng.randint(0, T)
        for dx in (-T, 0, T):
            for dy in (-T, 0, T):
                d.ellipse((x + dx - 2, y + dy - 2, x + dx + 2, y + dy + 2), fill=(255, 255, 255, 190))
    return finish_tile(img)

def tile_lava():
    rng = random.Random(3)
    img = tex(T, hx("221a1c"), hx("4a3a3a"), 31, grain=5, cells=(4, 8, 16), gamma=1.4)
    d = ImageDraw.Draw(img, "RGBA")
    # rock plates
    for _ in range(26):
        x, y = rng.randint(0, T), rng.randint(0, T)
        r = rng.randint(10, 22)
        pts = [(x + math.cos(a) * r * rng.uniform(.7, 1.1), y + math.sin(a) * r * rng.uniform(.7, 1.1)) for a in np.linspace(0, 6.28, 7)[:-1]]
        for dx in (-T, 0, T):
            for dy in (-T, 0, T):
                d.polygon([(px + dx, py + dy) for px, py in pts], fill=(70, 58, 56, 70))
    glow = new(T)
    gd = ImageDraw.Draw(glow)
    core = new(T)
    cd = ImageDraw.Draw(core)
    def walker(x, y, ang, steps, depth=0):
        pts = [(x, y)]
        for _ in range(steps):
            ang += rng.uniform(-0.8, 0.8)
            l = rng.randint(14, 28)
            x += math.cos(ang) * l
            y += math.sin(ang) * l
            pts.append((x, y))
            if depth < 2 and rng.random() < 0.28:
                walker(x, y, ang + rng.choice([-1, 1]) * rng.uniform(0.7, 1.2), 3, depth + 1)
        w = 10 - depth * 3
        for dx in (-T, 0, T):
            for dy in (-T, 0, T):
                P = [(px + dx, py + dy) for px, py in pts]
                gd.line(P, fill=(255, 90, 10, 255), width=w + 4, joint="curve")
                cd.line(P, fill=(255, 190, 70, 255), width=max(2, w - 3), joint="curve")
                cd.line(P, fill=(255, 245, 190, 255), width=max(1, w - 7), joint="curve")
    for _ in range(8):
        walker(rng.randint(0, T), rng.randint(0, T), rng.uniform(0, 6.28), 8)
    # molten pools
    for cx, cy, r in [(60, 190, 16), (200, 70, 13)]:
        for dx in (-T, 0, T):
            for dy in (-T, 0, T):
                gd.ellipse((cx + dx - r, cy + dy - r * .7, cx + dx + r, cy + dy + r * .7), fill=(255, 100, 12, 255))
                cd.ellipse((cx + dx - r * .6, cy + dy - r * .4, cx + dx + r * .6, cy + dy + r * .4), fill=(255, 205, 90, 255))
    big = glow.filter(ImageFilter.GaussianBlur(14))
    arr = np.asarray(img, np.float32)[..., :3].copy()
    screen_add(arr, big, 0.9)
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(2)))
    img.alpha_composite(core.filter(ImageFilter.GaussianBlur(1)))
    # dark crust edge shading
    return finish_tile(img)

def tile_mountain():
    rng = random.Random(8)
    img = tex(T, hx("6a6154"), hx("8c8272"), 51, grain=5)
    sh = mk(T)
    sd = ImageDraw.Draw(sh)
    peaks = [(56, 196, 66, 92), (192, 204, 60, 78), (122, 150, 84, 116)]  # cx, base_y, half width, height
    peaks = sorted(peaks, key=lambda p: p[1])
    nz = tnoise(T, 14, 5)
    def jag(a, b, n=6, amp=9):
        pts = []
        for i in range(n + 1):
            t = i / n
            x = a[0] * (1 - t) + b[0] * t
            y = a[1] * (1 - t) + b[1] * t
            if 0 < i < n:
                x += rng.uniform(-amp, amp)
                y += rng.uniform(-amp, amp)
            pts.append((x, y))
        return pts
    for cx, by, hw, h in peaks:
        sd.polygon([(cx - hw * .5, by), (cx, by - h), (cx + hw + 42, by + 28), (cx + hw * .7, by + 20)], fill=255)
    comp(img, solid(img.size, (0, 0, 0), 120), sh.filter(ImageFilter.GaussianBlur(7)))
    for cx, by, hw, h in peaks:
        apex = (cx, by - h)
        bl = (cx - hw, by + 6)
        br = (cx + hw, by + 6)
        rb = (cx + hw * 0.1, by + 22)  # ridge bottom
        left = jag(apex, bl) + [rb]
        right = jag(apex, br) + [rb]
        def facets(poly, fm):
            for i in range(1, len(poly) - 1):
                tri = [apex, poly[i], poly[i + 1]]
                tm = mk()
                ImageDraw.Draw(tm).polygon(tri, fill=255)
                v = rng.choice([-1, 1])
                comp(img, solid(img.size, (255, 255, 255) if v > 0 else (0, 0, 0), rng.randint(14, 46)), ImageChops.multiply(tm, fm))
        def face(poly, c1, c2):
            m = mk(T)
            ImageDraw.Draw(m).polygon(poly, fill=255)
            g = vgrad(T, T, c1, c2)
            a = np.asarray(g, np.float32).copy()
            a[..., :3] *= (0.82 + 0.35 * nz[..., None])
            g = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")
            comp(img, g, m)
            return m
        fm_l = face(left, hx("b4a48c"), hx("6e604e"))
        facets(left, fm_l)
        fm_r = face(right, hx("5e5248"), hx("2c2622"))
        facets(right, fm_r)
        # ridge highlight + strata lines
        d = ImageDraw.Draw(img, "RGBA")
        d.line([apex, (cx + hw * .08, by + 8), rb], fill=(240, 228, 205, 90), width=2)
        for k in range(1, 4):
            t = k / 4.5
            p1 = (apex[0] + (bl[0] - apex[0]) * t, apex[1] + (bl[1] - apex[1]) * t)
            p2 = (apex[0] + (rb[0] - apex[0]) * t, apex[1] + (rb[1] - apex[1]) * t)
            d.line([p1, p2], fill=(70, 58, 48, 70), width=2)
        # snowy / bright cap
        cap = [apex, (cx - hw * .17, apex[1] + h * .24), (cx - hw * .04, apex[1] + h * .19), (cx + hw * .06, apex[1] + h * .28), (cx + hw * .16, apex[1] + h * .22)]
        capm = mk()
        ImageDraw.Draw(capm).polygon(cap, fill=255)
        comp(img, solid(img.size, (238, 240, 244), 235), ImageChops.multiply(capm, ImageChops.lighter(fm_l, fm_r)))
        capr = mk()
        ImageDraw.Draw(capr).polygon([apex, (cx + hw * .2, apex[1] + h * .2), (cx + hw * .08, apex[1] + h * .26), (cx, apex[1] + h * .1)], fill=255)
        comp(img, solid(img.size, (170, 180, 196), 220), ImageChops.multiply(capr, fm_r))
    # loose rocks
    d = ImageDraw.Draw(img, "RGBA")
    for _ in range(9):
        x, y = rng.randint(6, T - 6), rng.randint(214, 246)
        r = rng.randint(4, 9)
        d.ellipse((x - r + 2, y - r + 3, x + r + 2, y + r + 3), fill=(0, 0, 0, 80))
        d.ellipse((x - r, y - r * .8, x + r, y + r * .8), fill=(110, 100, 90, 255))
        d.ellipse((x - r * .7, y - r * .7, x + r * .2, y), fill=(160, 150, 136, 255))
    return finish_tile(img)

def tile_crystal():
    rng = random.Random(14)
    img = tex(T, hx("0d1830"), hx("1b2f55"), 61, grain=4)
    # floor glow
    arr = np.asarray(img, np.float32)[..., :3].copy()
    screen_add(arr, glow_layer(T, T, 128, 150, 130, (40, 190, 255), 0.55, 1.6))
    screen_add(arr, glow_layer(T, T, 150, 130, 70, (255, 220, 90), 0.25, 1.6))
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    d = ImageDraw.Draw(img, "RGBA")
    for _ in range(26):
        x, y = rng.randint(0, T), rng.randint(0, T)
        d.ellipse((x - 2, y - 2, x + 2, y + 2), fill=(90, 150, 230, 90))
    sh = mk(T)
    sd = ImageDraw.Draw(sh)
    # crystals: (x, base_y, half width, height, base colour, tilt)
    cs = [(70, 192, 18, 62, (40, 150, 235), -0.18), (190, 190, 16, 56, (255, 214, 90), 0.2),
          (96, 208, 22, 82, (53, 208, 255), -0.05), (150, 212, 26, 112, (80, 225, 255), 0.06),
          (120, 214, 16, 52, (255, 232, 140), 0.14), (200, 218, 14, 44, (60, 190, 250), 0.3)]
    cs = sorted(cs, key=lambda c: c[1])
    def poly(x, by, hw, h, tilt):
        tip = (x + h * tilt, by - h)
        sh_ = h * 0.78
        tl = (x - hw + sh_ * tilt, by - sh_)
        tr = (x + hw + sh_ * tilt, by - sh_)
        return tip, tl, tr, (x - hw, by), (x + hw, by), (x, by + 6)
    for x, by, hw, h, col, tilt in cs:
        tip, tl, tr, bl, br, bm = poly(x, by, hw, h, tilt)
        sd.polygon([bl, bm, br, (br[0] + 30, br[1] + 8), (tl[0] + 34, tl[1] + 18)], fill=255)
    comp(img, solid(img.size, (0, 0, 20), 150), sh.filter(ImageFilter.GaussianBlur(6)))
    for x, by, hw, h, col, tilt in cs:
        tip, tl, tr, bl, br, bm = poly(x, by, hw, h, tilt)
        gl = mk(T)
        ImageDraw.Draw(gl).polygon([tip, tl, bl, bm, br, tr], fill=255)
        add_glow(img, gl, col, 12, 0.9)
        mid_top = tip
        mid_bot = bm
        # left facet (light), right facet (dark), top cap
        for poly_pts, c1, c2 in [([tip, tl, bl, bm], lit(col, .6), col), ([tip, bm, br, tr], col, drk(col, .55))]:
            m = mk(T)
            ImageDraw.Draw(m).polygon(poly_pts, fill=255)
            comp(img, vgrad(T, T, c1, c2), m)
        d = ImageDraw.Draw(img, "RGBA")
        d.line([tip, bm], fill=lit(col, .85) + (230,), width=2)
        d.line([tip, tl, bl], fill=lit(col, .8) + (200,), width=2)
        d.polygon([tip, tl, (tip[0] + (tr[0] - tl[0]) * .5, tip[1] + (tl[1] - tip[1]) * 1.0), tr], fill=lit(col, .55) + (110,))
        d.line([bl, bm, br], fill=drk(col, .6) + (255,), width=3)
    # sparkles
    d = ImageDraw.Draw(img, "RGBA")
    for x, y, r in [(150, 60, 9), (62, 100, 6), (214, 110, 7)]:
        d.polygon([(x, y - r), (x + r * .22, y - r * .22), (x + r, y), (x + r * .22, y + r * .22), (x, y + r), (x - r * .22, y + r * .22), (x - r, y), (x - r * .22, y - r * .22)], fill=(255, 255, 255, 230))
    return finish_tile(img)

def tile_ruin():
    rng = random.Random(21)
    img = tex(T, hx("30353c"), hx("4a5058"), 71, grain=5)
    d = ImageDraw.Draw(img, "RGBA")
    for _ in range(16):
        x, y = rng.randint(0, T), rng.randint(0, T)
        d.ellipse((x - 4, y - 3, x + 4, y + 3), fill=(80, 84, 90, 160))
    sh = mk(T)
    sd = ImageDraw.Draw(sh)
    # blocks: x, y (top-face top-left), w, d (depth of top face), height
    blocks = [(20, 40, 92, 52, 40), (126, 28, 80, 46, 56), (30, 124, 70, 50, 30), (112, 118, 100, 62, 46)]
    def chip(pts):
        return pts
    for x, y, w, dep, h in blocks:
        sd.polygon([(x, y + dep), (x + w, y + dep), (x + w + 36, y + dep + 30), (x + 34, y + dep + h + 26), (x, y + dep + h)], fill=255)
    comp(img, solid(img.size, (0, 0, 0), 170), sh.filter(ImageFilter.GaussianBlur(6)))
    nz = tnoise(T, 18, 9)
    for x, y, w, dep, h in blocks:
        # broken top: cut a corner
        cut = rng.choice([0, 1])
        cw, cd_ = rng.randint(18, 30), rng.randint(14, 22)
        top = [(x, y), (x + w, y), (x + w, y + dep), (x, y + dep)]
        if cut == 0:
            top = [(x, y), (x + w - cw, y), (x + w - cw + 8, y + cd_), (x + w, y + cd_ + 6), (x + w, y + dep), (x, y + dep)]
        else:
            top = [(x + cw, y), (x + w, y), (x + w, y + dep), (x, y + dep), (x, y + cd_ + 8), (x + cw - 6, y + cd_)]
        front = [(x, y + dep), (x + w, y + dep), (x + w, y + dep + h), (x, y + dep + h)]
        # front face
        m = mk(T)
        ImageDraw.Draw(m).polygon(front, fill=255)
        g = vgrad(T, T, hx("757b84"), hx("40454d"))
        a = np.asarray(g, np.float32).copy()
        a[..., :3] *= (0.85 + 0.3 * nz[..., None])
        comp(img, Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA"), m)
        m = mk(T)
        ImageDraw.Draw(m).polygon(top, fill=255)
        g = vgrad(T, T, hx("b0b6bd"), hx("8d949c"))
        a = np.asarray(g, np.float32).copy()
        a[..., :3] *= (0.85 + 0.3 * nz[..., None])
        comp(img, Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA"), m)
        d = ImageDraw.Draw(img, "RGBA")
        d.line(top + [top[0]], fill=(214, 220, 228, 220), width=2)
        d.line([(x, y + dep), (x + w, y + dep)], fill=(40, 44, 50, 255), width=3)
        d.line([(x + w, y + dep), (x + w, y + dep + h)], fill=(30, 33, 38, 200), width=3)
        # cracks on front
        cx0 = x + rng.randint(10, w - 10)
        pts = [(cx0, y + dep + 2)]
        for _ in range(4):
            pts.append((pts[-1][0] + rng.randint(-9, 9), pts[-1][1] + h / 4))
        d.line(pts, fill=(20, 22, 26, 220), width=2)
        # rebar
        for _ in range(rng.randint(1, 2)):
            rx = x + rng.randint(8, w - 8)
            d.line([(rx, y + 4), (rx + rng.randint(-8, 8), y - rng.randint(8, 16))], fill=(150, 84, 44, 255), width=3)
        # rubble
        for _ in range(3):
            px, py = x + rng.randint(-8, w + 10), y + dep + h + rng.randint(2, 10)
            r = rng.randint(3, 6)
            d.ellipse((px - r, py - r, px + r, py + r), fill=(94, 98, 106, 255))
            d.ellipse((px - r, py - r, px, py), fill=(140, 146, 154, 255))
    return finish_tile(img)

def tile_base():
    rng = random.Random(2)
    img = tex(T, hx("3a4a62"), hx("52657f"), 81, grain=3, cells=(4, 8, 16))
    d = ImageDraw.Draw(img, "RGBA")
    # panels
    for i in range(0, T + 1, 64):
        d.line([(i, 0), (i, T)], fill=(14, 22, 36, 200), width=3)
        d.line([(0, i), (T, i)], fill=(14, 22, 36, 200), width=3)
        d.line([(i + 3, 0), (i + 3, T)], fill=(120, 140, 168, 90), width=2)
        d.line([(0, i + 3), (T, i + 3)], fill=(120, 140, 168, 90), width=2)
    for x in (16, 80, 144, 208):
        for y in (16, 80, 144, 208):
            d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=(24, 32, 46, 255))
            d.ellipse((x - 3, y - 3, x + 1, y + 1), fill=(140, 156, 180, 255))
    cx = cy = 128
    gold = (255, 214, 110)
    arr = np.asarray(img, np.float32)[..., :3].copy()
    screen_add(arr, glow_layer(T, T, cx, cy, 150, gold, 0.5, 1.4))
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    # dark inner disc
    m = mk(T)
    ImageDraw.Draw(m).ellipse((cx - 80, cy - 80, cx + 80, cy + 80), fill=255)
    comp(img, glow_layer(T, T, cx, cy, 82, (22, 30, 48), 1, 0.35).point(lambda v: v), m)
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse((cx - 78, cy - 78, cx + 78, cy + 78), fill=(20, 28, 44, 200))
    # glowing ring
    ring = mk(T)
    rd = ImageDraw.Draw(ring)
    rd.ellipse((cx - 86, cy - 86, cx + 86, cy + 86), fill=255)
    rd.ellipse((cx - 72, cy - 72, cx + 72, cy + 72), fill=0)
    add_glow(img, ring, gold, 10, 1.4)
    fill(img, ring, hx("fff6d0"), hx("ffc850"), bevel=0.3)
    inner = mk(T)
    idr = ImageDraw.Draw(inner)
    idr.ellipse((cx - 62, cy - 62, cx + 62, cy + 62), outline=255, width=3)
    comp(img, solid(img.size, (255, 240, 190), 150), inner)
    # chevrons pointing to the centre
    chev = mk(T)
    cd = ImageDraw.Draw(chev)
    for k in range(4):
        pts = []
        base = [(-22, -58), (0, -38), (22, -58), (22, -48), (0, -26), (-22, -48)]
        ang = math.radians(90 * k)
        pts = [(cx + x * math.cos(ang) - y * math.sin(ang), cy + x * math.sin(ang) + y * math.cos(ang)) for x, y in base]
        cd.polygon(pts, fill=255)
    add_glow(img, chev, gold, 6, 1.0)
    fill(img, chev, hx("ffffff"), hx("ffd06a"), bevel=0.2)
    # centre light
    cm = mk(T)
    ImageDraw.Draw(cm).ellipse((cx - 11, cy - 11, cx + 11, cy + 11), fill=255)
    add_glow(img, cm, (255, 240, 190), 14, 1.5)
    fill(img, cm, (255, 255, 255), hx("ffe9a8"), bevel=0)
    # corner hazard marks
    d = ImageDraw.Draw(img, "RGBA")
    for sx, sy in [(0, 0), (1, 0), (0, 1), (1, 1)]:
        px = 10 if sx == 0 else T - 10
        py = 10 if sy == 0 else T - 10
        d.rectangle((px - 4, py - 4, px + 4, py + 4), fill=(255, 214, 110, 200))
    return finish_tile(img)

TILES = {"plain": tile_plain, "forest": tile_forest, "water": tile_water, "lava": tile_lava,
         "mountain": tile_mountain, "crystal": tile_crystal, "ruin": tile_ruin, "base": tile_base}

def make_tiles():
    for k, fn in TILES.items():
        save_png(fn(), os.path.join(A, "tiles", f"t_{k}.png"))
        print("tile", k)

# ----------------------------------------------------------------------------
# ICONS
# ----------------------------------------------------------------------------
GD = os.path.join(ROOT, "scripts", "game", "game_data.gd")
INK = (6, 10, 20)

def down(img, n=64):
    return img.resize((n, n), Image.LANCZOS)

def pm(poly, size=256):
    m = mk(size)
    ImageDraw.Draw(m).polygon(S(poly), fill=255)
    return m

def em(x0, y0, x1, y1, size=256):
    m = mk(size)
    ImageDraw.Draw(m).ellipse(S([(x0, y0), (x1, y1)]) [0] + S([(x0, y0), (x1, y1)])[1], fill=255)
    return m

def rm(x0, y0, x1, y1, r, size=256):
    m = mk(size)
    ImageDraw.Draw(m).rounded_rectangle((x0 * K, y0 * K, x1 * K, y1 * K), radius=r * K, fill=255)
    return m

def rmp(x0, y0, x1, y1, r, size=256):
    m = mk(size)
    ImageDraw.Draw(m).rounded_rectangle((x0, y0, x1, y1), radius=r, fill=255)
    return m

def sub(a, b):
    return ImageChops.subtract(a, b)

def uni(*ms):
    out = ms[0]
    for m in ms[1:]:
        out = ImageChops.lighter(out, m)
    return out

def parse_table(name, nxt):
    items = {}
    try:
        txt = open(GD, encoding="utf-8").read()
        i = txt.index(f"const {name} :=")
        j = txt.index(f"const {nxt}", i)
        for line in txt[i:j].split("\n"):
            m = re.match(r'\s*"(\w+)":\s*\{"name"', line)
            if not m:
                continue
            g = re.search(r'"glyph":\s*"(\w+)"', line)
            c = re.search(r'"color":\s*Color\("(\w+)"\)', line)
            t = re.search(r'"tier":\s*(\d)', line)
            e = re.search(r'"element":\s*"(\w+)"', line)
            items[m.group(1)] = dict(glyph=g.group(1) if g else "core", color=c.group(1) if c else "ffffff",
                                     tier=int(t.group(1)) if t else 1, element=e.group(1) if e else "light")
    except Exception as ex:  # pragma: no cover
        print("WARN: could not parse", name, ex)
    return items

# --- element badges ---------------------------------------------------------
ELEM = {"fire": "ff6a2b", "water": "3aa0ff", "wind": "57e0a0", "thunder": "ffd93b", "earth": "c9954f", "light": "f2ecff"}
ELEM_GRAD = {"fire": ("fff0a0", "ff5a1f"), "water": ("e8f8ff", "3a9aff"), "wind": ("f0fff8", "3fd092"),
             "thunder": ("ffffe0", "ffc412"), "earth": ("f6e2b8", "b9822f"), "light": ("ffffff", "d2c6ff")}

def sym_fire(img, g):
    pts = [(33, 9), (40, 21), (47, 33), (45, 44), (38, 51), (28, 52), (20, 46), (18, 36), (23, 28), (27, 34), (29, 22)]
    m = mk()
    ImageDraw.Draw(m).polygon(S(cr(pts, 8)), fill=255)
    fill(img, m, hx(g[0]), hx(g[1]), glow=hx(g[1]), glow_r=10, bevel=0.0)
    pts2 = [(33, 27), (38, 37), (39, 45), (34, 50), (28, 49), (25, 43), (27, 37), (30, 41)]
    m2 = mk()
    ImageDraw.Draw(m2).polygon(S(cr(pts2, 8)), fill=255)
    fill(img, m2, (255, 255, 235), hx("ffc040"), bevel=0.0)

def sym_water(img, g):
    r, cx, cy = 15, 32, 38
    d = 28
    a = math.acos(r / d)
    t1 = (cx + r * math.sin(a), cy - r * math.cos(a))
    t2 = (cx - r * math.sin(a), cy - r * math.cos(a))
    m = mk()
    dr = ImageDraw.Draw(m)
    dr.polygon(S([(32, 10), t1, t2]), fill=255)
    dr.ellipse(S([(cx - r, cy - r)])[0] + S([(cx + r, cy + r)])[0], fill=255)
    fill(img, m, hx(g[0]), hx(g[1]), glow=hx(g[1]), glow_r=10, bevel=0.0)
    hl = mk()
    ImageDraw.Draw(hl).polygon(S(arc(32, 38, 10, 110, 200, 12) + arc(32, 38, 6.5, 200, 110, 12)), fill=255)
    comp(img, solid(img.size, (255, 255, 255), 230), hl)

def sym_wind(img, g):
    m = mk()
    d = ImageDraw.Draw(m)
    l1 = [(12, 25), (34, 25)] + arc(34, 18, 7, 90, -150, 16)[0:]
    pline(d, S(l1), 20, 255)
    l2 = [(10, 34)] + [(46, 34)] + arc(46, 41, 7, -90, 150, 16)
    pline(d, S([(10, 34), (46, 34)] + arc(46, 41, 7, -90, 160, 16)), 20, 255)
    pline(d, S([(16, 44), (28, 44)] + arc(28, 50, 5, -90, -300, 14)), 18, 255)
    fill(img, m, hx(g[0]), hx(g[1]), glow=hx(g[1]), glow_r=9, bevel=0.25)

def sym_thunder(img, g):
    pts = [(38, 8), (19, 35), (30, 35), (24, 57), (46, 27), (34, 27), (44, 8)]
    m = pm(pts)
    fill(img, m, hx(g[0]), hx(g[1]), outline=hx("a06a00"), ow=2, glow=hx(g[1]), glow_r=10, bevel=0.3)

def sym_earth(img, g):
    pts = [(32, 9), (48, 22), (45, 46), (32, 55), (19, 46), (16, 22)]
    m = pm(pts)
    fill(img, m, hx(g[0]), hx(g[1]), outline=hx("5a3a12"), ow=2, glow=hx(g[1]), glow_r=8, bevel=0.0)
    c = (32, 31)
    tris = [([pts[0], pts[1], c], (255, 255, 255, 70)), ([pts[1], pts[2], c], (0, 0, 0, 40)), ([pts[2], pts[3], c], (0, 0, 0, 90)),
            ([pts[3], pts[4], c], (0, 0, 0, 110)), ([pts[4], pts[5], c], (0, 0, 0, 40)), ([pts[5], pts[0], c], (255, 255, 255, 120))]
    for tp, col in tris:
        comp(img, solid(img.size, col[:3], col[3]), pm(tp))
    d = ImageDraw.Draw(img, "RGBA")
    for a, b in zip(pts, pts[1:] + pts[:1]):
        d.line(S([a, c]), fill=(90, 58, 18, 150), width=3)
    d.line(S([pts[5], pts[0], pts[1]]), fill=(255, 245, 220, 200), width=4)

def sym_light(img, g):
    pts = []
    for i in range(16):
        r = 22 if i % 2 == 0 else 7
        a = math.radians(i * 22.5 - 90)
        pts.append((32 + r * math.cos(a), 32 + r * math.sin(a)))
    m = pm(pts)
    fill(img, m, hx(g[0]), hx(g[1]), glow=(220, 210, 255), glow_r=10, glow_s=1.4, bevel=0.0)
    c = em(24, 24, 40, 40)
    fill(img, c, (255, 255, 255), hx("e6dcff"), glow=(255, 255, 255), glow_r=6, bevel=0.0)

SYM = {"fire": sym_fire, "water": sym_water, "wind": sym_wind, "thunder": sym_thunder, "earth": sym_earth, "light": sym_light}

def circ(r, cx=128, cy=128):
    m = mk()
    ImageDraw.Draw(m).ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    return m

def badge(el):
    c = hx(ELEM[el])
    img = new(256)
    outer = circ(118)
    add_glow(img, outer, c, 9, 0.9)
    comp(img, vgrad(256, 256, lit(c, .6), drk(c, .5)), outer)
    comp(img, solid(img.size, (0, 0, 0), 150), circ(110))
    comp(img, vgrad(256, 256, drk(c, .72), drk(c, .9)), circ(106))
    comp(img, glow_layer(256, 256, 128, 118, 110, c, 0.55, 1.2), circ(106))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse((128 - 98, 128 - 98, 128 + 98, 128 + 98), outline=lit(c, .3) + (110,), width=3)
    # glassy highlight along the top rim
    hl = mk()
    ImageDraw.Draw(hl).polygon(arc(128, 128, 112, 200, 330, 30) + arc(128, 128, 104, 330, 200, 30), fill=255)
    comp(img, solid(img.size, (255, 255, 255), 120), hl)
    SYM[el](img, ELEM_GRAD[el])
    return down(img)

def make_element_icons():
    for el in ELEM:
        save_png(badge(el), os.path.join(A, "icons", f"el_{el}.png"))
        print("icon el", el)

# --- materials ----------------------------------------------------------------
def shadow_ellipse(img, cx, cy, rx, ry, a=110):
    m = mk()
    ImageDraw.Draw(m).ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=255)
    comp(img, solid(img.size, (0, 0, 0), a), m.filter(ImageFilter.GaussianBlur(6)))

def draw_crystal(img, x, by, hw, h, col, tilt=0.0, glow=True):
    tip = (x + h * tilt, by - h)
    sh_ = h * 0.76
    tl = (x - hw + sh_ * tilt, by - sh_)
    tr = (x + hw + sh_ * tilt, by - sh_)
    bl, br, bm = (x - hw, by), (x + hw, by), (x - hw * .1, by + hw * .35)
    whole = mk()
    ImageDraw.Draw(whole).polygon([tip, tl, bl, bm, br, tr], fill=255)
    if glow:
        add_glow(img, whole, col, 12, 1.1)
    comp(img, solid(img.size, INK), whole.filter(ImageFilter.MaxFilter(7)))
    for pts, c1, c2 in [([tip, tl, bl, bm], lit(col, .65), col), ([tip, bm, br, tr], lit(col, .1), drk(col, .55))]:
        m = mk()
        ImageDraw.Draw(m).polygon(pts, fill=255)
        comp(img, vgrad(256, 256, c1, c2), m)
    d = ImageDraw.Draw(img, "RGBA")
    d.line([tip, bm], fill=lit(col, .85) + (230,), width=4)
    d.line([tip, tl, bl], fill=(255, 255, 255, 190), width=4)
    d.polygon([tip, tl, ((tl[0] + tr[0]) / 2, tl[1] - 4), tr], fill=(255, 255, 255, 70))

def mat_alloy():
    img = new(256)
    shadow_ellipse(img, 128, 218, 90, 14, 130)
    col = hx("b8c4d8")
    def ingot(x, y, w, h, dx=30, dy=-22):
        front = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
        top = [(x, y), (x + dx, y + dy), (x + w + dx, y + dy), (x + w, y)]
        side = [(x + w, y), (x + w + dx, y + dy), (x + w + dx, y + h + dy), (x + w, y + h)]
        for pts, c1, c2 in [(front, lit(col, .35), drk(col, .15)), (side, drk(col, .3), drk(col, .55)), (top, lit(col, .8), lit(col, .35))]:
            m = mk()
            ImageDraw.Draw(m).polygon(pts, fill=255)
            comp(img, solid(img.size, INK), m.filter(ImageFilter.MaxFilter(7)))
        for pts, c1, c2 in [(side, drk(col, .3), drk(col, .55)), (front, lit(col, .4), drk(col, .15)), (top, lit(col, .85), lit(col, .4))]:
            m = mk()
            ImageDraw.Draw(m).polygon(pts, fill=255)
            comp(img, vgrad(256, 256, c1, c2), m)
        d = ImageDraw.Draw(img, "RGBA")
        d.line([(x + 6, y + 6), (x + w - 6, y + 6)], fill=(255, 255, 255, 150), width=4)
        d.line([(x, y), (x + dx, y + dy), (x + w + dx, y + dy)], fill=(255, 255, 255, 200), width=3)
        d.polygon([(x + 12, y + 14), (x + w - 12, y + 14), (x + w - 18, y + h - 8), (x + 18, y + h - 8)], outline=(30, 40, 60, 90))
    ingot(30, 160, 84, 44)
    ingot(112, 160, 84, 44)
    ingot(70, 112, 84, 44)
    add_glow(img, em(120, 90, 136, 106), (255, 255, 255), 6, 0.0)
    return down(img)

def mat_crystal():
    img = new(256)
    shadow_ellipse(img, 128, 222, 80, 12, 120)
    c = hx("52d6ff")
    draw_crystal(img, 76, 210, 26, 100, lit(c, .1) if False else hx("3a9cff"), -0.08)
    draw_crystal(img, 178, 214, 24, 84, hx("63e4ff"), 0.1)
    draw_crystal(img, 128, 224, 38, 176, c, 0.03)
    d = ImageDraw.Draw(img, "RGBA")
    for x, y, r in [(176, 60, 16), (60, 100, 10)]:
        d.polygon([(x, y - r), (x + r * .22, y - r * .22), (x + r, y), (x + r * .22, y + r * .22), (x, y + r), (x - r * .22, y + r * .22), (x - r, y), (x - r * .22, y - r * .22)], fill=(255, 255, 255, 235))
    return down(img)

def mat_cell():
    base = new(256)
    c = hx("d6ff4a")
    body = rmp(76, 50, 180, 232, 22)
    add_glow(base, body, c, 12, 0.7)
    cap = rmp(106, 22, 150, 56, 8)
    fill(base, cap, hx("e8eef8"), hx("8a98b0"), outline=INK, ow=3, bevel=0.4)
    comp(base, solid(base.size, INK), body.filter(ImageFilter.MaxFilter(7)))
    comp(base, vgrad(256, 256, hx("8a9bb4"), hx("2c384c")), body)
    inner = rmp(88, 66, 168, 218, 14)
    comp(base, vgrad(256, 256, hx("0c1420"), hx("18243a")), inner)
    # charge bars
    for i in range(4):
        y1 = 76 + i * 36
        bar = rmp(98, y1, 158, y1 + 28, 6)
        t = i / 3
        fill(base, bar, lit(hx("e6ff6a"), .3), mix(hx("a8e830"), hx("e8ff50"), 1 - t), bevel=0.35, glow=c, glow_r=5, glow_s=0.8)
    d = ImageDraw.Draw(base, "RGBA")
    d.rounded_rectangle((90, 52, 100, 220), radius=4, fill=(255, 255, 255, 70))
    img = new(256)
    img.alpha_composite(rot(base, -22, (128, 140)))
    sh = new(256)
    shadow_ellipse(sh, 128, 238, 70, 10, 110)
    sh.alpha_composite(img)
    return down(sh)

def mat_shard():
    img = new(256)
    c = hx("d46bff")
    # aura wisps
    wisp = mk()
    wd = ImageDraw.Draw(wisp)
    for k in range(3):
        pts = [(128 + (40 + t * 5) * math.cos(t * .28 + k * 2.1), 140 + (40 + t * 5) * 0.9 * math.sin(t * .28 + k * 2.1)) for t in range(2, 20)]
        wd.line(pts, fill=255, width=6)
    comp(img, solid(img.size, lit(c, .35), 120), wisp.filter(ImageFilter.GaussianBlur(1.5)))
    add_glow(img, wisp, c, 6, 0.8)
    def shard(pts, c1):
        m = mk()
        ImageDraw.Draw(m).polygon(pts, fill=255)
        add_glow(img, m, c1, 14, 1.0)
        comp(img, solid(img.size, INK), m.filter(ImageFilter.MaxFilter(7)))
        cx = sum(p[0] for p in pts) / len(pts)
        cy = sum(p[1] for p in pts) / len(pts)
        n = len(pts)
        for i in range(n):
            tri = [pts[i], pts[(i + 1) % n], (cx, cy)]
            mm = mk()
            ImageDraw.Draw(mm).polygon(tri, fill=255)
            ang = math.atan2((pts[i][1] + pts[(i + 1) % n][1]) / 2 - cy, (pts[i][0] + pts[(i + 1) % n][0]) / 2 - cx)
            lt = 0.5 + 0.5 * math.cos(ang + 2.4)
            col = mix(drk(c1, .6), lit(c1, .7), lt)
            comp(img, solid(img.size, col), mm)
        d = ImageDraw.Draw(img, "RGBA")
        d.line(pts[:3], fill=(255, 255, 255, 190), width=4)
    shard([(132, 22), (176, 118), (158, 150), (182, 222), (108, 238), (84, 150), (104, 104)], c)
    shard([(52, 142), (76, 176), (66, 218), (36, 196)], hx("b050f0"))
    d = ImageDraw.Draw(img, "RGBA")
    for x, y, r in [(190, 70, 12), (60, 80, 8), (200, 180, 7)]:
        d.polygon([(x, y - r), (x + r * .25, y - r * .25), (x + r, y), (x + r * .25, y + r * .25), (x, y + r), (x - r * .25, y + r * .25), (x - r, y), (x - r * .25, y - r * .25)], fill=(255, 235, 255, 230))
    return down(img)

def make_material_icons():
    for k, fn in {"alloy": mat_alloy, "crystal": mat_crystal, "cell": mat_cell, "shard": mat_shard}.items():
        save_png(fn(), os.path.join(A, "icons", f"mat_{k}.png"))
        print("icon mat", k)

# --- equipment ----------------------------------------------------------------
GOLD = hx("ffcc33")

def rmask(inset, rad):
    m = mk()
    ImageDraw.Draw(m).rounded_rectangle((inset, inset, 256 - inset, 256 - inset), radius=rad, fill=255)
    return m

def eq_plate(tier, tint):
    img = new(256)
    outer = rmask(8, 46)
    if tier == 3:
        add_glow(img, outer, GOLD, 9, 1.5)
    comp(img, solid(img.size, INK), outer)
    base_in = rmask(16, 38)
    comp(img, vgrad(256, 256, hx("1a2a48"), hx("0a1222")), outer)
    comp(img, glow_layer(256, 256, 128, 120, 150, tint, 0.28, 1.4), rmask(14, 40))
    if tier == 1:
        bc = mix(tint, hx("6a7a96"), .45)
        fill(img, sub(outer, rmask(16, 38)), lit(bc, .35), drk(bc, .3), bevel=0.3)
    elif tier == 2:
        bc = mix(tint, hx("8aa0c0"), .35)
        fill(img, sub(outer, rmask(14, 40)), lit(bc, .4), drk(bc, .25), bevel=0.3)
        fill(img, sub(rmask(22, 33), rmask(26, 30)), lit(bc, .3), drk(bc, .2), bevel=0.0)
    else:
        fill(img, sub(outer, rmask(21, 34)), hx("fff2b0"), hx("c28a14"), bevel=0.45)
        fill(img, sub(rmask(27, 29), rmask(30, 26)), lit(tint, .4), tint, bevel=0.0)
    return img

def G(img, mask, tint, **kw):
    kw.setdefault("outline", INK)
    kw.setdefault("ow", 3)
    kw.setdefault("bevel", 0.5)
    fill(img, mask, lit(tint, kw.pop("tl", .55)), drk(tint, kw.pop("td", .3)), **kw)

def glyph_claw(img, t):
    for i, (ox, by) in enumerate([(0, 54), (11, 57), (22, 53)]):
        pts = crescent((15 + ox, 10), (12 + ox, 26), (22 + ox, 42), (34 + ox, by), 5.2)
        m = mk()
        ImageDraw.Draw(m).polygon(S(pts), fill=255)
        G(img, m, t, glow=t, glow_r=7, glow_s=0.8)

def glyph_cannon(img, t):
    breech = rm(8, 25, 26, 44, 4)
    G(img, breech, drk(t, .15), tl=.35)
    grip = pm([(12, 42), (21, 42), (19, 54), (11, 54)])
    G(img, grip, drk(t, .35), tl=.2)
    barrel = rm(24, 28, 49, 40, 2)
    G(img, barrel, t)
    rib = rm(33, 25, 38, 43, 1.5)
    G(img, rib, drk(t, .2), tl=.3)
    muz = rm(47, 24, 54, 44, 2.5)
    G(img, muz, lit(t, .1))
    comp(img, glow_layer(256, 256, 58 * K, 34 * K, 20 * K, lit(t, .6), 1.0, 1.6))
    mu = em(54, 30, 60, 38)
    fill(img, mu, (255, 255, 255), lit(t, .5), bevel=0, glow=t, glow_r=6)
    d = ImageDraw.Draw(img, "RGBA")
    d.line(S([(12, 29), (24, 29)]), fill=(255, 255, 255, 150), width=4)
    d.line(S([(26, 31), (46, 31)]), fill=(255, 255, 255, 140), width=3)

def glyph_fang(img, t):
    pts = bez((14, 9), (8, 30), (22, 49), (50, 56), 28) + bez((50, 56), (38, 40), (40, 24), (38, 9), 28)[1:]
    m = mk()
    ImageDraw.Draw(m).polygon(S(pts), fill=255)
    G(img, m, t, glow=t, glow_r=9, glow_s=1.1, tl=.7, td=.2)
    # inner edge glow / ridge
    ridge = bez((22, 12), (19, 30), (29, 44), (44, 52), 24)
    d = ImageDraw.Draw(img, "RGBA")
    d.line(S(ridge), fill=(255, 255, 255, 190), width=5)
    base = rm(12, 5, 40, 13, 3)
    G(img, base, drk(t, .35), tl=.2, glow=None)
    d.ellipse(S([(23, 6.5)])[0] + S([(29, 11.5)])[0], fill=lit(t, .8) + (255,))

def glyph_plate(img, t):
    pts = [(12, 13), (25, 13), (32, 20), (39, 13), (52, 13), (55, 26), (47, 34), (43, 53), (21, 53), (17, 34), (9, 26)]
    m = mk()
    ImageDraw.Draw(m).polygon(S(pts), fill=255)
    G(img, m, t, glow=t, glow_r=5, glow_s=0.5)
    inner = pm([(22, 24), (32, 29), (42, 24), (40, 46), (24, 46)])
    fill(img, inner, drk(t, .3), drk(t, .6), outline=None, bevel=0.3)
    d = ImageDraw.Draw(img, "RGBA")
    d.line(S([(32, 20), (32, 52)]), fill=lit(t, .6) + (210,), width=4)
    for x, y in [(15, 25), (49, 25), (24, 49), (40, 49)]:
        d.ellipse(S([(x - 1.6, y - 1.6)])[0] + S([(x + 1.6, y + 1.6)])[0], fill=INK + (255,))
        d.ellipse(S([(x - 1.2, y - 1.4)])[0] + S([(x + .3, y + .2)])[0], fill=lit(t, .8) + (255,))

def glyph_shield(img, t):
    top = bez((13, 14), (22, 8), (42, 8), (51, 14), 14)
    right = bez((51, 14), (52, 34), (50, 44), (32, 57), 20)
    left = bez((32, 57), (14, 44), (12, 34), (13, 14), 20)
    pts = top + right[1:] + left[1:]
    m = mk()
    ImageDraw.Draw(m).polygon(S(pts), fill=255)
    G(img, m, t, glow=t, glow_r=8, glow_s=0.9)
    cx, cy = 32, 33
    ip = [(cx + (x - cx) * .74, cy + (y - cy) * .76) for x, y in pts]
    im = mk()
    ImageDraw.Draw(im).polygon(S(ip), fill=255)
    fill(img, im, drk(t, .45), drk(t, .75), outline=None, bevel=0.35)
    gem = pm([(32, 22), (40, 32), (32, 46), (24, 32)])
    fill(img, gem, (255, 255, 255), lit(t, .15), outline=INK, ow=2, bevel=0.0, glow=lit(t, .5), glow_r=8)
    comp(img, solid(img.size, t, 120), pm([(32, 22), (40, 32), (32, 36)]))
    comp(img, solid(img.size, (255, 255, 255), 170), pm([(32, 22), (24, 32), (32, 33)]))

def glyph_scale(img, t):
    clip = mk()
    ImageDraw.Draw(clip).polygon(S(cr([(32, 7), (52, 18), (52, 40), (32, 57), (12, 40), (12, 18)], 8)), fill=255)
    add_glow(img, clip, t, 7, 0.9)
    comp(img, solid(img.size, INK), clip.filter(ImageFilter.MaxFilter(7)))
    comp(img, solid(img.size, drk(t, .75)), clip)
    for r in range(7, -1, -1):
        y = 12 + r * 6.6
        xs = [8 + k * 12 + (6 if r % 2 else 0) for k in range(0, 6)]
        for x in xs:
            m = mk()
            ImageDraw.Draw(m).ellipse(S([(x - 7.6, y - 7.6)])[0] + S([(x + 7.6, y + 7.6)])[0], fill=255)
            m = ImageChops.multiply(m, clip)
            fill(img, m, lit(t, .6), drk(t, .2), outline=drk(t, .75), ow=2, bevel=0.5, bb=(0, int((y - 7.6) * K), 256, int((y + 7.6) * K)))
            d = ImageDraw.Draw(img, "RGBA")
    # rim
    ring = sub(clip, mk() if False else clip.filter(ImageFilter.MinFilter(9)))
    comp(img, solid(img.size, lit(t, .5), 200), ring)

def glyph_thruster(img, t):
    fl = mk()
    ImageDraw.Draw(fl).polygon(S(cr([(32, 62), (24, 46), (26, 40), (38, 40), (40, 46)], 8)), fill=255)
    fill(img, fl, hx("ffe27a"), hx("ff5a1f"), bevel=0, glow=hx("ff7a1a"), glow_r=9, glow_s=1.2)
    core = mk()
    ImageDraw.Draw(core).polygon(S(cr([(32, 56), (28, 46), (29, 41), (35, 41), (36, 46)], 6)), fill=255)
    fill(img, core, (255, 255, 255), hx("fff0a0"), bevel=0)
    bell = pm([(24, 28), (40, 28), (46, 42), (18, 42)])
    G(img, bell, t)
    body = rm(23, 8, 41, 30, 4)
    G(img, body, t, tl=.6)
    ring = rm(20, 24, 44, 30, 2)
    G(img, ring, drk(t, .2), tl=.4)
    d = ImageDraw.Draw(img, "RGBA")
    d.line(S([(26, 12), (26, 24)]), fill=(255, 255, 255, 170), width=4)
    d.line(S([(22, 38), (42, 38)]), fill=INK + (200,), width=3)

def glyph_sensor(img, t):
    c = (28, 36)
    stand = pm([(20, 56), (36, 56), (32, 48), (24, 48)])
    G(img, stand, drk(t, .3), tl=.3)
    stem = rm(26.5, 42, 31.5, 52, 1.5)
    G(img, stem, drk(t, .2), tl=.3)
    pts = arc(28, 34, 20, 40, 220, 28)
    dish = mk()
    ImageDraw.Draw(dish).polygon(S(pts), fill=255)
    G(img, dish, t, glow=t, glow_r=8, glow_s=0.8)
    inner = mk()
    ImageDraw.Draw(inner).polygon(S(arc(28, 34, 15.5, 42, 218, 24)), fill=255)
    fill(img, inner, drk(t, .5), lit(t, .1), outline=None, bevel=0.0)
    d = ImageDraw.Draw(img, "RGBA")
    d.line(S([(28, 34), (42, 20)]), fill=lit(t, .7) + (255,), width=5)
    fp = em(39, 17, 46, 24)
    fill(img, fp, (255, 255, 255), lit(t, .4), outline=INK, ow=2, bevel=0, glow=t, glow_r=6)
    for r in (9, 15):
        a = mk()
        pline(ImageDraw.Draw(a), S(arc(42.5, 20.5, r, -85, -5, 14)), 12, 255)
        fill(img, a, lit(t, .7), t, outline=None, bevel=0, glow=t, glow_r=4, glow_s=0.8)

def glyph_repair(img, t):
    w = mk()
    wd = ImageDraw.Draw(w)
    wd.rounded_rectangle((27 * K, 24 * K, 37 * K, 56 * K), radius=5 * K, fill=255)
    wd.ellipse((20 * K, 6 * K, 44 * K, 30 * K), fill=255)
    wd.rectangle((29 * K, 2 * K, 35 * K, 17 * K), fill=0)
    wd.ellipse((29.5 * K, 48 * K, 34.5 * K, 53 * K), fill=0)
    w = w.rotate(-42, resample=Image.BICUBIC, center=(32 * K + 14, 34 * K + 4))
    wc = mix(hx("c8d4e8"), t, .35)
    G(img, w, wc, glow=wc, glow_r=4, glow_s=0.4)
    pl = mk()
    pd = ImageDraw.Draw(pl)
    pd.rounded_rectangle((11 * K, 18 * K, 33 * K, 26 * K), radius=3 * K, fill=255)
    pd.rounded_rectangle((18 * K, 11 * K, 26 * K, 33 * K), radius=3 * K, fill=255)
    pl = ImageChops.offset(pl, 0, 0)
    pl = ImageChops.offset(pl, -2 * K, 0)
    pl = ImageChops.offset(pl, 0, 0)
    G(img, pl, t, glow=t, glow_r=9, glow_s=1.2, tl=.75, td=.1)

def hexpts(cx, cy, r, rot_=0):
    return [(cx + r * math.cos(math.radians(60 * i + rot_)), cy + r * math.sin(math.radians(60 * i + rot_))) for i in range(6)]

def glyph_core(img, t):
    outer = pm(hexpts(32, 32, 24, 30))
    G(img, outer, drk(t, .1), glow=t, glow_r=10, glow_s=1.0, tl=.35)
    mid = pm(hexpts(32, 32, 17.5, 30))
    fill(img, mid, drk(t, .7), drk(t, .85), outline=INK, ow=2, bevel=0.3)
    inner = pm(hexpts(32, 32, 12, 30))
    fill(img, inner, lit(t, .85), t, outline=None, bevel=0.3)
    comp(img, glow_layer(256, 256, 128, 128, 80, (255, 255, 255), 0.9, 2.0), inner)
    c = em(28, 28, 36, 36)
    fill(img, c, (255, 255, 255), (255, 255, 255), bevel=0, glow=lit(t, .6), glow_r=6)
    d = ImageDraw.Draw(img, "RGBA")
    for i in range(6):
        a = math.radians(60 * i + 30)
        d.line(S([(32 + 12 * math.cos(a), 32 + 12 * math.sin(a)), (32 + 17.5 * math.cos(a), 32 + 17.5 * math.sin(a))]), fill=lit(t, .6) + (230,), width=3)

def glyph_reactor(img, t):
    comp(img, glow_layer(256, 256, 128, 128, 120, t, 0.8, 1.8))
    specs = [(24, 4.2, [(15, 150), (175, 305), (330, 345)]), (17, 4.0, [(0, 360)]), (10.5, 3.4, [(30, 330)])]
    for r, w, segs in specs:
        m = mk()
        for a0, a1 in segs:
            pline(ImageDraw.Draw(m), S(arc(32, 32, r, a0, a1, 40)), w * K, 255)
        add_glow(img, m, t, 6, 0.9)
        comp(img, solid(img.size, INK), m.filter(ImageFilter.MaxFilter(5)))
        fill(img, m, lit(t, .65), t, outline=None, bevel=0.35)
    c = em(26.5, 26.5, 37.5, 37.5)
    fill(img, c, (255, 255, 255), lit(t, .7), bevel=0, glow=lit(t, .5), glow_r=10, glow_s=1.5)
    d = ImageDraw.Draw(img, "RGBA")
    for a in (0, 90, 180, 270):
        ar = math.radians(a)
        d.polygon(S([(32 + 7 * math.cos(ar), 32 + 7 * math.sin(ar)),
                     (32 + 14 * math.cos(ar + .15), 32 + 14 * math.sin(ar + .15)),
                     (32 + 14 * math.cos(ar - .15), 32 + 14 * math.sin(ar - .15))]), fill=(255, 255, 255, 160))

GLYPHS = {"claw": glyph_claw, "cannon": glyph_cannon, "fang": glyph_fang, "plate": glyph_plate, "shield": glyph_shield,
          "scale": glyph_scale, "thruster": glyph_thruster, "sensor": glyph_sensor, "repair": glyph_repair,
          "core": glyph_core, "reactor": glyph_reactor}

def equip_icon(info):
    t = hx(info["color"])
    img = eq_plate(info["tier"], t)
    GLYPHS.get(info["glyph"], glyph_core)(img, t)
    return down(img)

def make_equip_icons():
    eq = parse_table("EQUIP", "SETS")
    for k, info in eq.items():
        save_png(equip_icon(info), os.path.join(A, "icons", f"eq_{k}.png"))
        print("icon eq", k, info["glyph"], info["tier"])

# --- souls --------------------------------------------------------------------
def soul_orb(sid, info):
    c = hx(info["color"])
    img = new(256)
    cx, cy, r = 128, 132, 76
    comp(img, glow_layer(256, 256, cx, cy, 126, c, 0.85, 1.5))
    # orbiting sparks
    rng = random.Random(abs(hash(sid)) % 1000 if False else sum(map(ord, sid)))
    disk = circ(r, cx, cy)
    flat = new(256)
    two_tone = sid in ("yellow_dragon_soul", "taiji_soul")
    if two_tone:
        if sid == "taiji_soul":
            ca, cb = hx("f4f0ff"), hx("3a2f9a")
        else:
            ca, cb = hx("ffd24a"), hx("ff5a3b")
        flat.alpha_composite(solid(flat.size, cb))
        half = mk()
        hd = ImageDraw.Draw(half)
        hd.pieslice((cx - r, cy - r, cx + r, cy + r), 90, 270, fill=255)
        comp(flat, solid(flat.size, ca), half)
        top = circ(r // 2, cx, cy - r // 2)
        bot = circ(r // 2, cx, cy + r // 2)
        comp(flat, solid(flat.size, ca), top)
        comp(flat, solid(flat.size, cb), bot)
        comp(flat, solid(flat.size, cb), circ(r // 7, cx, cy - r // 2))
        comp(flat, solid(flat.size, ca), circ(r // 7, cx, cy + r // 2))
        flat = rot(flat, 18 if sid == "taiji_soul" else -25, (cx, cy))
        # soft swirl glints
        sw = mk()
        pline(ImageDraw.Draw(sw), arc(cx, cy, r * .78, 200, 300, 20), 7, 255)
        flat_sw = solid(flat.size, (255, 255, 255), 90)
        comp(flat, flat_sw, sw.filter(ImageFilter.GaussianBlur(2)))
    else:
        flat.alpha_composite(vgrad(256, 256, lit(c, .15), drk(c, .35)))
        sw = mk()
        sd = ImageDraw.Draw(sw)
        arms = 2 + sum(map(ord, sid)) % 3
        dirn = 1 if sum(map(ord, sid)) % 2 else -1
        for k in range(arms):
            a0 = k * 2 * math.pi / arms
            pts = []
            for i in range(40):
                tt = i / 39
                rr = 6 + tt * (r - 4)
                ang = a0 + dirn * tt * 3.4
                pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
            sd.line(pts, fill=255, width=16, joint="curve")
        comp(flat, solid(flat.size, lit(c, .55), 190), sw.filter(ImageFilter.GaussianBlur(3)))
        comp(flat, solid(flat.size, (255, 255, 255), 120), sw.filter(ImageFilter.GaussianBlur(1)).filter(ImageFilter.MinFilter(5)))
        comp(flat, glow_layer(256, 256, cx, cy, 36, lit(c, .8), 0.9, 1.5))
    # outline + body
    comp(img, solid(img.size, INK), circ(r + 6, cx, cy))
    comp(img, flat, disk)
    # sphere shading
    ys, xs = np.mgrid[0:256, 0:256].astype(np.float32)
    dh = np.sqrt((xs - (cx - 26)) ** 2 + (ys - (cy - 30)) ** 2) / (r * 1.5)
    dc = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2) / r
    hl = np.clip(1 - dh, 0, 1) ** 2 * 0.5
    shd = np.clip((dc - 0.45) / 0.55, 0, 1) ** 2.2 * 0.62 * np.clip((xs - cx + ys - cy) / (r * 1.0) + 0.9, 0, 1)
    arr = np.zeros((256, 256, 4), np.uint8)
    arr[..., :3] = 255
    arr[..., 3] = (hl * 255).astype(np.uint8)
    comp(img, Image.fromarray(arr, "RGBA"), disk)
    arr[..., :3] = 0
    arr[..., 3] = (np.clip(shd, 0, 1) * 255).astype(np.uint8)
    comp(img, Image.fromarray(arr, "RGBA"), disk)
    # rim light
    rim = sub(circ(r, cx, cy), circ(r - 6, cx, cy))
    ang_mask = mk()
    ImageDraw.Draw(ang_mask).polygon([(cx, cy)] + arc(cx, cy, r + 10, 170, 330, 20), fill=255)
    comp(img, solid(img.size, (255, 255, 255), 190), ImageChops.multiply(rim, ang_mask.filter(ImageFilter.GaussianBlur(6))))
    comp(img, solid(img.size, lit(c, .5), 110), rim)
    # specular
    sp = mk()
    ImageDraw.Draw(sp).ellipse((cx - 52, cy - 58, cx - 14, cy - 34), fill=255)
    sp = sp.rotate(35, center=(cx - 33, cy - 46)).filter(ImageFilter.GaussianBlur(2))
    comp(img, solid(img.size, (255, 255, 255), 235), sp)
    d = ImageDraw.Draw(img, "RGBA")
    # sparkles
    for x, y, rr in [(205, 66, 12), (46, 190, 9), (214, 196, 7)]:
        d.polygon([(x, y - rr), (x + rr * .22, y - rr * .22), (x + rr, y), (x + rr * .22, y + rr * .22), (x, y + rr), (x - rr * .22, y + rr * .22), (x - rr, y), (x - rr * .22, y - rr * .22)], fill=lit(c, .85) + (240,))
    return down(img)

def make_soul_icons():
    souls = parse_table("SOULS", "RECIPES")
    for k, info in souls.items():
        save_png(soul_orb(k, info), os.path.join(A, "icons", f"soul_{k}.png"))
        print("icon soul", k)


# ----------------------------------------------------------------------------
# UI BACKGROUNDS
# ----------------------------------------------------------------------------
W, H = 1280, 720
ORANGE = hx("ff7a1a")
CYAN = hx("35d0ff")
NAVY = hx("0b1220")
STEEL = hx("2c4363")

def grad_arr(stops, w=W, h=H):
    ys = np.linspace(0, 1, h, dtype=np.float32)
    pos = [p for p, _ in stops]
    out = np.zeros((h, w, 3), np.float32)
    for ch in range(3):
        col = np.interp(ys, pos, [c[ch] for _, c in stops])
        out[:, :, ch] = col[:, None]
    return out

def vignette(arr, strength=0.55, power=2.0, cx=0.5, cy=0.5):
    h, w = arr.shape[:2]
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((xs / w - cx) / 0.72) ** 2 + ((ys / h - cy) / 0.72) ** 2)
    arr *= (1 - strength * np.clip(d, 0, 1.3) ** power)[..., None]

def to_img(arr, noise=1.0, seed=0):
    if noise:
        arr = arr + np.random.RandomState(seed).normal(0, noise, arr.shape[:2] + (1,)).astype(np.float32)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")

def save_bg(img, path, limit=700 * 1024):
    mkdir(path)
    img.save(path, optimize=True)
    size = os.path.getsize(path)
    if size > limit:
        q = img.quantize(colors=256, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG)
        q.save(path, optimize=True)
        print("   (quantized %s: %d -> %d KB)" % (os.path.basename(path), size // 1024, os.path.getsize(path) // 1024))

def layer_ss(drawfn, ss=2):
    im = Image.new("RGBA", (W * ss, H * ss), (0, 0, 0, 0))
    drawfn(ImageDraw.Draw(im), ss)
    return im.resize((W, H), Image.LANCZOS)

def glow_add(arr, layer, radius, k=1.0, sharp=0.0):
    if radius:
        screen_add(arr, layer.filter(ImageFilter.GaussianBlur(radius)), k)
    if sharp:
        screen_add(arr, layer, sharp)

def el_glow(arr, cx, cy, rx, ry, color, strength=1.0, power=2.0):
    x0, x1 = max(0, int(cx - rx)), min(W, int(cx + rx) + 1)
    y0, y1 = max(0, int(cy - ry)), min(H, int(cy + ry) + 1)
    if x1 <= x0 or y1 <= y0:
        return
    ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    d = np.sqrt(((xs - cx) / rx) ** 2 + ((ys - cy) / ry) ** 2)
    a = np.clip(1 - d, 0, 1) ** power * strength
    arr[y0:y1, x0:x1] += a[..., None] * np.array(color, np.float32)

def calm_mask(x0, y0, x1, y1, blur=60, amount=0.72):
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).rectangle((x0, y0, x1, y1), fill=255)
    m = np.asarray(m.filter(ImageFilter.GaussianBlur(blur)), np.float32) / 255.0
    return 1 - amount * np.clip(m * 1.4, 0, 1)

def hex_grid(d, ss, size, color, ox=0, oy=0, width=1):
    w = math.sqrt(3) * size
    rows = int(H / (1.5 * size)) + 3
    cols = int(W / w) + 3
    for r in range(-1, rows):
        for c in range(-1, cols):
            cx = ox + c * w + (w / 2 if r % 2 else 0)
            cy = oy + r * 1.5 * size
            pts = [((cx + size * math.cos(math.radians(60 * i + 30))) * ss, (cy + size * math.sin(math.radians(60 * i + 30))) * ss) for i in range(6)]
            d.line(pts + [pts[0]], fill=color, width=width * ss // 2 or 1)

def buildings(rng, y_base, hmin, hmax, wmin, wmax, color, win=None, win_p=0.12, ss=2, d=None, x_start=-30):
    x = x_start
    while x < W + 40:
        w = rng.randint(wmin, wmax)
        h = rng.randint(hmin, hmax)
        top = y_base - h
        style = rng.random()
        pts = [(x, y_base + 300), (x, top + rng.randint(0, 14))]
        if style < 0.28:
            pts += [(x + w * .35, top), (x + w * .55, top + rng.randint(12, 44)), (x + w, top + rng.randint(0, 30))]
        elif style < 0.5:
            pts += [(x + w * .25, top), (x + w * .25, top - rng.randint(10, 34)), (x + w * .7, top - rng.randint(0, 20)), (x + w * .7, top + 6), (x + w, top + 6)]
        elif style < 0.62:
            pts += [(x + w * .5, top - rng.randint(20, 50)), (x + w, top + rng.randint(0, 10))]
        else:
            pts += [(x + w, top + rng.randint(0, 8))]
        pts += [(x + w, y_base + 300)]
        d.polygon([(px * ss, py * ss) for px, py in pts], fill=color)
        if rng.random() < 0.45:
            ax = x + w * rng.uniform(.2, .8)
            d.line([(ax * ss, top * ss), (ax * ss, (top - rng.randint(16, 46)) * ss)], fill=color, width=2 * ss // 2 or 1)
        if win is not None:
            for wy in range(int(top + 12), int(y_base), 11):
                for wx in range(int(x + 6), int(x + w - 8), 9):
                    if rng.random() < win_p:
                        d.rectangle((wx * ss, wy * ss, (wx + 3) * ss, (wy + 4) * ss), fill=win)
        x += int(w * rng.uniform(0.55, 0.95))

def mecha_head(d, ss, cx, by, s, color, eye):
    def P(pts):
        return [((cx + x * s) * ss, (by + y * s) * ss) for x, y in pts]
    d.polygon(P([(-62, 40), (-62, -70), (-44, -112), (-20, -128), (20, -128), (44, -112), (62, -70), (62, 40)]), fill=color)
    d.polygon(P([(-14, -126), (-80, -230), (-34, -128)]), fill=color)
    d.polygon(P([(14, -126), (80, -230), (34, -128)]), fill=color)
    d.polygon(P([(-62, -60), (-86, -30), (-70, 20), (-62, 10)]), fill=color)
    d.polygon(P([(62, -60), (86, -30), (70, 20), (62, 10)]), fill=color)
    d.polygon(P([(-40, -80), (40, -80), (34, -66), (-34, -66)]), fill=eye)

def make_title():
    rng = random.Random(7)
    arr = grad_arr([(0, hx("050810")), (0.32, hx("0a1226")), (0.58, hx("14213f")), (0.74, hx("2b2f55")), (0.78, hx("1a1c34")), (1, hx("070a14"))])
    calm = calm_mask(340, 60, 940, 260)[..., None]
    # horizon glows
    el_glow(arr, 640, 470, 800, 220, (255, 110, 30), 0.55, 1.5)
    el_glow(arr, 220, 520, 420, 150, (30, 150, 255), 0.30, 1.8)
    el_glow(arr, 1080, 520, 420, 150, (255, 90, 30), 0.26, 1.8)
    el_glow(arr, 640, 330, 520, 330, (40, 90, 200), 0.18, 1.6)
    # stars
    st = np.zeros((H, W, 3), np.float32)
    for _ in range(420):
        x, y = rng.randint(0, W - 1), int(abs(rng.gauss(0, 1)) * 150) + rng.randint(0, 200)
        if y > 460:
            continue
        b = rng.uniform(40, 200)
        st[y, x] += b
        if rng.random() < 0.08:
            st[y, max(0, x - 1):x + 2] += b * .5
            st[max(0, y - 1):y + 2, x] += b * .5
    arr += st * np.array([0.8, 0.9, 1.0], np.float32) * calm
    # hex grid, fades towards the horizon
    def grid(d, ss):
        hex_grid(d, ss, 42, (90, 170, 255, 34), 10, 5)
    gl = layer_ss(grid)
    gm = np.clip(np.linspace(1.0, 0.0, H) * 1.2, 0, 1)[:, None, None] ** 1.4
    la = np.asarray(gl, np.float32).copy()
    la[..., 3] *= gm[..., 0]
    screen_add(arr, Image.fromarray(la.astype(np.uint8), "RGBA"), 0.9 * 1.0)
    # distant mecha heads + city
    def far(d, ss):
        mecha_head(d, ss, 120, 500, 1.5, (30, 44, 80, 255), (60, 190, 255, 255))
        mecha_head(d, ss, 1190, 510, 1.35, (30, 44, 80, 255), (255, 130, 60, 255))
        buildings(random.Random(31), 480, 50, 190, 30, 80, (34, 50, 92, 255), (110, 190, 240, 170), 0.12, ss, d)
    fl = layer_ss(far)
    far_arr = np.asarray(fl, np.float32)
    al = far_arr[..., 3:4] / 255.0 * (1 - 0.5 * (1 - calm))
    arr = arr * (1 - al) + far_arr[..., :3] * al
    def mid(d, ss):
        buildings(random.Random(52), 548, 40, 170, 34, 90, (14, 21, 42, 255), (255, 160, 70, 190), 0.09, ss, d)
    ml = np.asarray(layer_ss(mid), np.float32)
    al = ml[..., 3:4] / 255.0 * (1 - 0.35 * (1 - calm))
    arr = arr * (1 - al) + ml[..., :3] * al
    # floor
    yy = np.linspace(0, 1, H, dtype=np.float32)[:, None, None]
    floor_mask = np.clip((np.arange(H)[:, None, None] - 585) / 14.0, 0, 1)
    floor_col = np.array(hx("0b1222"), np.float32) * (1 - yy) + np.array(hx("04070e"), np.float32) * yy
    arr = arr * (1 - floor_mask) + floor_col * floor_mask
    el_glow(arr, 640, 640, 700, 110, (255, 110, 30), 0.22, 1.5)
    el_glow(arr, 300, 650, 420, 90, (30, 140, 220), 0.18, 1.5)
    # floor perspective lines
    def floor_lines(d, ss):
        vx, vy = 640, 380
        for k in range(-18, 19):
            x2 = 640 + k * 160
            d.line([(vx * ss, vy * ss), (x2 * ss, (H + 40) * ss)], fill=(70, 140, 220, 40), width=ss)
        for t in range(1, 8):
            y = 590 + (t ** 1.8) * 4.2
            d.line([(0, y * ss), (W * ss, y * ss)], fill=(70, 140, 220, 34), width=ss)
    fm = np.asarray(layer_ss(floor_lines), np.float32).copy()
    fm[..., 3] *= floor_mask[..., 0] * np.clip((np.arange(H)[:, None] - 590) / 40, 0, 1)
    screen_add(arr, Image.fromarray(fm.astype(np.uint8), "RGBA"), 0.9)
    # energy rings
    def rings(d, ss):
        def ring_arcs(cx, cy, r, col, w, segs, rot0=0):
            for a0, a1 in segs:
                d.arc(((cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss), a0 + rot0, a1 + rot0, fill=col, width=int(w * ss))
        o = ORANGE + (255,)
        c = CYAN + (255,)
        ring_arcs(640, 450, 330, o, 5, [(10, 70), (95, 165), (190, 250), (275, 345)])
        ring_arcs(640, 450, 305, c, 3, [(0, 40), (50, 130), (140, 220), (230, 310), (320, 350)], 12)
        ring_arcs(640, 450, 262, o + (), 2, [(i * 15, i * 15 + 9) for i in range(24)])
        ring_arcs(640, 450, 372, c, 2, [(30, 100), (200, 290)])
        # ground ellipses
        for rx, ry, col, w in [(580, 78, c, 3), (450, 58, o, 4), (330, 42, c, 2)]:
            d.ellipse(((640 - rx) * ss, (650 - ry) * ss, (640 + rx) * ss, (650 + ry) * ss), outline=col, width=int(w * ss))
        # tick marks
        for i in range(72):
            a = math.radians(i * 5)
            r0, r1 = 392, 402 if i % 3 else 414
            d.line([((640 + r0 * math.cos(a)) * ss, (450 + r0 * math.sin(a)) * ss), ((640 + r1 * math.cos(a)) * ss, (450 + r1 * math.sin(a)) * ss)], fill=c[:3] + (150,), width=ss)
    rl = layer_ss(rings)
    ra = np.asarray(rl, np.float32).copy()
    ra[..., 3] *= (calm[..., 0] * 0.9)
    rl = Image.fromarray(ra.astype(np.uint8), "RGBA")
    glow_add(arr, rl, 16, 1.4)
    glow_add(arr, rl, 4, 0.8, sharp=0.55)
    # light beams behind the lineup
    for cx, col, k in [(640, (255, 120, 30), 0.5), (360, (40, 160, 255), 0.3), (930, (255, 100, 40), 0.3)]:
        el_glow(arr, cx, 470, 230 if cx == 640 else 160, 300, col, k, 1.8)
    # embers & motes
    def motes(d, ss):
        r = random.Random(99)
        for _ in range(170):
            x = r.uniform(0, W)
            y = H - (r.random() ** 1.9) * 560
            s = r.choice([1, 1, 1.5, 2, 2.5])
            col = r.choice([(255, 150, 60, 230), (255, 190, 100, 220), (110, 220, 255, 220)])
            d.ellipse(((x - s) * ss, (y - s) * ss, (x + s) * ss, (y + s) * ss), fill=col)
    ml = layer_ss(motes)
    ma = np.asarray(ml, np.float32).copy()
    ma[..., 3] *= calm[..., 0]
    ml = Image.fromarray(ma.astype(np.uint8), "RGBA")
    glow_add(arr, ml, 3, 1.0, sharp=0.9)
    def bokeh(d, ss):
        r = random.Random(5)
        for _ in range(22):
            x, y, s = r.uniform(0, W), r.uniform(280, 700), r.uniform(6, 16)
            col = r.choice([(255, 140, 50, 70), (80, 190, 255, 60)])
            d.ellipse(((x - s) * ss, (y - s) * ss, (x + s) * ss, (y + s) * ss), fill=col)
    bl = layer_ss(bokeh)
    glow_add(arr, bl, 5, 0.9)
    vignette(arr, 0.55, 2.0, 0.5, 0.52)
    # --- lineup ---------------------------------------------------------
    specs = [  # name, cx, bottom, size, flip, glow colour, depth
        ("eagle", 215, 470, 250, True, (255, 200, 70), 0.0),
        ("turtle", 1165, 700, 285, False, (50, 200, 230), 0.1),
        ("fox", 150, 700, 270, True, (190, 120, 255), 0.1),
        ("wolf", 395, 695, 345, True, (60, 170, 255), 0.05),
        ("rhino", 935, 692, 340, False, (255, 140, 60), 0.05),
        ("tiger", 630, 712, 440, False, (255, 120, 30), 0.0),
    ]
    sprites = []
    for name, cx, bot, size, flip, gc, depth in specs:
        sp = Image.open(os.path.join(A, "units", f"u_{name}.png")).convert("RGBA")
        if flip:
            sp = sp.transpose(Image.FLIP_LEFT_RIGHT)
        sp = sp.resize((size, size), Image.LANCZOS).filter(ImageFilter.UnsharpMask(1.2, 60, 2))
        x0, y0 = int(cx - size / 2), int(bot - size)
        sprites.append((name, sp, x0, y0, gc, depth, size, cx, bot))
        # back glow + ground shadow
        el_glow(arr, cx, y0 + size * 0.5, size * 0.75, size * 0.62, gc, 0.30 if name != "tiger" else 0.42, 1.8)
    for name, sp, x0, y0, gc, depth, size, cx, bot in sprites:
        if name == "eagle":
            continue
        m = Image.new("L", (W, H), 0)
        ImageDraw.Draw(m).ellipse((cx - size * .46, bot - size * 0.055 - 6, cx + size * .46, bot - size * 0.055 + size * .07), fill=255)
        m = np.asarray(m.filter(ImageFilter.GaussianBlur(8)), np.float32) / 255.0
        arr *= (1 - 0.7 * m)[..., None]
    base = to_img(arr, 0, 0).convert("RGBA")
    for name, sp, x0, y0, gc, depth, size, cx, bot in sprites:
        lay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        lay.alpha_composite(sp, (x0, y0)) if (0 <= x0 and 0 <= y0 and x0 + size <= W and y0 + size <= H) else lay.paste(sp, (x0, y0))
        al = lay.getchannel("A")
        rim = al.filter(ImageFilter.GaussianBlur(10)).point(lambda v: int(v * 0.8))
        rl = solid((W, H), gc, 255)
        rl.putalpha(rim)
        base.alpha_composite(rl)
        if depth:
            dk = np.asarray(lay, np.float32).copy()
            dk[..., :3] = dk[..., :3] * (1 - depth) + np.array([20, 30, 60], np.float32) * depth
            lay = Image.fromarray(dk.astype(np.uint8), "RGBA")
        base.alpha_composite(lay)
    # final grade
    a = np.asarray(base.convert("RGB"), np.float32)
    bot_fade = np.clip((np.arange(H)[:, None, None] - 640) / 90.0, 0, 1) * 0.35
    a *= (1 - bot_fade)
    save_bg(to_img(a, 0.5, 3), os.path.join(A, "ui", "bg_title.png"))
    print("bg_title")

def gear_pts(cx, cy, r, teeth, depth, rot_=0):
    pts = []
    for i in range(teeth * 4):
        a = math.radians(rot_ + i * 360 / (teeth * 4))
        rr = r if i % 4 in (1, 2) else r - depth
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    return pts

def make_camp():
    rng = random.Random(12)
    arr = grad_arr([(0, hx("0e1a2e")), (0.5, hx("0c1627")), (1, hx("070d19"))])
    el_glow(arr, 640, 330, 700, 420, (30, 60, 110), 0.30, 1.6)
    el_glow(arr, 200, 700, 380, 120, (255, 110, 30), 0.14, 1.6)
    el_glow(arr, 1080, 700, 380, 120, (40, 170, 255), 0.12, 1.6)
    def lines(d, ss):
        # blueprint grid
        for x in range(0, W + 1, 32):
            major = x % 160 == 0
            d.line([(x * ss, 0), (x * ss, H * ss)], fill=(70, 140, 220, 30 if major else 12), width=ss)
        for y in range(0, H + 1, 32):
            major = y % 160 == 0
            d.line([(0, y * ss), (W * ss, y * ss)], fill=(70, 140, 220, 30 if major else 12), width=ss)
        # gears
        for cx, cy, r, teeth, rot_ in [(250, 210, 230, 18, 0), (1060, 560, 300, 22, 7), (900, 120, 120, 12, 14), (160, 640, 110, 12, 3)]:
            d.polygon([(x * ss, y * ss) for x, y in gear_pts(cx, cy, r, teeth, r * 0.08, rot_)], outline=(53, 208, 255, 34), width=2 * ss)
            for f in (0.72, 0.5, 0.18):
                d.ellipse(((cx - r * f) * ss, (cy - r * f) * ss, (cx + r * f) * ss, (cy + r * f) * ss), outline=(53, 208, 255, 26), width=ss)
            for k in range(6):
                a = math.radians(rot_ + k * 60)
                d.line([((cx + r * .18 * math.cos(a)) * ss, (cy + r * .18 * math.sin(a)) * ss), ((cx + r * .72 * math.cos(a)) * ss, (cy + r * .72 * math.sin(a)) * ss)], fill=(53, 208, 255, 24), width=3 * ss)
        # circuit traces
        r = random.Random(4)
        for _ in range(26):
            x, y = r.randrange(0, W, 32), r.randrange(0, H, 32)
            pts = [(x, y)]
            for _ in range(r.randint(2, 4)):
                if r.random() < .5:
                    x += r.choice([-1, 1]) * r.randint(2, 6) * 32
                else:
                    y += r.choice([-1, 1]) * r.randint(1, 4) * 32
                pts.append((x, y))
            d.line([(px * ss, py * ss) for px, py in pts], fill=(255, 122, 26, 36), width=2 * ss)
            for px, py in (pts[0], pts[-1]):
                d.ellipse(((px - 4) * ss, (py - 4) * ss, (px + 4) * ss, (py + 4) * ss), outline=(255, 122, 26, 60), width=ss)
        # hangar ceiling trusses
        for k in range(-2, 12):
            x = k * 140
            d.line([(x * ss, 0), ((x + 100) * ss, 70 * ss)], fill=(120, 160, 220, 22), width=2 * ss)
            d.line([((x + 100) * ss, 0), (x * ss, 70 * ss)], fill=(120, 160, 220, 22), width=2 * ss)
        d.line([(0, 70 * ss), (W * ss, 70 * ss)], fill=(120, 160, 220, 40), width=3 * ss)
        d.line([(0, 0), (W * ss, 0)], fill=(120, 160, 220, 40), width=6 * ss)
        # floor perspective
        for k in range(-10, 11):
            d.line([(640 * ss, 560 * ss), ((640 + k * 190) * ss, (H + 20) * ss)], fill=(70, 140, 220, 20), width=ss)
        for t in range(1, 6):
            y = 560 + t * t * 6
            d.line([(0, y * ss), (W * ss, y * ss)], fill=(70, 140, 220, 20), width=ss)
    ll = layer_ss(lines)
    glow_add(arr, ll, 6, 0.5, sharp=1.0)
    # light cones from the ceiling
    for cx in (330, 950):
        el_glow(arr, cx, 40, 220, 520, (40, 120, 200), 0.10, 2.2)
    vignette(arr, 0.65, 1.8)
    save_bg(to_img(arr, 0.35, 5), os.path.join(A, "ui", "bg_camp.png"))
    print("bg_camp")

def make_battle():
    arr = grad_arr([(0, hx("0c1626")), (1, hx("060b16"))])
    el_glow(arr, 420, 370, 600, 380, (30, 56, 98), 0.7, 1.4)
    el_glow(arr, 1040, 360, 360, 400, (22, 38, 66), 0.5, 1.5)
    def lines(d, ss):
        for x in range(0, W + 1, 48):
            d.line([(x * ss, 0), (x * ss, H * ss)], fill=(70, 140, 220, 26), width=ss)
        for y in range(0, H + 1, 48):
            d.line([(0, y * ss), (W * ss, y * ss)], fill=(70, 140, 220, 26), width=ss)
        for x in range(0, W + 1, 240):
            d.line([(x * ss, 0), (x * ss, H * ss)], fill=(70, 140, 220, 38), width=ss)
        for y in range(0, H + 1, 240):
            d.line([(0, y * ss), (W * ss, y * ss)], fill=(70, 140, 220, 20), width=ss)
        # side panel hex pattern
        hex_grid(d, ss, 46, (70, 140, 220, 34), 806, 90)
        # corner brackets around the map area
        x0, y0, x1, y1 = 14, 70, 802, 666
        L = 36
        for (ax, ay, sx, sy) in [(x0, y0, 1, 1), (x1, y0, -1, 1), (x0, y1, 1, -1), (x1, y1, -1, -1)]:
            d.line([(ax * ss, (ay + sy * L) * ss), (ax * ss, ay * ss), ((ax + sx * L) * ss, ay * ss)], fill=(53, 208, 255, 110), width=3 * ss)
        # top tick marks
        for x in range(24, 800, 24):
            d.line([(x * ss, 66 * ss), (x * ss, (72 if x % 96 else 76) * ss)], fill=(53, 208, 255, 50), width=ss)
    ll = layer_ss(lines)
    glow_add(arr, ll, 5, 0.45, sharp=1.0)
    # scanlines
    sl = np.ones((H, 1, 1), np.float32)
    sl[::3] = 0.965
    arr *= sl
    vignette(arr, 0.6, 1.9)
    save_bg(to_img(arr, 0.35, 6), os.path.join(A, "ui", "bg_battle.png"))
    print("bg_battle")

def make_result():
    rng = np.random.RandomState(8)
    arr = grad_arr([(0, hx("070b16")), (0.5, hx("0b1426")), (1, hx("050810"))])
    cx, cy = 640, 345
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    dx, dy = xs - cx, (ys - cy)
    r = np.sqrt(dx * dx + dy * dy)
    th = np.arctan2(dy, dx)
    def rays(seed, n, p):
        rs = np.random.RandomState(seed)
        v = np.zeros_like(th)
        for k in range(n):
            ang = rs.uniform(-math.pi, math.pi)
            wd = rs.uniform(0.012, 0.05)
            amp = rs.uniform(0.35, 1.0)
            dd = np.angle(np.exp(1j * (th - ang)))
            v += amp * np.exp(-(dd / wd) ** 2) * 1.0
        return np.clip(v, 0, 1.4) ** p
    fall = 1.0 / (1.0 + (r / 260.0) ** 1.35)
    ro = rays(1, 46, 1.0) * fall
    rc = rays(2, 30, 1.0) * fall * 0.7
    arr += ro[..., None] * np.array([255, 130, 38], np.float32) * 0.62
    arr += rc[..., None] * np.array([40, 190, 255], np.float32) * 0.55
    el_glow(arr, cx, cy, 520, 360, (255, 110, 30), 0.35, 1.7)
    el_glow(arr, cx, cy, 330, 230, (50, 190, 255), 0.22, 2.0)
    el_glow(arr, cx, cy, 190, 190, (255, 220, 160), 0.6, 1.8)
    el_glow(arr, cx, cy, 70, 70, (255, 255, 255), 1.0, 1.2)
    def rings(d, ss):
        for rr, col, w in [(150, (255, 160, 70, 200), 3), (240, (53, 208, 255, 170), 2), (360, (255, 122, 26, 120), 2), (500, (53, 208, 255, 80), 2)]:
            d.ellipse(((cx - rr) * ss, (cy - rr * .62) * ss, (cx + rr) * ss, (cy + rr * .62) * ss), outline=col, width=w * ss)
        r2 = random.Random(3)
        for _ in range(120):
            a = r2.uniform(0, 6.28)
            rad = r2.uniform(120, 620)
            x, y = cx + rad * math.cos(a), cy + rad * math.sin(a) * 0.8
            s = r2.choice([1, 1.5, 2, 3])
            col = r2.choice([(255, 190, 110, 230), (140, 230, 255, 230), (255, 255, 255, 220)])
            d.ellipse(((x - s) * ss, (y - s) * ss, (x + s) * ss, (y + s) * ss), fill=col)
        # floor line
        d.line([(0, 620 * ss), (W * ss, 620 * ss)], fill=(53, 208, 255, 50), width=2 * ss)
    rl = layer_ss(rings)
    glow_add(arr, rl, 8, 1.0, sharp=0.9)
    # darken top/bottom bands so UI stays readable
    band = np.clip(np.abs(ys - cy) / 420.0, 0, 1) ** 2.2
    arr *= (1 - 0.45 * band)[..., None]
    vignette(arr, 0.5, 2.0)
    save_bg(to_img(arr, 0.35, 7), os.path.join(A, "ui", "bg_result.png"))
    print("bg_result")

# ----------------------------------------------------------------------------
# EMBLEMS / SHARE
# ----------------------------------------------------------------------------
def hex_poly(cx, cy, r, rot0=-90):
    return [(cx + r * math.cos(math.radians(rot0 + 60 * i)), cy + r * math.sin(math.radians(rot0 + 60 * i))) for i in range(6)]

def mirror(pts):
    return pts + [(100 - x, y) for x, y in reversed(pts)]

def emblem(size, plate=True):
    n = size * 4
    k = n / 100.0
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    def P(pts):
        return [(x * k, y * k) for x, y in pts]
    def mpoly(pts):
        m = Image.new("L", (n, n), 0)
        ImageDraw.Draw(m).polygon(P(pts), fill=255)
        return m
    def paint(mask, c1, c2, outline=None, ow=0):
        if outline is not None:
            comp(img, solid(img.size, outline), mask.filter(ImageFilter.MaxFilter(int(ow * k) * 2 + 1)))
        comp(img, vgrad(n, n, c1, c2), mask)
    if plate:
        pm_ = Image.new("L", (n, n), 0)
        ImageDraw.Draw(pm_).rounded_rectangle((0, 0, n - 1, n - 1), radius=22 * k, fill=255)
        comp(img, vgrad(n, n, hx("1b2c4c"), hx("070d1a")), pm_)
        comp(img, glow_layer(n, n, n / 2, n * 0.58, n * 0.7, (255, 122, 26), 0.22, 1.5), pm_)
        ring = ImageChops.subtract(pm_, Image.new("L", (n, n), 0))
        inner = Image.new("L", (n, n), 0)
        ImageDraw.Draw(inner).rounded_rectangle((2.6 * k, 2.6 * k, n - 2.6 * k, n - 2.6 * k), radius=19.5 * k, fill=255)
        comp(img, vgrad(n, n, hx("4a6a96"), hx("1e3150")), ImageChops.subtract(pm_, inner))
    scale = 1.0 if plate else 1.18
    def T_(pts):
        return [(50 + (x - 50) * scale, 50 + (y - 50) * scale) for x, y in pts]
    hexo = T_(hex_poly(50, 50, 41))
    hexi = T_(hex_poly(50, 50, 33.5))
    hm = mpoly(hexo)
    add_glow(img, hm, ORANGE, 5 * k, 1.5)
    paint(hm, hx("ffc070"), hx("ff6a10"), outline=(6, 10, 20), ow=1.0)
    him = mpoly(hexi)
    comp(img, vgrad(n, n, hx("1a2a4a"), hx("0a1224")), him)
    comp(img, glow_layer(n, n, n / 2, n * 0.62, n * 0.42, (255, 122, 26), 0.45, 1.6), him)
    # fusion ring arcs (cyan) on the inside of the hexagon
    d = ImageDraw.Draw(img, "RGBA")
    ar = Image.new("L", (n, n), 0)
    ad = ImageDraw.Draw(ar)
    rr = 29 * scale
    for a0, a1 in [(145, 215), (325, 395)]:
        ad.arc((50 * k - rr * k, 50 * k - rr * k, 50 * k + rr * k, 50 * k + rr * k), a0, a1, fill=255, width=int(2.6 * k))
    add_glow(img, ar, CYAN, 2.5 * k, 1.5)
    comp(img, solid(img.size, lit(CYAN, .5)), ar)
    # tiger head
    half = [(50, 30), (41, 25), (31, 15), (26, 31), (23, 42), (19, 51), (26, 52), (21, 60), (30, 61), (29, 68), (39, 68), (44, 76), (50, 79)]
    head = [(x, y) for x, y in half] + [(100 - x, y) for x, y in reversed(half[1:-1])]
    head = T_(head)
    hmask = mpoly(head)
    paint(hmask, hx("ffd08a"), hx("ff6a14"), outline=(6, 10, 20), ow=1.1)
    d = ImageDraw.Draw(img, "RGBA")
    ink = (14, 18, 34, 255)
    def poly_(pts, col):
        d.polygon(P(T_(pts)), fill=col)
    def line_(pts, w):
        d.line(P(T_(pts)), fill=ink, width=int(w * k), joint="curve")
    # stripes
    for pts in [[(50, 31), (50, 41)], [(43, 32), (46, 40)], [(57, 32), (54, 40)], [(24, 49), (33, 52)], [(76, 49), (67, 52)], [(26, 58), (34, 58)], [(74, 58), (66, 58)]]:
        line_(pts, 2.4)
    # muzzle
    poly_([(41, 62), (59, 62), (56, 74), (50, 79), (44, 74)], (255, 236, 205, 255))
    poly_([(45, 57), (55, 57), (50, 64)], ink)
    line_([(50, 64), (50, 69)], 1.8)
    line_([(43, 70), (50, 69), (57, 70)], 1.8)
    # eyes
    for sx in (1, -1):
        def X(x):
            return 50 + sx * (50 - x) * -1 if False else (x if sx == 1 else 100 - x)
        eye = [(X(33), 43), (X(46), 47), (X(44), 52), (X(34), 49)]
        poly_(eye, (6, 10, 20, 255))
        e2 = [(X(35), 45), (X(44), 48), (X(43), 50.5), (X(36), 48.5)]
        poly_(e2, (150, 245, 255, 255))
    eg = Image.new("L", (n, n), 0)
    ImageDraw.Draw(eg).polygon(P(T_([(33, 43), (46, 47), (44, 52), (34, 49)])), fill=255)
    ImageDraw.Draw(eg).polygon(P(T_([(67, 43), (54, 47), (56, 52), (66, 49)])), fill=255)
    add_glow(img, eg, CYAN, 1.8 * k, 1.6)
    return img.resize((size, size), Image.LANCZOS)

def make_emblem_fuse():
    n = 512
    k = n / 128.0
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    def ring(cx, cy, r, w):
        m = Image.new("L", (n, n), 0)
        d = ImageDraw.Draw(m)
        d.ellipse(((cx - r - w / 2) * k, (cy - r - w / 2) * k, (cx + r + w / 2) * k, (cy + r + w / 2) * k), fill=255)
        d.ellipse(((cx - r + w / 2) * k, (cy - r + w / 2) * k, (cx + r - w / 2) * k, (cy + r - w / 2) * k), fill=0)
        return m
    r, w = 34, 10.5
    ra = ring(45, 64, r, w)
    rb = ring(83, 64, r, w)
    add_glow(img, ra, ORANGE, 4 * k, 1.6)
    add_glow(img, rb, CYAN, 4 * k, 1.6)
    def paint(m, c1, c2):
        comp(img, solid(img.size, (6, 10, 20)), m.filter(ImageFilter.MaxFilter(int(2.2 * k) * 2 + 1)))
        comp(img, vgrad(n, n, c1, c2), m)
        d = ImageDraw.Draw(img, "RGBA")
    # orange ring, then cyan ring over, then re-draw orange at the upper crossing for the weave
    paint(ra, hx("ffc27a"), hx("ff6a10"))
    paint(rb, hx("b8f4ff"), hx("1fa8e0"))
    cross = Image.new("L", (n, n), 0)
    ImageDraw.Draw(cross).ellipse(((64 - 13) * k, (31 - 15) * k, (64 + 13) * k, (31 + 15) * k), fill=255)
    top_o = ImageChops.multiply(ra, cross)
    comp(img, solid(img.size, (6, 10, 20)), ImageChops.multiply(ra.filter(ImageFilter.MaxFilter(int(2.2 * k) * 2 + 1)), cross))
    comp(img, vgrad(n, n, hx("ffc27a"), hx("ff6a10")), top_o)
    d = ImageDraw.Draw(img, "RGBA")
    # inner highlight lines
    hl = Image.new("L", (n, n), 0)
    hd = ImageDraw.Draw(hl)
    hd.arc(((45 - r) * k, (64 - r) * k, (45 + r) * k, (64 + r) * k), 200, 260, fill=255, width=int(1.6 * k))
    hd.arc(((83 - r) * k, (64 - r) * k, (83 + r) * k, (64 + r) * k), 280, 340, fill=255, width=int(1.6 * k))
    comp(img, solid(img.size, (255, 255, 255), 200), hl)
    # fusion core in the lens
    cm = Image.new("L", (n, n), 0)
    ImageDraw.Draw(cm).polygon([(x * k, y * k) for x, y in hex_poly(64, 64, 7.5)], fill=255)
    add_glow(img, cm, (255, 230, 190), 6 * k, 1.8)
    comp(img, solid(img.size, (6, 10, 20)), cm.filter(ImageFilter.MaxFilter(int(1.2 * k) * 2 + 1)))
    comp(img, vgrad(n, n, (255, 255, 255), hx("ffd49a")), cm)
    img = img.resize((128, 128), Image.LANCZOS)
    save_png(img, os.path.join(A, "ui", "emblem_fuse.png"))
    print("emblem_fuse")

def make_share():
    big = emblem(256, True)
    save_png(big, os.path.join(A, "share", "favicon.png"))
    sm = emblem(64, True)
    sm = sm.filter(ImageFilter.UnsharpMask(0.8, 40, 2))
    save_png(sm, os.path.join(A, "share", "favicon_small.png"))
    save_png(emblem(128, False), os.path.join(A, "share", "loading_logo.png"))
    print("share")

def make_ui():
    make_title()
    make_camp()
    make_battle()
    make_result()
    make_emblem_fuse()

def main():
    want = set(sys.argv[1:]) or {"tiles", "icons", "ui", "share", "sheet"}
    if "tiles" in want:
        make_tiles()
    if "icons" in want:
        make_element_icons()
        make_material_icons()
        make_equip_icons()
        make_soul_icons()
    if "ui" in want:
        make_ui()
    if "share" in want:
        make_share()
    if "sheet" in want:
        contact_sheet()

def contact_sheet(path="/home/ubuntu/art_check_sheet.png", scale=2):
    names = []
    for sub_, pre in [("tiles", "t_"), ("icons", "el_"), ("icons", "mat_"), ("icons", "eq_"), ("icons", "soul_")]:
        d = os.path.join(A, sub_)
        if os.path.isdir(d):
            fs = sorted(f for f in os.listdir(d) if f.startswith(pre) and f.endswith(".png"))
            names.append([os.path.join(d, f) for f in fs])
    cell = 64 * scale + 8
    cols = 10
    rows = sum((len(r) + cols - 1) // cols for r in names)
    sheet = Image.new("RGBA", (cols * cell + 8, rows * cell + 8), hx("0b1220") + (255,))
    y = 0
    for row in names:
        for i, f in enumerate(row):
            im = Image.open(f).convert("RGBA").resize((64 * scale, 64 * scale), Image.NEAREST)
            sheet.alpha_composite(im, (8 + (i % cols) * cell, 8 + (y + i // cols) * cell))
        y += (len(row) + cols - 1) // cols
    sheet.save(path)


if __name__ == "__main__":
    main()
