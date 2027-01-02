class_name ResultScreen
extends Control
## Shown after a battle: rewards, recruits, rank and next steps.

signal retry
signal to_camp
signal next_stage
signal language_changed

var result := "victory"
var data: Dictionary = {}
var stage_index := 0
var campaign: Campaign

func setup(c: Campaign, index: int, res: String, d: Dictionary) -> void:
	campaign = c
	stage_index = index
	result = res
	data = d

func _ready() -> void:
	UiKit.full(self)
	var bg := TextureRect.new()
	bg.texture = UiKit.tex("res://assets/ui/bg_result.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(bg)
	add_child(bg)
	var bgm_toggle := UiKit.audio_toggle_button("bgm", Vector2(220, 52))
	UiKit.at(bgm_toggle, 16, 6, 220, 52)
	add_child(bgm_toggle)
	var sfx_toggle := UiKit.audio_toggle_button("attack_sfx", Vector2(220, 52))
	UiKit.at(sfx_toggle, 16, 66, 220, 52)
	add_child(sfx_toggle)
	var language := UiKit.header_button(I18n.locale_label(), "language")
	var lang_rect := UiKit.header_slot_rect("language")
	UiKit.at(language, lang_rect.position.x, lang_rect.position.y, lang_rect.size.x, lang_rect.size.y)
	language.pressed.connect(func() -> void:
		I18n.cycle_locale()
		language_changed.emit())
	add_child(language)
	var win := result == "victory"
	var st := GameData.stage(stage_index)
	var p := UiKit.panel(Color(0.05, 0.09, 0.16, 0.94), UiKit.GOLD if win else UiKit.BAD, 12)
	UiKit.at(p, 270, 46, 740, 628)
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	p.add_child(v)
	var head := UiKit.label(UiKit.T("作戰成功") if win else UiKit.T("作戰失敗"), 52, UiKit.GOLD if win else UiKit.BAD)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(head)
	var trial_ctx: Dictionary = data.get("trial_context", {})
	var sub_text := UiKit.T("ui.stage_title", {"i": stage_index + 1, "n": GameData.stage_name(st)})
	if not trial_ctx.is_empty():
		sub_text = UiKit.T("trial.result_guardian", {"region": int(trial_ctx.get("region", 0)) + 1}) if bool(trial_ctx.get("guardian", false)) else UiKit.T("trial.result_title", {"region": int(trial_ctx.get("region", 0)) + 1, "node": int(trial_ctx.get("node", 0)) + 1})
	var sub := UiKit.label(sub_text, 20, UiKit.TEXT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var stats: Dictionary = data.get("stats", {})
	var line := UiKit.T("回合 {t}　擊破 {k}　損失 {l}　合體 {f}　連攜 {c}　元素反應 {r}", {
		"t": data.get("turns", 0), "k": stats.get("kills", 0), "l": stats.get("losses", 0),
		"f": stats.get("fusions", 0), "c": stats.get("combos", 0), "r": stats.get("reactions", 0)})
	var sl := UiKit.wrap_label(line, 15, UiKit.MUTED)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sl)
	v.add_child(HSeparator.new())
	if win:
		var rw: Dictionary = data.get("reward", {})
		var rank := str(rw.get("rank", "B"))
		var ev: Dictionary = rw.get("eval", {})
		if trial_ctx.is_empty():
			var rl := UiKit.label(UiKit.T("result.rank_score", {"r": rank, "s": int(ev.get("score", 0))}), 40, UiKit.GOLD if rank == "S" else (UiKit.CYAN if rank == "A" else UiKit.ORANGE_HI))
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(rl)
		if not ev.is_empty():
			var bd := UiKit.wrap_label(UiKit.T("result.rank_breakdown", {
				"speed": int(ev.get("speed", 0)), "survival": int(ev.get("survival", 0)),
				"technique": int(ev.get("technique", 0)), "objective": int(ev.get("objective", 0)),
				"par": int(ev.get("par", 0))}), 15, UiKit.MUTED)
			bd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(bd)
		if rank == "B":
			for key: String in ev.get("advice", []):
				var tip := UiKit.wrap_label(UiKit.T("result.advice_prefix") + UiKit.T(key), 16, UiKit.ORANGE_HI)
				tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				v.add_child(tip)
		v.add_child(UiKit.label(UiKit.T("獲得道具") if bool(rw.get("first", false)) else UiKit.T("重玩獎勵"), 18, UiKit.CYAN))
		var grid := HFlowContainer.new()
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 8)
		v.add_child(grid)
		for g: Array in rw.get("gained", []):
			var chip := HBoxContainer.new()
			chip.add_theme_constant_override("separation", 4)
			chip.add_child(UiKit.icon_rect(UiKit.item_tex(str(g[0])), Vector2(44, 44)))
			chip.add_child(UiKit.label("%s x%d" % [GameData.item_name(str(g[0])), int(g[1])], 16, UiKit.TEXT))
			grid.add_child(chip)
		var rank_gained: Array = rw.get("rank_gained", [])
		if not rank_gained.is_empty():
			v.add_child(UiKit.label(UiKit.T("result.rank_reward", {"r": str(rw.get("best_rank", rank))}), 18, UiKit.GOLD))
			var rgrid := HFlowContainer.new()
			rgrid.add_theme_constant_override("h_separation", 12)
			rgrid.add_theme_constant_override("v_separation", 8)
			v.add_child(rgrid)
			for g2: Array in rank_gained:
				var chip2 := HBoxContainer.new()
				chip2.add_theme_constant_override("separation", 4)
				chip2.add_child(UiKit.icon_rect(UiKit.item_tex(str(g2[0])), Vector2(44, 44)))
				chip2.add_child(UiKit.label("%s x%d" % [GameData.item_name(str(g2[0])), int(g2[1])], 16, UiKit.GOLD))
				rgrid.add_child(chip2)
		elif str(rw.get("best_rank", "")) != "S":
			var s_tier: Dictionary = GameData.rank_reward_tier(stage_index, "S")
			var s_items: Array = []
			for id3: String in s_tier:
				s_items.append("%s x%d" % [GameData.item_name(id3), int(s_tier[id3])])
			var hint := UiKit.wrap_label(UiKit.T("result.rank_reward_next", {"items": "+".join(PackedStringArray(s_items))}), 15, UiKit.MUTED)
			hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(hint)
		var armor_unlocked := str(rw.get("armor_unlocked", ""))
		if armor_unlocked != "":
			v.add_child(UiKit.label(UiKit.T("result.armor_unlocked", {"name": GameData.item_name(armor_unlocked)}), 19, UiKit.GOLD))
		var seal: Dictionary = rw.get("seal", {})
		if not seal.is_empty():
			v.add_child(UiKit.label(UiKit.T("中層封印 {n}/3", {"n": int(seal.get("progress", 0))}), 19, UiKit.GOLD))
			if bool(seal.get("done", false)):
				v.add_child(UiKit.wrap_label(UiKit.T("第 11 關與 AI 試煉塔已開啟"), 17, UiKit.CYAN))
			elif int(seal.get("chapter_cleared", 0)) >= 1:
				v.add_child(UiKit.wrap_label(UiKit.T("下一章：{name}", {"name": UiKit.T("第二章・封印錨點" if int(seal.chapter_cleared) == 1 else ("第三章・劍豪決鬥" if int(seal.chapter_cleared) == 2 else "第四章・三錨點共鳴"))}), 15, UiKit.CYAN))
		if str(rw.get("codex_unlocked", "")) != "":
			v.add_child(UiKit.label(UiKit.T("result.codex_unlocked"), 19, UiKit.GOLD))
		if bool(rw.get("first", false)):
			var hints: Array = []
			for h: Dictionary in GameData.first_clear_unlock_preview(stage_index):
				hints.append(UiKit.T(str(h.key), h.params))
			if not hints.is_empty():
				var hl := UiKit.wrap_label(UiKit.T("result.unlock_preview", {"items": "、".join(PackedStringArray(hints))}), 16, UiKit.CYAN)
				hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				v.add_child(hl)
		if int(rw.get("alert_shards", 0)) > 0:
			v.add_child(UiKit.label(UiKit.T("result.alert_bonus", {"n": int(rw.alert_shards)}), 17, UiKit.ORANGE_HI))
		if bool(rw.get("badge_new", false)):
			v.add_child(UiKit.label("★ " + UiKit.T("result.conqueror_badge"), 19, UiKit.GOLD))
		if bool(rw.get("overlord_badge_new", false)):
			v.add_child(UiKit.label("◆ " + UiKit.T("result.zi_overlord_badge"), 20, UiKit.GOLD))
		var rec := str(rw.get("recruited", ""))
		if rec != "":
			v.add_child(HSeparator.new())
			var rr := HBoxContainer.new()
			rr.alignment = BoxContainer.ALIGNMENT_CENTER
			rr.add_theme_constant_override("separation", 12)
			v.add_child(rr)
			rr.add_child(UiKit.icon_rect(UiKit.unit_tex(rec), Vector2(80, 80)))
			var rcol := VBoxContainer.new()
			rr.add_child(rcol)
			rcol.add_child(UiKit.label(UiKit.T("新同伴加入!"), 20, UiKit.GOOD))
			rcol.add_child(UiKit.label("%s  %s" % [GameData.unit_name(rec), GameData.unit_role(rec)], 18, UiKit.TEXT))
		if campaign.all_cleared():
			v.add_child(UiKit.wrap_label(UiKit.T("全部關卡已攻略完成!可以重玩任何關卡,嘗試不同的合體與裝備組合。"), 15, UiKit.GOLD))
	else:
		var reason := str(stats.get("defeat_reason", "wipe"))
		var rl2 := UiKit.label(UiKit.T("result.defeat_reason_" + reason), 20, UiKit.ORANGE_HI)
		rl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rl2)
		var advice_keys: Array = Campaign.defeat_advice(stage_index, int(data.get("turns", 0)), stats) if campaign.is_first_attempt(stage_index) else []
		for key: String in advice_keys:
			var tip := UiKit.wrap_label(UiKit.T("result.advice_prefix") + UiKit.T(key), 16, UiKit.TEXT)
			tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(tip)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var camp := UiKit.button(UiKit.T("回到指揮中心") if trial_ctx.is_empty() else UiKit.T("trial.back_tower"), "normal", Vector2(0, 50), 20)
	camp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	camp.pressed.connect(func() -> void: to_camp.emit())
	row.add_child(camp)
	var again := UiKit.button(UiKit.T("再戰一次"), "normal", Vector2(0, 50), 20)
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	again.disabled = campaign != null and not campaign.can_play_stage(stage_index)
	again.pressed.connect(func() -> void: retry.emit())
	row.add_child(again)
	if win and stage_index + 1 < GameData.stage_count():
		var nxt := UiKit.button(UiKit.T("下一關"), "primary", Vector2(0, 50), 20)
		nxt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nxt.pressed.connect(func() -> void: next_stage.emit())
		row.add_child(nxt)
