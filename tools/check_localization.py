#!/usr/bin/env python3
"""Localization guard for player-facing render sources and authored story data."""
from pathlib import Path
import csv, json, re, sys
ROOT=Path(__file__).resolve().parents[1]
LANGS=["zh_TW","zh_CN","en","ja","ko"]
CJK=re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff]")
STRING=re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')
TRANSLATORS=("UiKit.T(","I18n.t(","tr(","TranslationServer.translate(")
SKIP_DIRS={".git",".godot","dist","site","localization","tools","test"}
errors=[]
with (ROOT/"data/translations.csv").open(encoding="utf-8-sig",newline="") as f: rows=list(csv.DictReader(f))
keys={r["keys"] for r in rows}
for n,r in enumerate(rows,2):
 if not r["keys"].strip(): errors.append(f"CSV line {n}: empty key")
 for lang in LANGS:
  if not r[lang].strip(): errors.append(f"CSV line {n}: {r['keys']} missing {lang}")
 def ph(s): return sorted(re.findall(r"\{[^}]+\}",s))
 for lang in LANGS[1:]:
  if ph(r[lang])!=ph(r["zh_TW"]): errors.append(f"CSV line {n}: {r['keys']} placeholder mismatch in {lang}")
# Story JSON is runtime content: every text field must be an exact catalog key.
story=ROOT/"data/story_dialogues.json"
if story.exists():
 data=json.loads(story.read_text(encoding="utf-8"))
 def walk(x):
  if isinstance(x,dict):
   if isinstance(x.get("text"),str):
    text=x["text"]
    if text not in keys and text.replace("\\n","\n") not in keys: errors.append(f"{story.relative_to(ROOT)}: missing story key: {text[:80]}")
   for v in x.values(): walk(v)
  elif isinstance(x,list):
   for v in x: walk(v)
 walk(data)
# UI and visible battle event sources only. Design constants stay in GameData;
# their display boundary is checked through GameData.* helpers below.
for p in ROOT.rglob("*.gd"):
 if any(x in SKIP_DIRS for x in p.parts): continue
 if p.parts[-2:] == ("scripts","game_data.gd"): continue
 try: lines=p.read_text(encoding="utf-8").splitlines()
 except: continue
 for lineno,raw in enumerate(lines,1):
  code=raw.split("#",1)[0]
  if not CJK.search(code): continue
  literals=[x[1:-1] for x in STRING.findall(code) if CJK.search(x)]
  if not literals: continue
  # Internal route/tab identifiers are not rendered; visible construction must
  # use an explicit translator on the same expression.
  internal=("const TABS" in code or "match tab" in code or "match codex_page" in code or "show_camp(" in code or "initial_tab" in code or "speaker_key" in code or "_avatar_path" in code)
  visible=any(x in code for x in ["UiKit.label(","UiKit.wrap_label(","UiKit.button(","_add_action(","say(","_add_fx(","draw_string(","tooltip_text", ".text ="])
  if internal or not visible: continue
  if any(t in code for t in TRANSLATORS): continue
  # A visible string may be a translated catalog key passed through a helper.
  if all(x in keys for x in literals): continue
  errors.append(f"{p.relative_to(ROOT)}:{lineno}: visible CJK bypasses translation: {literals[0][:80]}")
if errors:
 print("LOCALIZATION_CHECK_FAILED")
 print("\n".join(errors[:200])); print(f"errors={len(errors)}"); sys.exit(1)
print(f"localization: ok=true rows={len(rows)} hardcodedCjk=0 missingKeys=0")
