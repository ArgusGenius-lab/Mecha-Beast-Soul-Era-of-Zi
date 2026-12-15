"""替代 Manus verify 的 missingGlyphs 檢查: CSV+劇情所有字元是否被遊戲字型鏈覆蓋。"""
import csv, json
from pathlib import Path
from fontTools.ttLib import TTFont, TTCollection
ROOT = Path(__file__).resolve().parents[1]
chars = set()
for r in csv.DictReader(open(ROOT/'data/translations.csv', encoding='utf-8-sig')):
    for v in r.values(): chars.update(v)
chars.update((ROOT/'data/story_dialogues.json').read_text(encoding='utf-8'))
chars = {c for c in chars if not c.isspace()}
covered = set()
for p in sorted((ROOT/'assets/fonts').glob('*')):
    if p.suffix.lower() in ('.ttf','.otf','.woff2'):
        try:
            f = TTFont(p, fontNumber=0, lazy=True)
            covered.update(chr(cp) for cp in f.getBestCmap())
        except Exception as e:
            print('skip', p.name, e)
    elif p.suffix.lower() == '.ttc':
        try:
            for f in TTCollection(p, lazy=True).fonts:
                covered.update(chr(cp) for cp in f.getBestCmap())
        except Exception as e:
            print('skip', p.name, e)
missing = sorted(chars - covered)
print(f'chars={len(chars)} covered={len(chars & covered)} missingGlyphs={len(missing)}')
print('missing:', ''.join(missing[:200]))
