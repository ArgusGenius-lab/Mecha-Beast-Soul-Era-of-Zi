# Equipment Series (data-driven)

Equipment series are defined in one place: `GameData.SERIES` in
`scripts/game/game_data.gd`. The codex "裝備系列" page, its filter tabs, the
equipment list labels, and Full-Set Fusion bonuses are all generated from
that table — no UI code changes are needed to add a series.

## Current series

| id | name | pieces | set bonus |
| --- | --- | --- | --- |
| `general` | 通用 / General | 7 (all tier-1 gear) | no |
| `flare` | 烈焰 / Flame | 3 | ATK +15%, attacks burn |
| `storm` | 雷霆 / Storm | 3 | Move +1, attacks slow |
| `dragon` | 龍皇 / Dragon Emperor | 3 | all stats +12%, fusion +1 turn |

Equipment without a `series` field, or with an unknown/disabled series id,
falls back to `general` (通用系列 / General Series / 汎用シリーズ /
범용 시리즈). The UI never shows `NULL` / `<null>`.

## Adding a new series (e.g. a future CAS-style換裝 series)

1. Add one entry to `GameData.SERIES`, e.g.:

   ```gdscript
   "cas": {"name": "CAS換裝", "desc": "…", "color": Color("66ccff"),
           "glyph": "plate", "order": 40, "enabled": true, "bonus": true,
           "effects": {"def_mult": 1.1, "mov_add": 1}},
   ```

   Fields: `name`/`desc` (zh_TW fallback text), `color`, `glyph`, `order`
   (tab/section sort), `enabled` (false hides it from players while keeping
   the data), `bonus` (true = 3 pieces trigger Full-Set Fusion), `effects`
   (generic stat modifiers: `hp_mult`, `atk_mult`, `def_mult`, `mov_add`,
   `fuse_bonus_add`).

2. Add five-locale rows to `data/translations.csv`:

   ```
   series.cas.name,…
   series.cas.desc,…
   ```

3. Tag equipment with `"series": "cas"` in `GameData.EQUIP`.

That's it: the codex section and filter tab appear automatically, sorted by
`order`. On-hit status effects tied to a set (burn/slow) still live in
`scripts/game/battle.gd` keyed by series id — add a branch there only if the
new series needs a unique on-hit effect.

## CAS series (implemented)

`cas` (CAS外掛武裝) is a live example of the data-driven flow: six tier-4
pieces, **locked tower-clear rewards** (`locked: true`): not craftable, not in any shop/list, cannot be equipped until `Campaign.unlock_armor(id)` is called (persisted in save `unlocked_armors`). They occupy the dedicated `armor_set` slot (one set per unit). Art auto-loads from `assets/ai/armor/<id>.png` with glyph-icon fallback. Codex shows locked silhouettes (??? / 未解鎖) only..

Unlock binding: CAS 1-3 （獵鷹高機動翼 / 邦聯雙管重炮 / 暗影光學披風） are granted by clearing campaign stages 7/8/9. The remaining three （猩紅荷電粒子炮 / 泰坦全彈發射倉 / 原核奈米修復矩陣） stay `locked` and are reserved as rewards of the **AI 試煉塔 (AI Trial Tower)** mode — the command center's single reserved tower entry (formerly AI 挑戰賽）; do not add a separate tower entry. All six unlock through `Campaign.unlock_armor(id)`.

| piece | slot | effect (all implemented in battle) |
| --- | --- | --- |
| 獵鷹高機動翼 | module | flying (ignores deep water/obstacles), Move +2 |
| 邦聯雙管重炮 | weapon | ATK +10, Range +2, Move -1, skill 扇形掃射 (splash) |
| 暗影光學披風 | armor | 35% evasion in forest/mountain/ruins, first strike crits (x1.5) |
| 猩紅荷電粒子炮 | weapon | ATK +14, skill 荷電粒子炮 (map-wide line pierce, overheat next turn) |
| 泰坦全彈發射倉 | armor | DEF +25%, HP +20%, Move -1, skill 全彈齊射 (sure-hit splash) |
| 原核奈米修復矩陣 | module | adjacent allies heal 15% HP/turn, skill 戰術超頻 (ATK +30%) |
