from pathlib import Path
import csv

root = Path(__file__).resolve().parents[1]

def replace(path, pairs):
    p = root / path
    s = p.read_text()
    for old, new in pairs:
        if old not in s:
            print('MISS', path, old[:80])
        s = s.replace(old, new)
    p.write_text(s)

replace('scripts/ui/command_center.gd', [
('var _title: Label\n', 'var _title: Label\nvar _resource_label: Label\nvar _language_button: Button\n'),
('var res := UiKit.label(_resource_line(), 14, UiKit.TEXT)\n\t\thr.add_child(res)', '_resource_label = UiKit.label(_resource_line(), 14, UiKit.TEXT)\n\t\thr.add_child(_resource_label)'),
('var back := UiKit.button(UiKit.T("返回標題"), "ghost", Vector2(112, 38))', 'var back := UiKit.button(UiKit.T("返回標題"), "ghost", Vector2(128, 38), 14)'),
('var language := UiKit.button(I18n.locale_label(), "ghost", Vector2(108, 38), 14)\n\t\tlanguage.pressed.connect(func() -> void:\n\t\t\tI18n.cycle_locale()\n\t\t\tlanguage.text = I18n.locale_label()\n\t\t\tlanguage_changed.emit())', '_language_button = UiKit.button(I18n.locale_label(), "ghost", Vector2(108, 38), 14)\n\t\t_language_button.pressed.connect(func() -> void:\n\t\t\tI18n.cycle_locale()\n\t\t\tlanguage_changed.emit())\n\t\tI18n.locale_changed.connect(_on_locale_changed)'),
('hr.add_child(language)', 'hr.add_child(_language_button)'),
('func _resource_line() -> String:', 'func _on_locale_changed(_locale: String) -> void:\n\tif is_instance_valid(_language_button):\n\t\t_language_button.text = I18n.locale_label()\n\tif is_instance_valid(_resource_label):\n\t\t_resource_label.text = _resource_line()\n\t_refresh()\n\nfunc _resource_line() -> String:'),
('return "　".join(PackedStringArray(parts))', 'return UiKit.T("ui.resources", {"items": "　".join(PackedStringArray(parts))})'),
('iv.add_child(UiKit.label(UiKit.T("戰役進度：%d / %d 關解鎖　・　已通關 %d 關　・　編隊 %d 台" % [campaign.unlocked + 1, GameData.stage_count(), campaign.cleared.size(), campaign.roster.size()]), 14, UiKit.CYAN))', 'iv.add_child(UiKit.label(UiKit.T("ui.campaign_progress", {"unlocked": campaign.unlocked + 1, "total": GameData.stage_count(), "cleared": campaign.cleared.size(), "roster": campaign.roster.size()}), 14, UiKit.CYAN))'),
])

replace('scripts/ui/camp_screen.gd', [
('var back := UiKit.button(UiKit.T("返回指揮中心"), "ghost", Vector2(140, 36))', 'var back := UiKit.button(UiKit.T("返回指揮中心"), "ghost", Vector2(184, 36), 14)'),
('box.add_child(UiKit.wrap_label(str(d.desc), 13, UiKit.MUTED))', 'box.add_child(UiKit.wrap_label(GameData.unit_desc(id), 13, UiKit.MUTED))'),
('box.add_child(UiKit.wrap_label("◆ " + str((GameData.SETS[set_id] as Dictionary).bonus), 13, UiKit.GOLD))', 'box.add_child(UiKit.wrap_label("◆ " + GameData.set_bonus(set_id), 13, UiKit.GOLD))'),
('desc = str(e.desc)', 'desc = GameData.item_desc(item_id)'),
('return "%s\\n%s" % [GameData.item_name(id), str((GameData.EQUIP[id] as Dictionary).desc)]', 'return "%s\\n%s" % [GameData.item_name(id), GameData.item_desc(id)]'),
('return "%s\\n%s" % [GameData.item_name(id), str((GameData.SOULS[id] as Dictionary).desc)]', 'return "%s\\n%s" % [GameData.item_name(id), GameData.item_desc(id)]'),
('return "%s\\n%s" % [GameData.item_name(id), str((GameData.MATERIALS.get(id, {}) as Dictionary).get("desc", ""))]', 'return "%s\\n%s" % [GameData.item_name(id), GameData.item_desc(id)]'),
('str(r.desc)', 'UiKit.T("reaction.%s.desc" % key) if I18n.has_key("reaction.%s.desc" % key) else str(r.desc)'),
('str(r.name), sub', 'GameData.reaction_name(key), sub'),
('UiKit.T("第{i}關　{n}", {"i": i + 1, "n": GameData.stage_name(st) if not locked else "???"})', 'UiKit.T("ui.stage_title", {"i": i + 1, "n": GameData.stage_name(st) if not locked else UiKit.T("???")})'),
('UiKit.T("第{i}關　{n}", {"i": sel_stage + 1, "n": GameData.stage_name(st)})', 'UiKit.T("ui.stage_title", {"i": sel_stage + 1, "n": GameData.stage_name(st)})'),
('UiKit.T("目標:") + GameData.stage_goal(st)', 'UiKit.T("ui.goal", {"value": GameData.stage_goal(st)})'),
('UiKit.T("首次通關獎勵:") + "、".join(PackedStringArray(rw))', 'UiKit.T("ui.first_clear_reward", {"items": "、".join(PackedStringArray(rw))})'),
('UiKit.T("同伴加入:") + GameData.unit_name(str(st.recruit))', 'UiKit.T("ui.recruit", {"name": GameData.unit_name(str(st.recruit))})'),
('UiKit.T("本關系統:") + "、".join(PackedStringArray(feats))', 'UiKit.T("ui.stage_system", {"items": "、".join(PackedStringArray(feats))})'),
('"%s %d / %d" % [UiKit.T("出擊編成"), campaign.squad.size(), limit]', 'UiKit.T("ui.deploy_count", {"count": campaign.squad.size(), "limit": limit})'),
])

replace('scripts/ui/battle_screen.gd', [
('var turn_text := "第 %d 回合" % state.turn', 'var turn_text := UiKit.T("ui.turn", {"turn": state.turn})'),
('turn_text += " / %d" % limit', 'turn_text += UiKit.T("ui.turn_limit", {"limit": limit})'),
('parts.append("能量晶 %d" % state.crystals)', 'parts.append(UiKit.T("ui.crystals", {"count": state.crystals}))'),
('parts.append("佔領 %d/2" % state.hold_turns)', 'parts.append(UiKit.T("ui.occupy", {"count": state.hold_turns}))'),
('label_text = "預測傷害 %d" % dmg', 'label_text = UiKit.T("ui.predicted_damage", {"damage": dmg})'),
('label_text += "(屬性有利)"', 'label_text += UiKit.T("ui.element_advantage")'),
('label_text += "(屬性不利)"', 'label_text += UiKit.T("ui.element_disadvantage")'),
('str((GameData.SETS[u.set_id] as Dictionary).bonus)', 'GameData.set_bonus(u.set_id)'),
])

# Add stable catalog entries while preserving the existing CSV order.
path = root / 'data/translations.csv'
with path.open(newline='', encoding='utf-8-sig') as f:
    rows = list(csv.DictReader(f))
fields = ['keys','zh_TW','zh_CN','en','ja','ko']
new = {
'ui.resources': ['資源：{items}','资源：{items}','Resources: {items}','資源：{items}','자원: {items}'],
'ui.campaign_progress': ['戰役進度：{unlocked} / {total} 關解鎖　・　已通關 {cleared} 關　・　編隊 {roster} 台','战役进度：解锁 {unlocked} / {total} 关　・　通关 {cleared} 关　・　编队 {roster} 台','Campaign: {unlocked}/{total} unlocked · {cleared} cleared · {roster} units','戦役進行：{unlocked}/{total}話解放・クリア {cleared}話・編成 {roster}機','캠페인: {unlocked}/{total} 해금 · {cleared} 클리어 · 편성 {roster}대'],
'ui.stage_title': ['第{i}關　{n}','第{i}关　{n}','STAGE {i}  {n}','第{i}話　{n}','스테이지 {i}  {n}'],
'ui.goal': ['目標：{value}','目标：{value}','Objective: {value}','目標：{value}','목표: {value}'],
'ui.first_clear_reward': ['首次通關獎勵：{items}','首次通关奖励：{items}','First-clear reward: {items}','初回クリア報酬：{items}','첫 클리어 보상: {items}'],
'ui.recruit': ['夥伴加入：{name}','伙伴加入：{name}','Reinforcement joins: {name}','仲間加入：{name}','동료 합류: {name}'],
'ui.stage_system': ['本關系統：{items}','本关系统：{items}','Stage systems: {items}','本話システム：{items}','스테이지 시스템: {items}'],
'ui.deploy_count': ['出擊編成 {count}/{limit}','出击编成 {count}/{limit}','Deployment {count}/{limit}','出撃編成 {count}/{limit}','출격 편성 {count}/{limit}'],
'ui.turn': ['第 {turn} 回合','第 {turn} 回合','TURN {turn}','{turn}ターン','{turn}턴'],
'ui.turn_limit': [' / {limit}',' / {limit}',' / {limit}',' / {limit}',' / {limit}'],
'ui.crystals': ['能量晶 {count}','能量晶 {count}','Energy crystals: {count}','エネルギー結晶 {count}','에너지 결정 {count}'],
'ui.occupy': ['佔領 {count}/2','占领 {count}/2','Occupy {count}/2','占領 {count}/2','점령 {count}/2'],
'ui.predicted_damage': ['預測傷害 {damage}','预测伤害 {damage}','Predicted damage {damage}','予測ダメージ {damage}','예상 피해 {damage}'],
'ui.element_advantage': ['（屬性有利）','（属性有利）',' (Element advantage)','（属性有利）',' (속성 우세)'],
'ui.element_disadvantage': ['（屬性不利）','（属性不利）',' (Element disadvantage)','（属性不利）',' (속성 불리)'],
}
existing={r['keys'] for r in rows}
for k,v in new.items():
    if k not in existing:
        rows.append(dict(zip(fields,[k]+v)))
with path.open('w',newline='',encoding='utf-8-sig') as f:
    w=csv.DictWriter(f,fieldnames=fields); w.writeheader(); w.writerows(rows)
print('added', sum(k not in existing for k in new))
