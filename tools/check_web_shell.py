#!/usr/bin/env python3
"""Static audit of the web shell fullscreen / add-to-home-screen flow.

Covers what can be verified without a real device: web/loading.html
hint gating, first-gesture fullscreen, manifest fallback order, PWA
update gate, canvas fitting, manifest.json fields, export preset PWA
settings, itch packaging copy step, and the GDScript standalone /
fullscreen capability checks. Real-device behaviour (iPhone Safari,
iPad webkit fullscreen, Android orientation lock) still needs a
physical check; this script guards against regressions in the logic
that decides which path each platform takes.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
fails = []
count = 0


def check(cond, label):
    global count
    count += 1
    if not cond:
        fails.append(label)


shell = (ROOT / "web/loading.html").read_text(encoding="utf-8")
ui_kit = (ROOT / "scripts/ui/ui_kit.gd").read_text(encoding="utf-8")
preset = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
package = (ROOT / "tools/package_web.sh").read_text(encoding="utf-8")
manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))

# --- Manifest link order: guaranteed Godot manifest first, rich
# manifest.json only as an upgrade when the package ships it (itch).
# Pages cannot ship manifest.json (workflow not writable by the
# GitHub App), so the default must never point at a missing file.
link = shell.find('<link rel="manifest" href="./index.manifest.json">')
check(link >= 0, "shell manifest defaults to ./index.manifest.json")
check(0 <= link < shell.find("$GODOT_HEAD_INCLUDE"),
      "shell manifest link precedes Godot head include (first link wins)")
check("fetch('./manifest.json', { method: 'HEAD' })" in shell
      and "if (r.ok)" in shell
      and "href = './manifest.json'" in shell,
      "manifest.json upgrade only when HEAD succeeds")
check("href = './index.manifest.json'" not in shell,
      "no fallback swap to Godot manifest (no 404 race window)")

# --- Apple add-to-home-screen metadata (iOS standalone path).
check('<link rel="apple-touch-icon" href="./index.apple-touch-icon.png">' in shell,
      "apple-touch-icon relative path")
for meta in ('name="apple-mobile-web-app-capable" content="yes"',
             'name="apple-mobile-web-app-status-bar-style"',
             'name="apple-mobile-web-app-title"',
             'name="mobile-web-app-capable" content="yes"',
             'name="theme-color" content="#071225"',
             "viewport-fit=cover"):
    check(meta in shell, f"shell meta {meta}")

# --- fs-hint: only iOS devices with NO element fullscreen (iPhone),
# never standalone, dismissal lasts 7 days.
check("if (!standalone && isIOS && !fsSupported && !fsHintDismissed) showFsHint();" in shell,
      "fs-hint gated on iOS + no fullscreen support + not standalone")
check("const FS_HINT_TTL_MS = 7 * 24 * 60 * 60 * 1000;" in shell,
      "fs-hint dismissal TTL is 7 days")
check("sbs-fs-hint-dismissed" in shell, "fs-hint dismissal persisted")
for lang in ("'zh-TW'", "'zh-CN'", "'en'", "'ja'", "'ko'"):
    check(shell.count(lang) >= 2, f"shell texts cover {lang} (orientation + fs hint)")

# --- First-gesture fullscreen: any pointer type, primary button only,
# hint-close / retry clicks do not burn the one attempt.
check("document.addEventListener('pointerdown', (ev) => {" in shell,
      "first-gesture handler receives the event")
check("!isTouch" not in shell and "isTouch" not in shell,
      "desktop mouse first click is not blocked by a touch gate")
check("ev.button !== 0" in shell, "right/middle click does not trigger fullscreen")
check("ev.target.closest('#fs-hint, #loading-retry')" in shell,
      "hint close / retry click does not consume the fullscreen attempt")
check("if (standalone || fsTried) return;" in shell,
      "standalone launch and repeat gestures skip auto-fullscreen")
check("sessionStorage.setItem('sbs-fs-tried', '1')" in shell,
      "auto-fullscreen attempted once per session")
check("el.requestFullscreen || el.webkitRequestFullscreen" in shell,
      "standard + webkit fullscreen request")
check("screen.orientation.lock('landscape')" in shell,
      "landscape lock attempted after fullscreen")

# --- Standalone detection in shell and GDScript must agree; the
# GDScript side must not mistake element fullscreen for a
# home-screen launch (that would hide the exit toggle).
for token in ("(display-mode: fullscreen)", "(display-mode: standalone)",
              "navigator.standalone"):
    check(token in shell, f"shell standalone checks {token}")
    check(token in ui_kit, f"ui_kit standalone checks {token}")
check("!document.fullscreenElement&&!document.webkitFullscreenElement" in ui_kit,
      "ui_kit standalone excludes element fullscreen")
check("document.documentElement.requestFullscreen||document.documentElement.webkitRequestFullscreen" in ui_kit,
      "ui_kit fullscreen capability includes webkit prefix (iPad)")
check("if is_ios_web() and not fullscreen_supported():" in ui_kit,
      "iPhone notice only when iOS and fullscreen unsupported")

# --- PWA update gate: activate + reload only before the game is
# ready, never mid-session, and never hang loading.
check("window.__sbsSwGate" in shell, "SW update gate exists")
check("window.__sbsGameReady" in shell and "sw-update-pending" in shell,
      "SW reload guarded by game-ready + pending flag")
check(shell.count("setTimeout(resolve, 8000)") >= 2,
      "SW gate has hard timeouts (loading never hangs)")
check("if (window.__sbsSwGate) await window.__sbsSwGate;" in shell,
      "engine start waits on SW gate")

# --- Canvas fitting + rotate hint.
check("window.visualViewport" in shell and "const fitCanvas" in shell,
      "fitCanvas uses visualViewport")
for ev in ("'resize'", "'orientationchange'", "'fullscreenchange'",
           "'webkitfullscreenchange'"):
    check(ev in shell, f"fitCanvas refits on {ev}")
check("const gutter = w >= 1024 ? 24 : 0" in shell
      and "root.clientWidth" in shell and "Math.floor" in shell,
      "desktop canvas gutter + visible-viewport clamp (no right-edge clip)")
check("@media (orientation: portrait) and (max-width: 900px)" in shell
      and "html.portrait #orientation-hint" in shell,
      "portrait rotate hint (CSS + JS class)")

# --- manifest.json (itch ZIP copy): fullscreen landscape, relative.
check(manifest.get("display") == "fullscreen", "manifest display fullscreen")
check(manifest.get("orientation") == "landscape", "manifest orientation landscape")
check(manifest.get("start_url") == "./index.html", "manifest start_url relative")
check(manifest.get("scope") == "./", "manifest scope relative")
check(manifest.get("theme_color") == "#071225"
      and manifest.get("background_color") == "#071225",
      "manifest theme/background match shell")
sizes = {icon.get("sizes") for icon in manifest.get("icons", [])}
check({"512x512", "180x180", "144x144"} <= sizes, "manifest icon sizes present")
check(all(icon["src"].startswith("./index.") for icon in manifest["icons"]),
      "manifest icon paths relative to build root")

# --- Export preset PWA generation (Pages index.manifest.json source).
for token in ("progressive_web_app/enabled=true",
              "progressive_web_app/display=0",
              "progressive_web_app/orientation=1",
              'html/custom_html_shell="res://web/loading.html"'):
    check(token in preset, f"export preset {token}")
m = re.search(r"progressive_web_app/background_color=Color\(([^)]+)\)", preset)
check(m is not None, "export preset PWA background color set")
if m:
    rgb = [round(float(v) * 255) for v in m.group(1).split(",")[:3]]
    check(rgb == [0x07, 0x12, 0x25],
          f"export preset PWA background matches #071225 (got {rgb})")

# --- itch packaging ships manifest.json at the ZIP root (relative).
check("cp manifest.json build/web/manifest.json" in package,
      "package_web.sh copies manifest.json into the build")

if fails:
    print(f"WEB SHELL CHECK FAIL {len(fails)}/{count}")
    for f in fails:
        print(" -", f)
    sys.exit(1)
print(f"WEB SHELL CHECK PASS {count}")
