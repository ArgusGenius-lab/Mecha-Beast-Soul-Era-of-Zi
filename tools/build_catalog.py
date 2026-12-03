#!/usr/bin/env python3
"""Build localization/zh-TW.json (identity entries for every T("...") literal, merged with
tools/catalog_base.json) and, with --font, the Traditional Chinese glyph subset.

Usage: python3 tools/build_catalog.py [--font /path/NotoSansTC.ttf]
"""
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = os.path.join(ROOT, "tools", "catalog_base.json")
OUT = os.path.join(ROOT, "localization", "zh-TW.json")
PATTERN = re.compile(r'(?:\bT|I18n\.t|I18n\.text)\(\s*"((?:[^"\\\n]|\\.)*)"')
SKIP = {".git", ".godot", "build", "dist", "site", "node_modules", ".manus-webdev", "test"}


def walk(exts):
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for f in files:
            if f.endswith(exts):
                yield os.path.join(base, f)


def unescape(s):
    return s.replace("\\n", "\n").replace('\\"', '"').replace("\\\\", "\\")


def has_cjk(s):
    return any("\u2e80" <= c <= "\u9fff" or "\uff00" <= c <= "\uffef" for c in s)


def main():
    catalog = {}
    if os.path.exists(BASE):
        catalog.update(json.load(open(BASE, encoding="utf8")))
    for path in walk((".gd",)):
        text = open(path, encoding="utf8").read()
        for m in PATTERN.finditer(text):
            key = unescape(m.group(1))
            if has_cjk(key) and key not in catalog:
                catalog[key] = key
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    print("catalog entries:", len(catalog))

    if "--font" in sys.argv:
        font = sys.argv[sys.argv.index("--font") + 1]
        chars = set()
        for path in walk((".gd", ".json", ".html", ".md")):
            if "assets" in path.split(os.sep) or path.endswith(("package.json", "assets.lock.json")):
                continue
            chars.update(open(path, encoding="utf8", errors="ignore").read())
        # Big5 level 1 (common characters) as a safety net for future edits.
        for hi in range(0xA4, 0xC7):
            for lo in list(range(0x40, 0x7F)) + list(range(0xA1, 0xFF)):
                try:
                    chars.add(bytes([hi, lo]).decode("big5"))
                except UnicodeDecodeError:
                    pass
        chars.update(chr(c) for c in range(0x20, 0x7F))
        chars.update("　・、。,:;!?()「」『』【】〈〉《》…—×÷±→←↑↓★☆◆◇●○▲▼■□♪")
        chars = {c for c in chars if c.strip() or c in (" ", "　")}
        text_file = "/tmp/subset_chars.txt"
        open(text_file, "w", encoding="utf8").write("".join(sorted(chars)))
        out = os.path.join(ROOT, "assets", "fonts")
        os.makedirs(out, exist_ok=True)
        dest = os.path.join(out, "NotoSansTC-VF.subset.woff2")
        subprocess.check_call([
            "pyftsubset", font, "--text-file=" + text_file, "--output-file=" + dest,
            "--flavor=woff2", "--layout-features=kern,locl", "--no-hinting", "--drop-tables+=DSIG",
        ])
        print("font:", dest, os.path.getsize(dest), "chars:", len(chars))


if __name__ == "__main__":
    main()
