from pathlib import Path
import csv, re
from opencc import OpenCC
t2s=OpenCC('t2s')
rows=list(csv.DictReader(open(Path(__file__).resolve().parents[1]/'data/translations.csv',encoding='utf-8-sig')))
cjk=re.compile(r'[\u4e00-\u9fff]'); kana=re.compile(r'[\u3040-\u30ff]'); hangul=re.compile(r'[\uac00-\ud7a3]')
print('rows',len(rows))
for loc in ['zh_CN','en','ja','ko']:
    same=[r['keys'] for r in rows if r[loc]==r['zh_TW']]
    print(loc,'same-as-zhTW',len(same),'hasCJK',sum(bool(cjk.search(r[loc])) for r in rows))
print('en kana',sum(bool(kana.search(r['en'])) for r in rows),'en hangul',sum(bool(hangul.search(r['en'])) for r in rows))
print('ja hangul',sum(bool(hangul.search(r['ja'])) for r in rows),'ko kana',sum(bool(kana.search(r['ko'])) for r in rows))
print('en CJK rows:',[(r['keys'],r['en']) for r in rows if cjk.search(r['en'])])
print('ko same rows:',[r['keys'] for r in rows if r['ko']==r['zh_TW'] and cjk.search(r['zh_TW'])])
trad=[r['keys'] for r in rows if not r['keys'].startswith('lang.') and t2s.convert(r['zh_CN'])!=r['zh_CN']]
print('zh_CN traditional residual:',len(trad),trad[:20])
print('ja same rows:',[r['keys'] for r in rows if r['ja']==r['zh_TW'] and cjk.search(r['zh_TW'])])
