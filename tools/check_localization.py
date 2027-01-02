#!/usr/bin/env python3
"""Localization guard for player-facing render sources and authored story data."""
from pathlib import Path
import csv, json, re, sys
ROOT=Path(__file__).resolve().parents[1]
LANGS=["zh_TW","zh_CN","en","ja","ko"]
CJK=re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff]")
KANA=re.compile(r"[\u3040-\u30fa\u30fc-\u30ff]")  # exclude ・ separator
HANGUL=re.compile(r"[\uac00-\ud7a3]")
# Script-mix guards (2026-12-22: two stage-10 dialogue rows were column-shifted
# left, so zh_TW showed Simplified, en showed Japanese, ja showed Korean).
# Curated chars that only occur in one Chinese script; legit shared/variant
# chars (台岩群干才秘布吃游核里谷豆...) are deliberately excluded.
SIMPLIFIED_ONLY=set("这们个为国时过进远运还对开关闭问间闻阅队阶阳阴际陆陈随隐难云电风飞饭饮馆马鱼鸟龙龟简华语说读写听见观买卖读谁谢识证评词试诚话该详误课调谈请论诸诺谋谓谚谤谦谨谣谬谭谱谴贝负贡财责贤败账货质贩贪贫贱购贮贯贴贵贷贸费贺贻贼贿赁赂赃资赋赌赎赏赐赔赖赘赚赛赝赞赠赢双层护机质剑撑压连续绊极击体车长门风")
TRADITIONAL_ONLY=set("這們個為國時過進遠運還對開關閉問間聞閱隊階陽陰際陸陳隨隱難雲電風飛飯飲館馬魚鳥龍龜簡華語說讀寫聽見觀買賣誰謝識證評詞試誠話該詳誤課調談請論諸諾謀謂諺謗謙謹謠謬譚譜譴貝負貢財責賢敗賬貨質販貪貧賤購貯貫貼貴貸貿費賀貽賊賄賃賂贓資賦賭贖賞賜賠賴贅賺賽贗贊贈贏雙層護機質劍撐壓連續絆極擊窺體車長門")
STRING=re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')
TRANSLATORS=("UiKit.T(","I18n.t(","tr(","TranslationServer.translate(")
SKIP_DIRS={".git",".godot","dist","site","localization","tools","test"}
errors=[]
with (ROOT/"data/translations.csv").open(encoding="utf-8-sig",newline="") as f: rows=list(csv.DictReader(f))
keys={r["keys"] for r in rows}
seen_keys={}
for n,r in enumerate(rows,2):
 if not r["keys"].strip(): errors.append(f"CSV line {n}: empty key")
 if r["keys"] in seen_keys: errors.append(f"CSV line {n}: duplicate key {r['keys'][:60]} (first at line {seen_keys[r['keys']]})")
 seen_keys[r["keys"]]=n
 for lang in LANGS:
  if not r[lang].strip(): errors.append(f"CSV line {n}: {r['keys']} missing {lang}")
 def ph(s): return sorted(re.findall(r"\{[^}]+\}",s))
 for lang in LANGS[1:]:
  if ph(r[lang])!=ph(r["zh_TW"]): errors.append(f"CSV line {n}: {r['keys']} placeholder mismatch in {lang}")
 # Legacy %-style rows are formatted with GDScript's % operator; the count
 # and order of %d/%s must match across languages or formatting breaks.
 def pct(s): return re.findall(r"%[ds]",s)
 for lang in LANGS[1:]:
  if pct(r[lang])!=pct(r["zh_TW"]): errors.append(f"CSV line {n}: {r['keys']} percent-placeholder mismatch in {lang}")
 if not r["keys"].startswith("lang."):
  bad="".join(sorted(set(r["zh_TW"])&SIMPLIFIED_ONLY))
  if bad: errors.append(f"CSV line {n}: {r['keys'][:60]} zh_TW contains Simplified-only chars: {bad}")
  bad="".join(sorted(set(r["zh_CN"])&TRADITIONAL_ONLY))
  if bad: errors.append(f"CSV line {n}: {r['keys'][:60]} zh_CN contains Traditional-only chars: {bad}")
  if KANA.search(r["en"]) or HANGUL.search(r["en"]): errors.append(f"CSV line {n}: {r['keys'][:60]} en contains kana/hangul (column shift?)")
  if CJK.search(r["en"]): errors.append(f"CSV line {n}: {r['keys'][:60]} en contains CJK (untranslated/column shift?)")
  if HANGUL.search(r["ja"]): errors.append(f"CSV line {n}: {r['keys'][:60]} ja contains hangul (column shift?)")
  if KANA.search(r["ko"]): errors.append(f"CSV line {n}: {r['keys'][:60]} ko contains kana (column shift?)")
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
