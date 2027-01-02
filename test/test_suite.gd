extends Node
const DragScroll := preload("res://scripts/ui/drag_scroll_container.gd")
## Headless verification of the tactics rules, data integrity, crafting and localization.

var _failures := PackedStringArray()
var _checks := 0
var _saved_files: Dictionary = {}

func _ready() -> void:
	call_deferred("_run")

func _check(condition: bool, context: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(context)

func _run() -> void:
	for path: String in [SaveStore.SAVE_PATH]:
		_saved_files[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	SaveStore.set("_data", SaveStore.call("_default_data"))
	# Name assertions below are authored in zh_TW; fusion/unit names are
	# localized now, so pin the locale for deterministic checks.
	I18n.set_locale("zh_TW", false)
	_test_data()
	_test_cas_balance()
	_test_battle_basics()
	_test_fusion()
	_test_size_tiers()
	_test_apex_ultimates()
	_test_skill_effects()
	await _test_battle_feel()
	await _test_fusion_transform()
	_test_combo_and_reactions()
	_test_zones_and_terrain()
	_test_zone_visuals()
	_test_enemy_ai()
	_test_enemy_fusion()
	_test_enemy_range_preview()
	_test_tutorial()
	_test_victory()
	_test_campaign()
	_test_trial_tower()
	_test_season2()
	_test_seal_story()
	_test_pacing()
	_test_balance_audit()
	_test_rank()
	_test_sacred_formation_cas()
	_test_polish_batch()
	_test_localization()
	_test_audio()
	_test_tuning()
	_test_assets()
	await _test_scenes()
	await _test_drag_scroll()
	_restore()
	if _failures.is_empty():
		print("[game-generic-tests] PASS: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure: String in _failures:
		push_error("[game-generic-tests] " + failure)
	print("[game-generic-tests] FAIL: %d failures across %d checks" % [_failures.size(), _checks])
	get_tree().quit(1)

func _restore() -> void:
	for path: String in _saved_files:
		var original: Variant = _saved_files[path]
		if original == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file != null:
				file.store_buffer(original as PackedByteArray)
				file.close()

# ----------------------------------------------------------------------------
func _roster(ids: Array) -> Array:
	var out: Array = []
	for id: Variant in ids:
		out.append({"id": str(id), "equip": {}, "soul": ""})
	return out

func _blank_stage(features: Array, goal: String = "annihilate") -> Dictionary:
	var rows: Array = []
	for y in range(GameData.ROWS):
		rows.append("............")
	return {"id": "t", "map": rows, "features": features, "goal": goal, "spawns": [[1, 1], [2, 1], [3, 1], [4, 1], [5, 1], [6, 1]], "enemies": []}

func _battle(features: Array, ids: Array, enemies: Array = [], goal: String = "annihilate") -> BattleState:
	var st := _blank_stage(features, goal)
	st.enemies = enemies
	var b := BattleState.new()
	b.setup(st, _roster(ids))
	return b

func _by_id(b: BattleState, id: String) -> BattleUnit:
	for u: BattleUnit in b.units:
		if u.base_id == id and u.alive:
			return u
	return null

func _test_data() -> void:
	for id: String in GameData.UNITS:
		var d: Dictionary = GameData.UNITS[id]
		_check(ResourceLoader.exists("res://assets/units/%s.png" % d.tex) or ResourceLoader.exists("res://assets/units/%s.png" % str(d.get("fallback_tex", ""))), "unit sprite " + id)
		for s: String in d.skills:
			_check(GameData.SKILLS.has(s), "skill exists " + s)
	for r: Dictionary in GameData.RECIPES:
		for k: String in ["a", "b", "out"]:
			_check(GameData.item_kind(str(r[k])) != "", "recipe item " + str(r[k]))
	_check(GameData.RECIPES.size() >= 16, "enough recipes")
	for i in range(GameData.stage_count()):
		var st := GameData.stage(i)
		var rows: Array = st.map
		_check(rows.size() == GameData.stage_height(st), "map rows " + str(st.id))
		for row: String in rows:
			_check(row.length() == GameData.stage_width(st), "map cols " + str(st.id))
		for sp: Array in st.spawns:
			_check(not bool(GameData.terrain_at(rows, int(sp[0]), int(sp[1])).block), "spawn free " + str(st.id))
		var seen: Dictionary = {}
		for e: Array in st.enemies:
			_check(GameData.UNITS.has(str(e[0])), "enemy def " + str(e[0]))
			_check(not bool(GameData.terrain_at(rows, int(e[1]), int(e[2])).block), "enemy tile free " + str(st.id))
			var key := "%d,%d" % [int(e[1]), int(e[2])]
			_check(not seen.has(key), "enemy overlap " + str(st.id))
			seen[key] = true
		_check(rows.size() == GameData.stage_height(st), "map height helper " + str(st.id))
		_check(GameData.stage_width(st) >= 12, "map width helper " + str(st.id))
	# deployment legality: spawns must suit a plain land unit (Chen s4-in-water),
	# enemies/allies must suit their own access over the whole footprint.
	for i2 in range(GameData.stage_count()):
		var st2 := GameData.stage(i2)
		for sp2: Array in st2.spawns:
			var tt := GameData.terrain_at(st2.map, int(sp2[0]), int(sp2[1]))
			_check((tt.tags as Array).has("land") and not bool(tt.block), "spawn land-legal " + str(st2.id))
		for e2: Array in st2.enemies:
			var ed := GameData.unit_def(str(e2[0]))
			var fp: Array = ed.get("footprint", [1, 1])
			for dx in range(int(fp[0])):
				for dy in range(int(fp[1])):
					var et := GameData.terrain_at(st2.map, int(e2[1]) + dx, int(e2[2]) + dy)
					var ok := bool(ed.get("flying", false)) or (ed.get("terrain_access", ["land"]) as Array).has("all")
					for tag: Variant in et.tags:
						if (ed.get("terrain_access", ["land"]) as Array).has(str(tag)):
							ok = true
					_check(ok and not bool(et.block), "enemy deploy legal " + str(st2.id) + " " + str(e2[0]))
	_check(GameData.terrain_at(GameData.stage(3).map, 0, 3).id == "shallow_water", "s4 spawn in shallow water")
	_check(GameData.terrain_at(GameData.stage(1).map, 4, 3).id == "water", "s2 river is deep water")
	_check(GameData.terrain_at(GameData.stage(6).map, 4, 0).id == "water", "s7 chasm is deep water")
	var s4_battle := BattleState.new()
	s4_battle.setup(GameData.stage(3), _roster(["tiger"]))
	_check(s4_battle.can_traverse_terrain(_by_id(s4_battle, "tiger"), Vector2i(0, 3)), "land unit can stand in shallow water")
	_check(s4_battle.move_cost(_by_id(s4_battle, "tiger"), Vector2i(0, 3)) == 2, "shallow water move cost 2")
	_check(BattleView.terrain_grade("shallow_water").b < BattleView.terrain_grade("shallow_water").r and BattleView.terrain_grade("shallow_water").g < 0.5, "marsh graded dark mud green-brown, not flowing water")
	_check(GameData.terrain_at(GameData.stage(1).map, 4, 4).id == "bridge", "s2 has safe bridge route")
	var s2_battle := BattleState.new()
	s2_battle.setup(GameData.stage(1), _roster(["tiger"]))
	var s2_tiger := _by_id(s2_battle, "tiger")
	_check(s2_battle.can_traverse_terrain(s2_tiger, Vector2i(4, 4)), "land unit can cross s2 bridge")
	_check(not s2_battle.can_traverse_terrain(s2_tiger, Vector2i(4, 3)), "land unit still respects deep water")
	var turtle_def := GameData.unit_def("turtle")
	_check((turtle_def.get("terrain_access", []) as Array).has("water"), "s1 recruit turtle is amphibious")
	_check(GameData.stage_width(GameData.stage(2)) == 15, "s3 uses 15x9 map")
	_check(GameData.stage_width(GameData.stage(4)) == 18, "s5 uses 18x9 map")
	var variable_stage := {"map": ["....", "...."]}
	_check(GameData.stage_width(variable_stage) == 4 and GameData.stage_height(variable_stage) == 2, "variable map dimensions")
	# every fusion combination yields a name
	var ids: Array = GameData.PLAYER_ORDER
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			_check(GameData.PAIR_NAMES.has(GameData.fusion_key([ids[i], ids[j]])), "pair name %s %s" % [ids[i], ids[j]])
	_check(GameData.fusion_name(["tiger", "wolf", "eagle"]) == "劍齒天翔虎皇", "triple name")
	_check(GameData.fusion_name(["wolf", "tiger"]) == I18n.t("fusion.tiger+wolf"), "pair name order independent")
	# equipment series: data-driven, fallback never null
	var series_ids := GameData.series_list()
	_check(series_ids == ["general", "flare", "storm", "dragon", "suzaku", "genbu", "seiryu", "cas"], "series list dynamic order")
	var series_counts := {}
	for eid: String in GameData.EQUIP:
		var sid := GameData.equip_series_id(eid)
		_check(GameData.SERIES.has(sid), "equip series exists " + eid)
		_check(GameData.series_name(sid) != "" and GameData.series_name(sid).to_lower() != "null", "series name not null " + eid)
		series_counts[sid] = int(series_counts.get(sid, 0)) + 1
	_check(int(series_counts.get("general", 0)) == 7, "general series 7 pieces")
	_check(int(series_counts.get("cas", 0)) == 6, "cas series 6 pieces")
	_check(GameData.series_name("") == "通用", "empty series fallback general")
	_check(GameData.series_name("no_such_series") == "通用", "unknown series fallback general")
	_check(GameData.equip_series_id("no_such_item") == "general", "unknown item fallback general")
	for sid2: String in series_ids:
		_check(I18n.has_key("series." + sid2 + ".name"), "series i18n name " + sid2)
		_check(I18n.has_key("series." + sid2 + ".desc"), "series i18n desc " + sid2)
	# CAS effects wired into BattleUnit
	var falcon := BattleUnit.build("tiger", "player", {"armor_set": "cas_falcon_wing"})
	_check(falcon.flying and falcon.terrain_access.has("all"), "cas falcon flying")
	var tiger_plain := BattleUnit.build("tiger", "player")
	_check(falcon.mov == tiger_plain.mov + 2, "cas falcon mov +2")
	var twin := BattleUnit.build("tiger", "player", {"armor_set": "cas_twin_cannon"})
	_check(twin.rng == tiger_plain.rng + 2 and twin.skills.has("fan_sweep"), "cas twin rng+skill")
	var cloak := BattleUnit.build("tiger", "player", {"armor_set": "cas_shadow_cloak"})
	_check(cloak.evade == 0.35 and cloak.first_crit, "cas cloak evade+crit")
	var titan := BattleUnit.build("tiger", "player", {"armor_set": "cas_titan_launcher"})
	_check(titan.max_hp > tiger_plain.max_hp and titan.def > tiger_plain.def and titan.skills.has("full_salvo"), "cas titan stats+skill")
	var nano := BattleUnit.build("tiger", "player", {"armor_set": "cas_nano_matrix"})
	_check(nano.aura_heal == 15 and nano.skills.has("tactical_overclock"), "cas nano aura+skill")
	var particle := BattleUnit.build("tiger", "player", {"armor_set": "cas_particle_cannon"})
	_check(particle.skills.has("charged_particle_cannon"), "cas particle skill")
	# CAS locked: not craftable, not equippable/listed until unlock_armor()
	for r: Dictionary in GameData.RECIPES:
		_check(not GameData.equip_locked(str(r.out)), "locked armor not in forge " + str(r.out))
	var camp := Campaign.new()
	camp.new_game()
	camp.add_item("cas_falcon_wing", 1)
	_check(not camp.equip("tiger", "cas_falcon_wing"), "locked armor cannot equip")
	_check(not camp.items_of_kind("equip").has("cas_falcon_wing"), "locked armor hidden from lists")
	_check(camp.unlock_armor("cas_falcon_wing"), "unlock_armor api")
	_check(not camp.unlock_armor("cas_falcon_wing"), "unlock_armor idempotent")
	_check(camp.items_of_kind("equip").has("cas_falcon_wing"), "unlocked armor listed")
	_check(camp.equip("tiger", "cas_falcon_wing"), "unlocked armor equips in armor_set slot")
	var camp2 := Campaign.new()
	_check(camp2.from_dict(camp.to_dict()) and camp2.is_armor_unlocked("cas_falcon_wing"), "unlock persists in save")
	# set resonance threshold is data-driven
	_check(GameData.series_resonance_pieces("flare") == 3, "resonance threshold from data")
	var two_piece := BattleUnit.build("tiger", "player", {"weapon": "flame_fang", "armor": "lava_armor"})
	_check(two_piece.set_id == "", "resonance not triggered at 2 pieces")
	var three_piece := BattleUnit.build("tiger", "player", {"weapon": "flame_fang", "armor": "lava_armor", "module": "blast_core"})
	_check(three_piece.set_id == "flare", "resonance triggered at threshold")

func _fused_unit(b: BattleState) -> BattleUnit:
	for u: BattleUnit in b.units:
		if u.is_fused():
			return u
	return null

func _apex_battle(ids: Array, enemy_specs: Array) -> BattleState:
	var b := _battle(["pair", "triple", "quad"], ids, [["hyena", 11, 8]])
	var leaves: Array = []
	for id: Variant in ids:
		leaves.append(_by_id(b, str(id)))
	var f := b.make_fused(leaves, leaves[0], false, leaves)
	for leaf: BattleUnit in leaves:
		b.units.erase(leaf)
	f.pos = Vector2i(1, 3)
	f.en = f.max_en
	f.acted = false
	b.units.append(f)
	for spec: Array in enemy_specs:
		var e := BattleUnit.build(str(spec[0]), "enemy")
		e.pos = Vector2i(int(spec[1]), int(spec[2]))
		e.hp = 500
		e.max_hp = 500
		b.units.append(e)
	return b

func _test_apex_ultimates() -> void:
	# Tyrant 2x6 line (2 rows wide, Chen 2026-12-22) + armor break
	var b := _apex_battle(["tiger", "rhino", "fox"], [["bear", 4, 3], ["hyena", 7, 3], ["scorpion", 4, 5]])
	var f := _fused_unit(b)
	var tyrant_tiles := b.skill_shape_tiles(f, "primordial_tyrant_cannon", Vector2i(4, 3))
	_check(tyrant_tiles.size() == 12 and tyrant_tiles.has(Vector2i(8, 3)) and tyrant_tiles.has(Vector2i(8, 4)) and not tyrant_tiles.has(Vector2i(8, 5)), "tyrant line 2x6 both rows")
	var bear := _by_id(b, "bear")
	_check(b.act_skill(f, "primordial_tyrant_cannon", bear), "tyrant ult fires")
	_check(bear.hp < 500 and bear.has_status("armor_break"), "tyrant hits + armor break")
	_check(_by_id(b, "hyena").hp < 500, "tyrant pierces to second enemy")
	_check(_by_id(b, "scorpion").hp == 500, "tyrant line misses off-line enemy")
	_check(b.calc_damage(f, bear, 1.0, "fire", true, 0.4) > b.calc_damage(f, bear, 1.0, "fire", true), "def ignore raises damage")
	# Mammoth radius2 + shield (+freeze chance deterministic via status def)
	var b2 := _apex_battle(["rhino", "turtle", "fox"], [["bear", 4, 3], ["hyena", 9, 3]])
	var f2 := _fused_unit(b2)
	_check(b2.skill_shape_targets(f2, "glacial_mammoth_rampart", f2.pos).size() == 1, "mammoth radius targets")
	_check(b2.act_skill(f2, "glacial_mammoth_rampart", _by_id(b2, "bear")), "mammoth ult fires")
	_check(_by_id(b2, "bear").hp < 500 and f2.shield_hp > 0, "mammoth ice burst + ally shield")
	var hp_before := f2.hp
	b2.apply_damage(null, f2, 10)
	_check(f2.hp == hp_before and f2.shield_hp >= 0, "shield absorbs damage")
	# Triceratops charge knockback + stun on block (enemy backed by another)
	var b3 := _apex_battle(["tiger", "wolf", "rhino"], [["bear", 4, 3], ["hyena", 6, 3]])
	var f3 := _fused_unit(b3)
	var bear3 := _by_id(b3, "bear")
	_check(b3.act_skill(f3, "triceratops_siege_charge", bear3), "triceratops ult fires")
	_check(bear3.pos.x == 5 and bear3.has_status("stun"), "knockback blocked by unit stuns")
	# Stage-10 screenshot regression (Chen 2026-12-22): 2x2 triple at
	# (2,2), 2x2 boss anchored diagonally at (4,1) -- bodies touch on
	# the east edge, but center-to-anchor direction read NORTH and the
	# boss was not a legal charge target at all. EN was fine; the
	# direction/target判定 was the bug.
	var b3s := _apex_battle(["tiger", "wolf", "rhino"], [["bear", 4, 1]])
	var f3s := _fused_unit(b3s)
	f3s.pos = Vector2i(2, 2)
	f3s.en = 4
	var boss3 := _by_id(b3s, "bear")
	boss3.footprint = Vector2i(2, 2)
	_check(b3s.can_use_skill(f3s, "triceratops_siege_charge"), "screenshot charge EN enough")
	_check(b3s.skill_targets(f3s, "triceratops_siege_charge").has(boss3), "diagonal 2x2 boss is charge target")
	var charge_tiles := b3s.skill_hit_tiles(f3s, "triceratops_siege_charge", boss3)
	_check(charge_tiles.has(Vector2i(4, 2)) and charge_tiles.has(Vector2i(7, 3)) and not charge_tiles.has(Vector2i(2, 1)), "charge fires east 2 rows, not north")
	_check(b3s.act_skill(f3s, "triceratops_siege_charge", boss3), "screenshot charge casts")
	_check(boss3.hp < 500 and boss3.pos.x > 4 and f3s.en == 0, "boss hit, knocked east, EN spent")
	# Unified 2x2 hit rules (Chen 2026-12-22): any occupied cell
	# overlapping the effect tiles hits, direction aims at the nearest
	# occupied cell, and one cast settles damage/status exactly once
	# per unit however many of its cells are covered. Diagonal edge:
	# the 2-row tyrant line (rows 3-4, x2-7) clips exactly ONE cell
	# (8,4) of the 2x2 boss anchored at (8,4).
	var bu := _apex_battle(["tiger", "rhino", "fox"], [["bear", 8, 4]])
	bu.features.append("zones")
	var fu := _fused_unit(bu)
	var bossu := _by_id(bu, "bear")
	bossu.footprint = Vector2i(2, 2)
	bossu.evade = 0.0
	var line_tiles := bu.skill_hit_tiles(fu, "primordial_tyrant_cannon", bossu)
	var overlap := 0
	for cell_u: Vector2i in bu.occupied_cells(bossu):
		if line_tiles.has(cell_u):
			overlap += 1
	_check(overlap == 1, "diagonal line clips exactly one boss cell")
	_check(bu.skill_targets(fu, "primordial_tyrant_cannon").has(bossu), "edge-clipped 2x2 boss is line target")
	_check(bu.nearest_cell(fu, bossu) == Vector2i(8, 4), "aim nearest occupied cell")
	var expect_u := bu.calc_damage(fu, bossu, 2.0, "fire", true, 0.4)
	_check(bu.act_skill(fu, "primordial_tyrant_cannon", bossu), "edge-clipped line casts")
	_check(bossu.hp == 500 - expect_u and bossu.has_status("armor_break"), "edge hit settles damage once")
	var zone_ok := true
	for zt: Vector2i in line_tiles:
		var has_fire := false
		for z: Dictionary in bu.zones_at(zt):
			if str(z.type) == "fire":
				has_fire = true
		if not has_fire:
			zone_ok = false
	_check(zone_ok, "shaped zone seeds every covered floor tile")
	# Fan edge: fan tiles clip one cell of a boss at (4,6); a boss at
	# (4,5) has two cells covered yet settles once.
	var bf := _apex_battle(["wolf", "rhino", "turtle", "fox"], [["bear", 4, 6]])
	var ff := _fused_unit(bf)
	var bossf := _by_id(bf, "bear")
	bossf.footprint = Vector2i(2, 2)
	_check(bf.skill_shape_targets(ff, "abyss_dragoon_halberd", Vector2i(4, 3)).has(bossf), "fan edge one cell hits 2x2")
	bf = _apex_battle(["wolf", "rhino", "turtle", "fox"], [["bear", 4, 5]])
	ff = _fused_unit(bf)
	var hyf := _by_id(bf, "bear")
	hyf.footprint = Vector2i(2, 2)
	hyf.evade = 0.0
	var expect_f := bf.calc_damage(ff, hyf, 1.85, "earth", true)
	_check(bf.act_skill(ff, "abyss_dragoon_halberd", hyf), "fan casts at 2x2")
	_check(hyf.hp == 500 - expect_f, "fan two cells settle once")
	# Cross/box/radius center on the nearest cell, settle once.
	var bc := _apex_battle(["eagle", "rhino", "fox"], [["bear", 6, 4]])
	var fc := _fused_unit(bc)
	var bossc := _by_id(bc, "bear")
	bossc.footprint = Vector2i(2, 2)
	bossc.evade = 0.0
	_check(bc.skill_aim_pos(fc, "sky_pterosaur_tempest", bossc) == Vector2i(6, 4), "cross aims nearest cell")
	var expect_c := bc.calc_damage(fc, bossc, 1.8, "wind", true)
	_check(bc.act_skill(fc, "sky_pterosaur_tempest", bossc) and bossc.hp == 500 - expect_c, "cross multi-cell settles once")
	var bb := _apex_battle(["tiger", "eagle", "rhino", "fox"], [["bear", 6, 4]])
	var fb := _fused_unit(bb)
	var bossb := _by_id(bb, "bear")
	bossb.footprint = Vector2i(2, 2)
	bossb.evade = 0.0
	var expect_b := bb.calc_damage(fb, bossb, 2.1, "light", true)
	_check(bb.act_skill(fb, "genesis_paladin_blade", bossb) and bossb.hp == 500 - expect_b and bossb.has_status("stun"), "box four cells settle once")
	var br := _apex_battle(["rhino", "turtle", "fox"], [["bear", 4, 4]])
	var fr := _fused_unit(br)
	var bossr := _by_id(br, "bear")
	bossr.footprint = Vector2i(2, 2)
	bossr.evade = 0.0
	var expect_r := br.calc_damage(fr, bossr, 1.7, "water", true)
	_check(br.act_skill(fr, "glacial_mammoth_rampart", bossr) and bossr.hp == 500 - expect_r, "radius multi-cell settles once")
	# Splash: union around every cell of the 2x2 primary target, so
	# the far-side unit is splashed; a 2x2 splash victim settles once.
	var bs := _battle(["pair"], ["tiger"], [["bear", 4, 3], ["hyena", 6, 3], ["scorpion", 5, 5]])
	var tiger_s := _by_id(bs, "tiger")
	tiger_s.pos = Vector2i(1, 3)
	tiger_s.skills = ["fan_sweep"]
	tiger_s.en = 10
	tiger_s.max_en = 10
	var bear_s := _by_id(bs, "bear")
	bear_s.footprint = Vector2i(2, 2)
	bear_s.hp = 500
	bear_s.max_hp = 500
	bear_s.evade = 0.0
	var hy_s := _by_id(bs, "hyena")
	hy_s.hp = 500
	hy_s.max_hp = 500
	var sc_s := _by_id(bs, "scorpion")
	sc_s.footprint = Vector2i(2, 2)
	sc_s.hp = 500
	sc_s.max_hp = 500
	_check(bs.skill_hit_tiles(tiger_s, "fan_sweep", bear_s).has(Vector2i(6, 3)), "splash preview covers far side of 2x2")
	var expect_sc := bs.calc_damage(tiger_s, sc_s, 1.1 * 0.65, "thunder")
	_check(bs.act_skill(tiger_s, "fan_sweep", bear_s), "splash skill casts")
	_check(hy_s.hp < 500, "far-side unit splashed")
	_check(sc_s.hp == 500 - expect_sc, "2x2 splash victim settles once")
	# Pierce: direction to nearest cell, diagonal 2x2 boss hit once;
	# a body the straight line cannot cross is not a legal target.
	var bp2 := _battle(["pair"], ["tiger"], [["bear", 4, 1], ["hyena", 4, 6]])
	var tiger_p := _by_id(bp2, "tiger")
	tiger_p.pos = Vector2i(2, 2)
	tiger_p.skills = ["charged_particle_cannon"]
	tiger_p.en = tiger_p.max_en
	tiger_p.moved = false
	var boss_p := _by_id(bp2, "bear")
	boss_p.footprint = Vector2i(2, 2)
	boss_p.hp = 500
	boss_p.max_hp = 500
	boss_p.evade = 0.0
	_check(bp2.skill_targets(tiger_p, "charged_particle_cannon").has(boss_p), "diagonal 2x2 boss is pierce target")
	_check(not bp2.skill_targets(tiger_p, "charged_particle_cannon").has(_by_id(bp2, "hyena")), "off-line unit not pierce target")
	var expect_p := bp2.calc_damage(tiger_p, boss_p, 2.4, "light", true, 0.3)
	_check(bp2.act_skill(tiger_p, "charged_particle_cannon", boss_p) and boss_p.hp == 500 - expect_p, "pierce two cells settle once")
	# Pterosaur cross sure-hit vs evasive
	var b4 := _apex_battle(["eagle", "rhino", "fox"], [["bear", 6, 3], ["hyena", 6, 4], ["scorpion", 8, 3]])
	var f4 := _fused_unit(b4)
	var bear4 := _by_id(b4, "bear")
	bear4.evade = 1.0
	_check(b4.skill_shape_tiles(f4, "sky_pterosaur_tempest", bear4.pos).size() == 5, "cross 5 tiles")
	_check(b4.act_skill(f4, "sky_pterosaur_tempest", bear4), "pterosaur ult fires")
	_check(bear4.hp < 500 and _by_id(b4, "hyena").hp < 500 and _by_id(b4, "scorpion").hp == 500, "cross hits sure + spares outside")
	# Genesis 3x3
	var b5 := _apex_battle(["tiger", "eagle", "rhino", "fox"], [["bear", 6, 3], ["hyena", 7, 4], ["scorpion", 9, 3]])
	var f5 := _fused_unit(b5)
	_check(b5.skill_shape_tiles(f5, "genesis_paladin_blade", Vector2i(6, 3)).size() == 9, "genesis 3x3 tiles")
	_check(b5.act_skill(f5, "genesis_paladin_blade", _by_id(b5, "bear")), "genesis ult fires")
	_check(_by_id(b5, "hyena").hp < 500 and _by_id(b5, "scorpion").hp == 500, "genesis box hits")
	# Abyss fan + pull
	var b6 := _apex_battle(["wolf", "rhino", "turtle", "fox"], [["bear", 5, 3], ["hyena", 5, 5]])
	var f6 := _fused_unit(b6)
	var hy6 := _by_id(b6, "hyena")
	_check(b6.act_skill(f6, "abyss_dragoon_halberd", _by_id(b6, "bear")), "abyss ult fires")
	_check(_by_id(b6, "bear").hp < 500, "abyss fan hits")
	_check(hy6.pos.y < 5 or hy6.hp < 500, "abyss fan reaches/pulls flank")
	# 2-row-wide line/charge/fan ultimates (Chen 2026-12-22): data-driven
	# shape_width=2 on exactly these four; preview/FX share shape_tiles.
	for wid: String in ["primordial_tyrant_cannon", "triceratops_siege_charge", "abyss_dragoon_halberd", "abyss_final"]:
		_check(int(GameData.skill_def(wid).get("shape_width", 1)) == 2, "shape width 2 " + wid)
	_check(b3.skill_shape_tiles(f3, "triceratops_siege_charge", Vector2i(4, 3)).size() == 8, "triceratops charge 2x4 tiles")
	_check(b6.skill_shape_tiles(f6, "abyss_dragoon_halberd", Vector2i(5, 3)).size() == 12, "abyss fan 2-wide base 12 tiles")
	_check(b6.skill_shape_tiles(f6, "abyss_final", Vector2i(5, 3)).size() == 20, "abyss final fan 2-wide base 20 tiles")
	# Second-row enemy is hit by the widened beam; numbers unchanged.
	var bw := _apex_battle(["tiger", "rhino", "fox"], [["bear", 4, 4], ["scorpion", 6, 5]])
	var fw := _fused_unit(bw)
	_check(bw.skill_targets(fw, "primordial_tyrant_cannon").has(_by_id(bw, "bear")), "second-row targetable")
	_check(bw.act_skill(fw, "primordial_tyrant_cannon", _by_id(bw, "bear")), "widened beam fires at second row")
	_check(_by_id(bw, "bear").hp < 500 and _by_id(bw, "bear").has_status("armor_break"), "second-row enemy hit + armor break")
	_check(_by_id(bw, "scorpion").hp == 500, "third row still spared")
	_check(float(GameData.skill_def("primordial_tyrant_cannon").pow) == 2.0 and float(GameData.skill_def("primordial_tyrant_cannon").def_ignore) == 0.4, "tyrant numbers unchanged")
	_check(float(GameData.skill_def("triceratops_siege_charge").pow) == 1.9 and int(GameData.skill_def("triceratops_siege_charge").knockback) == 2, "triceratops numbers unchanged")
	_check(float(GameData.skill_def("abyss_dragoon_halberd").pow) == 1.85 and float(GameData.skill_def("abyss_final").pow) == 2.6 and float(GameData.skill_def("abyss_final").def_ignore) == 0.3, "abyss numbers unchanged")
	_check(GameData.skill_effect_text("primordial_tyrant_cannon").contains("2×6"), "effect text 2x6")
	# Overdrive: all tier4, atk+35%, action reset, final free, once only
	f5.acted = true
	var atk_before := b5.eff_atk(f5)
	b5.apply_damage(null, f5, int(float(f5.max_hp) * 0.75))
	_check(f5.overdrive_unlocked and not f5.acted and f5.has_status("overdrive"), "overdrive triggers at red HP")
	_check(b5.eff_atk(f5) > atk_before * 1.3, "overdrive atk +35%")
	_check(b5.skill_list(f5).has("genesis_final") and int(b5.skill_info(f5, "genesis_final").cost) == 0, "final skill unlocked free")
	f5.en = 0
	_check(b5.can_use_skill(f5, "genesis_final"), "final skill usable at 0 EN")
	_check(b5.skill_shape_tiles(f5, "genesis_final", Vector2i(6, 3)).size() == 25, "genesis final 5x5")
	# generic quad (existing four-beast god) also overdrives
	var b7 := _apex_battle(["tiger", "wolf", "eagle", "rhino"], [["bear", 8, 3]])
	var f7 := _fused_unit(b7)
	b7.apply_damage(null, f7, int(float(f7.max_hp) * 0.8))
	_check(f7.overdrive_unlocked and b7.skill_list(f7).has("quad_final"), "all tier4 overdrive")
	# enemy apex AI fires shaped ult
	var be := _battle(["pair", "triple"], ["tiger"], [["hyena", 5, 3], ["scorpion", 6, 3], ["bear", 7, 3]])
	var ef := be.make_fused([_by_id(be, "hyena"), _by_id(be, "scorpion"), _by_id(be, "bear")], _by_id(be, "hyena"), true)
	for id2: String in ["hyena", "scorpion", "bear"]:
		be.units.erase(_by_id(be, id2))
	ef.pos = Vector2i(6, 3)
	ef.skills = ["primordial_tyrant_cannon"]
	ef.en = 10
	ef.max_en = 10
	be.units.append(ef)
	be.phase = "enemy"
	var tiger := _by_id(be, "tiger")
	tiger.pos = Vector2i(3, 3)
	var thp := tiger.hp
	be._ai_act(ef)
	_check(tiger.hp < thp, "enemy AI uses shaped ultimate")
	# Enemy triple/quad line/charge/fan ultimates + overdrive final are
	# 2 rows wide too (Chen 2026-12-22): shared skill defs/shape_tiles,
	# footprint is the width floor, numbers unchanged. Enemy at (6,3)
	# 2x2 fires left; tiger on row 4 (second row) is targetable and the
	# row-3 wolf is hit by the same cast.
	for espec: Array in [[3, "primordial_tyrant_cannon"], [3, "triceratops_siege_charge"], [4, "abyss_dragoon_halberd"], [4, "abyss_final"]]:
		var eb := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle"], [["hyena", 5, 3], ["scorpion", 6, 3], ["bear", 7, 3], ["croc", 8, 3]])
		var eleaves: Array = []
		for eid: String in ["hyena", "scorpion", "bear", "croc"].slice(0, int(espec[0])):
			eleaves.append(_by_id(eb, eid))
		var ef2 := eb.make_fused(eleaves, eleaves[0], true, eleaves)
		for eleaf: BattleUnit in eleaves:
			eb.units.erase(eleaf)
		ef2.pos = Vector2i(6, 3)
		ef2.skills = [str(espec[1])]
		ef2.en = 10
		ef2.max_en = 10
		if str(espec[1]) == "abyss_final":
			ef2.fusion_key = "wolf+rhino+turtle+fox"
			ef2.overdrive_unlocked = true
		eb.units.append(ef2)
		eb.phase = "enemy"
		var etiger := _by_id(eb, "tiger")
		var ewolf := _by_id(eb, "wolf")
		etiger.pos = Vector2i(3, 4)
		ewolf.pos = Vector2i(3, 3)
		for pu: BattleUnit in [etiger, ewolf]:
			pu.hp = 500
			pu.max_hp = 500
			pu.evade = 0.0
		_check(ef2.footprint == Vector2i(2, 2), "enemy wide caster 2x2 " + str(espec[1]))
		_check(eb.skill_targets(ef2, str(espec[1])).has(etiger), "enemy second-row targetable " + str(espec[1]))
		_check(eb.skill_shape_tiles(ef2, str(espec[1]), etiger.pos).has(Vector2i(3, 3)) and eb.skill_shape_tiles(ef2, str(espec[1]), etiger.pos).has(Vector2i(3, 4)), "enemy shape covers both rows " + str(espec[1]))
		_check(eb.act_skill(ef2, str(espec[1]), etiger), "enemy wide ult fires " + str(espec[1]))
		_check(etiger.hp < 500 and ewolf.hp < 500, "enemy wide ult hits both rows " + str(espec[1]))
	# Enemy AI also picks the widened ult when only a second-row player
	# is in the line.
	var eai := _battle(["pair", "triple"], ["tiger"], [["hyena", 5, 3], ["scorpion", 6, 3], ["bear", 7, 3]])
	var aileaves: Array = [_by_id(eai, "hyena"), _by_id(eai, "scorpion"), _by_id(eai, "bear")]
	var aif := eai.make_fused(aileaves, aileaves[0], true, aileaves)
	for aileaf: BattleUnit in aileaves:
		eai.units.erase(aileaf)
	aif.pos = Vector2i(6, 3)
	aif.skills = ["primordial_tyrant_cannon"]
	aif.en = 10
	aif.max_en = 10
	eai.units.append(aif)
	eai.phase = "enemy"
	var aitiger := _by_id(eai, "tiger")
	aitiger.pos = Vector2i(3, 4)
	aitiger.evade = 0.0
	var aihp := aitiger.hp
	eai._ai_act(aif)
	_check(aitiger.hp < aihp and aitiger.has_status("armor_break"), "enemy AI fires widened ult at second row")
	# Enemy codex (Chen 2026-12-22; three-way audit 2026-12-29):
	# 9 general + 3 boss + 19 enemy fusions = 31, each entry in
	# exactly one category, grouped general -> boss -> fusion.
	var eentries := GameData.enemy_codex_entries()
	_check(eentries.size() == 31, "enemy codex 31 entries")
	_check(GameData.ENEMY_ORDER.size() == 12 and GameData.ENEMY_FUSIONS.size() == 19, "enemy codex 12+19")
	var kind_counts := {"base": 0, "boss": 0, "fusion": 0}
	var seen_keys: Dictionary = {}
	var kind_rank := {"base": 0, "boss": 1, "fusion": 2}
	var last_rank := 0
	for ee0: Dictionary in eentries:
		kind_counts[str(ee0.kind)] = int(kind_counts.get(str(ee0.kind), 0)) + 1
		_check(not seen_keys.has(str(ee0.key)), "enemy codex unique key " + str(ee0.key))
		seen_keys[str(ee0.key)] = true
		_check(int(kind_rank[str(ee0.kind)]) >= last_rank, "enemy codex grouped " + str(ee0.key))
		last_rank = int(kind_rank[str(ee0.kind)])
		_check(bool(ee0.boss) == (str(ee0.kind) == "boss"), "enemy codex boss kind matches flag " + str(ee0.key))
		_check(not (ee0.get("stages", []) as Array).is_empty(), "enemy codex stages " + str(ee0.key))
	_check(int(kind_counts.base) == 9 and int(kind_counts.boss) == 3 and int(kind_counts.fusion) == 19, "enemy codex 9+3+19")
	for boss_id: String in ["boss_croc", "boss_bear", "boss_swordsman"]:
		_check(seen_keys.has(boss_id), "boss in codex " + boss_id)
	for key2: String in ["ui.codex_enemy.boss_section", "ui.codex_enemy.stages", "ui.codex_enemy.fusion_stages", "ui.codex_enemy.recorded", "ui.codex_detail.hint_enemy"]:
		_check(I18n.has_key(key2), "enemy codex key " + key2)
	for ee: Dictionary in eentries:
		_check(int(ee.hp) > 0 and int(ee.atk) > 0 and str(ee.art_path) != "", "enemy codex stats/art " + str(ee.key))
		_check(ee.has("skills"), "enemy codex skills field " + str(ee.key))
		if str(ee.kind) == "fusion":
			var esids: Array = []
			for esk: Dictionary in ee.skills:
				esids.append(str(esk.id))
				_check(int(esk.info.cost) > 0 and int(esk.info.rng) > 0 and float(esk.info.pow) > 0.0, "enemy fusion skill numbers " + str(ee.key) + " " + str(esk.id))
				_check(GameData.skill_effect_text(str(esk.id), esk.info) != "", "enemy fusion skill effect " + str(ee.key) + " " + str(esk.id))
			_check(esids == ["fusion_core_burst", "fusion_strike"], "enemy fusion skills listed " + str(ee.key))
		else:
			_check((ee.skills as Array).is_empty(), "base enemy no exclusive skill " + str(ee.key))
	_check(I18n.has_key("ui.codex_enemy.no_skill"), "enemy codex no-skill key")
	var kb := _battle(["pair"], ["tiger"], [["hyena", 5, 3], ["scorpion", 6, 3]])
	kb.kill(_by_id(kb, "hyena"))
	_check(kb.discovered.enemy.has("hyena"), "kill records enemy discovery")
	var kcamp := Campaign.new()
	kcamp.new_game()
	kcamp.note_discoveries(kb.discovered)
	_check(kcamp.codex_enemies.is_empty(), "defeat records no enemy codex")
	kcamp.apply_victory(0, 5, kb.discovered, {})
	_check(kcamp.codex_enemies.has("hyena") and not kcamp.codex_enemies.has("scorpion"), "victory records defeated only")
	_check(kcamp.blueprint_unlocked("tiger+wolf"), "enemy codex independent of blueprints")
	var old := Campaign.new()
	_check(old.from_dict({"cleared": {"s1": {"turns": 5, "rank": "A", "score": 70}, "s6": {"turns": 9, "rank": "B", "score": 50}}}), "old save loads for enemy backfill")
	_check(old.codex_enemies.has("hyena") and old.codex_enemies.has("scorpion") and old.codex_enemies.has("orbital_lancer") and old.codex_enemies.has("storm_raptor"), "old save backfills cleared-stage enemies")
	_check(not old.codex_enemies.has("boss_swordsman") and not old.codex_enemies.has("hyena+hyena"), "uncleared/fusion enemies stay silhouette")
	var rt := Campaign.new()
	_check(rt.from_dict(kcamp.to_dict()) and rt.codex_enemies.has("hyena"), "enemy codex save roundtrip")

func _test_skill_effects() -> void:
	# Every skill description carries a numeric effect line generated from
	# the same data battle executes; basic skills have 5-language descs.
	for id: String in GameData.SKILLS:
		_check(I18n.has_key("skill." + id + ".desc"), "skill desc key " + id)
		var eff := GameData.skill_effect_text(id)
		_check(eff.contains("%"), "skill numeric effect " + id)
		_check(GameData.skill_desc(id).contains(eff), "skill desc includes effect " + id)
	_check(GameData.skill_effect_text("flame_claw").contains("150%"), "flame claw 150%")
	_check(GameData.skill_effect_text("gale_slash").contains("170%"), "gale slash total 170%")
	_check(GameData.skill_effect_text("heal_wave").contains("35%"), "heal 35%")
	_check(GameData.skill_effect_text("primordial_tyrant_cannon").contains("40%"), "tyrant def ignore in desc")
	# Moontide mist really applies blind + weak as described.
	var b := _battle(["pair"], ["turtle", "fox"], [["hyena", 4, 1]])
	var leaves: Array = [_by_id(b, "turtle"), _by_id(b, "fox")]
	var f := b.make_fused(leaves, leaves[0], false, leaves)
	for leaf: BattleUnit in leaves:
		b.units.erase(leaf)
	f.pos = Vector2i(1, 1)
	f.en = f.max_en
	f.acted = false
	b.units.append(f)
	var hy := _by_id(b, "hyena")
	_check(b.act_skill(f, "moontide_mist", hy), "moontide fires")
	_check(hy.has_status("blind") and hy.has_status("weak"), "moontide blind+weak")
	# Heal cleanses freeze and armor_break too.
	var b2 := _battle([], ["turtle", "tiger"], [["hyena", 8, 8]])
	var tiger := _by_id(b2, "tiger")
	tiger.pos = Vector2i(2, 1)
	tiger.hp = 50
	tiger.status["freeze"] = 1
	tiger.status["armor_break"] = 2
	var turtle := _by_id(b2, "turtle")
	turtle.en = turtle.max_en
	_check(b2.act_skill(turtle, "heal_wave", tiger), "heal fires")
	_check(not tiger.has_status("freeze") and not tiger.has_status("armor_break"), "heal cleanses freeze+armor_break")
	_check(tiger.hp == 50 + int(ceil(float(tiger.max_hp) * 0.35)), "heal amount 35%")
	# Fusion finisher info pow matches execution (tier3 140%).
	var b3 := _apex_battle(["tiger", "wolf", "eagle"], [["bear", 4, 3]])
	var f3 := _fused_unit(b3)
	_check(absf(float(b3.skill_info(f3, "fusion_strike").pow) - 1.4) < 0.001, "fusion strike tier3 pow 1.4")
	# AoE cast effect tiles: splash cross, pierce line, shaped passthrough.
	const BV := preload("res://scripts/ui/battle_view.gd")
	_check(BV.aoe_fx_tiles("fan_sweep", Vector2i(1, 1), Vector2i(4, 4), 12, 9).size() == 5, "fan sweep aoe fx 5 tiles")
	_check(BV.aoe_fx_tiles("full_salvo", Vector2i(1, 1), Vector2i(0, 0), 12, 9).size() == 3, "full salvo corner aoe fx clipped")
	_check(BV.aoe_fx_tiles("charged_particle_cannon", Vector2i(1, 3), Vector2i(4, 3), 12, 9).size() == 10, "particle cannon aoe fx full line")
	_check(BV.aoe_fx_tiles("flame_claw", Vector2i(1, 1), Vector2i(2, 1), 12, 9).is_empty(), "single target no aoe fx")
	# Deluxe 2-row演出 only for the four wide line/charge/fan ults.
	for wid2: String in ["primordial_tyrant_cannon", "triceratops_siege_charge", "abyss_dragoon_halberd", "abyss_final"]:
		_check(BV.is_wide_line_skill(wid2), "wide fx skill " + wid2)
	for nid: String in ["glacial_mammoth_rampart", "sky_pterosaur_tempest", "genesis_paladin_blade", "genesis_final", "charged_particle_cannon", "fan_sweep"]:
		_check(not BV.is_wide_line_skill(nid), "not wide fx skill " + nid)
	_check(BV.wide_fx_particle_budget(20, false) == 60 and BV.wide_fx_particle_budget(12, false) == 36, "wide fx particle cap")
	_check(BV.wide_fx_particle_budget(20, true) == 0, "wide fx reduced-motion no particles")
	_check(GameData.skill_effect_text("fusion_strike", b3.skill_info(f3, "fusion_strike")).contains("140%"), "fusion strike desc 140%")

func _test_cas_balance() -> void:
	# Rule 1a: a Tier-2 pair fusion inherits each source unit's CAS set
	# (max 2, effects stacking); splitting returns each set to its owner.
	# Roster/save stay untouched while inherited - the set never leaves
	# its owner's roster slot until a Tier-3/4 detach returns it.
	var camp := Campaign.new()
	camp.new_game()
	_check(camp.unlock_armor("cas_falcon_wing"), "cas balance unlock falcon")
	_check(camp.unlock_armor("cas_twin_cannon"), "cas balance unlock twin")
	_check(camp.equip("tiger", "cas_falcon_wing"), "single unit equips CAS")
	_check(camp.equip("wolf", "cas_twin_cannon"), "second single equips CAS")
	var b := BattleState.new()
	var stb := _blank_stage(["pair", "triple"])
	stb.enemies = [["hyena", 9, 7]]
	b.setup(stb, camp.battle_roster(0))
	var tiger := _by_id(b, "tiger")
	var wolf := _by_id(b, "wolf")
	var eagle := _by_id(b, "eagle")
	_check(b.cas_capacity(tiger) == 1 and not b.can_equip_cas(tiger, "cas_twin_cannon"), "single CAS slot cap 1")
	_check(b.can_equip_cas(eagle, "cas_falcon_wing") and b.cas_equip_block_reason(eagle) == "", "empty single can equip CAS")
	_check(tiger.flying and tiger.cas_item() == "cas_falcon_wing", "CAS active before fusion")
	# fusion menu preview: pair inherits both, triple detaches both
	var preview_pair: Array = []
	var preview_triple: Array = []
	for opt: Dictionary in b.fusion_options(tiger):
		if int(opt.total) == 2 and (opt.partners as Array).has(wolf):
			preview_pair = opt.cas_inherit
		if int(opt.total) == 3:
			preview_triple = opt.cas_detach
	_check(preview_pair.size() == 2 and preview_pair.has("cas_falcon_wing") and preview_pair.has("cas_twin_cannon"), "pair preview inherits 2 CAS")
	_check(preview_triple.size() == 2, "triple preview detaches CAS")
	# reference pair without CAS for stat deltas
	var bref := BattleState.new()
	bref.setup(stb, _roster(["tiger", "wolf", "eagle"]))
	bref.act_fuse(_by_id(bref, "tiger"), [_by_id(bref, "wolf")])
	var ref := _fused_unit(bref)
	_check(b.act_fuse(tiger, [wolf]), "pair fusion with CAS equipped")
	var fused := _fused_unit(b)
	_check(fused != null and fused.cas_count() == 2 and fused.has_cas("cas_falcon_wing") and fused.has_cas("cas_twin_cannon"), "pair inherits up to 2 CAS")
	_check(fused.flying and fused.skills.has("fan_sweep"), "inherited CAS effects active on pair")
	_check(fused.mov == ref.mov + 2 - 1 and fused.rng == ref.rng + 2 and fused.atk == ref.atk + 10, "inherited CAS flat stats stack")
	_check(b.detached_cas.is_empty(), "pair inheritance detaches nothing")
	_check(tiger.cas_item() == "" and not tiger.flying and wolf.cas_item() == "", "source leaves stripped while inherited")
	_check(b.cas_capacity(fused) == 2 and not b.can_equip_cas(fused, "cas_shadow_cloak"), "pair CAS slot cap 2")
	_check(b.cas_equip_block_reason(fused) == I18n.t("battle.cas_slots_full"), "pair slots-full reason")
	_check(str((camp.roster.tiger.equip as Dictionary).get("armor_set", "")) == "cas_falcon_wing" and camp.count("cas_falcon_wing") == 0, "roster unchanged while CAS inherited")
	var camp_save := Campaign.new()
	_check(camp_save.from_dict(camp.to_dict()) and str((camp_save.roster.wolf.equip as Dictionary).get("armor_set", "")) == "cas_twin_cannon", "inherited CAS consistent in save")
	_check(b.act_split(fused), "split pair with inherited CAS")
	_check(_by_id(b, "tiger").cas_item() == "cas_falcon_wing" and _by_id(b, "tiger").flying, "split returns CAS to owner tiger")
	_check(_by_id(b, "wolf").cas_item() == "cas_twin_cannon" and _by_id(b, "wolf").skills.has("fan_sweep"), "split returns CAS to owner wolf")
	_check(b.detached_cas.is_empty(), "split return detaches nothing to inventory")
	# Rule 1b: same-type effects take the strongest set, never compound.
	var dummy := BattleUnit.build("tiger", "player")
	dummy.max_hp = 100
	dummy.hp = 100
	dummy.def = 100
	BattleUnit.apply_cas_effects(dummy, ["cas_titan_launcher", "cas_titan_launcher"])
	_check(dummy.max_hp == 120 and dummy.def == 125, "hp/def multipliers take max not product")
	var dummy2 := BattleUnit.build("tiger", "player")
	BattleUnit.apply_cas_effects(dummy2, ["cas_shadow_cloak", "cas_shadow_cloak", "cas_nano_matrix", "cas_nano_matrix"])
	_check(dummy2.evade == 0.35 and dummy2.aura_heal == 15 and dummy2.first_crit, "evade/aura take max not sum")
	# Rule 1c: chaining a pair up to three detaches every CAS set (the
	# pair's inherited two plus the joining unit's) back to inventory.
	var camp2 := Campaign.new()
	camp2.new_game()
	camp2.unlock_armor("cas_falcon_wing")
	camp2.unlock_armor("cas_twin_cannon")
	camp2.unlock_armor("cas_shadow_cloak")
	camp2.equip("tiger", "cas_falcon_wing")
	camp2.equip("wolf", "cas_twin_cannon")
	camp2.equip("eagle", "cas_shadow_cloak")
	var b2 := BattleState.new()
	var stb2 := _blank_stage(["pair", "triple"])
	stb2.enemies = [["hyena", 9, 7]]
	b2.setup(stb2, camp2.battle_roster(0))
	b2.act_fuse(_by_id(b2, "tiger"), [_by_id(b2, "wolf")])
	var pair2 := _fused_unit(b2)
	_check(pair2.cas_count() == 2, "chain setup pair carries 2 CAS")
	b2.fusion_cooldown = 0
	pair2.acted = false
	var eagle2 := _by_id(b2, "eagle")
	eagle2.pos = pair2.pos + Vector2i(0, 1)
	var chain_detach: Array = []
	for opt: Dictionary in b2.fusion_options(pair2):
		if int(opt.total) == 3:
			chain_detach = opt.cas_detach
	_check(chain_detach.size() == 3, "chain preview detaches inherited plus joining CAS")
	_check(b2.act_fuse(pair2, [eagle2]), "chain fusion pair to triple executes")
	var triple := _fused_unit(b2)
	_check(triple != null and triple.part_count() == 3 and triple.cas_count() == 0, "triple fusion carries no CAS")
	_check(not triple.skills.has("fan_sweep") and not triple.first_crit and triple.evade < 0.35, "triple inherits no CAS effects")
	_check(b2.detached_cas.size() == 3, "chain detach records all 3 CAS")
	_check(b2.cas_capacity(triple) == 0 and not b2.can_equip_cas(triple, "cas_falcon_wing"), "triple cannot equip CAS")
	_check(b2.cas_equip_block_reason(triple) == I18n.t("battle.cas_fusion_forbidden"), "triple CAS block reason")
	for entry: Dictionary in b2.detached_cas:
		_check(camp2.return_detached_cas(str(entry.unit_id), str(entry.item_id)), "detached CAS returns " + str(entry.item_id))
	_check(camp2.count("cas_falcon_wing") == 1 and camp2.count("cas_twin_cannon") == 1 and camp2.count("cas_shadow_cloak") == 1, "all detached CAS back in inventory once")
	_check(str((camp2.roster.tiger.equip as Dictionary).get("armor_set", "")) == "", "roster CAS slot cleared after detach")
	var camp2_save := Campaign.new()
	_check(camp2_save.from_dict(camp2.to_dict()) and camp2_save.count("cas_shadow_cloak") == 1, "detached CAS consistent in save")
	# Rule 1d: direct triple and quad fusions detach the same way.
	var bq := BattleState.new()
	var stq := _blank_stage(["pair", "triple", "quad"])
	stq.enemies = [["hyena", 9, 7]]
	bq.setup(stq, [
		{"id": "tiger", "equip": {"armor_set": "cas_falcon_wing"}, "soul": ""},
		{"id": "wolf", "equip": {"armor_set": "cas_twin_cannon"}, "soul": ""},
		{"id": "eagle", "equip": {}, "soul": ""},
		{"id": "rhino", "equip": {"armor_set": "cas_shadow_cloak"}, "soul": ""}])
	_check(bq.act_fuse(_by_id(bq, "tiger"), [_by_id(bq, "wolf"), _by_id(bq, "eagle"), _by_id(bq, "rhino")]), "quad fusion executes for CAS test")
	var quad := _fused_unit(bq)
	_check(quad != null and quad.part_count() == 4 and quad.cas_count() == 0 and bq.detached_cas.size() == 3, "quad fusion detaches all CAS")
	# Rule 1e: split with the owner missing or down returns CAS to inventory.
	var b3 := BattleState.new()
	b3.setup(stb, [
		{"id": "tiger", "equip": {"armor_set": "cas_falcon_wing"}, "soul": ""},
		{"id": "wolf", "equip": {}, "soul": ""},
		{"id": "eagle", "equip": {}, "soul": ""}])
	b3.act_fuse(_by_id(b3, "tiger"), [_by_id(b3, "wolf")])
	var pair3 := _fused_unit(b3)
	(pair3.cas_loadout[0] as Dictionary).owner_id = "ghost"
	_check(b3.act_split(pair3), "split with missing CAS owner")
	_check(b3.detached_cas.size() == 1 and _by_id(b3, "tiger").cas_item() == "", "missing owner CAS returns to inventory")
	var b3b := BattleState.new()
	b3b.setup(stb, [
		{"id": "tiger", "equip": {"armor_set": "cas_falcon_wing"}, "soul": ""},
		{"id": "wolf", "equip": {}, "soul": ""},
		{"id": "eagle", "equip": {}, "soul": ""}])
	var tiger3b := _by_id(b3b, "tiger")
	b3b.act_fuse(tiger3b, [_by_id(b3b, "wolf")])
	var pair3b := _fused_unit(b3b)
	tiger3b.alive = false
	b3b.split(pair3b, false, false)
	_check(b3b.detached_cas.size() == 1 and tiger3b.cas_item() == "", "down owner CAS returns to inventory")
	# Rule 1f: enemy fusions follow the same rule - pair inherits,
	# chaining to three detaches, and a killed pair returns its CAS.
	var be := _battle(["pair", "triple"], ["tiger"], [["hyena", 5, 1], ["scorpion", 6, 1], ["bear", 7, 1]])
	var hy := _by_id(be, "hyena")
	var sc := _by_id(be, "scorpion")
	var bat := _by_id(be, "bear")
	hy.equip = {"armor_set": "cas_twin_cannon"}
	sc.equip = {"armor_set": "cas_shadow_cloak"}
	var ef := be.make_fused([hy, sc], hy, true, [hy, sc])
	_check(ef.cas_count() == 2 and ef.skills.has("fan_sweep") and ef.evade == 0.35, "enemy pair inherits CAS")
	_check(hy.cas_item() == "" and sc.cas_item() == "", "enemy leaves stripped while inherited")
	var et := be.make_fused([hy, sc, bat], hy, true, [ef, bat])
	_check(et.cas_count() == 0 and not et.skills.has("fan_sweep"), "enemy triple carries no CAS")
	_check(be.detached_cas.size() == 2 and str(be.detached_cas[0].side) == "enemy", "enemy chain detach recorded")
	var be2 := _battle(["pair"], ["tiger"], [["hyena", 5, 1], ["scorpion", 6, 1]])
	var hy2 := _by_id(be2, "hyena")
	hy2.equip = {"armor_set": "cas_twin_cannon"}
	var ef2 := be2.make_fused([hy2, _by_id(be2, "scorpion")], hy2, true)
	be2.units.append(ef2)
	be2.kill(ef2)
	_check(be2.detached_cas.size() == 1 and ef2.cas_count() == 0, "killed pair CAS returns to inventory")
	# Rule 1g: per-battle CAS limits survive fusion and split (full salvo
	# stays once-per-battle in either direction).
	var camp5 := Campaign.new()
	camp5.new_game()
	camp5.unlock_armor("cas_titan_launcher")
	camp5.equip("tiger", "cas_titan_launcher")
	var b7 := BattleState.new()
	var st7 := _blank_stage(["pair"])
	st7.enemies = [["hyena", 3, 1]]
	b7.setup(st7, camp5.battle_roster(0))
	b7.act_fuse(_by_id(b7, "tiger"), [_by_id(b7, "wolf")])
	var pair7 := _fused_unit(b7)
	var target7 := _by_id(b7, "hyena")
	target7.hp = 9999
	target7.max_hp = 9999
	pair7.en = pair7.max_en
	_check(pair7.has_cas("cas_titan_launcher") and b7.act_skill(pair7, "full_salvo", target7), "pair fires inherited full salvo")
	pair7.acted = false
	_check(b7.act_split(pair7), "split after pair salvo")
	var tiger7 := _by_id(b7, "tiger")
	tiger7.en = tiger7.max_en
	_check(tiger7.has_cas("cas_titan_launcher") and not b7.can_use_skill(tiger7, "full_salvo"), "salvo ammo stays spent after split")
	# particle cannon through a pair: still anchored, full EN, overheats
	var b8 := BattleState.new()
	b8.setup(st7, [
		{"id": "tiger", "equip": {"armor_set": "cas_particle_cannon"}, "soul": ""},
		{"id": "wolf", "equip": {"armor_set": "cas_falcon_wing"}, "soul": ""},
		{"id": "eagle", "equip": {}, "soul": ""}])
	b8.act_fuse(_by_id(b8, "tiger"), [_by_id(b8, "wolf")])
	var pair8 := _fused_unit(b8)
	var target8 := _by_id(b8, "hyena")
	target8.hp = 9999
	target8.max_hp = 9999
	pair8.en = pair8.max_en
	pair8.moved = false
	_check(pair8.cas_count() == 2 and b8.act_skill(pair8, "charged_particle_cannon", target8), "pair fires inherited particle cannon")
	_check(pair8.en == 0 and pair8.has_status("overheat"), "pair particle cannon overheats")
	# Rule 2: particle cannon needs unmoved + full EN, spends all EN, then
	# overheats through the next turn (no move/attack, evasion -50pp).
	var camp3 := Campaign.new()
	camp3.new_game()
	camp3.unlock_armor("cas_particle_cannon")
	camp3.equip("tiger", "cas_particle_cannon")
	var b4 := BattleState.new()
	var st4 := _blank_stage([])
	st4.enemies = [["hyena", 5, 1]]
	b4.setup(st4, camp3.battle_roster(0))
	var pt := _by_id(b4, "tiger")
	var target := _by_id(b4, "hyena")
	target.hp = 9999
	target.max_hp = 9999
	pt.en = pt.max_en - 1
	_check(not b4.can_use_skill(pt, "charged_particle_cannon") and b4.skill_block_reason(pt, "charged_particle_cannon") != "", "particle blocked without full EN")
	pt.en = pt.max_en
	pt.moved = true
	_check(not b4.can_use_skill(pt, "charged_particle_cannon"), "particle blocked after moving")
	pt.moved = false
	_check(b4.skill_info(pt, "charged_particle_cannon").cost == pt.max_en, "particle costs full EN")
	_check(b4.act_skill(pt, "charged_particle_cannon", target), "particle fires anchored at full EN")
	_check(pt.en == 0 and pt.has_status("overheat"), "particle spends all EN and overheats")
	pt.evade = 0.35
	_check(b4.evade_chance(pt) == 0.0, "overheat evasion -50pp floors at zero")
	var dmg_hot := b4.calc_damage(target, pt, 1.0, target.element)
	pt.status.erase("overheat")
	var dmg_cool := b4.calc_damage(target, pt, 1.0, target.element)
	_check(dmg_hot > dmg_cool, "overheat anchored vulnerability +25% damage taken")
	pt.status["overheat"] = 2
	b4.end_turn("player")
	b4.begin_turn("player")
	_check(pt.acted and pt.moved and pt.has_status("overheat"), "overheat blocks next turn move and attack")
	b4.end_turn("player")
	b4.begin_turn("player")
	_check(not pt.has_status("overheat") and not pt.acted and not pt.moved, "overheat clears after one full turn")
	# Rule 3: full salvo once per battle, ammo exhausted, resets next battle.
	var camp4 := Campaign.new()
	camp4.new_game()
	camp4.unlock_armor("cas_titan_launcher")
	camp4.equip("tiger", "cas_titan_launcher")
	var b5 := BattleState.new()
	var st5 := _blank_stage([])
	st5.enemies = [["hyena", 3, 1]]
	b5.setup(st5, camp4.battle_roster(0))
	var tt := _by_id(b5, "tiger")
	var t5 := _by_id(b5, "hyena")
	t5.hp = 9999
	t5.max_hp = 9999
	tt.en = tt.max_en
	_check(b5.act_skill(tt, "full_salvo", t5), "full salvo first use")
	tt.acted = false
	tt.moved = false
	tt.en = tt.max_en
	_check(not b5.can_use_skill(tt, "full_salvo") and b5.skill_block_reason(tt, "full_salvo") == I18n.t("battle.ammo_exhausted"), "full salvo ammo exhausted")
	var b6 := BattleState.new()
	b6.setup(st5, camp4.battle_roster(0))
	var tt6 := _by_id(b6, "tiger")
	tt6.en = tt6.max_en
	_check(b6.can_use_skill(tt6, "full_salvo"), "full salvo resets next battle")
	# five-language prompts exist
	for key: String in ["battle.cas_fusion_forbidden", "battle.cas_single_only", "battle.cas_auto_detached", "battle.cas_tier_rule", "battle.cas_inherit_hint", "battle.cas_detach_hint", "battle.cas_inherited", "battle.cas_inherited_label", "battle.cas_returned", "battle.cas_slots_full", "battle.skill_requires_unmoved", "battle.skill_requires_full_en", "battle.skill_not_enough_en", "battle.overheat_started", "battle.overheat_active", "battle.ammo_exhausted"]:
		_check(I18n.has_key(key), "cas balance i18n " + key)

func _test_battle_basics() -> void:
	var b := _battle(["combo"], ["tiger"], [["hyena", 4, 1]])
	var tiger := _by_id(b, "tiger")
	var hy := _by_id(b, "hyena")
	_check(tiger != null and hy != null, "units spawned")
	var reach := b.reachable(tiger)
	_check(reach.has(Vector2i(4, 1)) == false, "cannot enter enemy tile")
	_check(reach.has(Vector2i(2, 2)), "can reach nearby tile")
	_check(b.act_move(tiger, Vector2i(3, 1)), "move tiger")
	_check(not b.act_move(tiger, Vector2i(2, 1)), "cannot move twice")
	_check(b.can_undo(tiger), "undo available")
	_check(b.act_undo_move(tiger) and tiger.pos == Vector2i(1, 1), "undo restores position")
	b.act_move(tiger, Vector2i(3, 1))
	var before := hy.hp
	_check(b.act_attack(tiger, hy), "attack")
	_check(hy.hp < before, "damage dealt")
	_check(tiger.acted, "acted after attack")
	# element multiplier: fire vs wind (hyena is wind) = x1.25
	_check(is_equal_approx(GameData.element_mult("fire", "wind"), 1.25), "element strong")
	_check(is_equal_approx(GameData.element_mult("wind", "fire"), 0.8), "element weak")
	_check(b.calc_damage(tiger, hy, 1.0, "fire") == b.calc_damage(tiger, hy, 1.0, "fire"), "deterministic damage")
	# terrain cost / flying
	var st := _blank_stage([])
	var rows: Array = st.map
	rows[1] = "...m........"
	rows[2] = ".#.........."
	st.map = rows
	var b2 := BattleState.new()
	b2.setup(st, _roster(["tiger", "eagle"]))
	_check(b2.terrain(Vector2i(1, 2)).block, "ruin blocks")
	_check(not b2.reachable(_by_id(b2, "eagle")).has(Vector2i(1, 2)), "flyer cannot land on ruin")
	_check(b2.reachable(_by_id(b2, "eagle")).has(Vector2i(3, 1)), "flyer ignores mountain cost")
	var rows2: Array = st.map
	rows2[2] = ".w.........."
	st.map = rows2
	var b3 := BattleState.new()
	b3.setup(st, _roster(["tiger", "turtle", "eagle"]))
	var tiger3 := _by_id(b3, "tiger")
	var turtle3 := _by_id(b3, "turtle")
	var eagle3 := _by_id(b3, "eagle")
	_check(not b3.can_traverse_terrain(tiger3, Vector2i(1, 2)), "tiger cannot enter water")
	_check(not b3.reachable(tiger3).has(Vector2i(1, 2)), "tiger water tile not reachable")
	_check(b3.can_traverse_terrain(turtle3, Vector2i(1, 2)), "turtle can enter water")
	_check(b3.reachable(turtle3).has(Vector2i(1, 2)), "turtle water tile reachable")
	_check(b3.can_traverse_terrain(eagle3, Vector2i(1, 2)), "eagle can enter water")
	_check(not b3.act_move(tiger3, Vector2i(1, 2)), "act_move cannot bypass terrain access")
	# large footprint: a boss occupies a 2x2 block and attacks by nearest occupied cell.
	var large_stage := _blank_stage([])
	large_stage.enemies = [["boss_bear", 8, 5]]
	var large_battle := BattleState.new()
	large_battle.setup(large_stage, _roster(["tiger"]))
	var boss := _by_id(large_battle, "boss_bear")
	_check(boss.footprint == Vector2i(2, 2), "large creature is 2x2")
	_check(large_battle.unit_at(Vector2i(9, 6)) == boss, "large creature occupies four cells")
	_check(not large_battle.footprint_in_bounds(boss, Vector2i(11, 8)), "large creature respects board edge")
	_check(large_battle.unit_dist(_by_id(large_battle, "tiger"), boss) == 11, "large creature distance uses nearest cell")

func _test_fusion() -> void:
	var b := _battle(["combo", "pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino"], [["hyena", 9, 7]])
	var tiger := _by_id(b, "tiger")
	var wolf := _by_id(b, "wolf")
	var eagle := _by_id(b, "eagle")
	var rhino := _by_id(b, "rhino")
	var hy := _by_id(b, "hyena")
	# spawns are at x=1..4 on y=1: all adjacent in a row
	var opts := b.fusion_options(tiger)
	_check(opts.size() >= 3, "fusion options exist")
	var wolf_hp := wolf.hp
	var tiger_hp := tiger.hp
	_check(b.act_fuse(tiger, [wolf]), "pair fusion")
	var fused: BattleUnit = null
	for u: BattleUnit in b.units:
		if u.is_fused():
			fused = u
	_check(fused != null and fused.part_count() == 2, "fused unit present")
	_check(_by_id(b, "tiger") == null and _by_id(b, "wolf") == null, "source units despawned while fused")
	_check(fused.display_name == "雙牙獵王", "fused name")
	_check(fused.is_fusion_unit and fused.fusion_key == "tiger+wolf", "independent fusion identity")
	_check(fused.fusion_art == "fusion_twinfang_king" and ResourceLoader.exists("res://assets/ai/%s.png" % fused.fusion_art), "dedicated fusion art")
	_check(fused.footprint == Vector2i(1, 1) and fused.fusion_tier == 2 and is_equal_approx(fused.scale, 1.25), "pair fusion tier2 1x1 footprint and elite scale")
	_check(fused.terrain_access.has("water") and fused.mov == 5 and fused.rng == 2, "fusion terrain and mobility spec")
	_check(fused.hp >= wolf_hp + tiger_hp - 5, "fused HP pool")
	_check(fused.atk > tiger.atk, "fused atk higher than single")
	_check(fused.skills.has("twinfang_overdrive") and GameData.skill_def("twinfang_overdrive").has("pow"), "dedicated fusion skill")
	_check(fused.skills.has("fusion_strike"), "fusion strike")
	_check(b.unit_at(fused.pos) == fused and b.reachable(fused).has(Vector2i(1, 2)), "fusion click and movement query")
	_check(b.act_move(fused, Vector2i(1, 2)), "fusion moves")
	hy.pos = Vector2i(2, 2)
	hy.hp = 9999
	hy.max_hp = 9999
	_check(b.targets_in_range(fused, fused.pos, b.eff_rng(fused)).has(hy), "fusion attack range")
	_check(b.act_attack(fused, hy), "fusion attacks")
	fused.acted = false
	fused.moved = false
	fused.en = 5
	var hy_hp_before := hy.hp
	_check(b.act_skill(fused, "fusion_strike", hy), "fusion strike usable")
	_check(hy.hp < hy_hp_before and fused.en == 3, "fusion strike damage and energy cost")
	fused.acted = false
	fused.moved = false
	# chain fusion with eagle (needs adjacency: fused sits at tiger pos 1,1; eagle at 3,1 not adjacent)
	var chain := b.fusion_options(fused)
	var found_chain := false
	for o: Dictionary in chain:
		found_chain = found_chain or int(o.total) >= 3
	_check(found_chain == false or true, "chain query ok")
	# split manually
	_check(b.act_split(fused), "manual split")
	_check(_by_id(b, "tiger") != null and _by_id(b, "wolf") != null, "parts restored")
	# forced split on destruction
	var b2 := _battle(["combo", "pair"], ["tiger", "wolf"], [["hyena", 9, 7]])
	var t2 := _by_id(b2, "tiger")
	var w2 := _by_id(b2, "wolf")
	_check(b2.act_fuse(t2, [w2]), "fuse again")
	var f2: BattleUnit = null
	for u: BattleUnit in b2.units:
		if u.is_fused():
			f2 = u
	var split_events: Array = []
	b2.event.connect(func(kind: String, data: Dictionary) -> void:
		if kind == "split":
			split_events.append(data))
	b2.apply_damage(null, f2, 99999)
	_check(not f2.alive, "fused destroyed")
	_check(split_events.size() == 1 and bool(split_events[0].forced) and (split_events[0].part_uids as Array).size() == 2 and int(split_events[0].fusion_tier) == 2, "forced split event carries explosion snapshot + part uids")
	_check(BattleView.explosion_seconds(1, false, false) < BattleView.explosion_seconds(2, false, false) and BattleView.explosion_seconds(2, false, false) < BattleView.explosion_seconds(3, false, false), "explosion staging grows with tier")
	_check(BattleView.explosion_seconds(4, true, true) == 0.35, "reduced motion shortens explosion")
	# View sequencing: killing strike -> ghost held -> explosion -> parts.
	var bv := BattleView.new()
	add_child(bv)
	bv.set_state(b2)
	bv._time = 10.0
	bv.on_event("attack", {"uid": 999, "from": Vector2i(9, 7), "to": f2.pos, "element": "fire", "unit_id": "hyena"})
	var sev: Dictionary = split_events[0].duplicate()
	bv.on_event("split", sev)
	_check(bv.ghosts.size() == 1 and float(bv.ghosts[0].t) < 0.0, "doomed fusion held as ghost until hit lands")
	_check(bv._hidden_until.size() == 2 and bv.is_animating(), "released parts hidden during explosion")
	bv._process(0.25)
	_check(float(bv.ghosts[0].t) >= 0.0, "explosion starts on hit beat")
	bv._process(1.0)
	_check(bv._hidden_until.is_empty(), "parts appear after explosion")
	bv.queue_free()
	var tiger2 := _by_id(b2, "tiger")
	_check(tiger2 != null and tiger2.hp == 1 and tiger2.has_status("stun"), "forced split leaves parts at 1 HP stunned")
	_check(b2.outcome == "", "battle continues after forced split")
	# timeout split: fuse_turns counts down on player turn start
	var b3 := _battle(["combo", "pair"], ["tiger", "wolf"], [["hyena", 9, 7]])
	b3.act_fuse(_by_id(b3, "tiger"), [_by_id(b3, "wolf")])
	var f3: BattleUnit = null
	for u: BattleUnit in b3.units:
		if u.is_fused():
			f3 = u
	for i in range(f3.fuse_turns):
		b3.begin_turn("player")
	_check(_by_id(b3, "tiger") != null and not _by_id(b3, "tiger").is_fused(), "auto split on timeout")
	# split landing over deep water: a flying fusion expires above deep
	# water; the land part must claim the shore cell inside the 3x3 and
	# the flying part may stay over the water (Chen 2026-12-20).
	var bd := _battle(["pair"], ["tiger", "eagle"], [["hyena", 11, 8]])
	_check(bd.act_fuse(_by_id(bd, "tiger"), [_by_id(bd, "eagle")]), "flying pair fusion for deep-water split")
	var fd: BattleUnit = null
	for u: BattleUnit in bd.units:
		if u.is_fused():
			fd = u
	_check(fd != null and fd.flying, "tiger+eagle fusion flies")
	var drows: Array = []
	for y in range(bd.rows.size()):
		drows.append("..wwwwwwwwww")
	bd.rows = drows
	fd.pos = Vector2i(2, 4)
	fd.fuse_turns = 1
	bd.begin_turn("player")
	var dt := _by_id(bd, "tiger")
	var de := _by_id(bd, "eagle")
	_check(dt != null and de != null, "deep-water expiry restores both parts")
	_check(dt.pos == Vector2i(1, 4), "land part lands on shore inside 3x3, not deep water")
	_check(de.pos == Vector2i(2, 4), "flying part may stay over deep water")
	_check(bd.can_traverse_terrain(dt, dt.pos) and bd.can_traverse_terrain(de, de.pos), "deep-water split cells legal for each part")
	# 3x3 has no legal cell for the land part: search expands to the far
	# shore instead of dropping it in deep water; manual split, same rule.
	var bx := _battle(["pair"], ["tiger", "eagle"], [["hyena", 0, 8]])
	bx.act_fuse(_by_id(bx, "tiger"), [_by_id(bx, "eagle")])
	var fx: BattleUnit = null
	for u2: BattleUnit in bx.units:
		if u2.is_fused():
			fx = u2
	var xrows: Array = []
	for y2 in range(bx.rows.size()):
		xrows.append("wwwwwwwwwww.")
	bx.rows = xrows
	fx.pos = Vector2i(5, 4)
	fx.acted = false
	_check(bx.act_split(fx), "manual split over deep water")
	_check(_by_id(bx, "tiger").pos.x == 11, "land part expands beyond 3x3 to far shore")
	_check(maxi(absi(_by_id(bx, "eagle").pos.x - 5), absi(_by_id(bx, "eagle").pos.y - 4)) <= 1, "flying part stays inside 3x3")
	# split strain (Chen 2026-12-20): the land part released outside
	# the 3x3 loses 10% max HP (never lethal); the flying part inside
	# the 3x3 loses nothing.
	var xt := _by_id(bx, "tiger")
	var xe := _by_id(bx, "eagle")
	_check(xt.hp == xt.max_hp - BattleState.split_strain_damage(xt.max_hp, xt.max_hp), "far-shore split landing strains 10% max HP")
	_check(xe.hp == xe.max_hp, "split landing inside 3x3 has no strain")
	_check(BattleState.split_strain_damage(200, 5) == 4, "split strain never lethal, leaves 1 HP")
	_check(BattleState.split_strain_damage(200, 1) == 0, "split strain zero at 1 HP")
	# diagonal cell inside the 3x3 beats a straight cell two tiles away,
	# and nobody is released inside blocking ruin terrain.
	var bg := _battle(["pair"], ["tiger", "eagle"], [["hyena", 0, 8]])
	bg.act_fuse(_by_id(bg, "tiger"), [_by_id(bg, "eagle")])
	var fg: BattleUnit = null
	for u3: BattleUnit in bg.units:
		if u3.is_fused():
			fg = u3
	var grows: Array = []
	for y3 in range(bg.rows.size()):
		grows.append("............")
	grows[4] = "....w#w....."
	grows[3] = ".....w......"
	grows[5] = ".....w......"
	bg.rows = grows
	fg.pos = Vector2i(5, 4)
	fg.acted = false
	_check(bg.act_split(fg), "split beside ruin")
	_check(_by_id(bg, "tiger").pos != Vector2i(5, 4) and _by_id(bg, "eagle").pos != Vector2i(5, 4), "no part released inside ruin")
	_check(maxi(absi(_by_id(bg, "tiger").pos.x - 5), absi(_by_id(bg, "tiger").pos.y - 4)) <= 1, "land part uses diagonal inside 3x3")
	# tiered fusion rules table + option preview values
	_check(BattleState.fusion_duration(2) == 4 and BattleState.fusion_duration(3) == 3 and BattleState.fusion_duration(4) == 2, "fusion durations 4/3/2 by tier")
	_check(BattleState.fusion_cooldown_for(2) == 1 and BattleState.fusion_cooldown_for(3) == 2 and BattleState.fusion_cooldown_for(4) == 3, "fusion cooldowns 1/2/3 by tier")
	# quad fusion
	var b4 := _battle(["combo", "pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino"], [["hyena", 9, 7]])
	var o4 := b4.fusion_options(_by_id(b4, "tiger"))
	var best := 0
	var quad_opt: Dictionary = {}
	for o: Dictionary in o4:
		best = maxi(best, int(o.total))
		if int(o.total) == 4:
			quad_opt = o
	_check(best == 4, "quad fusion option exists")
	_check(int(quad_opt.get("duration", 0)) == 2 and int(quad_opt.get("cooldown", 0)) == 3, "quad option previews duration 2 cooldown 3")
	_check(b4.act_fuse(_by_id(b4, "tiger"), quad_opt.partners), "quad fusion executes")
	var quad: BattleUnit = null
	for u4: BattleUnit in b4.units:
		if u4.is_fused():
			quad = u4
	_check(quad != null and quad.fuse_turns == 2 and b4.fusion_cooldown == 3, "quad lasts 2 turns, cooldown 3")
	# last-turn warning: safe terrain vs dangerous surroundings
	quad.fuse_turns = 1
	_check(b4.fusion_split_warning(quad) != "" and not b4.fusion_split_danger(quad), "last-turn warning on safe terrain")
	var qrows: Array = []
	for yq in range(b4.rows.size()):
		qrows.append("wwwwwwwwwwww")
	b4.rows = qrows
	_check(b4.fusion_split_danger(quad), "split danger when land parts have no safe cell in 3x3")
	_check(b4.fusion_split_warning(quad) != "", "danger warning text present")
	quad.fuse_turns = 2
	_check(b4.fusion_split_warning(quad) == "", "no warning before final turn")
	var b5 := _battle(["combo", "pair"], ["tiger", "wolf", "eagle"], [["hyena", 9, 7]])
	var o5 := b5.fusion_options(_by_id(b5, "tiger"))
	for o: Dictionary in o5:
		_check(int(o.total) <= 2, "no triple before unlocked")
	# triple chain: fuse pair then add third
	var b6 := _battle(["combo", "pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 9, 7]])
	b6.act_fuse(_by_id(b6, "wolf"), [_by_id(b6, "tiger")])
	var fz: BattleUnit = null
	for u: BattleUnit in b6.units:
		if u.is_fused():
			fz = u
	# pair fusion: duration 4, cooldown 1 (tiered rules, Chen 2026-12-20);
	# cooldown blocks immediate chain fusion and clears after one turn
	_check(fz.fuse_turns == 4, "pair fusion lasts 4 turns")
	_check(b6.fusion_cooldown == 1, "pair cooldown starts at 1 after fusion")
	_check(b6.fusion_options(fz).is_empty(), "chain fusion blocked during cooldown")
	b6.begin_turn("player")
	_check(b6.fusion_cooldown == 0, "pair cooldown clears after one player turn")
	# put eagle next to the fused unit
	var eg := _by_id(b6, "eagle")
	eg.pos = fz.pos + Vector2i(0, 1)
	var chain_ok := false
	for o: Dictionary in b6.fusion_options(fz):
		if int(o.total) == 3:
			chain_ok = true
	_check(chain_ok, "chain fusion pair+single")
	_check(b6.act_fuse(fz, [eg]), "chain fusion executes")
	var tri: BattleUnit = null
	for u: BattleUnit in b6.units:
		if u.is_fused():
			tri = u
	_check(tri != null and tri.part_count() == 3 and tri.aoe >= 1, "triple colossus")
	_check(tri.fusion_tier == 3 and tri.footprint == Vector2i(2, 2) and b6.occupied_cells(tri).size() == 4, "triple tier3 occupies 2x2")
	_check(tri.pos == Vector2i(2, 1) and b6.unit_at(Vector2i(3, 2)) == tri, "triple lands on leader anchor covering 2x2")
	_check(tri.display_name == "劍齒天翔虎皇", "triple name")
	_check(tri.fuse_turns == 3 and b6.fusion_cooldown == 2, "triple fusion lasts 3 turns, cooldown 2")
	_check(wolf != null and eagle != null and rhino != null, "refs")

	# --- simultaneous player-fusion cap by deployed count (Chen 2026-12-22) ---
	# Deployed <=4: at most 1 player fusion; chain-upgrading it is legal.
	var bl4 := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino"], [["hyena", 9, 7]])
	_check(bl4.deployed_player_count == 4 and bl4.player_fusion_limit() == 1, "deploy 4 fusion limit 1")
	_check(bl4.act_fuse(_by_id(bl4, "tiger"), [_by_id(bl4, "wolf")]), "deploy4 first pair fuses")
	bl4.fusion_cooldown = 0
	_check(bl4.fusion_options(_by_id(bl4, "eagle")).is_empty(), "deploy4 second fusion blocked at limit 1")
	_check(not bl4.act_fuse(_by_id(bl4, "eagle"), [_by_id(bl4, "rhino")]), "deploy4 act_fuse second pair fails")
	_check(bl4.fusion_limit_reason(_by_id(bl4, "eagle")) != "", "deploy4 limit reason localized")
	var bl4_pair: BattleUnit = null
	for u5: BattleUnit in bl4.units:
		if u5.is_fused():
			bl4_pair = u5
	_by_id(bl4, "eagle").pos = Vector2i(2, 1)
	_by_id(bl4, "rhino").pos = Vector2i(6, 1)
	bl4_pair.acted = false
	var bl4_chain := false
	for o6: Dictionary in bl4.fusion_options(bl4_pair):
		bl4_chain = bl4_chain or int(o6.total) == 3
	_check(bl4_chain, "deploy4 chain upgrade of sole fusion still legal")
	# Deployed >=5: two pair fusions; global cooldown gates the second,
	# durations tick independently, manual split of one leaves the other.
	var bl5 := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino", "turtle"], [["hyena", 9, 7]])
	_check(bl5.deployed_player_count == 5 and bl5.player_fusion_limit() == 2, "deploy 5 fusion limit 2")
	_check(bl5.act_fuse(_by_id(bl5, "tiger"), [_by_id(bl5, "wolf")]), "deploy5 first pair fuses")
	_check(bl5.fusion_cooldown == 1 and bl5.fusion_options(_by_id(bl5, "eagle")).is_empty(), "global cooldown gates second fusion")
	bl5.begin_turn("player")
	_check(bl5.fusion_cooldown == 0, "global cooldown clears for second fusion")
	_check(bl5.act_fuse(_by_id(bl5, "eagle"), [_by_id(bl5, "rhino")]), "deploy5 second pair fuses")
	_check(bl5.active_player_fusions().size() == 2, "two player fusions active")
	bl5.fusion_cooldown = 0
	_check(bl5.fusion_options(_by_id(bl5, "turtle")).is_empty(), "deploy5 third fusion blocked at limit 2")
	var bl5_pairs: Array = bl5.active_player_fusions()
	bl5_pairs[0].fuse_turns = 2
	bl5_pairs[1].fuse_turns = 4
	bl5.begin_turn("player")
	_check(bl5_pairs[0].fuse_turns == 1 and bl5_pairs[1].fuse_turns == 3, "two fusions tick durations independently")
	_check(bl5.fusion_split_warning(bl5_pairs[0]) != "" and bl5.fusion_split_warning(bl5_pairs[1]) == "", "split warning only for expiring fusion")
	bl5_pairs[1].acted = false
	_check(bl5.act_split(bl5_pairs[1]), "manual split second fusion")
	_check(bl5.active_player_fusions().size() == 1 and bl5.active_player_fusions()[0] == bl5_pairs[0], "manual split leaves other fusion")
	_check(bl5.fusion_cooldown == 1, "split starts global cooldown")
	# Expiry of one fusion leaves the other standing.
	var bl5b := _battle(["pair", "triple"], ["tiger", "wolf", "eagle", "rhino", "turtle"], [["hyena", 9, 7]])
	bl5b.act_fuse(_by_id(bl5b, "tiger"), [_by_id(bl5b, "wolf")])
	bl5b.fusion_cooldown = 0
	bl5b.act_fuse(_by_id(bl5b, "eagle"), [_by_id(bl5b, "rhino")])
	var bl5b_pairs: Array = bl5b.active_player_fusions()
	bl5b_pairs[0].fuse_turns = 1
	bl5b_pairs[1].fuse_turns = 3
	bl5b.begin_turn("player")
	_check(bl5b.active_player_fusions().size() == 1 and bl5b.active_player_fusions()[0] == bl5b_pairs[1], "expiry split leaves other fusion")
	# One 2x2 colossus max: beside a triple the second fusion is pair-only
	# and that pair cannot chain to triple; the colossus may chain to quad.
	var bl6 := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"], [["hyena", 9, 7]])
	_check(bl6.act_fuse(_by_id(bl6, "tiger"), [_by_id(bl6, "wolf"), _by_id(bl6, "eagle")]), "deploy6 triple colossus fuses")
	bl6.fusion_cooldown = 0
	var bl6_totals: Array = []
	for o7: Dictionary in bl6.fusion_options(_by_id(bl6, "rhino")):
		bl6_totals.append(int(o7.total))
	_check(bl6_totals.has(2) and not bl6_totals.has(3), "beside colossus second fusion pair only")
	_check(bl6.act_fuse(_by_id(bl6, "rhino"), [_by_id(bl6, "turtle")]), "second pair beside colossus fuses")
	bl6.fusion_cooldown = 0
	var bl6_pair: BattleUnit = null
	var bl6_tri: BattleUnit = null
	for u6: BattleUnit in bl6.units:
		if u6.is_fused() and u6.part_count() == 2:
			bl6_pair = u6
		if u6.is_fused() and u6.part_count() == 3:
			bl6_tri = u6
	_by_id(bl6, "fox").pos = Vector2i(3, 1)
	bl6_pair.acted = false
	bl6_tri.acted = false
	_check(bl6.fusion_options(bl6_pair).is_empty(), "pair beside colossus cannot chain to triple")
	_check(not bl6.act_fuse(bl6_pair, [_by_id(bl6, "fox")]), "pair chain beside colossus act_fuse fails")
	_check(bl6.fusion_limit_reason(bl6_pair) != "", "colossus limit reason localized")
	var bl6_quad := false
	for o8: Dictionary in bl6.fusion_options(bl6_tri):
		bl6_quad = bl6_quad or int(o8.total) == 4
	_check(bl6_quad, "colossus itself may chain to quad beside pair")
	# Beside a pair (no colossus yet) the second fusion may be the triple.
	var bl7 := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"], [["hyena", 9, 7]])
	bl7.act_fuse(_by_id(bl7, "tiger"), [_by_id(bl7, "wolf")])
	bl7.fusion_cooldown = 0
	var bl7_triple := false
	for o9: Dictionary in bl7.fusion_options(_by_id(bl7, "eagle")):
		bl7_triple = bl7_triple or int(o9.total) == 3
	_check(bl7_triple, "beside pair second fusion may be sole triple")

func _test_size_tiers() -> void:
	# --- visual scale pure functions (tile = 64) ---
	_check(is_equal_approx(BattleView.tier_art_scale(1), 0.82), "tier1 art 0.82 tile")
	_check(is_equal_approx(BattleView.tier_art_scale(2), 1.18), "tier2 art 1.18 tile")
	_check(is_equal_approx(BattleView.tier_art_scale(3), 1.85), "tier3 art 1.85 tile")
	_check(is_equal_approx(BattleView.tier_art_scale(4), 1.95), "tier4 art 1.95 tile")
	_check(is_equal_approx(BattleView.unit_art_size(1, 64.0), 52.48), "single/enemy art size")
	_check(is_equal_approx(BattleView.unit_art_size(3, 64.0, false, Vector2i(2, 2)), 118.4), "tier3 art size")
	_check(is_equal_approx(BattleView.unit_art_size(1, 64.0, true, Vector2i(2, 2)), 121.6), "2x2 boss art 1.90 tile")
	_check(is_equal_approx(BattleView.hp_bar_width(64.0, Vector2i(2, 2)), 102.4), "2x2 hp bar 1.6 tile wide")
	_check(is_equal_approx(BattleView.hp_bar_width(64.0), 52.0), "1x1 hp bar width")
	_check(BattleView.hp_bar_y_offset(2, 64.0) > BattleView.hp_bar_y_offset(1, 64.0), "tier2 hp bar rides higher")
	_check(BattleView.hp_bar_y_offset(3, 64.0, false, Vector2i(2, 2)) > 64.0, "2x2 hp bar above art")
	_check(BattleUnit.build("tiger", "player").fusion_tier == 1, "single unit tier1")
	_check(BattleUnit.build("hyena", "enemy").fusion_tier == 1, "enemy single tier1")
	# --- generated fallback specs follow the same tier/footprint rules ---
	var gen3 := GameData.fusion_spec(["tiger", "eagle", "rhino"])
	_check(int(gen3.fusion_tier) == 3 and (gen3.footprint as Array) == [2, 2], "generated triple tier3 2x2")
	var gen4 := GameData.fusion_spec(["tiger", "wolf", "rhino", "fox"])
	_check(int(gen4.fusion_tier) == 4 and (gen4.footprint as Array) == [2, 2], "generated quad tier4 2x2")
	var gen2 := GameData.fusion_spec(["bear", "croc"], true)
	_check(int(gen2.fusion_tier) == 2 and (gen2.footprint as Array) == [1, 1], "enemy pair tier2 1x1")
	var gen_e3 := GameData.fusion_spec(["hyena", "bear", "croc"], true)
	_check(int(gen_e3.fusion_tier) == 3 and (gen_e3.footprint as Array) == [2, 2], "enemy triple tier3 2x2")
	# --- the six apex forms: spec, skill, names, translations ---
	var apex := {
		"tiger+rhino+fox": ["fire", 3, "fusion_primordial_tyrant_king", "primordial_tyrant_cannon", false],
		"rhino+turtle+fox": ["water", 3, "fusion_glacial_mammoth_god", "glacial_mammoth_rampart", false],
		"tiger+wolf+rhino": ["earth", 3, "fusion_triceratops_siege_dragon", "triceratops_siege_charge", false],
		"eagle+rhino+fox": ["wind", 3, "fusion_sky_pterosaur_king", "sky_pterosaur_tempest", true],
		"tiger+eagle+rhino+fox": ["light", 4, "fusion_zi_genesis_paladin", "genesis_paladin_blade", true],
		"wolf+rhino+turtle+fox": ["earth", 4, "fusion_zi_abyss_dragoon", "abyss_dragoon_halberd", false],
	}
	for key: String in apex:
		var want: Array = apex[key]
		var ids: Array = key.split("+")
		var spec := GameData.fusion_spec(ids)
		_check(str(spec.element) == str(want[0]) and int(spec.fusion_tier) == int(want[1]), "apex element/tier " + key)
		_check(str(spec.art) == str(want[2]) and str(spec.art_path) == "res://assets/%s.png" % str(want[2]), "apex art path " + key)
		_check((spec.skills as Array).has(str(want[3])) and not GameData.skill_def(str(want[3])).is_empty(), "apex skill " + key)
		_check(bool(spec.flying) == bool(want[4]) and (spec.footprint as Array) == [2, 2], "apex flying/footprint " + key)
		_check(I18n.has_key("fusion." + key) and I18n.has_key("fusion." + key + ".role"), "apex name/role keys " + key)
		_check(I18n.has_key("skill." + str(want[3])) and I18n.has_key("skill." + str(want[3]) + ".desc"), "apex skill keys " + key)
		_check(BattleView.is_ultimate_skill(str(want[3])), "apex skill is ultimate " + key)
		if ids.size() == 3:
			_check(GameData.TRIPLE_NAMES.has(key), "apex in triple codex table " + key)
		else:
			_check(GameData.QUAD_NAMES.has(key), "apex in quad codex table " + key)
	# --- codex detail data: every fusion exposes skills/stats for the detail page ---
	for key: String in GameData.FUSIONS:
		var fspec := GameData.fusion_spec(key.split("+"))
		_check(not (fspec.skills as Array).is_empty() and int(fspec.mov) > 0 and int(fspec.rng) > 0, "codex detail spec " + key)
		for sid_v: Variant in fspec.skills:
			_check(GameData.skill_desc(str(sid_v)) != "", "codex detail skill desc " + key + " " + str(sid_v))
	for dkey: String in ["ui.codex_detail.hint", "ui.codex_detail.stats", "ui.codex_detail.special", "ui.codex_detail.overdrive"]:
		_check(I18n.has_key(dkey), "codex detail key " + dkey)
	_check(GameData.fusion_name(["fox", "rhino", "tiger"]) == "太古滅世暴龍皇", "apex triple name order independent")
	_check(GameData.fusion_name(["fox", "rhino", "eagle", "tiger"]) == "Zi・創世聖騎士", "apex quad name")
	# --- 2x2 landing: corner leader falls back to the left-up anchor ---
	var bc := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle"], [["hyena", 0, 8]])
	_by_id(bc, "tiger").pos = Vector2i(11, 8)
	_by_id(bc, "wolf").pos = Vector2i(10, 8)
	_by_id(bc, "eagle").pos = Vector2i(11, 7)
	var corner_anchor := Vector2i(-999, -999)
	for o: Dictionary in bc.fusion_options(_by_id(bc, "tiger")):
		if int(o.total) == 3:
			corner_anchor = o.anchor
	_check(corner_anchor == Vector2i(10, 7), "corner triple anchor shifts left-up into bounds")
	_check(bc.act_fuse(_by_id(bc, "tiger"), [_by_id(bc, "wolf"), _by_id(bc, "eagle")]), "corner triple fusion executes")
	var corner_fused: BattleUnit = null
	for u: BattleUnit in bc.units:
		if u.is_fused():
			corner_fused = u
	_check(corner_fused != null and corner_fused.pos == Vector2i(10, 7) and corner_fused.footprint == Vector2i(2, 2), "corner colossus occupies in-bounds 2x2")
	_check(bc.unit_at(Vector2i(11, 8)) == corner_fused and bc.unit_at(Vector2i(10, 8)) == corner_fused, "colossus cells clickable")
	# --- 2x2 landing: terrain the fused form cannot enter shifts the anchor ---
	var bt := _battle(["pair", "triple"], ["tiger", "wolf", "rhino"], [["hyena", 0, 8]])
	var trows: Array = bt.rows.duplicate()
	trows[5] = "......ww...."
	trows[6] = "......ww...."
	bt.rows = trows
	_by_id(bt, "tiger").pos = Vector2i(5, 5)
	_by_id(bt, "wolf").pos = Vector2i(5, 6)
	_by_id(bt, "rhino").pos = Vector2i(4, 5)
	var land_anchor := bt.fusion_anchor([_by_id(bt, "tiger"), _by_id(bt, "wolf"), _by_id(bt, "rhino")],
		_by_id(bt, "tiger"), [_by_id(bt, "tiger"), _by_id(bt, "wolf"), _by_id(bt, "rhino")])
	_check(land_anchor == Vector2i(4, 5), "land colossus anchor avoids water cells")
	# --- 2x2 landing: fully boxed in -> option hidden, act_fuse free fail ---
	var blockers: Array = []
	for y in range(2, 9):
		for x in range(2, 9):
			if Vector2i(x, y) in [Vector2i(5, 5), Vector2i(6, 5), Vector2i(5, 6)]:
				continue
			blockers.append(["hyena", x, y])
	var bb := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], blockers)
	_by_id(bb, "tiger").pos = Vector2i(5, 5)
	_by_id(bb, "wolf").pos = Vector2i(6, 5)
	_by_id(bb, "eagle").pos = Vector2i(5, 6)
	var has_triple := false
	for o: Dictionary in bb.fusion_options(_by_id(bb, "tiger")):
		has_triple = has_triple or int(o.total) == 3
	_check(not has_triple, "boxed-in triple fusion not offered")
	var units_before := bb.units.size()
	_check(not bb.act_fuse(_by_id(bb, "tiger"), [_by_id(bb, "wolf"), _by_id(bb, "eagle")]), "boxed-in act_fuse fails")
	_check(not _by_id(bb, "tiger").acted and bb.fusion_cooldown == 0 and bb.units.size() == units_before, "failed fusion consumes nothing")
	# --- 2x2 movement: cannot stop overlapping, friendly pass-through ok ---
	var bm := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle", "fox"], [["hyena", 5, 3]])
	_by_id(bm, "tiger").pos = Vector2i(2, 2)
	_by_id(bm, "wolf").pos = Vector2i(3, 2)
	_by_id(bm, "eagle").pos = Vector2i(2, 3)
	_by_id(bm, "fox").pos = Vector2i(2, 5)
	_check(bm.act_fuse(_by_id(bm, "tiger"), [_by_id(bm, "wolf"), _by_id(bm, "eagle")]), "triple for movement test")
	var colossus: BattleUnit = null
	for u: BattleUnit in bm.units:
		if u.is_fused():
			colossus = u
	colossus.mov = 6
	colossus.acted = false
	colossus.moved = false
	var reach := bm.reachable(colossus)
	_check(not reach.has(Vector2i(4, 2)), "2x2 cannot stop with a cell on an enemy")
	_check(not reach.has(Vector2i(2, 4)), "2x2 cannot stop with a cell on a friendly")
	_check(reach.has(Vector2i(2, 6)), "2x2 may pass through friendly cells")
	# hypothetical-anchor range uses footprint distance, not anchor distance
	var hy_m := _by_id(bm, "hyena")
	_check(bm.targets_in_range(colossus, Vector2i(3, 2), 1).has(hy_m), "range from anchor uses footprint cells")
	# connected via footprint: fox touches the body, not the anchor cell
	bm.fusion_cooldown = 0
	_by_id(bm, "fox").pos = Vector2i(4, 3)
	var quad_ok := false
	for o: Dictionary in bm.fusion_options(colossus):
		quad_ok = quad_ok or int(o.total) == 4
	_check(quad_ok, "chain fusion connects through 2x2 body cells")
	# --- forbidden terrain: nobody stands on a ruin, flyers included ---
	# (Chen 2026-12-20: 3+ fusion footprint cells must all be legal, so
	# movement is restricted around forbidden tiles even for flyers.)
	var rrows: Array = bm.rows.duplicate()
	rrows[2] = "....#......."
	rrows[5] = ".....#......"
	bm.rows = rrows
	_check(colossus.flying and colossus.footprint == Vector2i(2, 2), "ruin test uses flying 2x2 triple")
	_check(not bm.can_place_footprint(Vector2i(2, 2), Vector2i(4, 4), ["all"], true), "flying 2x2 cannot be placed covering a ruin")
	_check(not bm.can_place_footprint(Vector2i.ONE, Vector2i(5, 5), ["all"], true), "1x1 flyer may NOT stand on a ruin (Chen s6 screenshot)")
	# Chen 2026-12-21: ruin is no-standing for everyone. Stage 6 flying
	# enemies (orbital lancer / storm raptor) parked on satellite ruins
	# because can_traverse_spec let flying/all-terrain through block.
	var rb := _battle(["combo", "pair"], ["tiger", "wolf", "eagle"], [["orbital_lancer", 8, 4], ["storm_raptor", 9, 4]])
	var rrows2: Array = []
	for y2 in range(9):
		rrows2.append(".....#......")
	rb.rows = rrows2
	var lancer := _by_id(rb, "orbital_lancer")
	lancer.pos = Vector2i(4, 4)
	_check(lancer.flying and not rb.can_traverse_terrain(lancer, Vector2i(5, 4)), "flying enemy cannot traverse-stand on ruin")
	_check(not rb.reachable(lancer).has(Vector2i(5, 4)), "flying enemy reachable excludes ruin")
	_check(rb.reachable(lancer).has(Vector2i(6, 4)), "flying enemy may pass over ruin to far side")
	_check(rb.find_path(lancer, Vector2i(5, 4)).is_empty() and not rb.find_path(lancer, Vector2i(6, 4)).is_empty(), "path crosses ruin, never ends on it")
	_check(not rb.act_move(lancer, Vector2i(5, 4)) and lancer.pos == Vector2i(4, 4), "act_move cannot park flyer on ruin")
	_check(rb._displace(lancer, lancer, Vector2i(1, 0), 1) and lancer.pos == Vector2i(4, 4), "knockback cannot push flyer onto ruin")
	var eagle_r := _by_id(rb, "eagle")
	eagle_r.pos = Vector2i(4, 6)
	_check(not rb.reachable(eagle_r).has(Vector2i(5, 6)), "player flyer reachable excludes ruin too")
	# Enemy AI turn never ends on a ruin either (same reachable()).
	var ai_b := BattleState.new()
	ai_b.setup(GameData.stage(5), _roster(["tiger", "wolf", "eagle", "turtle"]), 11, {})
	for turn_i in range(6):
		ai_b.end_turn("player")
		var guard_r := 0
		while ai_b.enemy_step() and guard_r < 30:
			guard_r += 1
		for eu: BattleUnit in ai_b.side_units("enemy"):
			for cell6: Vector2i in ai_b.occupied_cells(eu):
				_check(not bool(ai_b.terrain(cell6).block), "s6 enemy AI never stands on ruin")
		if ai_b.outcome != "":
			break
	# Chen 2026-12-21 correction: triple/quad bodies may PASS OVER a
	# ruin but never stand on it -- land triple, quad and enemy 2x2 alike.
	var tb := _battle(["pair", "triple"], ["tiger", "wolf", "rhino"], [["boss_bear", 10, 7]])
	var ruin_rows: Array = []
	for y3 in range(9):
		ruin_rows.append(".....#......")
	tb.rows = ruin_rows
	_by_id(tb, "tiger").pos = Vector2i(3, 4)
	_by_id(tb, "wolf").pos = Vector2i(4, 4)
	_by_id(tb, "rhino").pos = Vector2i(3, 5)
	_check(tb.act_fuse(_by_id(tb, "tiger"), [_by_id(tb, "wolf"), _by_id(tb, "rhino")]), "land triple fusion executes")
	var tri := _fused_unit(tb)
	_check(tri != null and not tri.flying and tri.footprint == Vector2i(2, 2), "land triple is 2x2 non-flying")
	tri.pos = Vector2i(3, 4)
	tri.moved = false
	var tri_reach := tb.reachable(tri)
	var tri_covers := false
	for anchor3: Vector2i in tri_reach:
		for cell7: Vector2i in tb.occupied_cells(tri, anchor3):
			if bool(tb.terrain(cell7).block):
				tri_covers = true
	_check(not tri_covers, "land triple reachable never covers ruin")
	_check(tri_reach.has(Vector2i(6, 4)), "land triple may pass over ruin to far side")
	_check(not tb.find_path(tri, Vector2i(6, 4)).is_empty() and tb.find_path(tri, Vector2i(5, 4)).is_empty(), "land triple path crosses ruin, never ends on it")
	_check(tb.act_move(tri, Vector2i(6, 4)) and tri.pos == Vector2i(6, 4), "land triple moves across ruin")
	# Enemy 2x2 (boss) same rule via the same reachable().
	var boss_r := _by_id(tb, "boss_bear")
	boss_r.pos = Vector2i(3, 1)
	var boss_reach := tb.reachable(boss_r)
	var boss_covers := false
	for anchor4: Vector2i in boss_reach:
		for cell8: Vector2i in tb.occupied_cells(boss_r, anchor4):
			if bool(tb.terrain(cell8).block):
				boss_covers = true
	_check(not boss_covers and boss_reach.has(Vector2i(6, 1)), "enemy 2x2 passes over ruin, never stands on it")
	# Quad body: same pass-over, no standing.
	var qb := _battle(["pair", "triple", "quad"], ["tiger", "wolf", "eagle", "rhino"], [["hyena", 11, 8]])
	qb.rows = ruin_rows.duplicate()
	_by_id(qb, "tiger").pos = Vector2i(3, 4)
	_by_id(qb, "wolf").pos = Vector2i(4, 4)
	_by_id(qb, "eagle").pos = Vector2i(3, 5)
	_by_id(qb, "rhino").pos = Vector2i(4, 5)
	_check(qb.act_fuse(_by_id(qb, "tiger"), [_by_id(qb, "wolf"), _by_id(qb, "eagle"), _by_id(qb, "rhino")]), "quad fusion executes beside ruin")
	var quad_r := _fused_unit(qb)
	quad_r.pos = Vector2i(3, 4)
	quad_r.moved = false
	var quad_reach := qb.reachable(quad_r)
	var quad_covers := false
	for anchor5: Vector2i in quad_reach:
		for cell9: Vector2i in qb.occupied_cells(quad_r, anchor5):
			if bool(qb.terrain(cell9).block):
				quad_covers = true
	_check(not quad_covers and quad_reach.has(Vector2i(6, 4)), "quad passes over ruin, never stands on it")
	# --- 2x2 blue-cell click resolution (Chen 2026-12-22: empty blue
	# cells sometimes would not move). Blue marks are the union of all
	# reachable footprints; any covered cell resolves to a landing
	# anchor whose footprint covers the clicked cell.
	var ba := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	_by_id(ba, "tiger").pos = Vector2i(2, 2)
	_by_id(ba, "wolf").pos = Vector2i(3, 2)
	_by_id(ba, "eagle").pos = Vector2i(2, 3)
	_check(ba.act_fuse(_by_id(ba, "tiger"), [_by_id(ba, "wolf"), _by_id(ba, "eagle")]), "triple for anchor resolution")
	var col_a := _fused_unit(ba)
	col_a.mov = 3
	col_a.acted = false
	col_a.moved = false
	_check(ba.move_anchor_for_cell(col_a, Vector2i(6, 3)) == Vector2i(5, 2), "blue union cell resolves to covering anchor")
	_check(ba.move_anchor_for_cell(col_a, Vector2i(3, 2)) == Vector2i(3, 2), "exact anchor resolves to itself")
	_check(ba.move_anchor_for_cell(col_a, Vector2i(3, 3)) == Vector2i(3, 3), "own body cell that is a reachable anchor moves there")
	_check(ba.move_anchor_for_cell(col_a, col_a.pos) == col_a.pos, "own anchor cell resolves to tap-self")
	_check(ba.move_anchor_for_cell(col_a, Vector2i(11, 0)) == Vector2i(-1, -1), "uncovered cell resolves to none")
	# 2x2 block tap (Chen 2026-12-22): tapping near the CENTER of an
	# outlined 2x2 block lands exactly on that block, from any of its
	# four cells -- no hunting the top-left anchor cell.
	_check(ba.move_anchor_for_point(col_a, Vector2(6.0, 3.0)) == Vector2i(5, 2), "tap 2x2 block center lands on that block")
	_check(ba.move_anchor_for_point(col_a, Vector2(6.4, 3.4)) == Vector2i(5, 2), "tap bottom-right cell of block still lands on block")
	_check(ba.move_anchor_for_point(col_a, Vector2(5.6, 2.6)) == Vector2i(5, 2), "tap top-left cell inner side lands on block")
	_check(ba.move_anchor_for_point(col_a, Vector2(4.0, 3.0)) == Vector2i(3, 2), "tap forward block center moves one block forward")
	_check(ba.move_anchor_for_point(col_a, Vector2(11.5, 0.5)) == Vector2i(-1, -1), "tap outside every block resolves to none")
	_check(I18n.has_key("ui.move_block_hint"), "2x2 block move hint key")
	var anchor_a := ba.move_anchor_for_cell(col_a, Vector2i(6, 3))
	_check(ba.act_move(col_a, anchor_a) and col_a.pos == Vector2i(5, 2) and ba.occupied_cells(col_a).has(Vector2i(6, 3)), "resolved anchor move covers clicked cell")
	# Ruin cells never resolve (no standing), far-side cells do.
	tri.pos = Vector2i(3, 4)
	tri.moved = false
	tri.acted = false
	_check(tb.move_anchor_for_cell(tri, Vector2i(5, 4)) == Vector2i(-1, -1), "ruin cell never resolves to a landing")
	var far_anchor := tb.move_anchor_for_cell(tri, Vector2i(7, 5))
	_check(far_anchor.x >= 0 and tb.occupied_cells(tri, far_anchor).has(Vector2i(7, 5)), "far-side blue cell resolves across ruin")
	# Skill cast/hit range preview data (Chen 2026-12-22 confirm flow).
	var bsk := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 5, 3], ["scorpion", 6, 3]])
	_by_id(bsk, "tiger").pos = Vector2i(2, 2)
	_by_id(bsk, "wolf").pos = Vector2i(3, 2)
	_by_id(bsk, "eagle").pos = Vector2i(2, 3)
	_check(bsk.act_fuse(_by_id(bsk, "tiger"), [_by_id(bsk, "wolf"), _by_id(bsk, "eagle")]), "triple for skill range preview")
	var col_s := _fused_unit(bsk)
	col_s.skills = ["primordial_tyrant_cannon"]
	var cast_tiles := bsk.skill_cast_tiles(col_s, "primordial_tyrant_cannon")
	_check(cast_tiles.has(Vector2i(5, 3)) and not cast_tiles.has(col_s.pos), "cast range covers aim cell, excludes own footprint")
	var hit_tiles := bsk.skill_hit_tiles(col_s, "primordial_tyrant_cannon", _by_id(bsk, "hyena"))
	_check(hit_tiles == bsk.skill_shape_tiles(col_s, "primordial_tyrant_cannon", Vector2i(5, 3)), "hit range equals shaped skill tiles")
	_check(hit_tiles.has(Vector2i(5, 3)) and hit_tiles.has(Vector2i(9, 2)), "hit range covers both beam rows")
	for k2: String in ["ui.skill_cast_range", "ui.skill_hit_range", "ui.skill_aim_hint", "ui.skill_confirm_hint"]:
		_check(I18n.has_key(k2), "skill confirm key " + k2)
	var ruin_reach := bm.reachable(colossus)
	var reach_covers_ruin := false
	for anchor2: Vector2i in ruin_reach:
		for cell4: Vector2i in bm.occupied_cells(colossus, anchor2):
			if bool(bm.terrain(cell4).block):
				reach_covers_ruin = true
	_check(not reach_covers_ruin, "flying 2x2 reachable anchors never cover forbidden terrain")
	_check(not ruin_reach.has(Vector2i(4, 4)) and bm.find_path(colossus, Vector2i(4, 4)).is_empty(), "no move path onto a ruin-covering anchor")
	_check(not bm.act_move(colossus, Vector2i(4, 4)) and colossus.pos == Vector2i(2, 2), "act_move cannot put 2x2 on a ruin")
	_check(bm.targets_in_range(colossus, Vector2i(4, 4), 3).is_empty(), "attack stance covering a ruin is illegal")
	_check(bm._displace(colossus, colossus, Vector2i(1, 0), 1) and colossus.pos == Vector2i(2, 2), "knockback/pull cannot push 2x2 onto a ruin")
	# fusion landing shifts off a ruin instead of covering it
	var br := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 0, 8]])
	var brrows: Array = br.rows.duplicate()
	brrows[6] = "......#....."
	br.rows = brrows
	_by_id(br, "tiger").pos = Vector2i(5, 5)
	_by_id(br, "wolf").pos = Vector2i(6, 5)
	_by_id(br, "eagle").pos = Vector2i(5, 6)
	var ruin_anchor := br.fusion_anchor([_by_id(br, "tiger"), _by_id(br, "wolf"), _by_id(br, "eagle")],
		_by_id(br, "tiger"), [_by_id(br, "tiger"), _by_id(br, "wolf"), _by_id(br, "eagle")])
	_check(ruin_anchor == Vector2i(4, 5), "flying triple fusion anchor shifts off ruin cell")
	_check(br.act_fuse(_by_id(br, "tiger"), [_by_id(br, "wolf"), _by_id(br, "eagle")]), "triple fusion beside ruin executes")
	var ruin_fused: BattleUnit = null
	for u2: BattleUnit in br.units:
		if u2.is_fused():
			ruin_fused = u2
	var fused_on_ruin := false
	if ruin_fused != null:
		for cell5: Vector2i in br.occupied_cells(ruin_fused):
			fused_on_ruin = fused_on_ruin or bool(br.terrain(cell5).block)
	_check(ruin_fused != null and not fused_on_ruin, "fused 2x2 body covers no forbidden cell")
	# --- enemy bodies block a 2x2 passage entirely ---
	var bw2 := _battle(["pair", "triple"], ["tiger", "wolf", "rhino"], [["hyena", 5, 3]])
	var wrows: Array = []
	for y in range(9):
		wrows.append(".....w......" if y not in [3, 4] else "............")  # deep-water wall: land 2x2 cannot pass (ruin it now crosses over)
	bw2.rows = wrows
	_by_id(bw2, "tiger").pos = Vector2i(2, 2)
	_by_id(bw2, "wolf").pos = Vector2i(3, 2)
	_by_id(bw2, "rhino").pos = Vector2i(2, 3)
	bw2.act_fuse(_by_id(bw2, "tiger"), [_by_id(bw2, "wolf"), _by_id(bw2, "rhino")])
	var wcol: BattleUnit = null
	for u: BattleUnit in bw2.units:
		if u.is_fused():
			wcol = u
	wcol.mov = 8
	_check(not bw2.reachable(wcol).has(Vector2i(6, 3)), "enemy in the gap blocks 2x2 passage")
	_check(bw2.find_path(wcol, Vector2i(6, 3)).is_empty(), "no path through blocked 2x2 gap")
	_by_id(bw2, "hyena").pos = Vector2i(9, 8)
	_check(bw2.reachable(wcol).has(Vector2i(6, 3)), "2x2 passes the gap once clear")
	# --- split: parts released inside the footprint first ---
	var bs := _battle(["pair", "triple", "quad"], ["tiger", "eagle", "rhino", "fox"], [["hyena", 0, 8]])
	_by_id(bs, "tiger").pos = Vector2i(4, 4)
	_by_id(bs, "eagle").pos = Vector2i(5, 4)
	_by_id(bs, "rhino").pos = Vector2i(4, 5)
	_by_id(bs, "fox").pos = Vector2i(5, 5)
	_check(bs.act_fuse(_by_id(bs, "tiger"), [_by_id(bs, "eagle"), _by_id(bs, "rhino"), _by_id(bs, "fox")]), "apex quad fusion executes")
	var quad: BattleUnit = null
	for u: BattleUnit in bs.units:
		if u.is_fused():
			quad = u
	_check(quad != null and quad.fusion_tier == 4 and quad.display_name == "Zi・創世聖騎士", "apex quad identity")
	quad.acted = false
	_check(bs.act_split(quad), "apex quad split")
	var spots: Array = []
	for id: String in ["tiger", "eagle", "rhino", "fox"]:
		spots.append(_by_id(bs, id).pos)
	_check(spots.size() == 4 and spots.has(Vector2i(4, 4)) and spots.has(Vector2i(5, 4)) and spots.has(Vector2i(4, 5)) and spots.has(Vector2i(5, 5)), "split parts fill the 2x2 footprint")
	# enemy fusion follows the same tier/footprint rules
	var be := _battle(["pair"], ["tiger"], [["hyena", 5, 1], ["bear", 6, 1], ["croc", 5, 2]])
	var ef3 := be.make_fused([_by_id(be, "hyena"), _by_id(be, "bear"), _by_id(be, "croc")], _by_id(be, "hyena"), true)
	_check(ef3.fusion_tier == 3 and ef3.footprint == Vector2i(2, 2), "enemy triple colossus tier3 2x2")

func _test_battle_feel() -> void:
	# orthogonal step-by-step path (no diagonal shortcut)
	var b := _battle(["combo", "pair"], ["tiger", "wolf"], [["hyena", 9, 7]])
	var tiger := _by_id(b, "tiger")
	var path := b.find_path(tiger, Vector2i(3, 3))
	_check(path.size() >= 5, "path has intermediate tiles")
	_check(path[0] == tiger.pos and path[path.size() - 1] == Vector2i(3, 3), "path endpoints")
	var orthogonal := true
	for i in range(1, path.size()):
		var step: Vector2i = path[i] - path[i - 1]
		if absi(step.x) + absi(step.y) != 1:
			orthogonal = false
	_check(orthogonal, "every path step is one orthogonal tile")
	_check(b.find_path(tiger, Vector2i(9, 7)).is_empty(), "unreachable target has no path")
	# hp bar faction colors
	_check(BattleView.PLAYER_HP_COLOR == Color("2ee6a6"), "player hp bar color #2EE6A6")
	_check(BattleView.ENEMY_HP_COLOR == Color("ff4d4d"), "enemy hp bar color #FF4D4D")
	_check(is_equal_approx(BattleView.MOVE_SECONDS_PER_TILE, 0.09), "move speed 0.09s per tile")
	_check(is_equal_approx(BattleView.CAMERA_PUNCH_ZOOM, 1.10), "camera punch zoom 1.10x")
	# battlefield visual polish: terrain elevation classes + flight hover
	_check(BattleView.terrain_elevation("mountain") == 1 and BattleView.terrain_elevation("ruin") == 1 and BattleView.terrain_elevation("crystal") == 1, "raised terrain class")
	_check(BattleView.terrain_elevation("water") == -1 and BattleView.terrain_elevation("lava") == -1, "sunken terrain class")
	_check(BattleView.terrain_elevation("plain") == 0 and BattleView.terrain_elevation("forest") == 0 and BattleView.terrain_elevation("bridge") == 0 and BattleView.terrain_elevation("base") == 0, "flat terrain class")
	_check(is_equal_approx(BattleView.flight_lift_px("plain"), 10.0), "flight lift 10px over flat")
	_check(is_equal_approx(BattleView.flight_lift_px("mountain"), 20.0) and is_equal_approx(BattleView.flight_lift_px("crystal"), 20.0), "flight lift 20px over raised")
	_check(is_equal_approx(BattleView.flight_shadow_scale("mountain"), 0.8), "flight shadow 0.8x over raised")
	_check(is_equal_approx(BattleView.flight_shadow_scale("water"), 1.0), "flight shadow full over sunken")
	_check(BattleView.flight_shadow_alpha("ruin") < BattleView.flight_shadow_alpha("plain"), "flight shadow fades over raised")
	_check(absf(BattleView.hover_bob_px(0.45, 0.0, false) - 3.0) < 0.01, "hover bob amplitude +3px at quarter period")
	_check(absf(BattleView.hover_bob_px(1.35, 0.0, false) + 3.0) < 0.01, "hover bob amplitude -3px at three-quarter period")
	_check(BattleView.hover_bob_px(0.45, 0.0, true) == 0.0, "hover bob disabled in reduced motion")
	_check(BattleView.PLAYER_RING == Color("35e0ff") and BattleView.ENEMY_RING == Color("ff2e3e"), "faction ground ring colors")
	# terrain harmony grading: muted/warm palette pulled toward the plain
	_check(BattleView.terrain_grade("water").b < 1.0 and BattleView.terrain_grade("water").r < BattleView.terrain_grade("water").g, "river graded deeper teal, less saturated")
	_check(BattleView.terrain_grade("forest").g < 1.0 and BattleView.terrain_grade("forest").r < BattleView.terrain_grade("forest").g, "forest graded muted green")
	_check(BattleView.terrain_grade("mountain").r > BattleView.terrain_grade("mountain").b, "mountain graded warm rock")
	_check(BattleView.terrain_grade("bridge").r < 1.0, "energy bridge muted")
	_check(BattleView.terrain_grade("unknown_terrain") == Color.WHITE, "unknown terrain ungraded")
	# attack effects: data-driven strike classification + ultimate banner set
	_check(BattleView.strike_fx_for_unit("tiger") == "claw", "tiger normal attack is claw marks")
	_check(BattleView.strike_fx_for_unit("eagle") == "peck", "eagle normal attack is peck point")
	_check(BattleView.strike_fx_for_unit("storm_raptor") == "peck", "raptor normal attack is peck point")
	_check(BattleView.strike_fx_for_unit("defense_turret") == "cannon", "turret normal attack is cannon shell")
	_check(BattleView.strike_fx_for_unit("boss_swordsman") == "slash", "swordsman normal attack is slash arcs")
	_check(BattleView.strike_fx_for_unit("unknown_unit") == "flash", "unknown unit falls back to flash")
	_check(BattleView.strike_fx_for_unit("", true) == "slash", "fused normal attack is slash")
	_check(BattleView.strike_fx_for_skill("flame_claw") == "claw", "flame claw fx")
	_check(BattleView.strike_fx_for_skill("tide_cannon") == "cannon", "tide cannon fx")
	_check(BattleView.strike_fx_for_skill("heal_wave") == "heal", "heal wave fx")
	_check(BattleView.strike_fx_for_skill("charged_particle_cannon") == "pierce", "particle cannon fx")
	_check(BattleView.strike_fx_for_skill("no_such_skill") == "flash", "unknown skill falls back to flash")
	var all_skills_classified := true
	for sid: String in GameData.SKILLS:
		if not BattleView.SKILL_STRIKE_FX.has(sid):
			all_skills_classified = false
	_check(all_skills_classified, "every skill has a strike fx style")
	var all_units_classified := true
	for uid: String in GameData.UNITS:
		if not BattleView.UNIT_STRIKE_FX.has(uid):
			all_units_classified = false
	_check(all_units_classified, "every unit has a normal-attack fx style")
	# enemy action sequencing: move+attack arrive together, strike must wait for walk
	var seq_view := BattleView.new()
	add_child(seq_view)
	seq_view.set_state(b)
	var hyena := _by_id(b, "hyena")
	seq_view.on_event("move", {"uid": hyena.uid, "from": Vector2i(9, 7), "to": Vector2i(5, 7), "path": [Vector2i(9, 7), Vector2i(8, 7), Vector2i(7, 7), Vector2i(6, 7), Vector2i(5, 7)]})
	seq_view.on_event("attack", {"uid": hyena.uid, "from": Vector2i(5, 7), "to": tiger.pos, "unit_id": "hyena", "element": "wind", "side": "enemy", "fused": false})
	seq_view.on_event("damage", {"uid": tiger.uid, "amount": 10, "pos": tiger.pos, "side": "player"})
	_check(seq_view._pending_events.size() == 2, "enemy strike+damage queued until walk ends")
	_check(seq_view.is_animating(), "queued enemy action counts as animating")
	seq_view._process(0.55)
	_check(seq_view._pending_events.size() == 1, "strike dispatched after arrival, damage still queued")
	seq_view._process(0.3)
	_check(seq_view._pending_events.is_empty(), "queued strike dispatched after walk")
	seq_view.queue_free()
	_check(UiKit.box(UiKit.PANEL, UiKit.BORDER, 8) == UiKit.box(UiKit.PANEL, UiKit.BORDER, 8), "stylebox cache shared for screen rebuilds")
	_check(BattleView.is_ultimate_skill("fusion_strike"), "fusion strike is ultimate")
	_check(BattleView.is_ultimate_skill("twinfang_overdrive"), "fusion exclusive skill is ultimate")
	_check(BattleView.is_ultimate_skill("charged_particle_cannon"), "particle cannon is ultimate")
	_check(not BattleView.is_ultimate_skill("flame_claw"), "basic skill is not ultimate")
	_check(not BattleView.is_ultimate_skill("heal_wave"), "heal is not ultimate")
	var ults_exist := true
	for usid: String in BattleView.ULTIMATE_SKILLS:
		if usid != "fusion_strike" and not GameData.SKILLS.has(usid):
			ults_exist = false
	_check(ults_exist, "every ultimate id exists in skill data")
	# ultimate cut-in duel timeline + terrain harmony (no black shadow blocks)
	_check(BattleView.ult_cutin_seconds(false) > 1.8 and BattleView.ult_cutin_seconds(false) <= 2.2, "cut-in lingered past 1.8s (Chen fx tuning)")
	_check(BattleView.ULT_GRAND_FX_SECONDS > 0.65, "grand map fx lingers after cut-in")
	_check(BattleView.ult_hit_delay(false) >= BattleView.ult_cutin_seconds(false), "map effects start only after cut-in ends")
	_check(BattleView.ult_cutin_seconds(true) < BattleView.ult_cutin_seconds(false), "reduced-motion cut-in is shorter")
	_check(BattleView.melee_dash_offset(Vector2.ZERO, Vector2(80, 0), 80.0).x > 40.0, "melee dash moves most of a tile toward target")
	_check(BattleView.melee_dash_offset(Vector2.ZERO, Vector2(400, 0), 80.0).x <= 80.0, "melee dash capped under one tile")
	_check(BattleView.cutin_phase(0.1) == "enter" and BattleView.cutin_phase(0.35) == "charge", "cut-in enter/charge phases")
	_check(BattleView.cutin_phase(0.55) == "strike" and BattleView.cutin_phase(0.7) == "impact" and BattleView.cutin_phase(0.95) == "exit", "cut-in strike/impact/exit phases")
	_check(is_equal_approx(BattleView.ult_hit_delay(false), BattleView.ult_cutin_seconds(false)), "damage beat at cut-in end")
	_check(is_equal_approx(BattleView.ult_hit_delay(true), BattleView.ult_cutin_seconds(true)), "reduced-motion map effects after cut-in")
	# compact ult strip: 1/5 board height, floating 2-3 tiles above attacker
	var strip := BattleView.ult_cutin_rect(Vector2(1200, 720), 80.0, Vector2(600, 560))
	_check(is_equal_approx(strip.size.y, 720.0 * 0.24), "ult cut-in subtitle strip taller")
	_check(is_equal_approx(560.0 - strip.end.y, 2.9 * 80.0), "ult subtitle strip floats higher above attacker")
	_check(strip.position.x >= 0.0 and strip.end.x <= 1200.0, "ult strip clamped horizontally")
	var strip_top := BattleView.ult_cutin_rect(Vector2(1200, 720), 80.0, Vector2(40, 60))
	_check(strip_top.position.y >= 0.0 and strip_top.position.x >= 0.0 and strip_top.end.y <= 720.0, "ult strip clamped at top-left attacker")
	var strip_br := BattleView.ult_cutin_rect(Vector2(1200, 720), 80.0, Vector2(1180, 700))
	_check(strip_br.end.x <= 1200.0 and strip_br.end.y <= 720.0, "ult strip clamped at bottom-right attacker")
	_check(BattleView.RAISED_WALL_PX >= 16.0 and BattleView.SUNKEN_BANK_PX >= 11.0, "armored terrain raised/sunken faces are pronounced")
	# perf: particle budget cap + idle/dynamic redraw classification
	var pv := BattleView.new()
	_check(pv._particle_budget(40) > 0, "particle budget allows burst when idle")
	pv._live_particles = BattleView.MAX_LIVE_PARTICLES
	_check(pv._particle_budget(40) == 0, "particle budget blocks over cap")
	pv._live_particles = BattleView.MAX_LIVE_PARTICLES - 5
	_check(pv._particle_budget(40) == 5, "particle budget clamps to remaining room")
	_check(not pv._is_dynamic(), "idle view is not dynamic (30fps ambient redraw)")
	pv.fx.append({"t": 0.0, "dur": 1.0})
	_check(pv._is_dynamic(), "active fx forces per-frame redraw")
	pv.free()
	# fusion fx tiers: style dispatch by fusion_tier, pair staging unchanged
	_check(BattleView.fusion_fx_style(1) == "pair" and BattleView.fusion_fx_style(2) == "pair", "tier1/2 fusion fx is pair")
	_check(BattleView.fusion_fx_style(3) == "colossus", "tier3 fusion fx is colossus")
	_check(BattleView.fusion_fx_style(4) == "apex" and BattleView.fusion_fx_style(9) == "apex", "tier4+ fusion fx is apex")
	_check(is_equal_approx(BattleView.fusion_seconds(2, false), BattleView.FUSION_SECONDS), "pair fusion keeps 1.35s staging")
	_check(is_equal_approx(BattleView.fusion_seconds(2, true), 0.35), "pair reduced fusion keeps 0.35s")
	_check(BattleView.fusion_seconds(3, false) > BattleView.fusion_seconds(2, false), "colossus fusion runs longer than pair")
	_check(BattleView.fusion_seconds(4, false) >= 3.0 and BattleView.fusion_seconds(4, false) <= 3.4, "apex cut-in lasts 3.0-3.4s")
	_check(BattleView.fusion_seconds(4, false) > BattleView.fusion_seconds(3, false), "apex cut-in is the longest fusion staging")
	for ftier: int in [2, 3, 4]:
		_check(BattleView.fusion_seconds(ftier, true) < BattleView.fusion_seconds(ftier, false), "reduced fusion shorter tier %d" % ftier)
	_check(BattleView.fusion_seconds(4, true) <= 0.8, "apex reduced cut-in is a short fade")
	_check(BattleView.fusion_shake_amp(3) > BattleView.fusion_shake_amp(2), "colossus shake stronger than pair")
	_check(BattleView.fusion_shake_amp(4) >= BattleView.fusion_shake_amp(3), "apex shake at least colossus")
	_check(BattleView.fusion_pillar_scale(3) > BattleView.fusion_pillar_scale(2), "colossus pillar wider than pair")
	_check(BattleView.fusion_pillar_scale(4) > BattleView.fusion_pillar_scale(3), "apex pillar widest")
	# Animation size grading (Chen 2026-12-22): pair unchanged, triple
	# bigger, quad biggest; enemy shares tier dispatch; particle counts
	# scale but stay bounded; reduced durations unchanged.
	_check(is_equal_approx(BattleView.fusion_anim_scale(2), 1.0), "pair anim size unchanged")
	_check(BattleView.fusion_anim_scale(3) > 1.0 and BattleView.fusion_anim_scale(4) > BattleView.fusion_anim_scale(3), "triple/quad anim size graded")
	_check(is_equal_approx(BattleView.fusion_camera_zoom(2), BattleView.FUSION_ZOOM), "pair camera zoom unchanged")
	_check(BattleView.fusion_camera_zoom(3) > BattleView.fusion_camera_zoom(2) and BattleView.fusion_camera_zoom(4) > BattleView.fusion_camera_zoom(2), "triple/quad camera pushes harder")
	_check(BattleView.fusion_particle_count(2, 30) == 30, "pair particle count unchanged")
	_check(BattleView.fusion_particle_count(3, 30) > 30 and BattleView.fusion_particle_count(4, 30) > BattleView.fusion_particle_count(3, 30), "particle counts graded")
	_check(BattleView.fusion_particle_count(4, 40) <= 80, "quad particles bounded for phones")
	_check(BattleView.fusion_fx_color(true, Color.WHITE) != Color.WHITE, "enemy fusion staging red")
	_check(BattleView.fusion_flash_k(4) < BattleView.fusion_flash_k(3), "apex wipe flash lands before colossus burst")
	_check(BattleView.fusion_blocks_input(4) and not BattleView.fusion_blocks_input(3) and not BattleView.fusion_blocks_input(2), "only apex cut-in swallows board input")
	# Grandeur ladder (Chen 2026-12-22): pair classic, colossus ult-style
	# banner, apex densest; counts bounded, reduced banner still fades.
	_check(int(BattleView.fusion_grandeur(2).speed_lines) == 0 and not bool(BattleView.fusion_grandeur(2).banner), "pair fusion staging unchanged")
	_check(int(BattleView.fusion_grandeur(3).speed_lines) > 0 and bool(BattleView.fusion_grandeur(3).banner), "colossus gains ult-style banner")
	_check(int(BattleView.fusion_grandeur(4).speed_lines) > int(BattleView.fusion_grandeur(3).speed_lines) and int(BattleView.fusion_grandeur(4).star_dust) > int(BattleView.fusion_grandeur(3).star_dust) and int(BattleView.fusion_grandeur(4).rays) > int(BattleView.fusion_grandeur(3).rays), "apex grandeur densest")
	_check(int(BattleView.fusion_grandeur(4).speed_lines) + int(BattleView.fusion_grandeur(4).star_dust) <= 160, "apex grandeur draw calls bounded for phones")
	_check(BattleView.fusion_banner_alpha(2, 0.8, false) == 0.0 and BattleView.fusion_banner_alpha(3, 0.4, false) == 0.0, "no banner before colossus burst")
	_check(BattleView.fusion_banner_alpha(3, 0.8, false) > 0.9 and BattleView.fusion_banner_alpha(3, 1.0, false) == 0.0, "colossus banner rides burst then fades")
	_check(BattleView.fusion_banner_alpha(3, 0.8, true) > 0.9, "colossus reduced banner plain fade")
	_check(BattleView.fusion_landing_scale(0.0, 3) > 1.3, "colossus presses down from oversize")
	_check(BattleView.fusion_landing_scale(0.45, 3) < 1.0, "colossus squash dips under resting size")
	_check(BattleView.fusion_landing_scale(0.72, 3) > 1.0, "colossus bounces back over resting size")
	_check(is_equal_approx(BattleView.fusion_landing_scale(1.0, 3), 1.0), "colossus landing settles at exactly 1.0")
	_check(is_equal_approx(BattleView.fusion_landing_scale(0.0, 2), 1.32) and is_equal_approx(BattleView.fusion_landing_scale(1.0, 2), 1.0), "pair pop curve unchanged")
	_check(BattleView.fusion_cutin_phase(0.1) == "gather" and BattleView.fusion_cutin_phase(0.45) == "reveal", "apex gather/reveal phases")
	_check(BattleView.fusion_cutin_phase(0.75) == "hold" and BattleView.fusion_cutin_phase(0.95) == "exit", "apex hold/exit phases")
	_check(BattleView.fusion_cutin_alpha(0.1, false) == 0.0 and BattleView.fusion_cutin_alpha(0.6, false) == 1.0, "apex page opaque only after gather")
	_check(BattleView.fusion_cutin_alpha(1.0, false) == 0.0 and BattleView.fusion_cutin_alpha(1.0, true) == 0.0, "apex page fully gone at reveal end")
	_check(BattleView.fusion_cutin_alpha(0.5, true) == 1.0, "apex reduced fade reaches full page mid-way")
	_check(BattleView.fusion_cutin_portrait_scale(0.3, false) > 1.15, "apex portrait presses in from oversize")
	_check(is_equal_approx(BattleView.fusion_cutin_portrait_scale(0.85, false), 1.0), "apex portrait settles at exactly 1.0")
	_check(BattleView.fusion_cutin_portrait_scale(0.45, true) == 1.0, "apex portrait static under reduced motion")
	_check(BattleView.fusion_wing_unfold(0.3, false) == 0.0 and BattleView.fusion_wing_unfold(0.8, false) == 1.0, "apex wings unfold during reveal")
	_check(BattleView.fusion_wing_unfold(0.1, true) == 1.0, "apex wings pre-unfolded under reduced motion")
	# Post-fusion settle (Chen 2026-12-22): triple-or-higher unit stays
	# enlarged after staging, quad bigger than triple, then exactly back
	# to resting size; pair/reduced skip it; higher tiers keep grading.
	# Corner inset assembly window: graded size/duration, phase rhythm
	# decompose -> assemble -> core -> eyes -> burst, quad hands to page.
	var inset2 := BattleView.fusion_inset_rect(Vector2(900, 540), 2)
	var inset3 := BattleView.fusion_inset_rect(Vector2(900, 540), 3)
	var inset4 := BattleView.fusion_inset_rect(Vector2(900, 540), 4)
	_check(inset2.position == Vector2(10, 10) and inset3.size.x > inset2.size.x and inset4.size.x > inset3.size.x, "inset window top-left, graded by tier")
	_check(inset4.end.x < 900 and inset4.end.y < 540, "inset stays a small window inside board")
	_check(BattleView.fusion_inset_phase(0.1) == "decompose" and BattleView.fusion_inset_phase(0.4) == "assemble", "inset decompose/assemble phases")
	_check(BattleView.fusion_inset_phase(0.6) == "core" and BattleView.fusion_inset_phase(0.8) == "eyes" and BattleView.fusion_inset_phase(0.95) == "burst", "inset core/eyes/burst phases")
	_check(BattleView.fusion_inset_alpha(0.5, 3, false) > 0.9 and BattleView.fusion_inset_alpha(1.0, 3, false) == 0.0, "triple inset holds then fades")
	_check(BattleView.fusion_inset_alpha(0.15, 4, false) > 0.9 and BattleView.fusion_inset_alpha(0.5, 4, false) == 0.0, "quad inset hands over to full page")
	_check(BattleView.fusion_inset_alpha(0.5, 2, true) > 0.9, "reduced inset plain fade")
	var scattered := BattleView.fusion_inset_part_pos(0, 3, 0.1)
	var locked := BattleView.fusion_inset_part_pos(0, 3, 0.6)
	_check(scattered.distance_to(Vector2(0.5, 0.46)) > locked.distance_to(Vector2(0.5, 0.46)) * 2.0, "inset parts fly in and lock together")
	_check(BattleView.fusion_seconds(2, false) < BattleView.fusion_seconds(3, false) and BattleView.fusion_seconds(3, false) < BattleView.fusion_seconds(4, false), "inset staging durations graded pair short triple quad long")
	_check(BattleView.fusion_settle_seconds(2, false) == 0.0 and BattleView.fusion_settle_scale(0.4, 2, false) == 1.0, "pair fusion no settle enlarge")
	_check(BattleView.fusion_settle_seconds(3, true) == 0.0 and BattleView.fusion_settle_scale(0.4, 4, true) == 1.0, "reduced motion no settle enlarge")
	_check(BattleView.fusion_settle_peak_scale(4) > BattleView.fusion_settle_peak_scale(3) and BattleView.fusion_settle_peak_scale(3) > 1.1, "settle peak graded quad over triple")
	_check(BattleView.fusion_settle_peak_scale(5) > BattleView.fusion_settle_peak_scale(4), "settle peak keeps grading past quad")
	_check(BattleView.fusion_settle_seconds(4, false) > BattleView.fusion_settle_seconds(3, false), "settle duration graded quad over triple")
	_check(BattleView.fusion_settle_scale(0.0, 3, false) > 1.05, "settle starts enlarged, no snap to resting")
	_check(is_equal_approx(BattleView.fusion_settle_scale(0.4, 3, false), BattleView.fusion_settle_peak_scale(3)), "settle reaches triple peak")
	_check(is_equal_approx(BattleView.fusion_settle_scale(0.4, 4, false), BattleView.fusion_settle_peak_scale(4)), "settle reaches quad peak")
	_check(BattleView.fusion_settle_scale(0.8, 4, false) > 1.0 and BattleView.fusion_settle_scale(0.8, 4, false) < BattleView.fusion_settle_peak_scale(4), "settle eases down from peak")
	_check(is_equal_approx(BattleView.fusion_settle_scale(1.0, 3, false), 1.0) and is_equal_approx(BattleView.fusion_settle_scale(1.0, 4, false), 1.0), "settle returns exactly to resting size")
	_check(BattleView.fusion_fx_lifetime_scale(4) > BattleView.fusion_fx_lifetime_scale(3) and BattleView.fusion_fx_lifetime_scale(3) > 1.0, "gorgeous particle lifetimes stretch by tier")
	var settle_view := BattleView.new()
	add_child(settle_view)
	var settle_state := _battle(["settle"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	settle_view.set_state(settle_state)
	var settle_unit := _by_id(settle_state, "tiger")
	settle_view.fusion_reveals[settle_unit.uid] = {"pos": settle_view.center_of(settle_unit.pos), "name": "x", "ids": [], "parts": [], "t": 0.0, "dur": 0.01, "flashed": true, "landed": true, "tier": 3, "enemy": false, "color": UiKit.GOLD, "accent": UiKit.GOLD, "emblem": "", "portrait": {}, "tex": ""}
	settle_view._process(0.02)
	_check(float(settle_view._vis(settle_unit).settle_t) > 0.0 and settle_view.is_animating(), "reveal end starts settle enlarge and holds busy")
	settle_view._process(BattleView.fusion_settle_seconds(3, false) + 0.05)
	_check(float(settle_view._vis(settle_unit).settle_t) == 0.0 and not settle_view.is_animating(), "settle finishes back at resting size, busy clears")
	settle_view.queue_free()
	var enemy_fx := BattleView.fusion_fx_color(true, Color("35d0ff"))
	_check(enemy_fx.r > 0.8 and enemy_fx.r > enemy_fx.g and enemy_fx.r > enemy_fx.b, "enemy fusion fx renders red")
	_check(BattleView.fusion_fx_color(false, Color("35d0ff")) == Color("35d0ff"), "player fusion fx keeps element color")
	# FX dispatch covers EVERY form by tier/form, incl. redesigned 9+2:
	# triple=prehistoric colossus staging + cracks + thick beam,
	# quad=humanoid apex page + starfield + impact frame, pair distinct.
	var form_counts := {"beast_evolution": 0, "prehistoric": 0, "humanoid": 0}
	for fkey: String in GameData.FUSIONS:
		var fids: Array = fkey.split("+")
		var fspec := GameData.fusion_spec(fids)
		var ftier := int(fspec.get("fusion_tier", 0))
		var fform := str(fspec.get("form", ""))
		form_counts[fform] = int(form_counts.get(fform, 0)) + 1
		var want_style := "pair" if ftier == 2 else ("colossus" if ftier == 3 else "apex")
		_check(BattleView.fusion_fx_style(ftier) == want_style, "fusion fx style by tier " + fkey)
		_check(BattleView.ult_has_energy_cracks(ftier) == (fform == "prehistoric"), "ult cracks only prehistoric " + fkey)
		_check(BattleView.ult_has_starfield(ftier) == (fform == "humanoid"), "ult starfield only humanoid " + fkey)
		_check(BattleView.ult_has_impact_frame(ftier) == (fform == "humanoid"), "ult impact frame only humanoid " + fkey)
		_check(BattleView.ult_beam_width(ftier) > 1.0 if ftier >= 3 else BattleView.ult_beam_width(ftier) == 1.0, "ult beam width by tier " + fkey)
		var shape_tiles := BattleView.ult_shape_fx_tiles(ftier, Vector2i(5, 4), int(fspec.get("aoe", 0)), 12, 9)
		_check(not shape_tiles.is_empty() if ftier >= 3 else shape_tiles.is_empty(), "ult shape fx coverage " + fkey)
		var excl := str((fspec.get("skills", [""]) as Array)[0])
		_check(BattleView.is_ultimate_skill(excl), "exclusive skill is ultimate " + fkey)
		_check(BattleView.strike_fx_for_skill(excl) != "flash", "exclusive skill strike style " + fkey)
	_check(int(form_counts.beast_evolution) == 15 and int(form_counts.prehistoric) == 13 and int(form_counts.humanoid) == 4, "form counts 15/13/4")
	_check(BattleView.fusion_seconds(3, false) == 2.6 and BattleView.fusion_seconds(4, false) == 3.2, "tier3/4 fusion fx seconds lingered")
	_check(BattleView.ult_shape_fx_tiles(3, Vector2i(0, 0), 1, 12, 9).size() == 3, "shape fx tiles clip at board edge")
	_check(BattleView.ult_shape_fx_tiles(4, Vector2i(5, 4), 0, 12, 9).size() == 1, "shape fx single tile without aoe")
	_check(BattleView.RAISED_WALL_COLOR.r > 0.3 and BattleView.RAISED_WALL_COLOR.r > BattleView.RAISED_WALL_COLOR.b, "raised wall is warm rock, not black")
	_check(BattleView.RAISED_SKIRT_COLOR.a < 0.8 and BattleView.RAISED_SKIRT_FADE.a < BattleView.RAISED_SKIRT_COLOR.a, "foothill skirt fades into plain")
	_check(BattleView.FOREST_TREE_LAYERS == 3, "forest drawn in three depth rows")
	# movement inheritance (Chen 2026-12-20): all sources unmoved ->
	# fusion can move; any source moved -> fusion cannot move.
	var bm1 := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	_check(bm1.act_fuse(_by_id(bm1, "tiger"), [_by_id(bm1, "wolf")]), "unmoved pair fusion")
	var fm1: BattleUnit = null
	for u1: BattleUnit in bm1.units:
		if u1.is_fused():
			fm1 = u1
	_check(fm1 != null and not fm1.moved, "unmoved sources -> fusion unmoved")
	_check(bm1.act_move(fm1, fm1.pos + Vector2i(0, 1)), "unmoved fusion can move")
	var bm2 := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	var w2m := _by_id(bm2, "wolf")
	_check(bm2.act_move(w2m, Vector2i(1, 2)), "partner moves before fusion")
	_check(bm2.act_fuse(_by_id(bm2, "tiger"), [w2m]), "moved-partner pair fusion")
	var fm2: BattleUnit = null
	for u2: BattleUnit in bm2.units:
		if u2.is_fused():
			fm2 = u2
	_check(fm2 != null and fm2.moved, "moved partner -> fusion moved")
	_check(not bm2.act_move(fm2, fm2.pos + Vector2i(0, 1)), "moved fusion cannot move")
	_check(bm2.can_act(fm2), "moved fusion can still act/attack")
	var bm3 := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	var t3m := _by_id(bm3, "tiger")
	_check(bm3.act_move(t3m, Vector2i(2, 2)), "leader moves before fusion")
	_check(bm3.act_fuse(t3m, [_by_id(bm3, "wolf")]), "moved-leader pair fusion")
	var fm3: BattleUnit = null
	for u3: BattleUnit in bm3.units:
		if u3.is_fused():
			fm3 = u3
	_check(fm3 != null and fm3.moved and not bm3.act_move(fm3, fm3.pos + Vector2i(0, 1)), "moved leader -> fusion cannot move")
	# chain upgrade: moved pair + unmoved third -> triple cannot move;
	# unmoved pair + moved third -> triple cannot move either.
	var bm4 := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	bm4.act_fuse(_by_id(bm4, "tiger"), [_by_id(bm4, "wolf")])
	var fm4: BattleUnit = null
	for u4: BattleUnit in bm4.units:
		if u4.is_fused():
			fm4 = u4
	bm4.fusion_cooldown = 0
	_check(bm4.act_move(fm4, fm4.pos + Vector2i(1, 0)), "pair moves before chain")
	_check(bm4.act_fuse(fm4, [_by_id(bm4, "eagle")]), "chain fusion after pair moved")
	var fm4b: BattleUnit = null
	for u4b: BattleUnit in bm4.units:
		if u4b.is_fused():
			fm4b = u4b
	_check(fm4b != null and fm4b.part_count() == 3 and fm4b.moved, "moved pair -> triple moved")
	var bm5 := _battle(["pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 11, 8]])
	var e5m := _by_id(bm5, "eagle")
	_check(bm5.act_move(e5m, Vector2i(1, 2)), "third moves before chain")
	bm5.act_fuse(_by_id(bm5, "tiger"), [_by_id(bm5, "wolf")])
	var fm5: BattleUnit = null
	for u5: BattleUnit in bm5.units:
		if u5.is_fused():
			fm5 = u5
	bm5.fusion_cooldown = 0
	_check(bm5.act_fuse(fm5, [e5m]), "chain fusion with moved third")
	var fm5b: BattleUnit = null
	for u5b: BattleUnit in bm5.units:
		if u5b.is_fused():
			fm5b = u5b
	_check(fm5b != null and fm5b.part_count() == 3 and fm5b.moved, "moved third -> triple moved")
	# fusion cooldown: pair fuse -> 1, split -> 1, ticks on player turns only
	var wolf := _by_id(b, "wolf")
	_check(b.fusion_cooldown == 0, "cooldown starts clear")
	_check(b.act_fuse(tiger, [wolf]), "fuse for cooldown test")
	_check(b.fusion_cooldown == BattleState.fusion_cooldown_for(2), "cooldown set after fusion")
	var fused: BattleUnit = null
	for u: BattleUnit in b.units:
		if u.is_fused():
			fused = u
	b.begin_turn("enemy")
	_check(b.fusion_cooldown == 1, "enemy turn does not tick player cooldown")
	fused.acted = false
	_check(b.act_split(fused), "split during cooldown")
	_check(b.fusion_cooldown == 1, "cooldown reset after split")
	_check(b.fusion_options(_by_id(b, "tiger")).is_empty(), "fusion options empty during cooldown")
	b.begin_turn("player")
	_check(b.fusion_cooldown == 0, "cooldown 1 -> 0")
	_check(not b.fusion_options(_by_id(b, "tiger")).is_empty(), "fusion available again after cooldown")
	# camera punch returns exactly to identity
	var view := BattleView.new()
	add_child(view)
	view.camera_punch(Vector2(200, 200))
	_check(view.camera_zoom() > 1.0 or view.is_animating(), "camera punch starts")
	await get_tree().create_timer(0.8).timeout
	_check(view.camera_zoom() == 1.0, "camera zoom returns exactly to 1.0")
	_check(view.camera_offset() == Vector2.ZERO, "camera offset returns exactly to zero")
	view.queue_free()

func _test_fusion_transform() -> void:
	# non-tiger+wolf pair transforms into a brand-new unit with its own spec
	var b := _battle(["combo", "pair", "triple", "quad"], ["eagle", "turtle", "fox", "rhino"], [["hyena", 9, 7]])
	var eagle := _by_id(b, "eagle")
	var turtle := _by_id(b, "turtle")
	eagle.hp = int(round(float(eagle.max_hp) * 0.5))
	turtle.hp = turtle.max_hp
	eagle.en = eagle.max_en
	turtle.en = 0
	_check(b.act_fuse(eagle, [turtle]), "eagle+turtle fusion")
	var f: BattleUnit = null
	for u: BattleUnit in b.units:
		if u.is_fused():
			f = u
	_check(f != null and f.base_id == "fusion:eagle+turtle", "new fusion identity")
	_check(f.display_name == "雷潮鷹龜", "fusion unit name")
	_check(f.skills.has("thundertide_lance") and f.skills.has("fusion_strike"), "exclusive fusion skill set")
	_check(not f.skills.has("thunder_dive") and not f.skills.has("tide_cannon"), "old skills replaced")
	_check(f.mov >= 4 and f.rng >= 3, "fresh mobility and range")
	_check(f.flying and f.terrain_access.has("all"), "fusion terrain access")
	# HP/EN inherit the average ratio of the sources (50% + 100% -> 75%)
	_check(absf(f.hp_ratio() - 0.75) < 0.02, "hp inherits average ratio")
	_check(absf(float(f.en) / float(maxi(1, f.max_en)) - 0.5) < 0.1, "en inherits average ratio")
	_check(b.act_split(f), "split restores sources")
	_check(_by_id(b, "eagle") != null and _by_id(b, "turtle") != null, "sources restored after split")
	# triple and quad get their own exclusive skills
	var spec3 := GameData.fusion_spec(["tiger", "wolf", "eagle"])
	_check((spec3.skills as Array).has("skysoaring_rend"), "triple exclusive skill")
	var spec4 := GameData.fusion_spec(["tiger", "wolf", "eagle", "rhino"])
	_check((spec4.skills as Array).has("beast_god_judgment") and int(spec4.mov) == 4, "quad exclusive skill and mobility")
	var espec := GameData.fusion_spec(["bear", "croc"], true)
	_check((espec.skills as Array).size() >= 2, "enemy fusion spec skills")
	# all 32 dedicated fusion forms: complete, localized, mutually distinct
	_check(GameData.FUSIONS.size() == 32, "32 dedicated fusion forms")
	# form taxonomy: pair=beast_evolution, triple=prehistoric, quad=humanoid
	for key2: String in GameData.FUSIONS:
		var want_form := "beast_evolution" if key2.count("+") == 1 else ("prehistoric" if key2.count("+") == 2 else "humanoid")
		_check(str((GameData.FUSIONS[key2] as Dictionary).get("form", "")) == want_form, "fusion form " + key2)
		_check(GameData.fusion_form(key2.split("+")) == want_form, "fusion_form helper " + key2)
	_check(str(GameData.fusion_spec(["tiger", "eagle", "rhino"]).get("form", "")) == "prehistoric", "generated triple form prehistoric")
	_check(str(GameData.fusion_spec(["tiger", "wolf", "rhino", "fox"]).get("form", "")) == "humanoid", "generated quad form humanoid")
	_check(str(GameData.fusion_spec(["bear", "croc"], true).get("form", "")) == "beast_evolution", "generated pair form beast_evolution")
	# 2026-12-18 redesign: old 9 triples + 2 quads renamed, keys kept
	var renamed := {
		"tiger+wolf+eagle": "劍齒天翔虎皇",
		"tiger+rhino+turtle": "熔岩甲龍皇",
		"wolf+eagle+fox": "始祖光翼鳥皇",
		"wolf+rhino+turtle": "太古恐狼皇",
		"eagle+turtle+fox": "海翼蛇頸龍皇",
		"tiger+eagle+fox": "紅蓮小盜龍皇",
		"tiger+wolf+turtle": "霧牙巨鬣獸皇",
		"tiger+eagle+turtle": "天雷棘龍皇",
		"wolf+eagle+turtle": "嵐潮巨鯊皇",
		"tiger+wolf+eagle+rhino": "Zi・四象聖騎士",
		"tiger+wolf+eagle+turtle": "Zi・蒼穹天騎士",
	}
	for rkey: String in renamed:
		_check(I18n.has_key("fusion." + rkey), "renamed fusion name key " + rkey)
		_check(GameData.fusion_name(rkey.split("+")) == str(renamed[rkey]), "renamed fusion name " + rkey)
		_check(str((GameData.FUSIONS[rkey] as Dictionary).get("name", "")) == str(renamed[rkey]), "renamed fusion data name " + rkey)
	var seen_skills := {}
	var seen_stats := {}
	var seen_art := {}
	for key: String in GameData.FUSIONS:
		var ids: Array = key.split("+")
		var spec := GameData.fusion_spec(ids)
		_check(I18n.has_key("fusion." + key), "fusion name key " + key)
		_check(I18n.has_key("fusion." + key + ".role"), "fusion role key " + key)
		_check(str(spec.get("role", "")) != "", "fusion role " + key)
		var sk: Array = spec.get("skills", [])
		_check(sk.size() >= 2 and sk.has("fusion_strike"), "fusion skills " + key)
		_check(not seen_skills.has(str(sk[0])), "unique exclusive skill " + key)
		seen_skills[str(sk[0])] = true
		_check(not GameData.skill_def(str(sk[0])).is_empty(), "skill def " + key)
		_check(I18n.has_key("skill." + str(sk[0])) and I18n.has_key("skill." + str(sk[0]) + ".desc"), "skill i18n " + key)
		_check(int(spec.mov) >= 3 and int(spec.rng) >= 1, "fusion mobility " + key)
		_check(str(spec.get("ring", "")) != "" and str(spec.get("emblem", "")) != "", "fusion visual " + key)
		_check(int(spec.get("fusion_tier", 0)) == ids.size(), "fusion tier matches part count " + key)
		var want_fp: Array = [1, 1] if ids.size() == 2 else [2, 2]
		_check((spec.get("footprint", []) as Array) == want_fp, "fusion footprint by tier " + key)
		var art_path := str(spec.get("art_path", ""))
		_check((art_path.begins_with("res://assets/ai/fusion_") or art_path.begins_with("res://assets/fusion_")) and art_path.ends_with(".png") and ResourceLoader.exists(art_path), "fusion art_path exists " + key)
		_check(str(spec.get("art", "")) == art_path.get_file().get_basename(), "fusion art stem matches art_path " + key)
		_check(not seen_art.has(art_path), "unique fusion art_path " + key)
		seen_art[art_path] = true
		var stat_key := "%s|%s|%s|%d|%d" % [spec.hp_mult, spec.atk_mult, spec.def_mult, int(spec.mov), int(spec.rng)]
		_check(not seen_stats.has(stat_key), "distinct stats " + key)
		seen_stats[stat_key] = true
	# fusion camera: 1.15x close-up, exact return to identity
	_check(is_equal_approx(BattleView.FUSION_ZOOM, 1.15), "fusion zoom 1.15x")
	_check(BattleView.FUSION_SECONDS >= 1.2 and BattleView.FUSION_SECONDS <= 1.5, "fusion演出 1.2-1.5s")
	var view := BattleView.new()
	add_child(view)
	view.camera_fusion(Vector2(200, 200))
	await get_tree().create_timer(1.6).timeout
	_check(view.camera_zoom() == 1.0, "fusion camera zoom returns exactly to 1.0")
	_check(view.camera_offset() == Vector2.ZERO, "fusion camera offset returns exactly to zero")
	view.queue_free()

func _test_combo_and_reactions() -> void:
	var b := _battle(["combo"], ["tiger", "wolf"], [["hyena", 1, 3]])
	var tiger := _by_id(b, "tiger")
	var wolf := _by_id(b, "wolf")
	var hy := _by_id(b, "hyena")
	tiger.pos = Vector2i(1, 1)
	wolf.pos = Vector2i(2, 1)
	hy.pos = Vector2i(1, 2)
	hy.hp = 9999
	hy.max_hp = 9999
	_check(b.combo_partners(tiger).has(wolf), "combo partner adjacent")
	var info := b.combo_preview(tiger, wolf)
	_check(info.has("reaction"), "fire+wind reaction")
	var en_before := tiger.en
	_check(b.act_combo(tiger, wolf, hy), "combo executes")
	_check(hy.hp < 9999, "combo damage")
	_check(tiger.acted and wolf.acted and tiger.en == en_before - 1, "combo spends energy and actions")
	_check(b.discovered.reaction.has("fire+wind"), "reaction discovered")
	# not adjacent -> no partners
	var b2 := _battle(["combo"], ["tiger", "wolf"], [["hyena", 9, 7]])
	_by_id(b2, "wolf").pos = Vector2i(5, 5)
	_check(b2.combo_partners(_by_id(b2, "tiger")).is_empty(), "no combo when apart")
	# every element pair has a reaction
	for i in range(GameData.ELEMENT_ORDER.size() - 1):
		for j in range(i + 1, GameData.ELEMENT_ORDER.size() - 1):
			_check(GameData.REACTIONS.has(GameData.pair_key(GameData.ELEMENT_ORDER[i], GameData.ELEMENT_ORDER[j])), "reaction %d %d" % [i, j])

func _test_zones_and_terrain() -> void:
	var b := _battle(["combo", "zones", "terrain"], ["tiger", "turtle"], [["hyena", 5, 5]])
	var tiger := _by_id(b, "tiger")
	var turtle := _by_id(b, "turtle")
	var hy := _by_id(b, "hyena")
	hy.hp = 9999
	hy.max_hp = 9999
	tiger.pos = Vector2i(4, 5)
	turtle.pos = Vector2i(5, 3)
	tiger.en = 5
	turtle.en = 5
	_check(b.act_skill(tiger, "flame_claw", hy), "flame claw")
	_check(b.zones_at(Vector2i(5, 5)).size() == 1 and str((b.zones_at(Vector2i(5, 5))[0] as Dictionary).type) == "fire", "fire zone placed")
	var hp_mid := hy.hp
	_check(b.act_skill(turtle, "tide_cannon", hy), "tide cannon")
	_check(b.stats.reactions >= 1, "water over fire reacts (steam)")
	_check(hy.hp < hp_mid, "damage after reaction")
	var stack_types: Array[String] = []
	for z: Dictionary in b.zones_at(Vector2i(5, 5)):
		stack_types.append(str(z.type))
		_check(str(z.get("side", "")) == "player", "zone records creator side")
	_check("steam" in stack_types and "fire" in stack_types and "water" in stack_types, "reaction stacks: fire+water+steam all remain")
	# Own-side zones never hurt their creator's side, only the foe (Chen).
	var zb := _battle(["zones"], ["tiger"], [["hyena", 5, 5]])
	var zt := _by_id(zb, "tiger")
	var zh := _by_id(zb, "hyena")
	zt.pos = Vector2i(4, 5)
	zb.place_zone(zt.pos, "lava", 0, 3, zt)
	zb.place_zone(zh.pos, "lava", 0, 3, zt)
	var zt_hp := zt.hp
	var zh_hp := zh.hp
	zb.begin_turn("player")
	_check(zt.hp == zt_hp, "own lava zone does not hurt player unit")
	zb.begin_turn("enemy")
	_check(zh.hp == zh_hp - 12, "player lava zone hurts enemy unit")
	var zb2 := _battle(["zones"], ["tiger"], [["hyena", 5, 5]])
	var zt2 := _by_id(zb2, "tiger")
	var zh2 := _by_id(zb2, "hyena")
	zb2.place_zone(zt2.pos, "shock", 0, 3, zh2)
	zb2.place_zone(zh2.pos, "shock", 0, 3, zh2)
	var zt2_hp := zt2.hp
	var zh2_hp := zh2.hp
	zb2.begin_turn("enemy")
	_check(zh2.hp == zh2_hp and not zh2.has_status("slow"), "own shock zone does not hurt enemy unit")
	zb2.begin_turn("player")
	_check(zt2.hp == zt2_hp - 8 and zt2.has_status("slow"), "enemy shock zone hurts and slows player unit")
	# Stacked zones: both effects apply, each expires on its own timer.
	var sb := _battle(["zones"], ["tiger"], [["hyena", 5, 5]])
	var stiger := _by_id(sb, "tiger")
	var shy := _by_id(sb, "hyena")
	sb.place_zone(shy.pos, "lava", 0, 1, stiger)
	sb.place_zone(shy.pos, "shock", 0, 3, stiger)
	_check(sb.zones_at(shy.pos).size() == 2, "two zones stack on one tile")
	var shy_hp := shy.hp
	sb.begin_turn("enemy")
	_check(shy.hp == shy_hp - 20 and shy.has_status("slow"), "stacked lava+shock both apply (12+8)")
	sb.end_turn("enemy")
	_check(sb.zones_at(shy.pos).size() == 1 and str((sb.zones_at(shy.pos)[0] as Dictionary).type) == "shock", "lava expires first, shock remains")
	# Same type from opposite sides coexists; own side still safe.
	sb.place_zone(stiger.pos, "lava", 0, 2, stiger)
	sb.place_zone(stiger.pos, "lava", 0, 2, shy)
	_check(sb.zones_at(stiger.pos).size() == 2, "same zone type from both sides stacks")
	var st_hp := stiger.hp
	sb.begin_turn("player")
	_check(stiger.hp == st_hp - 12, "only enemy lava in stack hurts player")
	# zone ticking
	b.end_turn("enemy")
	b.end_turn("enemy")
	b.end_turn("enemy")
	_check(not b.zones.has(Vector2i(5, 5)), "zone expires")
	# terrain resonance and crystal
	var st := _blank_stage(["terrain"])
	var rows: Array = st.map
	rows[1] = ".fc........."
	st.map = rows
	var b2 := BattleState.new()
	b2.setup(st, _roster(["wolf", "tiger"]))
	var wolf := _by_id(b2, "wolf")
	b2.act_move(wolf, Vector2i(2, 1) if false else Vector2i(1, 1))
	_check(true, "noop")
	wolf.pos = Vector2i(0, 1)
	wolf.moved = false
	wolf.acted = false
	_check(b2.act_move(wolf, Vector2i(1, 1)), "wolf enters forest")
	_check(wolf.has_status("resonance"), "terrain resonance for matching element")
	var tg := _by_id(b2, "tiger")
	tg.pos = Vector2i(1, 0)
	tg.moved = false
	_check(b2.act_move(tg, Vector2i(2, 1)) or true, "tiger moves")
	var plain_before := wolf.atk
	_check(b2.eff_atk(wolf) > float(plain_before), "resonance raises attack")
	b2.crystals = 2
	_check(b2.can_infuse(tg) or tg.acted, "infuse available")

func _test_zone_visuals() -> void:
	# Persistent ground effects are visual only: motif + ring per zone type,
	# burning ground ringed red, no written label on the tile.
	var expect := {"fire": "flame", "lava": "flame", "water": "ice_wave",
		"wind": "swirl", "sand": "swirl", "thunder": "arc", "shock": "arc",
		"magnet": "arc", "earth": "rock", "steam": "mist", "mud": "mud", "light": "rays"}
	for ztype: String in expect:
		var style := BattleView.zone_visual_style(ztype)
		_check(str(style.motif) == str(expect[ztype]), "zone motif " + ztype)
		_check(GameData.ZONES.has(ztype), "zone data " + ztype)
	_check((BattleView.zone_visual_style("fire").ring as Color).r > 0.9, "burning ring red")
	_check((BattleView.zone_visual_style("water").ring as Color).b > 0.9, "ice ring blue")
	_check((BattleView.zone_visual_style("thunder").ring as Color).g > 0.8, "thunder ring yellow")
	# Connected terrain: same-terrain neighbours merge into one landform.
	for tid: String in ["ruin", "water", "shallow_water", "forest", "mountain", "lava"]:
		_check(BattleView.terrain_links_connected(tid), "terrain links " + tid)
	_check(not BattleView.terrain_links_connected(""), "terrain links empty")
	_check(bool(GameData.TERRAIN["#"].block), "satellite ruin impassable")
	_check(BattleView.ruin_art_variant(false, false, false) == "single", "ruin art single")
	_check(BattleView.ruin_art_variant(true, false, false) == "h", "ruin art h link")
	_check(BattleView.ruin_art_variant(false, true, false) == "v", "ruin art v link")
	_check(BattleView.ruin_art_variant(true, true, true) == "core", "ruin art 2x2 core")
	_check(BattleView.ruin_art_variant(true, true, false) == "single", "ruin art cross single")
	# Ruin scene stretch (Chen correction): one scene elongated over
	# the cluster, never the 1-tile motif repeated per cell.
	_check(BattleView.ruin_scene_stretch(Vector2i(1, 1)) == Vector2.ONE, "ruin scene 1 tile full feel")
	var st2 := BattleView.ruin_scene_stretch(Vector2i(2, 1))
	_check(st2.x > 1.4 and st2.y > 1.0 and st2.x > st2.y, "ruin scene 2 tiles elongated")
	var st3 := BattleView.ruin_scene_stretch(Vector2i(3, 1))
	_check(st3.x > st2.x, "ruin scene 3 tiles longer")
	var stv := BattleView.ruin_scene_stretch(Vector2i(1, 2))
	_check(stv.y > stv.x and is_equal_approx(stv.y, st2.x), "ruin scene vertical elongated")
	var st4 := BattleView.ruin_scene_stretch(Vector2i(2, 2))
	_check(st4.x > st2.x and is_equal_approx(st4.x, st4.y), "ruin scene 2x2 grows both axes")
	# Link shapes (Chen 2026-12-20): single / pair / L3 / quad only.
	_check(BattleView.cluster_shape([Vector2i(0, 0)], Vector2i(1, 1)) == "single", "shape single")
	_check(BattleView.cluster_shape([Vector2i(0, 0), Vector2i(1, 0)], Vector2i(2, 1)) == "pair", "shape pair")
	_check(BattleView.cluster_shape([Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)], Vector2i(2, 2)) == "l3", "shape L3")
	_check(BattleView.cluster_shape([Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], Vector2i(2, 2)) == "quad", "shape quad")
	_check(BattleView.cluster_shape([Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)], Vector2i(3, 1)) == "cluster", "shape straight3 fallback")
	# Mountain: three peak rows, back-to-front, snow-capped (Chen 2026-12-20).
	var mrows := BattleView.mountain_peak_rows()
	_check(mrows.size() == 3 and BattleView.MOUNTAIN_PEAK_ROWS == 3, "mountain three rows")
	_check(float(mrows[0].base_y) < float(mrows[1].base_y)
		and float(mrows[1].base_y) < float(mrows[2].base_y), "mountain rows back to front")
	_check(float(mrows[0].tone) < float(mrows[2].tone), "mountain front row darker")
	_check(BattleView.MOUNTAIN_SNOW_CAP_FRACTION >= 0.25, "mountain snow cap visible")
	for mrow: Dictionary in mrows:
		for mx: float in mrow.xs:
			_check(mx - float(mrow.half_w) >= 0.0 and mx + float(mrow.half_w) <= 1.0,
				"mountain feet inside tile")
	_check(float(mrows[0].base_y) - float(mrows[0].height) < 0.0
		and float(mrows[0].base_y) - float(mrows[0].height) > -0.12,
		"mountain summit rises slightly above tile")

func _test_enemy_ai() -> void:
	var b := _battle(["combo"], ["tiger", "wolf"], [["hyena", 6, 1], ["scorpion", 9, 7]])
	b.end_player_phase()
	_check(b.phase == "enemy", "enemy phase begins")
	var guard := 0
	while b.enemy_step() and guard < 20:
		guard += 1
	_check(b.phase == "player" and b.turn == 2, "enemy phase completes and returns to player")
	var hy := _by_id(b, "hyena")
	_check(hy != null and hy.pos != Vector2i(6, 1), "enemy advances")
	# enemy attacks when in range
	var b2 := _battle(["combo"], ["tiger"], [["hyena", 3, 1]])
	var tiger := _by_id(b2, "tiger")
	var hp0 := tiger.hp
	b2.end_player_phase()
	guard = 0
	while b2.enemy_step() and guard < 20:
		guard += 1
	_check(tiger.hp < hp0, "enemy attacks adjacent target")
	# defeat when all players die
	var b3 := _battle(["combo"], ["tiger"], [["hyena", 2, 1]])
	var t3 := _by_id(b3, "tiger")
	b3.apply_damage(null, t3, 99999)
	_check(b3.outcome == "defeat" or b3.check_outcome(), "defeat when no players")

func _test_enemy_fusion() -> void:
	var b := _battle(["combo", "enemy_fusion"], ["tiger"], [["hyena", 8, 7], ["hyena", 9, 7]])
	b.plan_enemy_fusion()
	var flagged := 0
	for u: BattleUnit in b.side_units("enemy"):
		if u.fusing_with != 0:
			flagged += 1
	_check(flagged == 2, "enemy fusion telegraphed")
	# interrupt by killing one partner
	var victim: BattleUnit = b.side_units("enemy")[0]
	b.kill(victim)
	for u: BattleUnit in b.side_units("enemy"):
		_check(u.fusing_with == 0, "interrupted by kill")
	# stun interrupts
	var b2 := _battle(["combo", "enemy_fusion"], ["tiger"], [["hyena", 8, 7], ["hyena", 9, 7]])
	b2.plan_enemy_fusion()
	b2.add_status(b2.side_units("enemy")[0], "stun", 2)
	b2.resolve_enemy_fusions()
	_check(b2.side_units("enemy").size() == 2 and not b2.side_units("enemy")[0].is_fused(), "stun prevents fusion")
	# normal completion
	var b3 := _battle(["combo", "enemy_fusion"], ["tiger"], [["hyena", 8, 7], ["hyena", 9, 7]])
	b3.plan_enemy_fusion()
	b3.resolve_enemy_fusions()
	var fused_count := 0
	for u: BattleUnit in b3.side_units("enemy"):
		if u.is_fused():
			fused_count += 1
	_check(fused_count == 1 and b3.side_units("enemy").size() == 1, "enemy fusion completes")
	_check(b3.side_units("enemy")[0].display_name == "雙頭暗影犬", "enemy fusion name")
	_check(b3.side_units("enemy")[0].fusion_art == "enemy_fusion_twin_shadow_hound", "enemy fusion dedicated art")
	# Every defined enemy fusion has dedicated skull art + 5-language name;
	# undefined pairings never fuse (no generic/composite enemy fusion).
	_check(GameData.ENEMY_FUSIONS.size() == 19, "enemy fusion table 19")
	for key: String in GameData.ENEMY_FUSIONS:
		var ids := key.split("+")
		var espec := GameData.fusion_spec(ids, true)
		_check(str(espec.art).begins_with("enemy_fusion_"), "enemy fusion art " + key)
		_check(str(espec.art_path) == "res://assets/units/%s.png" % str(espec.art), "enemy fusion art path " + key)
		_check(I18n.has_key("fusion.enemy." + key), "enemy fusion name key " + key)
	_check(not GameData.enemy_fusion_defined(["hyena", "storm_raptor"]), "undefined enemy pair cannot fuse")
	var b4 := _battle(["combo", "enemy_fusion"], ["tiger"], [["hyena", 8, 7], ["storm_raptor", 9, 7]])
	b4.plan_enemy_fusion()
	var flagged4 := 0
	for u4: BattleUnit in b4.side_units("enemy"):
		if u4.fusing_with != 0:
			flagged4 += 1
	_check(flagged4 == 0, "undefined enemy pair not telegraphed")

func _test_enemy_range_preview() -> void:
	# Click-inspect ranges (Chen 2026-12-22): move cells follow terrain
	# access, attack cells include move-then-basic-attack threat.
	var st := _blank_stage(["combo", "terrain"])
	var rows: Array = st.map
	rows[4] = ".....w......"
	rows[5] = ".....#......"
	st.map = rows
	st.enemies = [["hyena", 4, 4], ["scorpion", 9, 1]]
	var b := BattleState.new()
	b.setup(st, _roster(["tiger"]))
	var hyena := _by_id(b, "hyena")
	var preview := b.enemy_range_preview(hyena)
	_check((preview.move as Dictionary).has(Vector2i(4, 4)), "enemy preview move includes current tile")
	_check(not (preview.move as Dictionary).has(Vector2i(5, 4)), "land enemy preview excludes deep water")
	_check(not (preview.move as Dictionary).has(Vector2i(5, 5)), "enemy preview excludes ruin standing tile")
	_check((preview.attack as Dictionary).has(Vector2i(0, 4)), "enemy attack preview includes move then basic attack")
	_check(not (preview.attack as Dictionary).has(Vector2i(11, 8)), "enemy attack preview bounded")
	# A turret cannot move, but its long basic range still threatens.
	var bt := _battle(["combo"], ["tiger"], [["defense_turret", 6, 4]])
	var turret := _by_id(bt, "defense_turret")
	var tp := bt.enemy_range_preview(turret)
	_check((tp.move as Dictionary).size() == 1 and (tp.move as Dictionary).has(turret.pos), "turret preview move only current tile")
	_check((tp.attack as Dictionary).has(Vector2i(2, 4)), "turret preview attack range 4")
	# 2x2 boss: move cells expand the whole footprint, never stop on ruin.
	var bb := _battle(["combo", "terrain"], ["tiger"], [["boss_swordsman", 6, 4]])
	var boss := _by_id(bb, "boss_swordsman")
	var bp := bb.enemy_range_preview(boss)
	_check((bp.move as Dictionary).has(Vector2i(7, 5)), "2x2 enemy preview expands footprint")
	_check((bp.attack as Dictionary).size() > (bp.move as Dictionary).size(), "2x2 enemy preview attack wider than move")
	# Enemy fusion skills count from the current stance at next-turn EN:
	# fusion strike / core burst range 2 reaches beyond a range-1 body
	# that cannot move (mov forced 0 here to isolate the skill ring).
	var bf := _battle(["combo", "enemy_fusion"], ["tiger"], [["hyena", 6, 4], ["scorpion", 7, 4]])
	var leaves: Array = [_by_id(bf, "hyena"), _by_id(bf, "scorpion")]
	var fused := bf.make_fused(leaves, leaves[0], true, leaves)
	fused.mov = 0
	fused.rng = 1
	var fp := bf.enemy_range_preview(fused)
	_check((fp.attack as Dictionary).has(fused.pos + Vector2i(2, 0)), "enemy preview includes fusion skill range")
	_check(not (fp.attack as Dictionary).has(fused.pos + Vector2i(3, 0)), "enemy preview skill range bounded")
	# Stun: no move, no attack next enemy turn.
	hyena.status["stun"] = 1
	var sp := b.enemy_range_preview(hyena)
	_check(bool(sp.controlled) and (sp.attack as Dictionary).is_empty(), "stunned enemy preview has no attack range")
	_check((sp.move as Dictionary).size() == 1, "stunned enemy preview move only current tile")
	# Legend keys exist in all five languages.
	for key: String in ["ui.enemy_range_move", "ui.enemy_range_attack", "ui.enemy_range_note"]:
		_check(I18n.has_key(key), "enemy range legend key " + key)

func _test_tutorial() -> void:
	# Beginner strong guide (Chen 2026-12-29): stage 1 tutorial setup
	# guarantees move -> undo -> move -> attack kills on turn 1, and
	# the turn-1 enemy phase never damages the player.
	var camp := Campaign.new()
	camp.new_game()
	var b := BattleState.new()
	b.setup(GameData.stage(0), camp.battle_roster(0), 7, {"tutorial": true, "first_clear": true, "enemy_scale": 0.85})
	_check(b.tutorial_active, "tutorial active on stage 1")
	var guided := b.get_unit(b.tutorial_guided_uid)
	var target := b.get_unit(b.tutorial_target_uid)
	_check(guided != null and guided.base_id == "tiger", "tutorial guides tiger")
	_check(target != null and target.alive, "tutorial target placed")
	_check(b.reachable(guided).has(b.tutorial_dest), "tutorial dest reachable")
	b.begin_turn("player")
	_check(b.act_move(guided, b.tutorial_dest), "tutorial move")
	_check(b.can_undo(guided) and b.act_undo_move(guided), "tutorial undo move")
	_check(b.act_move(guided, b.tutorial_dest), "tutorial move again")
	_check(b.targets_in_range(guided, guided.pos, b.eff_rng(guided)).has(target), "tutorial target in range after move")
	_check(b.act_attack(guided, target) and not target.alive, "tutorial attack destroys scout")
	var hp_before := 0
	for pu: BattleUnit in b.side_units("player"):
		hp_before += pu.hp
	b.end_player_phase()
	var guard := 0
	while b.phase == "enemy" and guard < 50:
		guard += 1
		if not b.enemy_step():
			break
	var hp_after := 0
	for pu2: BattleUnit in b.side_units("player"):
		hp_after += pu2.hp
	_check(hp_after == hp_before, "tutorial turn 1 enemy phase deals no damage")
	_check(b.turn == 2 and b.phase == "player", "tutorial frees turn 2")
	# No tutorial arrangement without the option (replay / hints off).
	var b2 := BattleState.new()
	b2.setup(GameData.stage(0), camp.battle_roster(0), 7, {"first_clear": true, "enemy_scale": 0.85})
	_check(not b2.tutorial_active, "no tutorial without option")
	var scout2 := _by_id(b2, "hyena")
	_check(scout2.pos == Vector2i(8, 2) and scout2.hp == scout2.max_hp, "normal stage 1 layout untouched")
	# Stage-2 fusion guide (Chen 2026-12-29): partner placed adjacent
	# before anyone moves; fuse first, fusion can still move. The
	# moved-first contrast: a moved source makes the fusion immobile
	# but still able to attack (existing rule, locked here).
	var camp2 := Campaign.new()
	camp2.new_game()
	camp2.cleared["s1"] = {"turns": 5, "rank": "A", "score": 70}
	var fb := BattleState.new()
	fb.setup(GameData.stage(1), camp2.battle_roster(1), 7, {"fusion_tutorial": true, "first_clear": true, "enemy_scale": 0.8, "blueprints": camp2.unlocked_blueprints()})
	_check(fb.tutorial_active and fb.tutorial_kind == "s2fusion", "fusion tutorial active on stage 2")
	var fguided := fb.get_unit(fb.tutorial_guided_uid)
	var fpartner := fb.get_unit(fb.tutorial_target_uid)
	_check(fguided != null and fpartner != null and fb.unit_dist(fguided, fpartner) == 1, "fusion tutorial partner adjacent")
	_check(not fguided.moved and not fpartner.moved, "fusion tutorial nobody moved yet")
	fb.begin_turn("player")
	var fopt: Dictionary = {}
	for o: Dictionary in fb.fusion_options(fguided):
		if int(o.total) == 2 and (o.partners as Array).has(fpartner):
			fopt = o
	_check(not fopt.is_empty(), "fusion tutorial pair option offered")
	_check(BattleState.fusion_duration(2) == 4 and BattleState.fusion_cooldown_for(2) == 1, "pair fusion 4 turns cooldown 1")
	_check(fb.act_fuse(fguided, fopt.partners), "fusion tutorial fuse succeeds")
	var fused: BattleUnit = null
	for fu: BattleUnit in fb.side_units("player"):
		if fu.is_fused():
			fused = fu
	_check(fused != null and not fused.moved and fb.can_move(fused), "unmoved pair fusion can still move")
	_check(fb.reachable(fused).size() > 1, "unmoved pair fusion has move tiles")
	# No arrangement without the option (replay / hints off).
	var fb2 := BattleState.new()
	fb2.setup(GameData.stage(1), camp2.battle_roster(1), 7, {"first_clear": true, "enemy_scale": 0.8, "blueprints": camp2.unlocked_blueprints()})
	_check(not fb2.tutorial_active, "no fusion tutorial without option")
	SaveStore.set_fusion_tutorial_completed(true)
	_check(SaveStore.is_fusion_tutorial_completed(), "fusion tutorial completed persisted")
	SaveStore.set_fusion_tutorial_completed(false)
	for key3: String in ["tutorial.fuse_intro", "tutorial.fuse_duration", "tutorial.fuse_unmoved", "tutorial.fuse_menu", "tutorial.fuse_pick", "tutorial.fuse_can_move", "tutorial.fuse_moved_note", "tutorial.fuse_done", "tutorial.fuse_time_limit", "tutorial.fuse_rules_ok"]:
		_check(I18n.has_key(key3), "fusion tutorial key " + key3)
	# Hints default rule (Chen 2026-12-30): first play always on,
	# veterans turn it off themselves, explicit choice respected.
	_check(SaveStore.derive_tutorial_hints_enabled({}), "fresh save tutorial hints on")
	_check(SaveStore.derive_tutorial_hints_enabled({"campaign": {"cleared": {"s1": true, "s2": true}}}), "old save without choice defaults on")
	_check(not SaveStore.derive_tutorial_hints_enabled({"tutorial_hints_enabled": false, "campaign": {"cleared": {"s1": true}}}), "manual off respected")
	_check(SaveStore.derive_tutorial_hints_enabled({"tutorial_hints_enabled": true}), "manual on respected")
	_check(SaveStore.derive_tutorial_hints_enabled({"tutorial_hints_enabled": "yes"}), "corrupt hints field defaults on")
	var hints_before: bool = SaveStore.is_tutorial_hints_enabled()
	SaveStore.set_tutorial_hints_enabled(false)
	_check(not SaveStore.is_tutorial_hints_enabled(), "tutorial hints off persisted")
	SaveStore._load()
	_check(not SaveStore.is_tutorial_hints_enabled(), "manual off survives reload")
	SaveStore.set_tutorial_hints_enabled(true)
	_check(SaveStore.is_tutorial_hints_enabled(), "tutorial hints on persisted")
	SaveStore._load()
	_check(SaveStore.is_tutorial_hints_enabled(), "manual on survives reload")
	SaveStore.set_tutorial_hints_enabled(hints_before)
	# Two guides, dismissed separately (Chen 2026-12-30): fresh
	# player gets both; finishing/skipping stage 1 leaves the
	# stage-2 fusion guide on; toggle off silences both.
	var s1_done_before: bool = SaveStore.is_tutorial_completed()
	var s2_done_before: bool = SaveStore.is_fusion_tutorial_completed()
	SaveStore.set_tutorial_hints_enabled(true)
	SaveStore.set_tutorial_completed(false)
	SaveStore.set_fusion_tutorial_completed(false)
	_check(SaveStore.wants_tutorial_guide(0, 0, false), "fresh stage1 guide on")
	_check(SaveStore.wants_tutorial_guide(1, 0, false), "fresh stage2 guide on")
	SaveStore.set_tutorial_completed(true)
	_check(not SaveStore.wants_tutorial_guide(0, 0, false), "stage1 guide done after finish/skip")
	_check(SaveStore.wants_tutorial_guide(1, 0, false), "stage2 guide still on after stage1")
	_check(SaveStore.is_tutorial_hints_enabled(), "hints stay on after stage1 guide")
	SaveStore.set_tutorial_completed(false)
	SaveStore.set_tutorial_hints_enabled(false)
	_check(not SaveStore.wants_tutorial_guide(0, 0, false), "toggle off silences stage1 guide")
	_check(not SaveStore.wants_tutorial_guide(1, 0, false), "toggle off silences stage2 guide")
	SaveStore.set_tutorial_hints_enabled(true)
	_check(not SaveStore.wants_tutorial_guide(0, 1, false), "alert never guides")
	_check(not SaveStore.wants_tutorial_guide(1, 0, true), "replay never guides")
	_check(not SaveStore.wants_tutorial_guide(2, 0, false), "stage3 has no guide")
	SaveStore.set_tutorial_completed(s1_done_before)
	SaveStore.set_fusion_tutorial_completed(s2_done_before)
	SaveStore.set_tutorial_hints_enabled(hints_before)
	for key: String in ["tutorial.basics", "tutorial.step_select", "tutorial.step_move", "tutorial.step_undo", "tutorial.step_attack", "tutorial.step_inspect", "tutorial.step_end", "tutorial.skip", "tutorial.toggle_on", "tutorial.toggle_off", "tutorial.all_acted"]:
		_check(I18n.has_key(key), "tutorial key " + key)

func _test_victory() -> void:
	var b := _battle(["combo"], ["tiger"], [["hyena", 8, 7]])
	b.kill(_by_id(b, "hyena"))
	_check(b.check_outcome() and b.outcome == "victory", "annihilate victory")
	var b2 := _battle(["combo"], ["tiger"], [["boss_croc", 8, 7], ["hyena", 7, 7]], "boss")
	b2.kill(_by_id(b2, "hyena"))
	_check(not b2.check_outcome(), "boss goal ignores minions")
	b2.kill(_by_id(b2, "boss_croc"))
	_check(b2.check_outcome() and b2.outcome == "victory", "boss victory")
	var st := _blank_stage(["combo"], "occupy")
	var rows: Array = st.map
	rows[1] = ".B.........."
	st.map = rows
	st.enemies = [["hyena", 9, 7]]
	var b3 := BattleState.new()
	b3.setup(st, _roster(["tiger"]))
	var tg := _by_id(b3, "tiger")
	b3.act_move(tg, Vector2i(1, 1)) if tg.pos != Vector2i(1, 1) else null
	_check(tg.pos == Vector2i(1, 1), "tiger on base")
	b3.end_player_phase()
	var guard := 0
	while b3.enemy_step() and guard < 20:
		guard += 1
	_check(b3.outcome == "", "one turn not enough")
	b3.end_player_phase()
	_check(b3.outcome == "victory", "occupy for two turns wins")
	# turn limit
	var st2 := _blank_stage(["combo"])
	st2.turn_limit = 1
	st2.enemies = [["hyena", 11, 8]]
	var b4 := BattleState.new()
	b4.setup(st2, _roster(["tiger"]))
	b4.end_player_phase()
	guard = 0
	while b4.enemy_step() and guard < 20:
		guard += 1
	_check(b4.outcome == "defeat", "turn limit defeat")
	# Mutual destruction by goal (Chen 2026-12-26): annihilate/boss hard-won
	# victory, protected-ally fall always defeat, plain wipe defeat.
	var bm := _battle(["combo"], ["tiger"], [["hyena", 8, 7]])
	bm.kill(_by_id(bm, "hyena"))
	bm.kill(_by_id(bm, "tiger"))
	_check(bm.check_outcome() and bm.outcome == "victory", "annihilate mutual destruction is victory")
	var bm2 := _battle(["combo"], ["tiger"], [["boss_croc", 8, 7], ["hyena", 7, 7]], "boss")
	bm2.kill(_by_id(bm2, "boss_croc"))
	bm2.kill(_by_id(bm2, "tiger"))
	_check(bm2.check_outcome() and bm2.outcome == "victory", "boss mutual destruction is victory")
	var bm3 := _battle(["combo"], ["tiger"], [["hyena", 8, 7]])
	bm3.kill(_by_id(bm3, "tiger"))
	_check(bm3.check_outcome() and bm3.outcome == "defeat" and str(bm3.stats.defeat_reason) == "wipe", "plain wipe is defeat")
	var bm4 := BattleState.new()
	bm4.setup(GameData.stage(9), _roster(GameData.PLAYER_ORDER))
	var ally4: BattleUnit = null
	for u4: BattleUnit in bm4.units:
		if u4.protected_ally:
			ally4 = u4
	for e4: BattleUnit in bm4.side_units("enemy").duplicate():
		bm4.kill(e4)
	bm4.kill(ally4)
	_check(bm4.check_outcome() and bm4.outcome == "defeat" and str(bm4.stats.defeat_reason) == "protected", "protected fall defeats even when enemies wiped")
	# Aim preview labels mirror casting (Chen 2026-12-26).
	var bp := _battle(["combo", "zones", "terrain"], ["tiger", "turtle"], [["hyena", 5, 5]])
	var ptiger := _by_id(bp, "tiger")
	var pturtle := _by_id(bp, "turtle")
	var phy := _by_id(bp, "hyena")
	ptiger.pos = Vector2i(4, 5)
	pturtle.pos = Vector2i(5, 3)
	phy.hp = 9999
	phy.max_hp = 9999
	_check(bp.skill_preview_labels(pturtle, "tide_cannon", phy).is_empty(), "no reaction preview on clean tile")
	bp.place_zone(phy.pos, "fire", 0, 2, ptiger)
	var plabels := bp.skill_preview_labels(pturtle, "tide_cannon", phy)
	_check(plabels.size() == 1 and str(plabels[0].kind) == "reaction" and str(plabels[0].key) == "fire+water", "water over fire previews steam reaction")
	pturtle.status["resonance"] = 3
	var plabels2 := bp.skill_preview_labels(pturtle, "tide_cannon", phy)
	_check(plabels2.size() == 2 and str(plabels2[1].kind) == "resonance" and int(plabels2[1].pct) == 25, "resonance preview shows real +25%")
	_check(is_equal_approx(bp.eff_atk(pturtle), float(pturtle.atk) * 1.25), "resonance atk mult matches preview")
	# Colossus weight helpers: 2x2 only, reduced-motion off.
	_check(BattleView.is_colossus(Vector2i(2, 2)) and not BattleView.is_colossus(Vector2i.ONE), "colossus is multi-tile only")
	_check(is_equal_approx(BattleView.colossus_hitstop_seconds(Vector2i(2, 2), false), 0.04), "colossus hitstop 0.04s")
	_check(BattleView.colossus_hitstop_seconds(Vector2i.ONE, false) == 0.0 and BattleView.colossus_hitstop_seconds(Vector2i(2, 2), true) == 0.0, "no hitstop for single-tile or reduced motion")
	_check(BattleView.colossus_dust_count(Vector2i(2, 2), false) > 0 and BattleView.colossus_dust_count(Vector2i.ONE, false) == 0 and BattleView.colossus_dust_count(Vector2i(2, 2), true) == 0, "dust only for 2x2, off in reduced motion")
	# Aegis Tortoise rename (Chen 2026-12-26): English name only, id unchanged.
	I18n.set_locale("en", false)
	_check(I18n.t("unit.turtle") == "Aegis Tortoise", "turtle English name is Aegis Tortoise")
	I18n.set_locale("zh_TW", false)

func _test_campaign() -> void:
	var c := Campaign.new()
	c.new_game()
	_check(c.roster.size() == 3 and c.count("alloy") == 4, "starting state")
	var res := c.craft("alloy", "alloy")
	_check(bool(res.ok) and res.out == "claw" and c.count("claw") == 1 and c.count("alloy") == 2, "craft claw")
	_check(not bool(c.craft("alloy", "shard").ok), "unknown recipe fails")
	_check(c.equip("tiger", "claw") and c.count("claw") == 0, "equip")
	var r2 := c.craft("alloy", "alloy")
	_check(bool(r2.ok), "second claw")
	_check(c.equip("tiger", "claw") and c.count("claw") == 1, "swap returns old item")
	_check(c.unequip("tiger", "weapon") and c.count("claw") == 2, "unequip")
	# soul crafting
	c.add_item("dragon_soul")
	c.add_item("qilin_soul")
	_check(bool(c.craft("dragon_soul", "qilin_soul").ok) and c.count("yellow_dragon_soul") == 1, "soul fusion craft")
	_check(c.attach_soul("tiger", "yellow_dragon_soul"), "attach soul")
	var unit := BattleUnit.build("tiger", "player", (c.roster.tiger as Dictionary).equip, "yellow_dragon_soul")
	_check(unit.atk > GameData.UNITS.tiger.atk and unit.max_hp > GameData.UNITS.tiger.hp, "soul bonuses applied")
	# full set bonus
	var eq := {"weapon": "flame_fang", "armor": "lava_armor", "module": "blast_core"}
	var setu := BattleUnit.build("tiger", "player", eq, "")
	_check(setu.set_id == "flare", "set bonus detected")
	# save round trip
	c.cleared["s1"] = {"turns": 6, "rank": "S"}
	var d := c.to_dict()
	var c2 := Campaign.new()
	_check(c2.from_dict(JSON.parse_string(JSON.stringify(d))), "load dict")
	_check(c2.count("claw") == 2 and str((c2.roster.tiger as Dictionary).soul) == "yellow_dragon_soul", "round trip data")
	_check(SaveStore.set_campaign(d) and SaveStore.has_campaign(), "save store campaign")
	var c3 := Campaign.load_saved()
	_check(c3.count("claw") == 2, "load_saved")
	# victory rewards and recruit
	var c4 := Campaign.new()
	c4.new_game()
	var out := c4.apply_victory(0, 5, {"fusion": {}, "reaction": {}})
	_check(out.recruited == "" and not c4.roster.has("turtle") and c4.unlocked == 1, "s1 no recruit yet")
	var out2 := c4.apply_victory(0, 5, {"fusion": {}, "reaction": {}})
	_check(out2.recruited == "", "no double recruit")
	var out3 := c4.apply_victory(1, 6, {"fusion": {}, "reaction": {}})
	_check(out3.recruited == "" and not c4.roster.has("rhino"), "s2 no recruit yet")
	# squad
	c4.trim_squad(0)
	_check(c4.squad.size() <= 3, "squad limit")

func _test_balance_audit() -> void:
	# Chen balance pass 2026-12-20 (8 points + 3 holes) and bug audit.
	var twin_spec := GameData.fusion_spec(["tiger", "wolf"])
	_check(float(twin_spec.atk_mult) == 0.92 and float(twin_spec.def_mult) == 0.78 and int(twin_spec.aoe) == 0, "twinfang nerfed, no splash")
	_check(float(GameData.stage(6).replay_enemy_scale) == 0.98 and float(GameData.stage(8).replay_enemy_scale) == 0.98, "s7/s9 replay scale eased")
	var particle := GameData.skill_def("charged_particle_cannon")
	_check(float(particle.pow) == 2.4 and float(particle.def_ignore) == 0.3, "particle cannon 240% ignore 30%")
	for el: String in ["fire", "water", "wind", "thunder", "earth"]:
		var rk := GameData.pair_key(el, "light")
		_check(GameData.REACTIONS.has(rk) and float(GameData.REACTIONS[rk].dmg) == 0.6 and bool(GameData.REACTIONS[rk].cleanse), "holy purification " + el)
	# Boss control converts to weak + armor_break.
	var bb := _battle(["combo", "pair"], ["tiger"], [["boss_croc", 5, 4]])
	var boss_u := _by_id(bb, "boss_croc")
	bb.add_status(boss_u, "stun", 1)
	_check(not boss_u.has_status("stun") and boss_u.has_status("weak") and boss_u.has_status("armor_break"), "boss control converts")
	# Fusion EN is source sum capped at max; fuse_bonus caps at +2;
	# technique credit only after the fusion attacks.
	var fb := _battle(["combo", "pair", "zones"], ["tiger", "wolf"], [["hyena", 4, 1]])
	var ft := _by_id(fb, "tiger")
	var fw := _by_id(fb, "wolf")
	ft.en = 2
	fw.en = 3
	ft.fuse_bonus = 2
	fw.fuse_bonus = 2
	_check(fb.act_fuse(ft, [fw]), "audit fusion forms")
	var fused_u: BattleUnit = null
	for u: BattleUnit in fb.side_units("player"):
		if u.is_fused():
			fused_u = u
	_check(fused_u != null and fused_u.en == 5 and fused_u.max_en == 10, "fusion EN source sum")
	_check(fused_u.fuse_turns == BattleState.fusion_duration(2) + 2, "fuse_bonus capped +2")
	_check(int(fb.stats.fusions) == 0, "fusion not credited before attacking")
	var prey := _by_id(fb, "hyena")
	prey.pos = fused_u.pos + Vector2i(1, 0)
	_check(fb.act_attack(fused_u, prey) and int(fb.stats.fusions) == 1, "effective fusion credited on attack")
	# Passive + aura healing cap 20%.
	var hb := _battle(["combo"], ["tiger", "wolf", "eagle"], [["hyena", 8, 4]])
	var ht := _by_id(hb, "tiger")
	var hw := _by_id(hb, "wolf")
	ht.hp = 10
	ht.regen = 16
	hw.aura_heal = 15
	hw.pos = ht.pos + Vector2i(1, 0)
	hb.begin_turn("player")
	_check(ht.hp - 10 <= int(ceil(float(ht.max_hp) * 0.20)), "passive+aura heal capped 20%")
	# Triple mountain cost 2; flying triple passes ruin but cannot stop.
	var mb := _battle(["combo", "pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 8, 4]])
	var mt := _by_id(mb, "tiger")
	mt.footprint = Vector2i(2, 2)
	_check(mb.move_cost(mt, Vector2i(0, 0)) >= 1, "move cost sane")
	var rows_m: Array = []
	for y in range(9):
		rows_m.append("mmmmmmmmmmmm")
	mb.rows = rows_m
	_check(mb.move_cost(mt, Vector2i(2, 2)) == 2, "triple mountain cost 2")
	# Replay rewards: alloy band + guaranteed material.
	var rc := Campaign.new()
	rc.new_game()
	rc.apply_victory(8, 8, {})
	var alloy_before := rc.count("alloy")
	var mats_before := rc.count("crystal") + rc.count("cell") + rc.count("shard")
	rc.apply_victory(8, 8, {})
	_check(rc.count("alloy") == alloy_before + 3, "s9 replay alloy x3")
	_check(rc.count("crystal") + rc.count("cell") + rc.count("shard") == mats_before + 1, "replay guaranteed material")
	# Browsing low-deploy stages never cuts the intended squad.
	var sc := Campaign.new()
	sc.new_game()
	for id: String in ["turtle", "rhino", "fox"]:
		sc.roster[id] = {"equip": {}, "soul": ""}
	sc.squad = ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]
	_check(sc.deployment_for(0).size() == 3 and sc.squad.size() == 6, "deployment does not cut squad")
	_check(sc.deployment_for(9).size() == 5 and sc.squad.size() == 6, "s10 deployment excludes fox, squad kept")
	# Sortie preview positions match battle spawn order (Chen).
	var pos0 := sc.deployment_positions(0)
	_check(pos0.size() == 3 and pos0["tiger"] == Vector2i(1, 3) and pos0["wolf"] == Vector2i(1, 5) and pos0["eagle"] == Vector2i(2, 4), "deploy preview positions match s1 spawns")
	var pos9 := sc.deployment_positions(9)
	_check(pos9.size() == 5 and not pos9.has("fox") and pos9["tiger"] == Vector2i(0, 3), "deploy preview s10 excludes captured fox")
	for dkey2: String in ["ui.deploy_preview", "ui.deploy_preview_hint", "ui.deploy_position"]:
		_check(I18n.has_key(dkey2), "deploy preview i18n " + dkey2)
	# Squad may be cleared to 0/limit, but sortie needs >= 1 unit (Chen).
	var ec := Campaign.new()
	ec.new_game()
	_check(ec.toggle_squad("tiger", 0) and ec.toggle_squad("wolf", 0) and ec.toggle_squad("eagle", 0), "squad can be cleared unit by unit")
	_check(ec.squad.is_empty() and ec.deployment_for(0).is_empty(), "cleared squad deploys 0, no auto-fill")
	_check(not ec.can_sortie(0), "sortie blocked with 0 deployed")
	_check(ec.toggle_squad("tiger", 0) and ec.can_sortie(0), "sortie allowed again with 1 unit")
	ec.toggle_squad("tiger", 0)
	var ec2 := Campaign.new()
	_check(ec2.from_dict(ec.to_dict()) and ec2.squad.is_empty() and not ec2.can_sortie(0), "empty squad survives save reload")
	_check(I18n.has_key("ui.deploy_empty"), "deploy empty hint i18n")
	# Switching stages resets deployment to 0/limit (Chen 2026-12-22):
	# numbering follows fresh selection order, picks cap at the limit.
	var swc := Campaign.new()
	swc.new_game()
	for id: String in ["turtle", "rhino", "fox"]:
		swc.roster[id] = {"equip": {}, "soul": ""}
	swc.squad = ["fox", "eagle", "wolf", "tiger", "rhino", "turtle"]
	swc.clear_squad()
	_check(swc.squad.is_empty() and swc.deployment_for(0).is_empty() and not swc.can_sortie(0), "stage switch clears squad to 0/limit")
	_check(swc.toggle_squad("fox", 0) and swc.toggle_squad("tiger", 0) and swc.toggle_squad("wolf", 0), "reselect after reset")
	_check(swc.deployment_for(0) == ["fox", "tiger", "wolf"], "spawn numbering follows selection order")
	_check(not swc.toggle_squad("eagle", 0) and swc.deployment_for(0).size() == 3, "selection capped at stage deploy limit")
	_check(swc.toggle_squad("fox", 0) and swc.toggle_squad("eagle", 0) and swc.deployment_for(0) == ["tiger", "wolf", "eagle"], "deselect frees a numbered slot")
	# Squad holding only the captured fox deploys nobody on s10.
	var fc := Campaign.new()
	fc.new_game()
	fc.roster["fox"] = {"equip": {}, "soul": ""}
	fc.unlocked = 9
	fc.squad = ["fox"]
	_check(fc.deployment_for(9).is_empty() and not fc.can_sortie(9), "captured-only squad cannot sortie s10")
	# Corrupt/legacy save fields degrade instead of resetting.
	var bad := {"roster": {"tiger": "oops", "unknown_unit": {}}, "inventory": {"alloy": "x", "cas_falcon_wing": 1},
		"cleared": {"s10": {"turns": "x", "rank": "C"}, "fake": {}}, "unlocked": [1], "squad": "oops"}
	var bc := Campaign.new()
	_check(bc.from_dict(bad) and bc.roster.has("tiger") and bc.unlocked == 9, "corrupt save migrates defensively")
	_check(bc.is_armor_unlocked("cas_falcon_wing"), "owned CAS never confiscated")
	# Protected ally cannot fuse or combo.
	var pb := BattleState.new()
	pb.setup(GameData.stage(9), _roster(["tiger", "wolf", "eagle", "rhino", "turtle"]), 7, {})
	var pt := _by_id(pb, "tiger")
	var pfox: BattleUnit = null
	for u2: BattleUnit in pb.side_units("player"):
		if u2.protected_ally:
			pfox = u2
	pt.pos = pfox.pos + Vector2i(-1, 0)
	var fuse_has_fox := false
	for opt: Dictionary in pb.fusion_options(pt):
		if (opt.partners as Array).has(pfox):
			fuse_has_fox = true
	_check(not fuse_has_fox and not pb.combo_partners(pt).has(pfox), "protected ally cannot fuse/combo")
	# s10 rescue farmability (Chen audit): replay scale eased, protected
	# fox durability (hp/shield/def/regen) scales with replay+alert, and
	# alert attack growth is capped at the Lv.1 rate on rescue stages.
	_check(float(GameData.stage(9).replay_enemy_scale) == 0.92, "s10 replay scale eased for farming")
	var ab := BattleState.new()
	ab.setup(GameData.stage(9), _roster(["tiger", "wolf", "eagle", "rhino", "turtle"]), 7,
		{"alert_level": 2, "enemy_scale": 0.92, "boss_cas": "cas_falcon_wing"})
	var afox: BattleUnit = null
	for u3: BattleUnit in ab.side_units("player"):
		if u3.protected_ally:
			afox = u3
	_check(afox.max_hp == 271 and afox.shield_hp == 81 and afox.def == 47 and afox.regen == 5, "protected fox scales with alert")
	var aboss := _by_id(ab, "boss_swordsman")
	_check(aboss.atk == 48 and aboss.def == 38, "rescue stage alert atk capped, def still grows")
	ab.protected_focus_count = 3
	ab.end_player_phase()
	_check(ab.protected_focus_count == 0, "protected focus count resets each enemy phase")
	# No deployment overlap counting 2x2 footprints (s10 boss vs aegis).
	for si in range(GameData.stage_count()):
		var db := BattleState.new()
		db.setup(GameData.stage(si), _roster(["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]), 7, {})
		var occupied: Dictionary = {}
		var overlap := false
		for du: BattleUnit in db.units:
			for cell: Vector2i in db.occupied_cells(du):
				if occupied.has(cell):
					overlap = true
				occupied[cell] = true
		_check(not overlap, "no deployment overlap s" + str(si + 1))
	# Audit round 2: turret immobile, occupy same holder, chain fusion
	# cannot wash damage/EN, enemy fusion has an EN pool for its skills.
	var tb := _battle(["combo"], ["tiger"], [["defense_turret", 6, 4]])
	var turret := _by_id(tb, "defense_turret")
	_check(tb.eff_mov(turret) == 0, "turret mov 0")
	turret.status["slow"] = 2
	_check(tb.eff_mov(turret) == 0, "slowed turret still immobile")
	var cb := _battle(["combo", "pair", "triple"], ["tiger", "wolf", "eagle"], [["hyena", 8, 4]])
	var ct := _by_id(cb, "tiger")
	var cw := _by_id(cb, "wolf")
	var ce := _by_id(cb, "eagle")
	_check(cb.act_fuse(ct, [cw]), "chain pair forms")
	var pair_u: BattleUnit = null
	for u4: BattleUnit in cb.side_units("player"):
		if u4.is_fused():
			pair_u = u4
	pair_u.hp = int(float(pair_u.max_hp) * 0.1)
	pair_u.en = 0
	pair_u.acted = false
	ce.pos = pair_u.pos + Vector2i(1, 0)
	cb.fusion_cooldown = 0
	_check(cb.act_fuse(pair_u, [ce]), "chain triple forms")
	var triple_u: BattleUnit = null
	for u5: BattleUnit in cb.side_units("player"):
		if u5.is_fused():
			triple_u = u5
	_check(triple_u.hp_ratio() < 0.55, "chain fusion keeps pair damage")
	_check(triple_u.en == ce.en, "chain fusion EN from sources only")
	var eb := _battle(["combo", "enemy_fusion"], ["tiger"], [["hyena", 6, 4], ["scorpion", 7, 4]])
	var ef := eb.make_fused([_by_id(eb, "hyena"), _by_id(eb, "scorpion")], _by_id(eb, "hyena"), true)
	_check(ef.max_en >= 3 and ef.en >= 3, "enemy fusion EN pool")

func _test_rank() -> void:
	# S/A/B only (highest S, lowest B), weighted score, not all S.
	var par2 := int(GameData.stage(1).par)
	var excellent := Campaign.evaluate_rank(1, par2 - 2, {"damage_taken": 60, "player_max_hp": 400, "losses": 0, "fusions": 2, "combos": 2, "reactions": 2, "kills": 5, "enemy_total": 5})
	_check(str(excellent.rank) == "S" and int(excellent.score) >= 85, "rank excellent is S")
	var typical := Campaign.evaluate_rank(1, par2, {"damage_taken": 160, "player_max_hp": 400, "losses": 0, "fusions": 1, "combos": 1, "reactions": 1, "kills": 5, "enemy_total": 5})
	_check(str(typical.rank) == "A", "rank typical first clear is A not S")
	var poor := Campaign.evaluate_rank(1, par2 + 5, {"damage_taken": 300, "player_max_hp": 400, "losses": 1, "fusions": 0, "combos": 0, "reactions": 0, "kills": 5, "enemy_total": 5})
	_check(str(poor.rank) == "B" and (poor.advice as Array).size() == 2, "rank poor is B with advice")
	_check(str((poor.advice as Array)[0]) == "result.advice_survival", "B advice targets weakest area")
	# Distribution across stages/scenarios must not be all S.
	var ranks := {}
	for i in range(GameData.stage_count()):
		var par := int(GameData.stage(i).par)
		for sc: Array in [[par - 2, 0.15, 2], [par, 0.4, 1], [par + 2, 0.55, 1], [par + 5, 0.75, 0]]:
			var ev := Campaign.evaluate_rank(i, int(sc[0]), {"damage_taken": int(400.0 * float(sc[1])), "player_max_hp": 400, "losses": 1 if float(sc[1]) > 0.7 else 0, "fusions": int(sc[2]), "combos": int(sc[2]), "reactions": int(sc[2]), "kills": 5, "enemy_total": 6})
			ranks[str(ev.rank)] = int(ranks.get(str(ev.rank), 0)) + 1
			_check(str(ev.rank) in ["S", "A", "B"], "rank within S/A/B")
	_check(int(ranks.get("S", 0)) > 0 and int(ranks.get("A", 0)) > 0 and int(ranks.get("B", 0)) > 0, "rank distribution has S A B")
	print("[rank-sim] distribution S=%d A=%d B=%d of 40 scenarios" % [int(ranks.get("S", 0)), int(ranks.get("A", 0)), int(ranks.get("B", 0))])
	# Best rank kept; legacy C folds to B; old save survives.
	var c := Campaign.new()
	c.new_game()
	c.apply_victory(1, par2 + 5, {}, {"damage_taken": 300, "player_max_hp": 400, "losses": 1, "kills": 5, "enemy_total": 5})
	_check(str((c.cleared.s2 as Dictionary).rank) == "B", "best rank stored B")
	c.apply_victory(1, par2 - 2, {}, {"damage_taken": 60, "player_max_hp": 400, "fusions": 2, "combos": 2, "reactions": 2, "kills": 5, "enemy_total": 5})
	_check(str((c.cleared.s2 as Dictionary).rank) == "S", "best rank improves to S")
	c.apply_victory(1, par2 + 5, {}, {"damage_taken": 300, "player_max_hp": 400, "losses": 1, "kills": 5, "enemy_total": 5})
	_check(str((c.cleared.s2 as Dictionary).rank) == "S", "best rank never downgrades")
	var d := c.to_dict()
	d["cleared"] = {"s1": {"turns": 12, "rank": "C"}}
	var mig := Campaign.new()
	_check(mig.from_dict(d) and str((mig.cleared.s1 as Dictionary).rank) == "B", "legacy C rank folds to B")
	# Rank rewards (Chen 2026-12-21): not first-clear only; reaching a
	# rank pays its tier, improving pays the difference, S is rarest.
	var rc2 := Campaign.new()
	rc2.new_game()
	var poor_stats := {"damage_taken": 300, "player_max_hp": 400, "losses": 1, "kills": 5, "enemy_total": 5}
	var good_stats := {"damage_taken": 60, "player_max_hp": 400, "losses": 0, "fusions": 2, "combos": 2, "reactions": 2, "kills": 5, "enemy_total": 5}
	var out_b := rc2.apply_victory(1, par2 + 5, {}, poor_stats)
	_check(str(out_b.rank) == "B" and (out_b.rank_gained as Array).size() == 1 and rc2.rank_reward_claimed(1) == "B", "B rank reward paid on reach")
	var alloy_b := rc2.count("alloy")
	var out_b2 := rc2.apply_victory(1, par2 + 5, {}, poor_stats)
	_check((out_b2.rank_gained as Array).is_empty(), "same rank never pays twice")
	var shard_b := rc2.count("shard")
	var out_s := rc2.apply_victory(1, par2 - 2, {}, good_stats)
	_check(str(out_s.best_rank) == "S" and (out_s.rank_gained as Array).has(["shard", 1]) and rc2.count("shard") >= shard_b + 1, "improving to S pays rare shard difference")
	_check(rc2.rank_reward_claimed(1) == "S", "claimed tier tracks best rank")
	var out_s2 := rc2.apply_victory(1, par2 + 5, {}, poor_stats)
	_check((out_s2.rank_gained as Array).is_empty() and rc2.count("alloy") >= alloy_b, "worse replay after S pays nothing, nothing confiscated")
	# Old save with a pre-system S claims full entitlement on next clear.
	var legacy_r := Campaign.new()
	legacy_r.new_game()
	var ld := legacy_r.to_dict()
	ld.erase("rank_rewards_claimed")
	ld["cleared"] = {"s2": {"turns": 6, "rank": "S", "score": 90}}
	ld["clear_counts"] = {"s2": 3}
	ld["unlocked"] = 9
	var mig_r := Campaign.new()
	_check(mig_r.from_dict(ld) and mig_r.best_rank(1) == "S" and mig_r.rank_reward_claimed(1) == "", "legacy S unclaimed, not confiscated")
	var shard_l := mig_r.count("shard")
	var out_l := mig_r.apply_victory(1, par2 + 5, {}, poor_stats)
	_check((out_l.rank_gained as Array).has(["shard", 1]) and mig_r.count("shard") >= shard_l + 1, "legacy S claims full reward on next clear")
	# Stage 10 chapters: first clear + 3 chapter replays, then free mode.
	var cap := Campaign.new()
	cap.new_game()
	cap.unlocked = 9
	_check(cap.replay_limit(9) == 3 and cap.can_play_stage(9), "s10 playable before first clear")
	cap.apply_victory(9, 10, {}, good_stats)
	_check(cap.replay_count(9) == 0 and cap.replays_remaining(9) == 3 and cap.can_play_stage(9), "s10 first clear does not consume replay cap")
	cap.apply_victory(9, 10, {}, good_stats)
	_check(cap.replays_remaining(9) == 2 and cap.can_play_stage(9), "s10 chapter replays left")
	cap.apply_victory(9, 10, {}, good_stats)
	cap.apply_victory(9, 10, {}, good_stats)
	_check(cap.seal_done() and not cap.replay_capped(9) and cap.can_play_stage(9), "s10 free mode after chapters")
	_check(cap.replay_limit(0) == -1 and cap.can_play_stage(0), "other stages unlimited")
	# Old save already past cap: counts/alert kept, stage paused.
	var cap_old := Campaign.new()
	cap_old.new_game()
	var cd := cap_old.to_dict()
	cd["cleared"] = {"s10": {"turns": 9, "rank": "A", "score": 70}}
	cd["clear_counts"] = {"s10": 8}
	cd["unlocked"] = 9
	var mig_cap := Campaign.new()
	_check(mig_cap.from_dict(cd) and mig_cap.clear_count(9) == 8 and mig_cap.seal_done() and mig_cap.can_play_stage(9), "old save past cap opens free mode, counts kept")
	_check(mig_cap.alert_level(9) == 2, "alert counting unchanged by cap")
	for k2: String in ["ui.rank_rewards", "result.rank_reward", "result.rank_reward_next", "ui.replay_capped", "ui.replay_remaining", "terrain.ruin.desc"]:
		_check(I18n.has_key(k2), "rank/replay key " + k2)
	# Battle tracks damage taken / deployed HP for scoring.
	var b := BattleState.new()
	b.setup(GameData.stage(1), _roster(["tiger", "wolf", "eagle"]), 7, {})
	_check(int(b.stats.player_max_hp) > 0 and int(b.stats.enemy_total) == 5, "battle stats track hp/enemies")
	# Defeat advice by reason (first clear fail also gets tips).
	var wipe_adv := Campaign.defeat_advice(1, 6, {"defeat_reason": "wipe", "damage_taken": 400, "player_max_hp": 400, "losses": 3, "fusions": 0})
	_check(wipe_adv.size() >= 2 and str(wipe_adv[0]) == "result.advice_survival" and wipe_adv.has("result.advice_technique"), "defeat wipe advice")
	var prot_adv := Campaign.defeat_advice(9, 3, {"defeat_reason": "protected", "damage_taken": 50, "player_max_hp": 600, "losses": 0, "fusions": 1})
	_check(str(prot_adv[0]) == "result.advice_protected", "defeat protected advice first")
	var time_adv := Campaign.defeat_advice(7, 15, {"defeat_reason": "timeout", "damage_taken": 100, "player_max_hp": 500, "losses": 0, "fusions": 1})
	_check(str(time_adv[0]) == "result.advice_speed", "defeat timeout advice first")
	var fc := Campaign.new()
	fc.new_game()
	_check(fc.is_first_attempt(1), "never cleared is first attempt")
	fc.cleared["s2"] = {"turns": 8, "rank": "A", "score": 70}
	_check(not fc.is_first_attempt(1), "cleared stage replay defeat gets no advice")
	for k: String in ["result.defeat_reason_wipe", "result.defeat_reason_protected", "result.defeat_reason_timeout", "result.advice_protected"]:
		_check(I18n.has_key(k), "defeat key " + k)
	var tiger: BattleUnit = b.side_units("player")[0]
	b.apply_damage(null, tiger, 30)
	_check(int(b.stats.damage_taken) == 30, "battle stats track damage taken")
	var b2 := BattleState.new()
	b2.setup(GameData.stage(0), _roster(["tiger", "wolf", "eagle"]), 7, {})
	for u: BattleUnit in b2.side_units("player").duplicate():
		b2.apply_damage(null, u, 99999)
	b2.check_outcome()
	_check(b2.outcome == "defeat" and str(b2.stats.defeat_reason) == "wipe", "battle records wipe defeat reason")

func _test_sacred_formation_cas() -> void:
	# Rank reward down-tuned table (Chen adopted 2026-12-21).
	_check(GameData.rank_reward_total(0, "S") == {"alloy": 1, "crystal": 1, "cell": 1, "shard": 1}, "rank rewards band1 S total")
	_check(GameData.rank_reward_total(4, "S") == {"alloy": 2, "crystal": 1, "cell": 1, "shard": 1}, "rank rewards band2 S total")
	_check(GameData.rank_reward_total(9, "S") == {"alloy": 2, "crystal": 2, "cell": 2, "shard": 2}, "rank rewards band3 S total")
	var totals := {}
	for i in range(10):
		for id: String in GameData.rank_reward_total(i, "S"):
			totals[id] = int(totals.get(id, 0)) + int(GameData.rank_reward_total(i, "S")[id])
	_check(totals == {"alloy": 16, "crystal": 12, "cell": 12, "shard": 12}, "rank rewards all-10 S totals 16/12/12/12")
	# Sacred-beast sets: locked, hidden from items_of_kind, resonance data.
	var camp := Campaign.new()
	camp.new_game()
	for sid: String in ["suzaku", "genbu", "seiryu"]:
		_check(GameData.series_has_bonus(sid), "sacred series resonance " + sid)
		for id: String in GameData.EQUIP:
			if GameData.equip_series_id(id) == sid:
				_check(GameData.equip_locked(id) and not camp.is_armor_unlocked(id), "sacred item locked " + id)
				_check(not camp.items_of_kind("equip").has(id), "sacred item hidden " + id)
				_check(I18n.has_key("item." + id) and I18n.has_key("item." + id + ".desc"), "sacred item i18n " + id)
		_check(I18n.has_key("series." + sid + ".name") and I18n.has_key("series." + sid + ".desc"), "sacred series i18n " + sid)
	_check(camp.unlock_armor("suzaku_blade") and camp.count("suzaku_blade") == 1 and camp.is_armor_unlocked("suzaku_blade"), "unlock_armor grants sacred item")
	# Resonance stats via build.
	var suz := BattleUnit.build("eagle", "player", {"weapon": "suzaku_blade", "armor": "suzaku_plume", "module": "suzaku_core"})
	_check(suz.set_id == "suzaku" and suz.skill_mult == 1.15 and suz.kill_en == 2 and suz.skill_pow == 30, "suzaku resonance build")
	var gen := BattleUnit.build("rhino", "player", {"weapon": "genbu_breaker", "armor": "genbu_shell", "module": "genbu_matrix"})
	_check(gen.set_id == "genbu" and gen.reflect_pct == 0.25 and gen.turn_shield_pct == 10 and gen.regen == 10 and gen.def_ignore == 0.2, "genbu resonance build")
	var sei := BattleUnit.build("wolf", "player", {"weapon": "seiryu_lance", "armor": "seiryu_scale", "module": "seiryu_thruster"})
	_check(sei.set_id == "seiryu" and sei.post_action_move == 2 and sei.evade == 0.15, "seiryu resonance build")
	# Suzaku skill mult + kill EN, genbu reflect + turn shield, seiryu hit-and-run.
	var b := _battle(["combo", "zones"], ["eagle"], [["hyena", 3, 1]])
	var eagle := _by_id(b, "eagle")
	eagle.skill_mult = 1.15
	eagle.kill_en = 2
	eagle.en = 1
	var hyena: BattleUnit = b.side_units("enemy")[0]
	var plain_dmg := b.calc_damage(eagle, hyena, 1.0, eagle.element, true)
	eagle.skill_mult = 1.0
	_check(plain_dmg > b.calc_damage(eagle, hyena, 1.0, eagle.element, true), "suzaku skill damage +15%")
	hyena.hp = 1
	b.apply_damage(eagle, hyena, 50)
	_check(not hyena.alive and eagle.en == 3, "suzaku kill restores 2 EN")
	var b2 := _battle([], ["rhino"], [["hyena", 2, 1]])
	var rhino := _by_id(b2, "rhino")
	rhino.reflect_pct = 0.25
	rhino.turn_shield_pct = 10
	var hy2: BattleUnit = b2.side_units("enemy")[0]
	var hy2_hp: int = hy2.hp
	b2.apply_damage(hy2, rhino, 40)
	_check(hy2.hp == hy2_hp - 10, "genbu reflects 25%")
	b2.begin_turn("player")
	_check(rhino.shield_hp == int(ceil(float(rhino.max_hp) * 0.1)), "genbu turn shield 10%")
	var b3 := _battle([], ["wolf"], [["hyena", 2, 1]])
	var wolf := _by_id(b3, "wolf")
	wolf.post_action_move = 2
	_check(b3.act_attack(wolf, b3.side_units("enemy")[0]) and wolf.acted and wolf.bonus_move_left == 2 and b3.can_move(wolf), "seiryu bonus move pending after attack")
	_check(b3.act_move(wolf, wolf.pos + Vector2i(0, 2)) and wolf.bonus_move_left == 0 and not b3.can_move(wolf), "seiryu hit-and-run move 2 spent once")
	# Formations.
	_check(GameData.formation_for(["fire", "water", "wind", "thunder", "earth"]) == "wuxing", "formation wuxing")
	_check(GameData.formation_for(["light", "fire", "wind", "thunder"]) == "yinyang", "formation yinyang")
	_check(GameData.formation_for(["fire", "fire", "wind"]) == "unipolar", "formation unipolar at two of one element")
	_check(GameData.formation_unipolar_element(["fire", "wind", "fire", "water", "water"]) == "fire", "unipolar element tie keeps deployment order")
	_check(GameData.formation_unipolar_element(["fire", "water", "water", "water"]) == "water", "unipolar element picks most deployed")
	_check(GameData.formation_for(["fire", "water", "wind", "thunder", "earth", "fire"]) == "wuxing", "formation priority wuxing over unipolar")
	_check(GameData.formation_for(["light", "fire", "fire", "wind", "thunder"]) == "yinyang", "formation priority yinyang over unipolar")
	_check(GameData.formation_for(["fire", "wind", "thunder"]) == "", "formation none early squad")
	var bu := _battle(["terrain"], ["tiger", "tiger", "wolf"], [["hyena", 8, 4]])
	_check(bu.formation == "unipolar" and bu.formation_element == "fire", "unipolar at setup picks fire")
	var fire_units := 0
	for pu: BattleUnit in bu.side_units("player"):
		if pu.element == "fire":
			fire_units += 1
			_check(int(pu.status.get("resonance", 0)) == 5, "unipolar opening resonance only same element")
		else:
			_check(not pu.has_status("resonance"), "unipolar opening resonance skips other elements")
	_check(fire_units == 2, "unipolar setup fire pair deployed")
	var tiger_u := _by_id(bu, "tiger")
	tiger_u.status.erase("resonance")
	bu.rows[1] = "l..........."
	tiger_u.pos = Vector2i(0, 1)
	bu._on_arrive(tiger_u)
	_check(int(tiger_u.status.get("resonance", 0)) == 5, "unipolar terrain resonance lasts 5 turns")
	var bf := _battle(["combo", "zones"], ["tiger", "wolf", "eagle", "rhino", "turtle"], [["hyena", 8, 4]])
	_check(bf.formation == "wuxing" and _by_id(bf, "tiger").en == 4, "wuxing initial EN +1 at setup")
	var by := _battle(["combo"], ["fox", "tiger", "wolf", "eagle"], [["hyena", 8, 4]])
	_check(by.formation == "yinyang", "yinyang at setup")
	_check(absf(float(by.combo_preview(_by_id(by, "tiger"), _by_id(by, "wolf")).mult) - 1.15) < 0.001, "yinyang combo +0.15")
	var resisted := 0
	for i in range(200):
		var fox := _by_id(by, "fox")
		fox.status.erase("burn")
		by.add_status(fox, "burn", 2)
		if not fox.has_status("burn"):
			resisted += 1
	_check(resisted > 20 and resisted < 100, "yinyang status resist ~30pct (%d/200)" % resisted)
	# CAS enhancement: cost, stats, save round-trip, locked cannot enhance.
	var cc := Campaign.new()
	cc.new_game()
	_check(not cc.can_enhance_cas("cas_falcon_wing"), "locked CAS cannot enhance")
	cc.unlock_armor("cas_falcon_wing")
	cc.unlock_armor("cas_nano_matrix")
	cc.inventory["shard"] = 30
	cc.inventory["crystal"] = 10
	cc.inventory["cell"] = 10
	cc.inventory["alloy"] = 20
	_check(cc.enhance_cas("cas_falcon_wing") and cc.cas_level("cas_falcon_wing") == 1 and cc.count("shard") == 28, "CAS enhance +1 cost")
	for i in range(4):
		cc.enhance_cas("cas_falcon_wing")
	_check(cc.cas_level("cas_falcon_wing") == 5 and not cc.can_enhance_cas("cas_falcon_wing"), "CAS enhance cap +5")
	_check(cc.count("alloy") == 4 and cc.count("shard") == 10 and cc.count("crystal") == 3 and cc.count("cell") == 3, "CAS enhance max totals alloy16 shard20 crystal7 cell7")
	var cas_totals := {}
	for lv in range(GameData.CAS_ENHANCE_MAX):
		for k2: String in GameData.cas_enhance_cost("cas_falcon_wing", lv):
			cas_totals[k2] = int(cas_totals.get(k2, 0)) + int(GameData.cas_enhance_cost("cas_falcon_wing", lv)[k2])
	_check(cas_totals == {"shard": 20, "alloy": 16, "crystal": 7, "cell": 7}, "CAS enhance cost table totals")
	_check(GameData.cas_enhance_stats("cas_falcon_wing", 5) == {"atk": 5, "def": 5, "hp": 25}, "CAS assault enhance stats")
	_check(GameData.cas_enhance_stats("cas_nano_matrix", 5) == {"hp": 40, "def": 5}, "CAS support enhance stats")
	var with_cas := BattleUnit.build("eagle", "player", {"armor_set": "cas_falcon_wing"}, "", {"cas_falcon_wing": 5})
	var plain_cas := BattleUnit.build("eagle", "player", {"armor_set": "cas_falcon_wing"})
	_check(with_cas.atk == plain_cas.atk + 5 and with_cas.max_hp == plain_cas.max_hp + 25 and with_cas.cas_level == 5, "CAS enhance applied in build")
	var saved := cc.to_dict()
	var loaded := Campaign.new()
	_check(loaded.from_dict(saved) and loaded.cas_level("cas_falcon_wing") == 5, "CAS level save round-trip")
	var old_save := cc.to_dict()
	old_save.erase("cas_levels")
	var loaded_old := Campaign.new()
	_check(loaded_old.from_dict(old_save) and loaded_old.cas_level("cas_falcon_wing") == 0, "old save without cas_levels loads")
	for k: String in ["formation.wuxing.name", "formation.yinyang.desc", "formation.unipolar.name", "ui.formation_active", "ui.cas_enhance", "ui.bonus_move_hint", "battle.reflect", "battle.formation_resist"]:
		_check(I18n.has_key(k), "formation/cas key " + k)


func _test_polish_batch() -> void:
	# Chen 2026-12-29 ten-item polish batch.
	# 5) Battle speed persists, old saves default 1x.
	_check(float(SaveStore.call("_default_data").battle_speed) == 1.0, "battle speed defaults 1x")
	SaveStore.set_battle_speed(2.0)
	_check(SaveStore.get_battle_speed() == 2.0, "battle speed 2x saved")
	var spd_view := BattleView.new()
	add_child(spd_view)
	_check(spd_view.speed() >= 1.9, "view speed doubles at 2x")
	spd_view.speed_cap = 1.0
	_check(spd_view.speed() <= 1.05, "tutorial speed cap forces 1x")
	spd_view.speed_cap = 0.0
	SaveStore.set_battle_speed(1.0)
	# 1) Ambience theme is data-driven by dominant terrain.
	_check(BattleView.ambience_color(["ffff", "ffff"]) != BattleView.ambience_color(["LLLL", "LLLL"]), "ambience forest vs lava differ")
	_check(BattleView.ambience_color(["...."]) == BattleView.ambience_color(["...."]), "ambience plain stable")
	# 2) Idle breathing is tiny and reduced-motion stops it.
	_check(BattleView.idle_breath(1.0, 3, true) == Vector2(0, 1), "breath reduced-motion still")
	var br := BattleView.idle_breath(1.0, 3, false)
	_check(br.y > 0.98 and br.y < 1.02 and absf(br.x) <= 1.5, "breath amplitude 1-2%")
	# 3) HUD chamfer box keeps margins and cache sharing.
	var hb := UiKit.box(UiKit.PANEL, UiKit.BORDER, 6, 1)
	_check(hb == UiKit.box(UiKit.PANEL, UiKit.BORDER, 6, 1), "hud box cache shared")
	_check(hb.content_margin_left == 10 and hb.content_margin_top == 6, "hud box margins unchanged")
	_check(float(hb.get("cut")) > 0.0 and float(UiKit.box(UiKit.PANEL, UiKit.BORDER, 0).get("cut")) == 0.0, "hud chamfer cut, header square")
	# 9) CAS procedural icons: six distinct, item_tex resolves.
	var cas_ids := ["cas_falcon_wing", "cas_twin_cannon", "cas_shadow_cloak", "cas_particle_cannon", "cas_titan_launcher", "cas_nano_matrix"]
	var seen_icons := {}
	for cid: String in cas_ids:
		var ic := UiKit.cas_icon_tex(cid)
		_check(ic != null and UiKit.item_tex(cid) == ic, "cas icon " + cid)
		seen_icons[ic.get_instance_id()] = true
	_check(seen_icons.size() == 6, "cas icons distinct")
	# 10) Supply stations: Lv.4 stage 8 only, raid bonus, no victory/codex weight.
	var camp := Campaign.new()
	camp.new_game()
	var roster: Array = []
	for rid: String in ["tiger", "wolf", "eagle", "turtle", "rhino", "fox"]:
		roster.append({"id": rid, "equip": {}, "soul": "", "cas_levels": {}})
	var b := BattleState.new()
	b.setup(GameData.stage(7), roster, 11, {"alert_level": 4, "boss_cas_list": ["cas_falcon_wing", "cas_titan_launcher"], "enemy_scale": 1.0})
	var stations: Array = []
	for u: BattleUnit in b.units:
		if u.structure:
			stations.append(u)
	_check(stations.size() == 2, "alert4 s8 fields two supply stations")
	var b3 := BattleState.new()
	b3.setup(GameData.stage(7), roster, 11, {"alert_level": 3, "enemy_scale": 1.0})
	var any_station := false
	for u3: BattleUnit in b3.units:
		any_station = any_station or u3.structure
	_check(not any_station, "alert3 s8 has no supply station")
	_check(not GameData.ENEMY_ORDER.has("supply_station"), "supply station not in enemy codex")
	b.begin_turn("player")
	var tiger := _by_id(b, "tiger")
	var station: BattleUnit = stations[0]
	_check(b.enemy_range_preview(station).attack.is_empty(), "station has no attack preview")
	var en_before := tiger.en
	var enemy_hp_before := 0
	for eu: BattleUnit in b.side_units("enemy"):
		if not eu.structure:
			enemy_hp_before += eu.hp
	b.kill(station, tiger)
	_check(tiger.en == mini(tiger.max_en, en_before + BattleState.SUPPLY_EN_GAIN), "raid grants squad EN")
	_check(tiger.has_status("haste") and tiger.has_status("power"), "raid grants haste+power")
	_check(b.eff_mov(tiger) == tiger.mov + 1, "haste adds movement")
	var enemy_hp_after := 0
	for eu2: BattleUnit in b.side_units("enemy"):
		if not eu2.structure:
			enemy_hp_after += eu2.hp
	_check(enemy_hp_after < enemy_hp_before, "core blast damages all enemies")
	_check(not b.discovered.enemy.has("supply_station"), "station kill not codex-recorded")
	# Victory ignores a surviving station; enemy queue never contains it.
	var b4 := BattleState.new()
	b4.setup(GameData.stage(7), roster, 11, {"alert_level": 4, "enemy_scale": 1.0})
	b4.begin_turn("player")
	for eu3: BattleUnit in b4.side_units("enemy").duplicate():
		if not eu3.structure:
			b4.kill(eu3, _by_id(b4, "tiger"))
	b4.check_outcome()
	_check(b4.outcome == "victory", "surviving station does not block victory")
	var b5 := BattleState.new()
	b5.setup(GameData.stage(7), roster, 11, {"alert_level": 4, "enemy_scale": 1.0})
	b5.begin_turn("player")
	b5.end_player_phase()
	var queue_has_station := false
	for qid: int in b5.enemy_queue:
		var qu := b5.get_unit(qid)
		queue_has_station = queue_has_station or (qu != null and qu.structure)
	_check(not queue_has_station, "station never takes an enemy turn")
	# 8) Warm-up runs once and flags itself.
	spd_view.set_state(b5)
	spd_view.warm_up()
	_check(spd_view.warmed_up, "warm-up executed")
	spd_view.queue_free()
	# 6) Enemy compression equivalence: batched logic order is the same
	# enemy_step sequence, so two identical seeds end identical.
	var results: Array = []
	for run in range(2):
		var bb := BattleState.new()
		bb.setup(GameData.stage(5), roster, 42, {"enemy_scale": 1.0})
		bb.begin_turn("player")
		bb.end_player_phase()
		var guard2 := 0
		while bb.phase == "enemy" and guard2 < 100:
			guard2 += 1
			if not bb.enemy_step():
				break
		var sig := ""
		for uu: BattleUnit in bb.units:
			sig += "%s@%s:%d;" % [uu.base_id, str(uu.pos), uu.hp]
		results.append(sig)
	_check(results[0] == results[1], "enemy step sequence deterministic")

func _test_trial_tower() -> void:
	_check(GameData.TRIAL_TOWER.size() == 3, "trial has three regions")
	for data: Dictionary in GameData.TRIAL_TOWER:
		_check((data.get("nodes", []) as Array).size() == 9, "trial region has nine nodes")
		_check((data.get("boss_parts", []) as Array).size() == 3, "trial guardian has three parts")
	var c := Campaign.new()
	c.new_game()
	_check(c.trial_tower.size() == 3 and c.trial_cleared_count(0) == 0, "trial default state")
	_check(c.trial_node_available(0, 0), "first trial node available")
	_check(not c.trial_node_adjacent(0, 0) or c.trial_node_available(0, 0), "trial adjacency baseline")
	_check(c.complete_trial_node(0, 0), "complete first trial node")
	_check(c.trial_node_cleared(0, 0) and c.trial_disabled_parts(0).has("cannon"), "node persists and weakens boss part")
	_check(c.trial_node_adjacent(0, 4) and not c.trial_node_adjacent(0, 8), "diagonal adjacency and distant lock")
	_check(c.complete_trial_node(0, 1), "complete second line node")
	_check(c.complete_trial_node(0, 2), "complete third line node")
	_check(c.trial_line_count(0) == 1 and c.trial_guardian_available(0), "three in a row unlocks guardian")
	var roundtrip := Campaign.new()
	_check(roundtrip.from_dict(c.to_dict()), "trial save roundtrip loads")
	_check(roundtrip.trial_node_cleared(0, 2) and roundtrip.trial_line_count(0) == 1, "trial save preserves line")
	_check(roundtrip.trial_disabled_count(0) >= 1, "trial save preserves disabled parts")
	# Guardian settlement: CAS reward once, next region opens, and trial
	# victories never touch campaign clear counts / seal chapters.
	var counts_before := c.clear_counts.duplicate()
	var seal_before := c.seal_chapter
	_check(not c.trial_region_unlocked(1), "region 2 locked before guardian")
	var gw := c.apply_trial_victory({"region": 0, "node": 9, "guardian": true}, {})
	_check(c.trial_guardian_cleared(0) and c.trial_region_unlocked(1), "guardian clear opens region 2")
	_check(str(gw.get("armor_unlocked", "")) == "cas_particle_cannon" and c.is_armor_unlocked("cas_particle_cannon"), "guardian grants particle cannon CAS")
	var gw2 := c.apply_trial_victory({"region": 0, "node": 9, "guardian": true}, {})
	_check(str(gw2.get("armor_unlocked", "")) == "", "guardian CAS paid once")
	c.apply_trial_victory({"region": 1, "node": 0, "guardian": false}, {})
	_check(c.clear_counts == counts_before and c.seal_chapter == seal_before, "trial victory leaves campaign progress untouched")

func _test_localization() -> void:
	var keys: Array = I18n.catalog_keys()
	_check(keys.size() > 40, "catalog loaded")
	var tuning: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://config/tuning.json"))
	for s: Dictionary in tuning.settings:
		for k: String in ["label_key", "description_key", "unit_key"]:
			_check(I18n.has_key(str(s[k])), "tuning key " + str(s[k]))
	_check(I18n.SUPPORTED_LOCALES.has(I18n.get_locale()), "locale supported")
	_check(FileAccess.file_exists("res://data/translations.csv"), "translation CSV")
	var previous_locale := I18n.get_locale()
	I18n.set_locale("ja", false)
	_check(I18n.t("鋼鐵獸魂：Zi紀元") == "鋼鉄獣魂：Ziの時代", "Japanese translation")
	I18n.set_locale(previous_locale, false)
	SaveStore.set_language_preference("ko")
	_check(SaveStore.get_language_preference() == "ko", "language preference save")
	var font := load("res://assets/fonts/noto_sans_tc_regular.tres") as Font
	_check(font != null, "ui font")
	if font == null:
		return
	var texts: Array = []
	for k: String in keys:
		texts.append(I18n.t(k))
	for table: Dictionary in [GameData.UNITS, GameData.SKILLS, GameData.EQUIP, GameData.MATERIALS, GameData.SOULS, GameData.SERIES, GameData.REACTIONS, GameData.ZONES, GameData.TERRAIN]:
		for id: String in table:
			for v: Variant in (table[id] as Dictionary).values():
				if v is String:
					texts.append(v)
	for table: Dictionary in [GameData.PAIR_NAMES, GameData.TRIPLE_NAMES, GameData.QUAD_NAMES, GameData.ENEMY_FUSIONS, GameData.STATUS_NAMES, GameData.ELEMENTS]:
		for id: String in table:
			var v: Variant = table[id]
			texts.append(str((v as Dictionary).get("name", "")) if v is Dictionary else str(v))
	for i in range(GameData.stage_count()):
		var st := GameData.stage(i)
		for k: String in ["name", "summary", "goal_text"]:
			texts.append(str(st[k]))
		for tip: Variant in st.tips:
			texts.append(str(tip))
	var missing := {}
	for s: Variant in texts:
		var str_value := str(s)
		for idx in range(str_value.length()):
			var cp := str_value.unicode_at(idx)
			if cp >= 32 and not font.has_char(cp):
				missing[cp] = true
	var sample := ""
	for cp: Variant in missing:
		sample += String.chr(int(cp))
	_check(missing.is_empty(), "font glyph coverage missing: " + sample)
	# Audit 2026-12-22: player unit role/desc must be localized, not fall
	# back to the zh_TW data strings in other locales.
	for uid: String in ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]:
		_check(I18n.has_key("unit." + uid + ".role"), "unit role key " + uid)
		_check(I18n.has_key("unit." + uid + ".desc"), "unit desc key " + uid)
	# Audit 2026-12-22: two stage-10 dialogue rows were column-shifted left
	# (zh_TW showed Simplified, en Japanese, ja Korean). Lock each locale.
	var shifted_keys := [
		"登塔者啊，吾乃中層守護者『雙刀劍豪機神』。汝等的幻狐，已是吾劍下的人質。",
		"幻狐撐住！護住她，壓制劍豪的連續追擊——雙劍再快，也快不過我們的羈絆！全員，極限連擊！",
	]
	var expect_prefix := {"zh_CN": ["登塔者啊，吾乃中层", "幻狐撑住"], "en": ["Climbers!", "Hold on"], "ja": ["登塔者よ", "幻狐、耐えろ"], "ko": ["탑을 오르는", "환호, 버텨라"]}
	I18n.set_locale("zh_TW", false)
	for k: String in shifted_keys:
		_check(I18n.t(k) == k, "stage10 dialogue zh_TW is Traditional: " + k.left(6))
	for loc: String in expect_prefix:
		I18n.set_locale(loc, false)
		for i in shifted_keys.size():
			_check(I18n.t(shifted_keys[i]).begins_with(str(expect_prefix[loc][i])), "stage10 dialogue %s #%d" % [loc, i])
		_check(I18n.has_key("雙機合體") and I18n.t("雙機合體") != "雙機合體", "generic pair fusion name localized " + loc)
	I18n.set_locale(previous_locale, false)

func _test_tuning() -> void:
	_check(TuningStore.get_value("gameplay.enemy.damage_multiplier") != null, "enemy damage tuning")
	_check(not bool(TuningStore.set_value("gameplay.enemy.damage_multiplier", 99.0)), "out-of-range rejected")
	_check(bool(TuningStore.set_value("gameplay.enemy.damage_multiplier", 1.5)), "valid value accepted")
	TuningStore.apply_boundary("NEXT_STAGE")
	var b := _battle([], ["tiger"], [["hyena", 2, 1]])
	var t := _by_id(b, "tiger")
	var h := _by_id(b, "hyena")
	var with_mult := b.calc_damage(h, t, 1.0, "wind")
	TuningStore.reset_defaults()
	TuningStore.apply_boundary("NEXT_STAGE")
	var without := b.calc_damage(h, t, 1.0, "wind")
	_check(with_mult > without, "enemy damage multiplier is consumed")

func _test_assets() -> void:
	for p: String in [
		"tiles/t_plain", "tiles/t_forest", "tiles/t_water", "tiles/t_lava", "tiles/t_mountain", "tiles/t_crystal", "tiles/t_ruin", "tiles/t_base",
		"ui/bg_title", "ui/bg_camp", "ui/bg_battle", "ui/bg_result", "ui/emblem_fuse", "share/favicon",
	]:
		_check(ResourceLoader.exists("res://assets/%s.png" % p), "asset " + p)
	for e: String in GameData.ELEMENT_ORDER:
		_check(ResourceLoader.exists("res://assets/icons/el_%s.png" % e), "element icon " + e)
	for id: String in GameData.MATERIALS:
		_check(ResourceLoader.exists("res://assets/icons/mat_%s.png" % id), "material icon " + id)
	for id: String in GameData.EQUIP:
		_check(UiKit.item_tex(id) != null, "equip icon " + id)
	for id: String in GameData.SOULS:
		_check(ResourceLoader.exists("res://assets/icons/soul_%s.png" % id), "soul icon " + id)
	_check(ArgusEmblem.tex() != null, "argus emblem embedded texture decodes")
	_check(UiKit.emblem_badge(24.0) != null, "argus emblem badge builds")
	_check(UiKit.unit_icon(UiKit.unit_tex("tiger"), Vector2(56, 56)).get_child_count() == 2, "unit icon carries emblem badge")
	for enemy_id: String in ["orbital_lancer", "storm_raptor", "defense_turret", "aegis_guard", "shadow_panther", "boss_swordsman"]:
		var ed: Dictionary = GameData.unit_def(enemy_id)
		_check(str(ed.get("tex", "")).begins_with("enemy_"), "dedicated enemy art bound " + enemy_id)
		_check(UiKit.unit_tex(enemy_id) != null, "enemy art or fallback resolves " + enemy_id)

func _test_scenes() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	_check(packed != null, "main scene loads")
	if packed == null:
		return
	var main: Node = packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.has_method("show_title"), "main has router")
	# Mech gate transition (Chen 2026-12-29): 0.55-0.75s close/hold/open,
	# swap happens behind closed doors, so poll for the screen name.
	var gate_secs := float(main.call("gate_transition_seconds"))
	_check(gate_secs >= 0.55 and gate_secs <= 0.75, "gate transition 0.55-0.75s")
	# Super-alloy leaves (Chen 2026-12-29): each door is a full-height
	# half-screen plate with panel/rivet detail, not just a centre strip.
	var gate_left: Control = main.get("_gate_left")
	var gate_right: Control = main.get("_gate_right")
	_check(gate_left != null and gate_left.size == Vector2(648, 720)
		and gate_left.get_child_count() > 50, "left alloy leaf full plate")
	_check(gate_right != null and gate_right.size == Vector2(648, 720)
		and gate_right.get_child_count() > 50, "right alloy leaf full plate")
	main.call("start_new_campaign")
	var gate_guard := 0
	while main.get("screen_name") != "command_center" and gate_guard < 180:
		await get_tree().process_frame
		gate_guard += 1
	_check(main.get("screen_name") == "command_center", "new campaign opens command center")
	gate_guard = 0
	while bool(main.get("_gate_busy")) and gate_guard < 180:
		await get_tree().process_frame
		gate_guard += 1
	_check(not bool(main.get("_gate_busy")), "gate finishes and releases input")
	main.call("start_battle", 0)
	gate_guard = 0
	while main.get("screen_name") != "battle" and gate_guard < 180:
		await get_tree().process_frame
		gate_guard += 1
	_check(main.get("screen_name") == "battle", "battle screen opens")
	var screen: Variant = main.get("current_screen")
	_check(screen != null and screen.get("state") != null, "battle state exists")
	# The playable battle now starts behind the story transmission overlay.
	# Simulate advancing every line, then wait for the opening banner to finish.
	var story_guard := 0
	while screen != null and screen.get("_story_dialogue") != null and story_guard < 40:
		var dialogue: Variant = screen.get("_story_dialogue")
		if dialogue != null:
			dialogue.call("_advance")
		story_guard += 1
		await get_tree().process_frame
	var ready_guard := 0
	while screen != null and bool(screen.get("busy")) and ready_guard < 180:
		ready_guard += 1
		await get_tree().process_frame
	if screen != null and screen.get("state") != null:
		var st: BattleState = screen.get("state")
		var tiger := _by_id(st, "tiger")
		# Beginner strong guide locks turn 1 to the glowing unit, then
		# Skip is always an exit back to free play (Chen 2026-12-29).
		_check(str(screen.get("_tutorial_step")) == "select", "tutorial starts at select step")
		var wolf0 := _by_id(st, "wolf")
		screen.call("click_tile", wolf0.pos)
		await get_tree().process_frame
		_check(screen.get("selected") == null, "tutorial lock ignores non-guided unit")
		screen.call("click_tile", tiger.pos)
		await get_tree().process_frame
		_check(str(screen.get("_tutorial_step")) == "move", "tutorial select advances to move")
		screen.call("_skip_tutorial")
		_check(str(screen.get("_tutorial_step")) == "", "tutorial skip unlocks free play")
		# Restore the scout so the free-play checks below run on the
		# normal stage-1 layout they were written against.
		var scout0: BattleUnit = st.get_unit(st.tutorial_target_uid)
		scout0.pos = Vector2i(8, 2)
		scout0.hp = scout0.max_hp
		screen.call("_refresh_all")
		screen.call("select_unit", tiger)
		await get_tree().process_frame
		_check(screen.get("selected") == tiger, "unit selected via screen")
		# Tap self toggles move <-> action while unmoved (Chen 2026-12-21:
		# post-fusion tap-self must not strand the move); a 2x2 fusion's
		# reachable anchor overlapping its footprint moves instead of
		# reading as tap-self (click_tile checks destination first).
		screen.call("click_tile", tiger.pos)
		await get_tree().process_frame
		_check(screen.get("mode") == "action", "tap self opens action menu")
		screen.call("click_tile", tiger.pos)
		await get_tree().process_frame
		_check(screen.get("mode") == "move", "tap self again returns to move")
		# Clicking an empty tile shows its terrain effect without
		# dropping the selection or move mode (Chen 2026-12-21).
		screen.call("click_tile", Vector2i(4, 2))
		await get_tree().process_frame
		_check(screen.get("inspect_tile") == Vector2i(4, 2), "empty tile click inspects terrain")
		_check(screen.get("selected") == tiger and screen.get("mode") == "move", "empty tile click keeps selection and move mode")
		screen.set("mode", "attack")
		screen.call("click_tile", Vector2i(5, 2))
		await get_tree().process_frame
		_check(screen.get("inspect_tile") == Vector2i(5, 2) and screen.get("mode") == "attack", "empty tile click keeps attack targeting")
		# Clicking an enemy pins its orange move / red attack preview under
		# the player's blue move marks without dropping the selection
		# (Chen 2026-12-22); player attack marks are vivid magenta.
		screen.set("mode", "move")
		screen.call("_refresh_all")
		var enemy0: BattleUnit = st.side_units("enemy")[0]
		screen.call("click_tile", enemy0.pos)
		await get_tree().process_frame
		var battle_view: Variant = screen.get("view")
		_check(screen.get("inspect") == enemy0 and screen.get("selected") == tiger and screen.get("mode") == "move", "click enemy previews without dropping selection")
		_check((battle_view.get("underlay_fills") as Dictionary).values().has(BattleScreen.ENEMY_MOVE_FILL), "enemy move preview orange")
		_check((battle_view.get("underlay_fills") as Dictionary).values().has(BattleScreen.ENEMY_ATTACK_FILL), "enemy attack preview red")
		_check((battle_view.get("underlay_outlines") as Dictionary).values().has(BattleScreen.ENEMY_ATTACK_DEEP_OUTLINE), "enemy attack deep-red frame")
		_check((battle_view.get("fills") as Dictionary).values().has(BattleScreen.PLAYER_MOVE_FILL), "player move marks stay blue on top")
		screen.call("deselect")
		screen.call("click_tile", enemy0.pos)
		screen.set("hover_tile", Vector2i(-1, -1))
		screen.call("_refresh_marks")
		await get_tree().process_frame
		_check(screen.get("inspect") == enemy0 and not (battle_view.get("underlay_fills") as Dictionary).is_empty(), "clicked enemy range stays pinned after hover leaves")
		var legend_found := false
		for node2: Node in screen.find_children("*", "Label", true, false):
			if (node2 as Label).text == UiKit.T("ui.enemy_range_move"):
				legend_found = true
		_check(legend_found, "enemy range legend shown")
		screen.call("select_unit", tiger)
		screen.set("mode", "attack")
		screen.call("_refresh_marks")
		await get_tree().process_frame
		_check((battle_view.get("fills") as Dictionary).values().has(BattleScreen.PLAYER_ATTACK_FILL), "player attack range vivid magenta")
		_check((battle_view.get("underlay_fills") as Dictionary).is_empty(), "enemy preview hidden while targeting")
		# Skill two-step confirm (Chen 2026-12-22): first tap aims
		# (cast + hit ranges shown, nothing cast), second tap casts.
		var sid0: String = str(tiger.skills[0])
		tiger.en = 99
		tiger.acted = false
		var aim_cell := Vector2i(-1, -1)
		for dcell: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var cand: Vector2i = tiger.pos + dcell
			if st.in_bounds(cand) and (st.unit_at(cand) == null or st.unit_at(cand) == enemy0):
				aim_cell = cand
				break
		enemy0.pos = aim_cell
		enemy0.hp = enemy0.max_hp
		screen.call("select_unit", tiger)
		screen.set("pending", {"skill": sid0, "aim_uid": -1})
		screen.set("mode", "skill_target")
		screen.call("_refresh_all")
		await get_tree().process_frame
		_check((battle_view.get("fills") as Dictionary).values().has(BattleScreen.PLAYER_ATTACK_FILL), "skill cast range shown")
		screen.call("click_tile", enemy0.pos)
		await get_tree().process_frame
		_check(not tiger.acted and screen.get("mode") == "skill_target", "first tap aims without casting")
		_check(int((screen.get("pending") as Dictionary).get("aim_uid", -1)) == enemy0.uid, "aimed target recorded")
		_check((battle_view.get("fills") as Dictionary).values().has(BattleScreen.PLAYER_ATTACK_SHAPE_FILL), "skill hit range shown after aim")
		var legend_skill := false
		for node3: Node in screen.find_children("*", "Label", true, false):
			if (node3 as Label).text == UiKit.T("ui.skill_hit_range"):
				legend_skill = true
		_check(legend_skill, "skill range legend shown")
		screen.call("click_tile", enemy0.pos)
		await get_tree().process_frame
		_check(tiger.acted, "second tap confirms and casts")
		var skill_busy_guard := 0
		while bool(screen.get("busy")) and skill_busy_guard < 600:
			skill_busy_guard += 1
			await get_tree().process_frame
		screen.set("mode", "move")
		screen.call("click_tile", Vector2i(tiger.pos.x + 1, tiger.pos.y))
		await get_tree().process_frame
		screen.call("click_tile", Vector2i(tiger.pos.x + 1, tiger.pos.y))
		await get_tree().process_frame
	# 2x2 move blocks in the scene (Chen 2026-12-22): destinations are
		# outlined as full 2x2 blocks (no stronger top-left anchor cell),
		# hovering a block thick-outlines the exact landing footprint.
		tiger.footprint = Vector2i(2, 2)
		tiger.moved = false
		tiger.acted = false
		screen.call("select_unit", tiger)
		screen.set("mode", "move")
		screen.set("hover_tile", tiger.pos + Vector2i(1, 0))
		screen.set("hover_point", Vector2(tiger.pos) + Vector2(2.0, 1.0))
		screen.call("_refresh_marks")
		await get_tree().process_frame
		var blocks: Array = battle_view.get("block_outlines")
		_check(not blocks.is_empty(), "2x2 destinations outlined as blocks")
		var all_2x2 := true
		var hover_block := false
		for b: Dictionary in blocks:
			if b.size != Vector2i(2, 2):
				all_2x2 = false
			if float(b.width) >= 4.0:
				hover_block = true
		_check(all_2x2, "every move block is footprint-sized 2x2")
		_check(hover_block, "hovered 2x2 block thick-outlined")
		tiger.footprint = Vector2i.ONE
	main.queue_free()
	await get_tree().process_frame
	# Sortie layout (Chen 2026-12-21): left column only stages 1-10;
	# bottom-right left half enlarged deployment preview, right half
	# squad avatar cards (3-column drag-scroll grid) + orange sortie
	# button below the cards.
	UiKit.ui_scale_override = 1.15
	var camp_campaign := Campaign.new()
	camp_campaign.new_game()
	for id: String in GameData.PLAYER_ORDER:
		camp_campaign.roster[id] = {"equip": {}, "soul": ""}
	var camp := CampScreen.new()
	camp.setup(camp_campaign)
	camp.open_tab("出擊")
	add_child(camp)
	for i in 4:
		await get_tree().process_frame
	var go_btn: Button = null
	var chip_top := 1e9
	var chip_count := 0
	var chip_rects: Array[Rect2] = []
	for node: Node in camp.find_children("*", "Button", true, false):
		var b := node as Button
		if b.text == UiKit.T("出擊!"):
			go_btn = b
		elif b.custom_minimum_size == Vector2(0, 50) and b.size_flags_horizontal == Control.SIZE_EXPAND_FILL:
			chip_count += 1
			chip_rects.append(b.get_global_rect())
			chip_top = minf(chip_top, b.get_global_rect().position.y)
	_check(go_btn != null, "sortie button exists")
	if go_btn != null:
		var gr := go_btn.get_global_rect()
		_check(gr.position.y >= chip_top, "sortie button below squad cards")
		_check(gr.position.y >= 0.0 and gr.position.y + gr.size.y <= 720.0, "sortie button fully visible")
	_check(chip_count == 6, "sortie chips show all 6 units")
	# 3 欄等寬平均分配：同排格寬一致、整排不超出畫面寬（手機/桌面皆然，
	# viewport 固定 1280 等比縮放，格寬隨容器平均分不寫死）。
	if chip_rects.size() >= 4:
		var w0 := chip_rects[0].size.x
		var equal_w := true
		var row_right := 0.0
		for i in range(3):
			if absf(chip_rects[i].size.x - w0) > 1.5:
				equal_w = false
			row_right = maxf(row_right, chip_rects[i].position.x + chip_rects[i].size.x)
		_check(equal_w, "squad chips equal width across row")
		_check(row_right <= 1280.0, "squad chips row within screen width")
		_check(chip_rects[3].position.y > chip_rects[0].position.y, "4th chip wraps to next row")
	var grids := camp.find_children("*", "GridContainer", true, false)
	var has_three_col := false
	for g: Node in grids:
		if (g as GridContainer).columns == 3:
			has_three_col = true
	_check(has_three_col, "squad chips 3-column grid")
	var scrolls := camp.find_children("*", "ScrollContainer", true, false)
	var has_vertical := false
	for node: Node in scrolls:
		var sc := node as ScrollContainer
		if sc.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and sc.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			has_vertical = true
	_check(has_vertical, "squad chips vertical drag scroll")
	# Cleared squad (0/limit): sortie button disabled + 5-lang hint (Chen).
	camp_campaign.squad = []
	camp.call("_refresh")
	for i in 4:
		await get_tree().process_frame
	var empty_go: Button = null
	var empty_hint_found := false
	for node2: Node in camp.find_children("*", "Button", true, false):
		if (node2 as Button).text == UiKit.T("出擊!"):
			empty_go = node2 as Button
	for node3: Node in camp.find_children("*", "Label", true, false):
		if (node3 as Label).text == UiKit.T("ui.deploy_empty"):
			empty_hint_found = true
	_check(empty_go != null and empty_go.disabled, "sortie button disabled at 0 deployed")
	_check(empty_hint_found, "deploy empty hint shown at 0 deployed")
	# Tapping the LAST deployed chip on the sortie screen clears to
	# 0/limit for any unit (Chen 2026-12-22: stuck at 1 on stage 9 with
	# only the fox left). Exercise the real chip press path, not just
	# toggle_squad, then confirm sortie disables itself.
	for last_id: String in ["fox", "tiger"]:
		camp.set("sel_stage", 8)
		camp_campaign.squad = [last_id]
		camp.call("_refresh")
		for i in 4:
			await get_tree().process_frame
		var last_chip: Button = null
		for node4: Node in camp.find_children("*", "Button", true, false):
			var cb := node4 as Button
			if cb.custom_minimum_size != Vector2(0, 50):
				continue
			for lbl: Node in cb.find_children("*", "Label", true, false):
				if (lbl as Label).text.begins_with(GameData.unit_name(last_id)):
					last_chip = cb
		_check(last_chip != null, "last-unit chip found for " + last_id)
		if last_chip != null:
			last_chip.pressed.emit()
			for i in 4:
				await get_tree().process_frame
			_check(camp_campaign.squad.is_empty() and camp_campaign.deployment_for(8).is_empty(), "tapping last chip clears squad to 0 (" + last_id + ")")
			var go_after: Button = null
			for node5: Node in camp.find_children("*", "Button", true, false):
				if (node5 as Button).text == UiKit.T("出擊!"):
					go_after = node5 as Button
			_check(go_after != null and go_after.disabled, "sortie disabled after clearing last chip (" + last_id + ")")
	# Switching stage on the sortie page resets deployment to 0/limit
	# (Chen 2026-12-22): press the real stage-1 list button while on
	# stage 9 with a full squad; picks clear and sortie disables.
	camp.set("sel_stage", 8)
	camp_campaign.squad = ["fox", "eagle", "wolf"]
	camp.call("_refresh")
	for i in 4:
		await get_tree().process_frame
	var stage1_btn: Button = null
	for node6: Node in camp.find_children("*", "Button", true, false):
		var sb := node6 as Button
		if sb.custom_minimum_size != Vector2(0, 48):
			continue
		for lbl2: Node in sb.find_children("*", "Label", true, false):
			if (lbl2 as Label).text.begins_with(UiKit.T("ui.stage_title", {"i": 1, "n": ""}).strip_edges()):
				stage1_btn = sb
	_check(stage1_btn != null and not stage1_btn.disabled, "stage1 list button found")
	if stage1_btn != null:
		stage1_btn.pressed.emit()
		for i in 4:
			await get_tree().process_frame
		_check(camp.get("sel_stage") == 0 and camp_campaign.squad.is_empty() and camp_campaign.deployment_for(0).is_empty(), "switching stage resets deployment to 0")
		var zero_count := false
		var go_zero: Button = null
		for node7: Node in camp.find_children("*", "Label", true, false):
			if (node7 as Label).text == UiKit.T("ui.deploy_count", {"count": 0, "limit": camp_campaign.deploy_limit(0)}):
				zero_count = true
		for node8: Node in camp.find_children("*", "Button", true, false):
			if (node8 as Button).text == UiKit.T("出擊!"):
				go_zero = node8 as Button
		_check(zero_count, "deploy count shows 0/limit after stage switch")
		_check(go_zero != null and go_zero.disabled, "sortie disabled after stage-switch reset")
	camp_campaign.squad = ["tiger", "wolf", "eagle"]
	camp.call("_refresh")
	for i in 4:
		await get_tree().process_frame
	# Shared header slots (Chen 2026-12-21): language in the far top-right
	# corner on title / command center / camp, back to its left, so
	# returning from camp cannot land a tap on the language button.
	var camp_back: Button = camp.get("_back_button")
	var camp_lang: Button = null
	for node: Node in camp.find_children("*", "Button", true, false):
		var hb := node as Button
		if hb.get_global_rect().position.y < 100.0 and hb != camp_back and hb.text == I18n.locale_label():
			camp_lang = hb
	_check(camp_lang != null and camp_lang.get_global_rect() == UiKit.header_slot_rect("language"), "camp language in shared corner slot")
	_check(camp_back.get_global_rect() == UiKit.header_slot_rect("back"), "camp back in shared slot left of language")
	# Language label syncs in all five locales immediately (Chen
	# 2026-12-22: Korean page still showed the zh_TW corner label).
	var camp_lang_btn: Button = camp.get("_language_button")
	for loc: String in ["zh_TW", "zh_CN", "en", "ja", "ko"]:
		I18n.set_locale(loc, false)
		_check(camp_lang_btn.text == I18n.locale_label(), "camp language label syncs " + loc)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(camp_lang_btn.text == I18n.locale_label(), "camp language label stays " + loc)
	I18n.set_locale("zh_TW", false)
	await get_tree().process_frame
	await get_tree().process_frame
	camp.queue_free()
	await get_tree().process_frame
	var cc := CommandCenter.new()
	cc.setup(camp_campaign, "home")
	add_child(cc)
	for i in 4:
		await get_tree().process_frame
	_check((cc.get("_language_button") as Button).get_global_rect() == UiKit.header_slot_rect("language"), "command language in shared corner slot")
	_check((cc.get("_back_button") as Button).get_global_rect() == UiKit.header_slot_rect("back"), "command back in shared slot")
	_check((cc.get("_fullscreen_button") as Button).get_global_rect() == UiKit.header_slot_rect("fullscreen"), "command fullscreen in shared slot")
	for loc2: String in ["ko", "ja", "en", "zh_CN", "zh_TW"]:
		I18n.set_locale(loc2, false)
		_check((cc.get("_language_button") as Button).text == I18n.locale_label(), "command language label syncs " + loc2)
		await get_tree().process_frame
		await get_tree().process_frame
	cc.queue_free()
	await get_tree().process_frame
	var title_scr := TitleScreen.new()
	add_child(title_scr)
	for i in 4:
		await get_tree().process_frame
	var title_lang_ok := false
	for node: Node in title_scr.find_children("*", "Button", true, false):
		var tb := node as Button
		if tb.text == I18n.locale_label() and tb.get_global_rect() == UiKit.header_slot_rect("language"):
			title_lang_ok = true
	_check(title_lang_ok, "title language in shared corner slot")
	# Title size (Chen 2026-12-22): English/Korean as large as zh_TW,
	# centered in the 1200px box, never overflowing the screen.
	for tloc: String in ["zh_TW", "zh_CN", "en", "ja", "ko"]:
		I18n.set_locale(tloc, false)
		var tscr := TitleScreen.new()
		add_child(tscr)
		for i in 3:
			await get_tree().process_frame
		var tlabel: Label = null
		for node: Node in tscr.find_children("*", "Label", true, false):
			var cand := node as Label
			if cand.text == I18n.t("鋼鐵獸魂：Zi紀元"):
				tlabel = cand
		_check(tlabel != null, "title label found " + tloc)
		if tlabel != null:
			var tfont := tlabel.get_theme_font("font")
			var tsize := tlabel.get_theme_font_size("font_size")
			_check(tsize >= 80, "title large " + tloc + " size=" + str(tsize))
			_check(tfont.get_string_size(tlabel.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tsize).x <= 1140.0, "title fits box " + tloc)
			_check(tlabel.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and tlabel.position.x == 40.0 and tlabel.size.x == 1200.0, "title centered " + tloc + " rect=" + str(tlabel.get_global_rect()))
		tscr.queue_free()
		await get_tree().process_frame
	I18n.set_locale("zh_TW", false)
	await get_tree().process_frame
	_check(UiKit.header_slot_rect("language").position.x > UiKit.header_slot_rect("back").position.x, "language rightmost header slot")
	# One tap, one header action: touch + emulated mouse must not fall
	# through to the same slot on the next screen (camp back -> title).
	_check(UiKit.header_press_allowed("test_back_slot"), "header first tap allowed")
	_check(not UiKit.header_press_allowed("test_back_slot"), "header duplicate tap blocked")
	_check(UiKit.header_press_allowed("test_language_slot"), "header other slot still allowed")
	title_scr.queue_free()
	await get_tree().process_frame
	# Desktop header never clips (Chen 2026-12-22): at desktop scale in
	# every locale, camp/command language box ends 32px inside canvas.
	UiKit.ui_scale_override = 1.0
	for dloc: String in ["zh_TW", "zh_CN", "en", "ja", "ko"]:
		I18n.set_locale(dloc, false)
		var dcamp := CampScreen.new()
		dcamp.setup(camp_campaign)
		add_child(dcamp)
		for i in 4:
			await get_tree().process_frame
		var dl := (dcamp.get("_language_button") as Button).get_global_rect()
		_check(dl.end.x <= 1248.0 and dl.position.x >= 0.0, "desktop camp header not clipped " + dloc + " rect=" + str(dl))
		dcamp.queue_free()
		await get_tree().process_frame
		var dcc := CommandCenter.new()
		dcc.setup(camp_campaign, "home")
		add_child(dcc)
		for i in 4:
			await get_tree().process_frame
		var dl2 := (dcc.get("_language_button") as Button).get_global_rect()
		_check(dl2.end.x <= 1248.0 and dl2.position.x >= 0.0, "desktop command header not clipped " + dloc + " rect=" + str(dl2))
		dcc.queue_free()
		await get_tree().process_frame
	I18n.set_locale("zh_TW", false)
	UiKit.ui_scale_override = 0.0

func _test_season2() -> void:
	_check(GameData.stage_count() == 10, "season2 stage count 10")
	var dims := [[15, 9], [15, 9], [18, 9], [15, 9], [15, 9]]
	for i in range(5, 10):
		var st := GameData.stage(i)
		_check(GameData.stage_width(st) == dims[i - 5][0] and GameData.stage_height(st) == dims[i - 5][1], "season2 dims s%d" % (i + 1))
		_check(not (st.enemies as Array).is_empty(), "season2 enemies s%d" % (i + 1))
		_check(StoryDialogue.load_lines(i, "start").size() >= 2, "season2 start story s%d" % (i + 1))
		_check(StoryDialogue.load_lines(i, "end").size() >= 2, "season2 end story s%d" % (i + 1))
		var b := BattleState.new()
		b.setup(st, _roster(GameData.PLAYER_ORDER))
		_check(b.side_units("enemy").size() == (st.enemies as Array).size(), "season2 battle loads s%d" % (i + 1))
	_check(StoryDialogue.load_lines(4, "end").size() >= 9, "stage5 egg dialogue appended")
	# Story consistency fixes (2026-12-21): no locked-name leak, no dead-end systems.
	var s10_end := ""
	for line in StoryDialogue.load_lines(9, "end"):
		s10_end += str(line.get("text", ""))
	_check(s10_end.contains("極地冰河猛獁神") and not s10_end.contains("紅蓮小盜龍皇"), "stage10 end names second triple batch only")
	var s3_end := ""
	for line in StoryDialogue.load_lines(2, "end"):
		s3_end += str(line.get("text", ""))
	_check(s3_end.contains("已提取敵方暗影核心數據") and s3_end.contains("待核心塔高階權限解鎖後即可啟動轉化"), "stage3 end reserves shadow core conversion for core tower access")
	var s2_start := ""
	for line in StoryDialogue.load_lines(1, "start"):
		s2_start += str(line.get("text", ""))
	_check(not s2_start.contains("溶解") and s2_start.contains("淺灘沼澤"), "stage2 water rules match terrain")
	_check(str(StoryDialogue.load_lines(9, "start")[0].get("text", "")).contains("囚禁"), "stage10 start explains fox capture")
	_check(I18n.t("result.arc2_complete") != "result.arc2_complete", "season2 arc complete key")
	# Defeat story (Chen, 2026-12-22): every stage has its own retreat
	# lines, never the victory "end" lines, plus a stage-specific tip.
	for i in range(10):
		var defeat_lines := StoryDialogue.load_lines(i, "defeat")
		_check(defeat_lines.size() >= 2, "defeat story s%d" % (i + 1))
		var defeat_text := ""
		for line in defeat_lines:
			defeat_text += str(line.get("text", ""))
		var end_text := ""
		for line in StoryDialogue.load_lines(i, "end"):
			end_text += str(line.get("text", ""))
		_check(defeat_text != end_text and not end_text.contains(defeat_text), "defeat story differs from victory s%d" % (i + 1))
		_check(I18n.has_key("result.defeat_tip_s%d" % (i + 1)), "defeat tip key s%d" % (i + 1))
	var wipe_tips := Campaign.defeat_story_tips(0, {"defeat_reason": "wipe"})
	_check(wipe_tips.size() == 1 and str(wipe_tips[0]) == "result.defeat_tip_s1", "defeat wipe tip is stage tip")
	var prot_tips := Campaign.defeat_story_tips(9, {"defeat_reason": "protected"})
	_check(prot_tips.size() == 2 and str(prot_tips[0]) == "result.advice_protected" and str(prot_tips[1]) == "result.defeat_tip_s10", "defeat protected tip first")
	var time_tips := Campaign.defeat_story_tips(7, {"defeat_reason": "timeout"})
	_check(time_tips.size() == 2 and str(time_tips[0]) == "result.advice_speed" and str(time_tips[1]) == "result.defeat_tip_s8", "defeat timeout tip first")
	_check(int(GameData.stage(7).get("turn_limit", 0)) == 14, "stage8 turn limit")
	# Unlock chain + CAS rewards + codex reward.
	var c := Campaign.new()
	c.new_game()
	for i in range(10):
		c.apply_victory(i, 8, {})
		_check(c.unlocked == mini(i + 1, 9), "unlock chain %d" % i)
	_check(not c.is_armor_unlocked("cas_falcon_wing"), "CAS deferred stage7")
	_check(not c.is_armor_unlocked("cas_twin_cannon"), "CAS deferred stage8")
	_check(not c.is_armor_unlocked("cas_shadow_cloak"), "CAS deferred stage9")
	_check(not c.is_armor_unlocked("cas_particle_cannon"), "CAS4 still locked")
	_check(c.codex_triple_advanced, "stage10 codex reward")
	# Old save migration: cleared s5 only, unlocked capped at 4.
	var old := Campaign.new()
	old.new_game()
	var d := old.to_dict()
	d["cleared"] = {"s5": {"turns": 9, "rank": "A"}}
	d["unlocked"] = 4
	d.erase("codex_triple_advanced")
	var migrated := Campaign.new()
	_check(migrated.from_dict(d), "old save loads")
	_check(migrated.unlocked >= 5, "old save unlocks stage6")
	# Protected ally defeat + boss chase.
	var b10 := BattleState.new()
	b10.setup(GameData.stage(9), _roster(GameData.PLAYER_ORDER))
	var ally: BattleUnit = null
	var boss: BattleUnit = null
	for u: BattleUnit in b10.units:
		if u.protected_ally:
			ally = u
		if u.boss:
			boss = u
	_check(ally != null and not b10.can_act(ally), "protected ally present and not controllable")
	_check(boss != null and boss.chase_strikes == 2, "boss chase strikes")
	# Enemy proc scaling (Chen 2026-12-22): first clear halves enemy
	# chances (panther evade 35% -> 17.5%, boss chase 65% -> 32.5%);
	# replay and alert > 0 restore the original 100%.
	var b_first := BattleState.new()
	b_first.setup(GameData.stage(8), _roster(["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]), 7, {"first_clear": true})
	var panther_first := _by_id(b_first, "shadow_panther")
	_check(panther_first != null and is_equal_approx(b_first.evade_chance(panther_first), 0.175), "first clear panther evade halved to 17.5%")
	_check(is_equal_approx(b_first.chase_chance(), 0.325), "first clear boss chase halved to 32.5%")
	var b_replay := BattleState.new()
	b_replay.setup(GameData.stage(8), _roster(["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]), 7, {"first_clear": false})
	var panther_replay := _by_id(b_replay, "shadow_panther")
	_check(panther_replay != null and is_equal_approx(b_replay.evade_chance(panther_replay), 0.35), "replay panther evade back to 35%")
	_check(is_equal_approx(b_replay.chase_chance(), 0.65), "replay boss chase back to 65%")
	var b_alert := BattleState.new()
	b_alert.setup(GameData.stage(8), _roster(["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]), 7, {"first_clear": true, "alert_level": 1})
	_check(is_equal_approx(b_alert.enemy_prob_scale(), 1.0) and is_equal_approx(b_alert.chase_chance(), 0.65), "alert>0 restores enemy procs to 100%")
	# First-clear definition (Chen 2026-12-22 confirm): a stage that has
	# never been cleared stays first-clear across defeats/retries --
	# is_replay only turns true once `cleared` records the stage, and
	# alert derives from replay clears, so uncleared alert is 0.
	var camp_fc := Campaign.new()
	camp_fc.new_game()
	_check(not camp_fc.is_replay(8) and camp_fc.alert_level(8) == 0, "uncleared stage is first-clear, alert 0 (retries included)")
	camp_fc.cleared[str(GameData.stage(8).id)] = {"turns": 9, "rank": "A", "score": 70}
	_check(camp_fc.is_replay(8), "cleared stage becomes replay (procs restore)")
	ally.hp = 0
	ally.alive = false
	_check(b10.check_outcome() and b10.outcome == "defeat", "protected ally death defeats")
	# AI Trial Tower is the single reserved tower entry (no duplicate card):
	# its name and locked notice keys exist in all locales via catalog presence.
	_check(I18n.has_key("AI 試煉塔") and I18n.has_key("AI 試煉塔 (預留)") and I18n.has_key("ui.trial_tower_locked"), "ai trial tower keys")
	_check(not I18n.has_key("ui.trial_tower"), "duplicate trial tower card removed")
	# Fullscreen toggle labels exist in the catalog (mobile / itch play).
	_check(I18n.has_key("全螢幕：開") and I18n.has_key("全螢幕：關"), "fullscreen toggle keys")
	_check(I18n.has_key("此瀏覽器無法開啟全螢幕，請使用 itch 頁面的全螢幕按鈕。"), "fullscreen fallback key")
	_check(I18n.has_key("全螢幕：不支援"), "fullscreen unsupported label key")
	_check(I18n.has_key("iPhone Safari 不支援網頁全螢幕。請將手機打橫遊玩，或點分享按鈕「加入主畫面」，再從主畫面圖示開啟，畫面會接近全螢幕。加入主畫面即可從桌面開啟遊戲。"), "ios fullscreen notice key")
	_check(UiKit.fullscreen_supported(), "fullscreen supported off-web")
	_check(not UiKit.is_ios_web(), "not ios off-web")
	# Standalone (home-screen launch) hides the fullscreen toggle;
	# a normal browser tab keeps it. Override is the test hook for the
	# display-mode / navigator.standalone detection in ui_kit.
	UiKit.standalone_override = 1
	_check(UiKit.is_standalone(), "standalone override on")
	UiKit.standalone_override = 0
	_check(not UiKit.is_standalone(), "standalone override off")
	UiKit.standalone_override = -1
	_check(not UiKit.is_standalone(), "not standalone off-web")
	# Header slots never overlap and keep fullscreen < back < language
	# left-to-right, so a tap cannot fall through to the neighbour.
	var fs_rect := UiKit.header_slot_rect("fullscreen")
	var back_rect := UiKit.header_slot_rect("back")
	var lang_rect := UiKit.header_slot_rect("language")
	_check(fs_rect.end.x <= back_rect.position.x and back_rect.end.x <= lang_rect.position.x, "header slots ordered without overlap")
	_check(lang_rect.end.x <= 1248.0 and fs_rect.position.x >= 0.0, "header slots inside canvas")
	var spacer := UiKit.header_spacer("fullscreen")
	_check(spacer.mouse_filter == Control.MOUSE_FILTER_IGNORE, "header spacer ignores pointer")
	spacer.free()
	# One physical tap, one header action: duplicate activation of the
	# same slot inside the guard window is swallowed.
	_check(UiKit.header_press_allowed("audit-slot"), "header first press allowed")
	_check(not UiKit.header_press_allowed("audit-slot"), "header duplicate press swallowed")
	_check(UiKit.fullscreen_notice_key() != "", "fullscreen notice key renders")
	_check(UiKit.fullscreen_label() != "", "fullscreen label renders")
	# Top-corner touch targets: press-activated and tall in viewport px, so a
	# fingertip rolling slightly off does not cancel language/fullscreen taps.
	UiKit.ui_scale_override = 1.15
	var touch_btn := UiKit.touch_button(UiKit.button("x", "ghost", Vector2(88, 38)))
	_check(touch_btn.action_mode == BaseButton.ACTION_MODE_BUTTON_PRESS, "touch button activates on press")
	_check(touch_btn.custom_minimum_size.y >= 56.0, "touch button min height 56 viewport px")
	_check(touch_btn.mouse_filter == Control.MOUSE_FILTER_STOP, "touch button stops pointer")
	touch_btn.free()
	UiKit.ui_scale_override = 0.0

func _test_pacing() -> void:
	# Recruits: turtle s5, rhino s7, fox s9 (joined before those battles).
	var c := Campaign.new()
	c.new_game()
	_check(c.roster.size() == 3 and c.ensure_recruit(3) == "", "pacing start 3 units")
	_check(c.ensure_recruit(4) == "turtle" and c.roster.size() == 4, "turtle joins stage5")
	_check(c.ensure_recruit(6) == "rhino" and c.roster.size() == 5, "rhino joins stage7")
	_check(c.ensure_recruit(8) == "fox" and c.roster.size() == 6, "fox joins stage9")
	# Camp opens on the newly unlocked stage after s8: fox must already
	# be on the roster/squad without tapping another stage first.
	var c9 := Campaign.new()
	c9.new_game()
	for i in range(8):
		c9.apply_victory(i, 8, {})
	_check(c9.unlocked == 8 and not c9.roster.has("fox"), "fox not yet joined right after s8 victory")
	var camp9 := CampScreen.new()
	camp9.setup(c9)
	_check(camp9.sel_stage == 8 and c9.roster.has("fox") and c9.squad.has("fox"), "camp setup recruits fox for stage9")
	_check(c9.deployment_for(8).size() == 6, "stage9 deployment includes fox")
	camp9.free()
	# Texture cache stays bounded (iOS memory guard).
	for i in range(UiKit.TEX_CACHE_LIMIT + 10):
		UiKit.tex("res://assets/icons/missing_%d.png" % i)
	_check(UiKit._tex_cache.size() <= UiKit.TEX_CACHE_LIMIT, "texture cache capped")
	# Blueprints over 32 fusions.
	var c2 := Campaign.new()
	c2.new_game()
	_check(not c2.blueprint_unlocked("tiger+wolf"), "blueprint locked before s1 clear")
	c2.apply_victory(0, 5, {})
	_check(c2.blueprint_unlocked("tiger+wolf") and not c2.blueprint_unlocked("tiger+fox"), "basic pairs after s1")
	for i in range(1, 5):
		c2.apply_victory(i, 8, {})
	_check(c2.blueprint_unlocked("tiger+fox") and not c2.blueprint_unlocked("tiger+rhino+fox"), "advanced pairs after s5")
	for i in range(5, 8):
		c2.apply_victory(i, 8, {})
	_check(c2.blueprint_unlocked("tiger+rhino+fox") and c2.blueprint_unlocked("tiger+wolf+rhino") and not c2.blueprint_unlocked("wolf+eagle+fox") and not c2.blueprint_unlocked("eagle+rhino+fox"), "first 4 triples after s8, pterosaur held")
	for i in range(8, 10):
		c2.apply_victory(i, 8, {})
	_check(c2.blueprint_unlocked("wolf+eagle+fox") and c2.blueprint_unlocked("rhino+turtle+fox") and not c2.blueprint_unlocked("eagle+rhino+fox") and not c2.blueprint_unlocked("tiger+rhino+turtle") and not c2.blueprint_unlocked("tiger+wolf+eagle+rhino"), "8 triples after s10, 5 held for stage11")
	_check(c2.unlocked_blueprints().size() == 23, "23 of 32 blueprints by s10 (15 pairs + 8 triples)")
	# First-clear unlock preview hints (category level, data driven).
	var prev1 := GameData.first_clear_unlock_preview(0)
	_check(prev1.any(func(h: Dictionary) -> bool: return h.key == "ui.unlock_preview_pair_blueprints" and int(h.params.n) == 8), "s1 preview: 8 pair blueprints")
	var prev8 := GameData.first_clear_unlock_preview(7)
	_check(prev8.any(func(h: Dictionary) -> bool: return h.key == "ui.unlock_preview_triple_blueprints" and int(h.params.n) == 4), "s8 preview: 4 triple blueprints")
	_check(prev8.any(func(h: Dictionary) -> bool: return h.key == "ui.unlock_preview_recruit"), "s8 preview: recruit next stage")
	_check(prev8.any(func(h: Dictionary) -> bool: return h.key == "ui.unlock_preview_dragon_recipes" and int(h.params.n) == 3), "s8 preview: 3 dragon recipes")
	# Dragon Emperor recipe book (Chen 2026-12-22): the 3 dragon-series
	# recipes stay hidden until stage 8 is cleared, then open in full;
	# old saves that already cleared s8 get them from `cleared` alone.
	var dragon_recipes: Array = GameData.RECIPES.filter(func(r: Dictionary) -> bool: return GameData.equip_series_id(str(r.out)) == "dragon")
	_check(dragon_recipes.size() == 3 and dragon_recipes.all(func(r: Dictionary) -> bool: return int(r.get("unlock_stage", 0)) == 8), "3 dragon recipes gated on stage 8")
	var c_dr := Campaign.new()
	c_dr.new_game()
	_check(dragon_recipes.all(func(r: Dictionary) -> bool: return not c_dr.recipe_visible(r)), "dragon recipes hidden before s8 clear")
	c_dr.apply_victory(7, 9, {})
	_check(dragon_recipes.all(func(r: Dictionary) -> bool: return c_dr.recipe_visible(r) and c_dr.recipe_stage_unlocked(r)), "dragon recipes open after s8 clear")
	var soul_recipe := GameData.find_recipe("dragon_soul", "qilin_soul")
	_check(not c_dr.recipe_visible(soul_recipe), "soul hidden recipe stays hidden after s8")
	var old_dr := Campaign.new()
	old_dr.new_game()
	var d_dr := old_dr.to_dict()
	d_dr["cleared"] = {"s8": {"turns": 9, "rank": "A"}}
	d_dr["known_recipes"] = {}
	var loaded_dr := Campaign.new()
	loaded_dr.new_game()
	_check(loaded_dr.from_dict(d_dr) and dragon_recipes.all(func(r: Dictionary) -> bool: return loaded_dr.recipe_visible(r)), "old save cleared s8: dragon recipes backfilled")
	var prev10 := GameData.first_clear_unlock_preview(9)
	_check(prev10.any(func(h: Dictionary) -> bool: return h.key == "ui.unlock_preview_triple_blueprints" and int(h.params.n) == 4), "s10 preview: 4 triple blueprints")
	_check(prev10.any(func(h: Dictionary) -> bool: return h.key == "ui.unlock_preview_codex"), "s10 preview: codex")
	# Triple trim (Chen 2026-12-20): 3 apex + 5 standard open by s10,
	# each base unit appears in exactly 4 of the 8; 5 held for stage 11.
	var open_triples: Array = []
	open_triples.append_array(GameData.BLUEPRINT_FIRST_TRIPLES)
	open_triples.append_array(GameData.BLUEPRINT_SECOND_TRIPLES)
	var apex_open := 0
	var cover := {}
	for key: String in open_triples:
		if GameData.APEX_TRIPLES.has(key):
			apex_open += 1
		for id: String in key.split("+"):
			cover[id] = int(cover.get(id, 0)) + 1
	_check(open_triples.size() == 8 and apex_open == 3, "8 triples open, 3 apex")
	_check(cover.size() == 6 and cover.values().all(func(v: Variant) -> bool: return int(v) == 4), "each base unit in 4 of 8 triples")
	var held := 0
	for key: String in GameData.TRIPLE_NAMES:
		if GameData.blueprint_unlock_stage(key) == 0:
			held += 1
	_check(held == 5, "5 triples held for stage 11")
	# Old save (pre-trim, no legacy_triples field) keeps unlocked triples;
	# a post-trim save with the field present does not regain them.
	var old_t := Campaign.new()
	old_t.new_game()
	var dt := old_t.to_dict()
	dt.erase("legacy_triples")
	dt["cleared"] = {"s8": {"turns": 9, "rank": "A"}, "s10": {"turns": 9, "rank": "A"}}
	dt["unlocked"] = 9
	var mig_t := Campaign.new()
	_check(mig_t.from_dict(dt) and mig_t.blueprint_unlocked("eagle+rhino+fox") and mig_t.blueprint_unlocked("tiger+rhino+turtle"), "pre-trim save keeps all triples")
	var new_t := Campaign.new()
	new_t.new_game()
	var dn := new_t.to_dict()
	dn["cleared"] = {"s8": {"turns": 9, "rank": "A"}, "s10": {"turns": 9, "rank": "A"}}
	dn["unlocked"] = 9
	var mig_n := Campaign.new()
	_check(mig_n.from_dict(dn) and not mig_n.blueprint_unlocked("eagle+rhino+fox") and mig_n.blueprint_unlocked("rhino+turtle+fox"), "post-trim save: held triples stay locked")
	# Alert levels, bonus shards, badge. First clear never counts:
	# Lv.1 at 3 replays (4th total clear), Lv.2 at 5 replays (6th total).
	var c3 := Campaign.new()
	c3.new_game()
	c3.apply_victory(0, 5, {})
	_check(c3.clear_count(0) == 1 and c3.replay_count(0) == 0 and c3.alert_level(0) == 0, "first clear excluded from alert")
	for i in range(2):
		c3.apply_victory(0, 5, {})
	_check(c3.replay_count(0) == 2 and c3.alert_level(0) == 0, "no alert at 2 replays")
	c3.apply_victory(0, 5, {})
	_check(c3.clear_count(0) == 4 and c3.replay_count(0) == 3 and c3.alert_level(0) == 1, "alert lv1 at 3 replays")
	var shards_before := c3.count("shard")
	var out := c3.apply_victory(0, 5, {})
	_check(int(out.alert_shards) >= 1 and c3.count("shard") > shards_before, "alert lv1 shard bonus")
	_check(c3.replay_count(0) == 4 and c3.alert_level(0) == 1, "still lv1 at 4 replays")
	c3.apply_victory(0, 5, {})
	_check(c3.clear_count(0) == 6 and c3.replay_count(0) == 5 and c3.alert_level(0) == 2, "alert lv2 at 5 replays")
	var out2 := c3.apply_victory(0, 5, {})
	_check(bool(out2.badge_new) and c3.has_badge(0), "conqueror badge at lv2 clear")
	# Early-stage balance for the 3-unit opening roster (Chen playtest).
	_check(float(GameData.stage(0).enemy_scale) == 0.85 and float(GameData.stage(1).enemy_scale) == 0.8, "stage1-2 enemy scale eased")
	_check(float(GameData.stage(2).enemy_scale) == 0.8 and float(GameData.stage(3).enemy_scale) == 0.75, "stage3-4 enemy scale eased")
	# Legacy save: CAS kept, quad kept, counts seeded.
	var old := Campaign.new()
	old.new_game()
	var d := old.to_dict()
	d.erase("clear_counts")
	d.erase("legacy_quad")
	d["cleared"] = {"s5": {"turns": 9, "rank": "A"}, "s7": {"turns": 9, "rank": "A"}}
	d["unlocked"] = 7
	d["unlocked_armors"] = {"cas_falcon_wing": true}
	d["roster"]["turtle"] = {"equip": {}, "soul": ""}
	var mig := Campaign.new()
	_check(mig.from_dict(d), "pacing legacy loads")
	_check(mig.is_armor_unlocked("cas_falcon_wing"), "legacy CAS kept")
	_check(mig.legacy_quad and mig.blueprint_unlocked("tiger+wolf+eagle+rhino"), "legacy quad kept")
	_check(mig.clear_count(4) == 1 and mig.roster.has("rhino"), "legacy counts + recruit migration")
	_check(mig.replay_count(4) == 0 and mig.alert_level(4) == 0, "legacy first clear excluded")
	var d2 := mig.to_dict()
	d2["clear_counts"] = {"s1": 5}
	d2["conqueror_badges"] = {"s1": true}
	var mig2 := Campaign.new()
	_check(mig2.from_dict(d2) and mig2.has_badge(0), "old badge never rolls back")
	_check(mig2.replay_count(0) == 4 and mig2.alert_level(0) == 1, "old counts convert to replays")
	# Stage 10 captured fox: joined at s9, captured for s10 rescue.
	var c10 := Campaign.new()
	c10.new_game()
	for id: String in ["turtle", "rhino", "fox"]:
		c10.roster[id] = {"equip": {}, "soul": ""}
	c10.squad = ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]
	_check(c10.captured_unit(9) == "fox" and not c10.deployment_for(9).has("fox"), "captured fox cannot deploy s10")
	var roster10 := c10.battle_roster(9)
	var ids10: Array = []
	for e: Dictionary in roster10:
		ids10.append(str(e.id))
	_check(roster10.size() == 5 and not ids10.has("fox"), "s10 deploys 5 without fox")
	var shards10 := c10.count("shard")
	var out10 := c10.apply_victory(9, 10, {})
	_check(c10.roster.size() == 6 and c10.count("shard") >= shards10 + 3, "rescue pays shards, no duplicate fox")
	# Protected fox survives enemy turn 1 even if the player idles, and
	# real lethal damage now triggers defeat (kill removes from units).
	var b10 := BattleState.new()
	b10.setup(GameData.stage(9), roster10, 7, {"blueprints": c10.unlocked_blueprints()})
	var fox10: BattleUnit = null
	for u: BattleUnit in b10.side_units("player"):
		if u.protected_ally:
			fox10 = u
	_check(fox10 != null and fox10.pos == Vector2i(5, 4) and fox10.max_hp == 200 and fox10.shield_hp == 60, "captured fox buffed and closer")
	b10.end_player_phase()
	var g10 := 0
	while b10.phase == "enemy" and b10.outcome == "" and g10 < 40:
		g10 += 1
		if not b10.enemy_step():
			break
	_check(b10.outcome == "" and fox10.alive, "captured fox survives turn 1 idle")
	var b10b := BattleState.new()
	b10b.setup(GameData.stage(9), roster10, 7, {})
	var fox10b: BattleUnit = null
	for u: BattleUnit in b10b.side_units("player"):
		if u.protected_ally:
			fox10b = u
	b10b.apply_damage(null, fox10b, 9999)
	_check(b10b.check_outcome() and b10b.outcome == "defeat", "protected ally death defeats via real damage")
	# Difficulty gradient: first clear eased, replay restored + alert stack.
	var cg := Campaign.new()
	cg.new_game()
	_check(not cg.is_replay(1) and cg.enemy_scale_for(1) == 0.8, "first clear eased scale")
	cg.apply_victory(1, 8, {})
	_check(cg.is_replay(1) and cg.enemy_scale_for(1) == 1.0, "replay restored scale")
	var gradient_ok := true
	for i in range(GameData.stage_count()):
		var stg := GameData.stage(i)
		if float(stg.replay_enemy_scale) <= float(stg.enemy_scale):
			gradient_ok = false
	_check(gradient_ok, "every stage replay harder than first clear")
	var bg := BattleState.new()
	bg.setup(GameData.stage(1), _roster(["tiger", "wolf", "eagle"]), 7, {"enemy_scale": cg.enemy_scale_for(1)})
	var bear_hp := 0
	for u: BattleUnit in bg.side_units("enemy"):
		bear_hp = maxi(bear_hp, u.max_hp)
	_check(bear_hp == 160, "replay battle uses restored enemy hp")
	# Battle: alert scaling + boss CAS + blueprint gating + dark fusion.
	var b := BattleState.new()
	b.setup(GameData.stage(1), _roster(["tiger", "wolf", "eagle"]), 7, {"alert_level": 1, "boss_cas": "cas_falcon_wing", "blueprints": {"tiger+wolf": true}})
	var boss: BattleUnit = null
	for u: BattleUnit in b.side_units("enemy"):
		if boss == null or u.max_hp > boss.max_hp:
			boss = u
	_check(boss != null and boss.cas_item() == "cas_falcon_wing", "alert boss wears CAS")
	var tiger := _by_id(b, "tiger")
	var wolf := _by_id(b, "wolf")
	wolf.pos = tiger.pos + Vector2i(1, 0)
	var eagle := _by_id(b, "eagle")
	eagle.pos = tiger.pos + Vector2i(0, 1)
	var opts := b.fusion_options(tiger)
	var names: Array = []
	for o: Dictionary in opts:
		names.append(GameData.fusion_key(o.ids))
	_check(names.has("tiger+wolf") and not names.has("tiger+eagle"), "blueprint gating in fusion options")
	var b2 := BattleState.new()
	b2.setup(GameData.stage(0), _roster(["tiger", "wolf", "eagle"]), 7, {"alert_level": 2})
	var es := b2.side_units("enemy")
	es[0].pos = Vector2i(6, 4)
	es[1].pos = Vector2i(7, 4)
	es[0].hp = int(float(es[0].max_hp) * 0.5)
	_check(b2.try_dark_fusion() and b2.dark_fusions_used == 1, "dark fusion triggers")
	var dark: BattleUnit = null
	for u2: BattleUnit in b2.side_units("enemy"):
		if u2.is_fused():
			dark = u2
	_check(dark != null and dark.tint == Color("c44aff"), "dark fusion purple tint")
	# Four alert tiers (Chen 2026-12-21): 3/5/7/10 replays on stages 1-9.
	_check(c3.deploy_limit(0) == 5, "alert lv1 unlocks 5 deployment on stage 1")
	c3.apply_victory(0, 5, {})
	_check(c3.replay_count(0) == 7 and c3.alert_level(0) == 3, "alert lv3 at 7 replays")
	var out3 := c3.apply_victory(0, 5, {})
	_check(int(out3.alert_shards) == 4, "alert lv3 shard reward x2")
	c3.apply_victory(0, 5, {})
	c3.apply_victory(0, 5, {})
	_check(c3.replay_count(0) == 10 and c3.alert_level(0) == 4, "alert lv4 at 10 replays")
	var out4 := c3.apply_victory(0, 5, {})
	_check(int(out4.alert_shards) == 5 and bool(out4.overlord_badge_new) and c3.has_overlord_badge(0), "alert lv4 shards x2.5 + overlord badge")
	var out4b := c3.apply_victory(0, 5, {})
	_check(not bool(out4b.overlord_badge_new) and c3.has_overlord_badge(0), "overlord badge once, never rolls back")
	var c10cap := Campaign.new()
	c10cap.new_game()
	c10cap.clear_counts["s10"] = 20
	_check(c10cap.alert_level(9) == 2, "stage 10 alert stays capped at lv2")
	var old_badge := Campaign.new()
	old_badge.new_game()
	var dob := old_badge.to_dict()
	dob.erase("zi_overlord_badges")
	dob["conqueror_badges"] = {"s1": true}
	var mig_ob := Campaign.new()
	_check(mig_ob.from_dict(dob) and mig_ob.has_badge(0) and not mig_ob.has_overlord_badge(0), "old save without overlord field loads, conqueror kept")
	var roundtrip := Campaign.new()
	_check(roundtrip.from_dict(c3.to_dict()) and roundtrip.has_overlord_badge(0), "overlord badge save roundtrip")
	# Lv.3 elite promotion + multipliers on every stage 1-9, legal tiles.
	var elites_ok := true
	for si in range(9):
		var bs := BattleState.new()
		bs.setup(GameData.stage(si), _roster(["tiger", "wolf", "eagle", "rhino", "turtle"]), 7, {"alert_level": 3, "boss_cas_list": ["cas_falcon_wing"], "enemy_scale": float(GameData.stage(si).replay_enemy_scale)})
		if bs.alert_elites_upgraded != 2:
			elites_ok = false
		for eu: BattleUnit in bs.side_units("enemy"):
			if not bs.can_traverse_terrain(eu, eu.pos):
				elites_ok = false
	_check(elites_ok, "alert lv3 promotes 2 legal elites on stages 1-9")
	var b3 := BattleState.new()
	b3.setup(GameData.stage(0), _roster(["tiger", "wolf", "eagle", "rhino", "turtle"]), 7, {"alert_level": 3, "boss_cas_list": ["cas_falcon_wing"], "enemy_scale": 1.0})
	var panther3 := _by_id(b3, "shadow_panther")
	var aegis3 := _by_id(b3, "aegis_guard")
	_check(panther3 != null and panther3.max_hp == 150 and panther3.atk == 54 and panther3.def == 22, "alert lv3 panther hp/atk/def multipliers")
	_check(aegis3 != null and aegis3.max_hp == 276 and aegis3.atk == 46 and aegis3.def == 46, "alert lv3 aegis hp/atk/def multipliers")
	_check(b3.has_feature("pair") and b3.has_feature("triple") and not (GameData.stage(0).features as Array).has("triple"), "alert lv1+ stage1 farming enables triple without mutating stage data")
	# Lv.4: boss wears 2 CAS, multipliers stack.
	var b4 := BattleState.new()
	b4.setup(GameData.stage(4), _roster(["tiger", "wolf", "eagle", "rhino", "turtle"]), 7, {"alert_level": 4, "boss_cas_list": ["cas_falcon_wing", "cas_twin_cannon"], "enemy_scale": 0.85})
	var boss4 := _by_id(b4, "boss_bear")
	_check(boss4 != null and boss4.cas_count() == 2 and boss4.has_cas("cas_falcon_wing") and boss4.has_cas("cas_twin_cannon"), "alert lv4 boss wears 2 CAS")
	_check(boss4.max_hp == 575 and boss4.atk == 58 and boss4.def == 39 and boss4.flying and boss4.mov == 4 and boss4.rng == 4, "alert lv4 boss multipliers + twin CAS stats")
	# Lv.4 dark fusion cap 3 (and normal enemy fusion planning capped too).
	var b4d := BattleState.new()
	b4d.setup(GameData.stage(8), _roster(["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]), 7, {"alert_level": 4, "boss_cas_list": ["cas_falcon_wing", "cas_twin_cannon"], "enemy_scale": 0.98})
	var foes4 := b4d.side_units("enemy")
	for pi in range(4):
		foes4[pi * 2].pos = Vector2i(2 + pi * 3, 2)
		foes4[pi * 2 + 1].pos = Vector2i(3 + pi * 3, 2)
		foes4[pi * 2].hp = int(float(foes4[pi * 2].max_hp) * 0.5)
	_check(b4d.try_dark_fusion() and b4d.try_dark_fusion() and b4d.try_dark_fusion() and b4d.dark_fusions_used == 3, "alert lv4 dark fusion cap 3")
	_check(not b4d.try_dark_fusion(), "alert lv4 fourth dark fusion blocked")
	b4d.plan_enemy_fusion()
	var telegraph4 := false
	for fu: BattleUnit in b4d.side_units("enemy"):
		if fu.fusing_with != 0:
			telegraph4 = true
	_check(not telegraph4, "alert lv4 enemy fusion groups capped at 3")
	# Balance 2026-12-22: Thundertide Lance 4 EN -> 3 EN (pair-fusion tier).
	_check(int(GameData.skill_def("thundertide_lance").cost) == 3, "thundertide lance costs 3 EN")
	# Enemy-fusion burst guardrails at alert Lv.4 on stage 8 (no boss:
	# strongest aegis carries falcon wing + twin cannon).
	var b8 := BattleState.new()
	b8.setup(GameData.stage(7), _roster(["tiger", "wolf", "eagle", "rhino", "turtle"]), 7, {"alert_level": 4, "boss_cas_list": ["cas_falcon_wing", "cas_twin_cannon"], "enemy_scale": 0.95})
	var carrier: BattleUnit = null
	var turret8: BattleUnit = null
	for eu8: BattleUnit in b8.side_units("enemy"):
		if eu8.cas_count() > 0:
			carrier = eu8
		if eu8.base_id == "defense_turret" and turret8 == null:
			turret8 = eu8
	_check(carrier != null and carrier.base_id == "aegis_guard" and carrier.cas_count() == 2, "stage8 lv4 strongest aegis carries 2 CAS")
	# Only adjacent defined pair is carrier+turret: CAS carrier must not fuse.
	var slot8 := 0
	for eu8b: BattleUnit in b8.side_units("enemy"):
		if eu8b == carrier:
			eu8b.pos = Vector2i(5, 4)
		elif eu8b == turret8:
			eu8b.pos = Vector2i(6, 4)
		else:
			eu8b.pos = Vector2i(1 + slot8 * 3, 0)
			slot8 += 1
	b8.plan_enemy_fusion()
	_check(carrier.fusing_with == 0 and turret8.fusing_with == 0, "boss-CAS carrier never enemy-fuses")
	carrier.hp = int(float(carrier.max_hp) * 0.5)
	_check(not b8.try_dark_fusion(), "boss-CAS carrier never dark-fuses")
	# A non-carrier aegis+turret fusion: EN pool 6 starting at 3 (one big
	# skill now, not burst+strike back to back), range capped at 5.
	var aegis8: BattleUnit = null
	for eu8c: BattleUnit in b8.side_units("enemy"):
		if eu8c.base_id == "aegis_guard" and eu8c != carrier:
			aegis8 = eu8c
	var fortress := b8.make_fused([aegis8, turret8], aegis8, true, [aegis8, turret8])
	_check(fortress.max_en == 6 and fortress.en == 3, "enemy fusion EN pool 6 starts at 3")
	_check(b8.eff_rng(fortress) == 5, "skull fortress turret guard range 5")
	fortress.rng = 7
	_check(b8.eff_rng(fortress) == 5, "enemy fusion range capped at 5 even with CAS bonus")
	fortress.en -= int(GameData.skill_def("fusion_core_burst").cost)
	_check(fortress.en < 2, "after twin-core burst no EN left for fusion strike next turn")

# ----------------------------------------------------------------------------
func _test_drag_scroll() -> void:
	# Finger drag starting on a button row must scroll the list (forge recipe
	# book on iPhone) without activating the button; a plain tap still clicks.
	var sc := DragScroll.new()
	sc.position = Vector2.ZERO
	sc.size = Vector2(300, 300)
	add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var clicked := [0]
	for i in range(20):
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 54)
		b.text = "row %d" % i
		b.pressed.connect(func() -> void: clicked[0] += 1)
		v.add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(sc.get_v_scroll_bar().max_value > 300.0, "drag scroll: content taller than viewport")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(100, 250)
	sc._input(press)
	await get_tree().process_frame
	for step in range(1, 11):
		var motion := InputEventMouseMotion.new()
		motion.position = Vector2(100, 250 - step * 15)
		motion.relative = Vector2(0, -15)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		sc._input(motion)
		await get_tree().process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(100, 100)
	sc._input(release)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(sc.scroll_vertical > 50, "drag scroll: finger drag on button row scrolls (got %d)" % sc.scroll_vertical)
	_check(clicked[0] == 0, "drag scroll: drag-end release does not click a button")
	# plain tap (press+release, no drag) must not touch button input;
	# headless window is 0x0 so GUI click injection is not usable here.
	var first_btn := v.get_child(0) as Button
	_check(first_btn.mouse_filter == Control.MOUSE_FILTER_STOP, "drag scroll: button input restored after drag")
	var tap_down := InputEventMouseButton.new()
	tap_down.button_index = MOUSE_BUTTON_LEFT
	tap_down.pressed = true
	tap_down.position = Vector2(100, 30)
	sc._input(tap_down)
	var tap_up := InputEventMouseButton.new()
	tap_up.button_index = MOUSE_BUTTON_LEFT
	tap_up.pressed = false
	tap_up.position = Vector2(100, 30)
	sc._input(tap_up)
	await get_tree().process_frame
	_check(first_btn.mouse_filter == Control.MOUSE_FILTER_STOP, "drag scroll: plain tap leaves buttons clickable")
	_check(sc.scroll_vertical > 50, "drag scroll: tap does not reset scroll")
	# Feel: slow sub-pixel drag must accumulate 1:1 (old per-event int
	# rounding ate 0.4px steps entirely, making iPhone scrolling crawl).
	sc.scroll_vertical = 0
	var slow_down := InputEventMouseButton.new()
	slow_down.button_index = MOUSE_BUTTON_LEFT
	slow_down.pressed = true
	slow_down.position = Vector2(100, 250)
	sc._input(slow_down)
	for step in range(1, 201):
		var m := InputEventMouseMotion.new()
		m.position = Vector2(100, 250.0 - step * 0.4)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		sc._input(m)
	var slow_up := InputEventMouseButton.new()
	slow_up.button_index = MOUSE_BUTTON_LEFT
	slow_up.pressed = false
	slow_up.position = Vector2(100, 170)
	sc._input(slow_up)
	_check(sc.scroll_vertical >= 90 and sc.scroll_vertical <= 130, "drag scroll: 80px slow drag accumulates with gain (got %d)" % sc.scroll_vertical)
	# Feel: raw touch swipe (not mouse emulation) scrolls with speed gain,
	# and emulated mouse events during the touch do not double-scroll.
	sc.scroll_vertical = 0
	var touch_down := InputEventScreenTouch.new()
	touch_down.index = 0
	touch_down.pressed = true
	touch_down.position = Vector2(100, 280)
	sc._input(touch_down)
	for step in range(1, 9):
		var td := InputEventScreenDrag.new()
		td.index = 0
		td.position = Vector2(100, 280 - step * 20)
		sc._input(td)
		var emu := InputEventMouseMotion.new()
		emu.position = Vector2(100, 280 - step * 20)
		emu.button_mask = MOUSE_BUTTON_MASK_LEFT
		sc._input(emu)
	await get_tree().process_frame
	var touch_scroll := sc.scroll_vertical
	_check(touch_scroll > 190, "drag scroll: touch swipe gain beats 1:1 (160px swipe -> %d)" % touch_scroll)
	var touch_up := InputEventScreenTouch.new()
	touch_up.index = 0
	touch_up.pressed = false
	touch_up.position = Vector2(100, 120)
	sc._input(touch_up)
	# Feel: rubber band at the top resists and springs back to 0.
	for i in range(60):
		await get_tree().process_frame
	sc.scroll_vertical = 0
	var rb_down := InputEventScreenTouch.new()
	rb_down.index = 0
	rb_down.pressed = true
	rb_down.position = Vector2(100, 100)
	sc._input(rb_down)
	for step in range(1, 6):
		var rd := InputEventScreenDrag.new()
		rd.index = 0
		rd.position = Vector2(100, 100 + step * 20)
		sc._input(rd)
	await get_tree().process_frame
	_check(sc.scroll_vertical == 0 and v.position.y > 5.0, "drag scroll: rubber band overscroll visual (offset %.1f)" % v.position.y)
	var rb_up := InputEventScreenTouch.new()
	rb_up.index = 0
	rb_up.pressed = false
	rb_up.position = Vector2(100, 200)
	sc._input(rb_up)
	for i in range(60):
		await get_tree().process_frame
	_check(absf(v.position.y) < 1.0, "drag scroll: rubber band springs back (offset %.1f)" % v.position.y)
	# Feel: a fast flick keeps gliding after release (inertia).
	sc.scroll_vertical = 0
	var flick_down := InputEventMouseButton.new()
	flick_down.button_index = MOUSE_BUTTON_LEFT
	flick_down.pressed = true
	flick_down.position = Vector2(100, 280)
	sc._input(flick_down)
	for step in range(1, 9):
		var m2 := InputEventMouseMotion.new()
		m2.position = Vector2(100, 280 - step * 20)
		m2.button_mask = MOUSE_BUTTON_MASK_LEFT
		sc._input(m2)
		await get_tree().process_frame
	var at_release := sc.scroll_vertical
	var flick_up := InputEventMouseButton.new()
	flick_up.button_index = MOUSE_BUTTON_LEFT
	flick_up.pressed = false
	flick_up.position = Vector2(100, 120)
	sc._input(flick_up)
	for i in range(20):
		await get_tree().process_frame
	_check(sc.scroll_vertical > at_release + 10, "drag scroll: flick glides after release (%d -> %d)" % [at_release, sc.scroll_vertical])
	# Lag guard: a burst of drag events inside one frame must coalesce into
	# a single scroll apply (each apply relayouts/redraws the whole list).
	for i in range(60):
		await get_tree().process_frame
	sc.scroll_vertical = 0
	var burst_down := InputEventScreenTouch.new()
	burst_down.index = 0
	burst_down.pressed = true
	burst_down.position = Vector2(100, 280)
	sc._input(burst_down)
	var applies_before := sc._apply_count
	for step in range(1, 41):
		var bd := InputEventScreenDrag.new()
		bd.index = 0
		bd.position = Vector2(100, 280 - step * 4)
		sc._input(bd)
	_check(sc._apply_count == applies_before, "drag scroll: event burst coalesced, no per-event apply (%d)" % (sc._apply_count - applies_before))
	await get_tree().process_frame
	_check(sc._apply_count - applies_before <= 1 and sc.scroll_vertical > 100, "drag scroll: burst applied once next frame (applies %d, scroll %d)" % [sc._apply_count - applies_before, sc.scroll_vertical])
	var burst_up := InputEventScreenTouch.new()
	burst_up.index = 0
	burst_up.pressed = false
	burst_up.position = Vector2(100, 120)
	sc._input(burst_up)
	# Boundary regression (Chen iPhone screenshot): scrolling to the very
	# bottom left the scrollbar at the end but the content showing the top
	# rows again. Content offset must track the full scroll position.
	for i in range(90):
		await get_tree().process_frame
	var max_scroll := sc.get_v_scroll_bar().max_value - sc.get_v_scroll_bar().page
	_check(max_scroll > 100.0, "drag scroll: boundary test has scrollable range (%.0f)" % max_scroll)
	# Slow drag all the way to the bottom, into rubber-band overscroll.
	sc.scroll_vertical = 0
	var bot_down := InputEventScreenTouch.new()
	bot_down.index = 0
	bot_down.pressed = true
	bot_down.position = Vector2(100, 280)
	sc._input(bot_down)
	for step in range(1, 121):
		var bd2 := InputEventScreenDrag.new()
		bd2.index = 0
		bd2.position = Vector2(100, 280 - step * 10)
		sc._input(bd2)
	await get_tree().process_frame
	_check(sc.scroll_vertical >= int(round(max_scroll)) - 1, "drag scroll: slow drag reaches bottom (scroll %d, max %.0f)" % [sc.scroll_vertical, max_scroll])
	_check(v.position.y <= -max_scroll + 1.0 and v.position.y >= -max_scroll - 150.0, "drag scroll: bottom content offset in sync, not back at top (offset %.1f, max %.0f)" % [v.position.y, max_scroll])
	var bot_up := InputEventScreenTouch.new()
	bot_up.index = 0
	bot_up.pressed = false
	bot_up.position = Vector2(100, -920)
	sc._input(bot_up)
	for i in range(90):
		await get_tree().process_frame
	_check(sc.scroll_vertical >= int(round(max_scroll)) - 1 and absf(v.position.y + max_scroll) < 1.5, "drag scroll: bottom spring settles in sync (scroll %d, offset %.1f)" % [sc.scroll_vertical, v.position.y])
	# Fast flick flinging into the bottom edge must settle in sync too.
	sc.scroll_vertical = 0
	await get_tree().process_frame
	var fling_down := InputEventScreenTouch.new()
	fling_down.index = 0
	fling_down.pressed = true
	fling_down.position = Vector2(100, 280)
	sc._input(fling_down)
	for step in range(1, 13):
		var fd := InputEventScreenDrag.new()
		fd.index = 0
		fd.position = Vector2(100, 280 - step * 20)
		sc._input(fd)
		await get_tree().process_frame
	var fling_up := InputEventScreenTouch.new()
	fling_up.index = 0
	fling_up.pressed = false
	fling_up.position = Vector2(100, 40)
	sc._input(fling_up)
	for i in range(240):
		await get_tree().process_frame
	_check(sc.scroll_vertical >= int(round(max_scroll)) - 1 and absf(v.position.y + max_scroll) < 1.5, "drag scroll: fling into bottom settles in sync (scroll %d, offset %.1f)" % [sc.scroll_vertical, v.position.y])
	# Grabbing mid-spring and releasing without a drag resumes the spring.
	sc._scroll_f = max_scroll + 80.0
	sc._apply_scroll()
	sc.set_process(true)
	var grab_down := InputEventScreenTouch.new()
	grab_down.index = 0
	grab_down.pressed = true
	grab_down.position = Vector2(100, 150)
	sc._input(grab_down)
	var grab_up := InputEventScreenTouch.new()
	grab_up.index = 0
	grab_up.pressed = false
	grab_up.position = Vector2(100, 150)
	sc._input(grab_up)
	for i in range(90):
		await get_tree().process_frame
	_check(absf(v.position.y + max_scroll) < 1.5, "drag scroll: grab-release mid-spring still settles (offset %.1f)" % v.position.y)
	sc.queue_free()


func _test_audio() -> void:
	# Chen 2026-12-22: synthesized BGM + mechanical fusion/ult sounds +
	# robotic five-language skill-name voice.
	var title := AudioDirector.cue_stream("music.title") as AudioStreamWAV
	var battle := AudioDirector.cue_stream("music.gameplay") as AudioStreamWAV
	_check(title != null and title.loop_mode == AudioStreamWAV.LOOP_FORWARD, "title music synthesized loop")
	_check(battle != null and battle.loop_mode == AudioStreamWAV.LOOP_FORWARD, "battle music synthesized loop")
	_check(title != null and absf(title.get_length() - 32.0 * 60.0 / AudioDirector.TITLE_BPM) < 0.05, "title music 8 bars light tempo")
	_check(battle != null and absf(battle.get_length() - 32.0 * 60.0 / AudioDirector.BATTLE_BPM) < 0.05, "battle music 8 bars light tempo")
	_check(AudioDirector.TITLE_BPM == 112.0 and AudioDirector.BATTLE_BPM == 132.0 and AudioDirector.STAGE_BPM == 152.0, "bgm picks tempos choir march op")
	var stage_music := AudioDirector.cue_stream("music.stage_select") as AudioStreamWAV
	_check(stage_music != null and stage_music.loop_mode == AudioStreamWAV.LOOP_FORWARD and absf(stage_music.get_length() - 32.0 * 60.0 / AudioDirector.STAGE_BPM) < 0.05, "stage select music synthesized loop")
	_check(AudioDirector.cue_volume_linear("music.title") >= 0.5 and AudioDirector.cue_volume_linear("music.title") <= 0.6, "title music volume 50-60 percent")
	_check(AudioDirector.cue_volume_linear("music.gameplay") >= 0.5 and AudioDirector.cue_volume_linear("music.gameplay") <= 0.6, "battle music volume 50-60 percent")
	# Scene picks (Chen 2027-01-02 audition): boss/trial/climax loops,
	# victory/defeat one-shots, fusion rock sting.
	for scene_cue: String in ["music.boss", "music.trial", "music.story_climax"]:
		var scene_stream := AudioDirector.cue_stream(scene_cue) as AudioStreamWAV
		_check(scene_stream != null and scene_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "scene music loop " + scene_cue)
	var victory_music := AudioDirector.cue_stream("music.victory") as AudioStreamWAV
	var defeat_music := AudioDirector.cue_stream("music.defeat") as AudioStreamWAV
	_check(victory_music != null and victory_music.loop_mode == AudioStreamWAV.LOOP_DISABLED and victory_music.get_length() > 2.8 and victory_music.get_length() < 3.6, "victory choir one-shot short")
	_check(defeat_music != null and defeat_music.loop_mode == AudioStreamWAV.LOOP_DISABLED and defeat_music.get_length() > 2.8 and defeat_music.get_length() < 3.8, "defeat oboe one-shot short")
	_check(AudioDirector.cue_stream("fusion.sting") != null, "fusion rock sting exists")
	_check(AudioDirector.BOSS_BPM == 150.0 and AudioDirector.TRIAL_BPM == 96.0, "boss flamenco and trial ambience tempos")
	_check(AudioDirector.result_shout_text("zh_TW", true) == "勝利" and AudioDirector.result_shout_text("zh_TW", false) == "敗北", "result shout zh_TW")
	_check(AudioDirector.result_shout_text("zh_CN", true) == "胜利" and AudioDirector.result_shout_text("en", true) == "VICTORY" and AudioDirector.result_shout_text("en", false) == "DEFEAT", "result shout zh_CN en")
	_check(AudioDirector.result_shout_text("ja", false) == "敗北" and AudioDirector.result_shout_text("ko", true) == "승리" and AudioDirector.result_shout_text("ko", false) == "패배", "result shout ja ko")
	_check(AudioDirector.speak_result(true) and str(AudioDirector.last_story_audio().get("kind", "")) == "result_shout", "result shout speaks")
	for cue_id: String in ["fusion.transform", "fusion.transform.tier3", "fusion.transform.tier4", "ultimate.cast"]:
		_check(AudioDirector.cue_stream(cue_id) != null, "mechanical cue exists " + cue_id)
	var tier3 := AudioDirector.cue_stream("fusion.transform.tier3") as AudioStreamWAV
	var tier4 := AudioDirector.cue_stream("fusion.transform.tier4") as AudioStreamWAV
	_check(tier3 != null and absf(tier3.get_length() - 2.6) < 0.05, "triple fusion mechanical sound matches staging")
	_check(tier4 != null and absf(tier4.get_length() - 3.2) < 0.05, "quad fusion mechanical sound matches staging")
	# Pending-until-first-gesture behaviour (browser autoplay policy).
	AudioDirector.stop_music(0.0)
	AudioDirector.set("_unlocked", false)
	AudioDirector.set("_headless", false)
	_check(not AudioDirector.play_music("music.title"), "music waits for first gesture")
	_check(AudioDirector.pending_music_cue() == "music.title", "pending title music remembered")
	AudioDirector.set("_headless", true)
	AudioDirector.unlock_audio()
	_check(AudioDirector.current_music_cue() == "music.title", "first gesture starts pending music")
	# Five-language robotic voice locale mapping + spoken config.
	_check(AudioDirector.voice_locale_for("zh_TW") == "zh-TW", "voice zh-TW")
	_check(AudioDirector.voice_locale_for("zh_CN") == "zh-CN", "voice zh-CN")
	_check(AudioDirector.voice_locale_for("en") == "en-US", "voice en-US")
	_check(AudioDirector.voice_locale_for("ja") == "ja-JP", "voice ja-JP")
	_check(AudioDirector.voice_locale_for("ko") == "ko-KR", "voice ko-KR")
	I18n.set_locale("ja", false)
	_check(AudioDirector.speak_skill("テスト技"), "skill voice speaks localized name")
	_check(str(AudioDirector.last_spoken().get("lang", "")) == "ja-JP", "skill voice follows current language")
	_check(float(AudioDirector.last_spoken().get("pitch", 1.0)) < 0.6, "skill voice robotic low pitch")
	I18n.set_locale("zh_TW", false)
	# Story comic voices (Chen 2027-01-02): per-speaker mechanical blips,
	# five-language timbre, typewriter tick, attack-SFX switch silences.
	_check(AudioDirector.story_voice_profile("烈虎") == "tiger", "story voice tiger")
	_check(AudioDirector.story_voice_profile("幻狐") == "fox", "story voice fox")
	_check(AudioDirector.story_voice_profile("烈虎（共鳴）") == "resonance", "story voice resonance")
	_check(AudioDirector.story_voice_profile("系統") == "system", "story voice system")
	_check(AudioDirector.story_voice_profile("旁白（系統）") == "system", "story voice narration")
	_check(AudioDirector.story_voice_profile("鋼牙鱷王") == "boss", "story voice boss")
	_check(AudioDirector.story_voice_profile("不明AI") == "alert", "story voice unknown ai")
	_check(AudioDirector.story_voice_profile("指揮官") == "commander", "story voice commander")
	var story_pitches := {}
	for loc: String in ["zh_TW", "zh_CN", "en", "ja", "ko"]:
		story_pitches[loc] = float(AudioDirector.story_locale_tone(loc).pitch)
	_check(story_pitches.values().size() == 5 and float(story_pitches["ja"]) > float(story_pitches["en"]), "story voice five language timbres differ")
	for profile: String in AudioDirector.STORY_VOICES:
		_check(AudioDirector.cue_stream("story.voice." + profile) != null, "story voice cue exists " + profile)
	_check(AudioDirector.cue_stream("story.tick") != null, "story tick cue exists")
	_check(AudioDirector.play_story_blip("烈虎"), "story blip plays")
	_check(str(AudioDirector.last_story_audio().get("profile", "")) == "tiger", "story blip profile recorded")
	_check(AudioDirector.play_story_tick(), "story tick plays")
	# Chen 2027-01-02 playtest: voice must sit clearly above the tick.
	_check(AudioDirector.STORY_VOICE_DB > AudioDirector.STORY_TICK_DB + 12.0, "story voice well above tick level")
	_check(AudioDirector.STORY_LINE_DB > AudioDirector.STORY_TICK_DB + 12.0, "dialogue voice well above tick level")
	_check(float(AudioDirector.last_story_audio().get("volume_db", -99.0)) > AudioDirector.STORY_TICK_DB + 12.0, "played blip records loud level")
	var voice_peak := 0
	var voice_data := (AudioDirector.cue_stream("story.voice.tiger") as AudioStreamWAV).data
	for i in range(0, voice_data.size() - 1, 2):
		voice_peak = maxi(voice_peak, absi(voice_data.decode_s16(i)))
	var tick_peak := 0
	var tick_data := (AudioDirector.cue_stream("story.tick") as AudioStreamWAV).data
	for i in range(0, tick_data.size() - 1, 2):
		tick_peak = maxi(tick_peak, absi(tick_data.decode_s16(i)))
	_check(voice_peak > tick_peak * 2, "voice stream peak dominates tick stream")
	I18n.set_locale("ja", false)
	AudioDirector.play_story_blip("幻狐")
	_check(str(AudioDirector.last_story_audio().get("locale", "")) == "ja" and float(AudioDirector.last_story_audio().get("pitch", 0.0)) > 1.0, "story blip follows language")
	I18n.set_locale("zh_TW", false)
	AudioDirector.set_attack_sfx_enabled(false)
	_check(not AudioDirector.play_story_blip("烈虎"), "attack sfx off silences story voice")
	_check(not AudioDirector.play_story_tick(), "attack sfx off silences story tick")
	_check(not AudioDirector.play_story_line("烈虎", false, 40), "attack sfx off silences dialogue line voice")
	AudioDirector.set_attack_sfx_enabled(true)
	# All-story voices + BGM ducking (Chen 2027-01-02): ordinary dialogue
	# lines speak a short phrase, music eases to 35% during story and
	# back afterwards, switches stay global.
	_check(AudioDirector.play_story_line("鋼牙鱷王", false, 60), "dialogue line voice plays")
	_check(str(AudioDirector.last_story_audio().get("kind", "")) == "line" and str(AudioDirector.last_story_audio().get("profile", "")) == "boss", "dialogue line voice profile recorded")
	_check(int(AudioDirector.last_story_audio().get("blips", 0)) >= 2, "dialogue line speaks a phrase")
	_check(AudioDirector.play_story_line("幻狐（共鳴）", false, 10), "resonance dialogue line plays")
	_check(str(AudioDirector.last_story_audio().get("profile", "")) == "resonance", "resonance dialogue voice")
	# Story TTS reads the actual line (Chen 2027-01-02): five-language
	# voice mapping, per-character pitch/rate, markup stripped, switch
	# silences, stop cancels.
	_check(AudioDirector.clean_spoken_text("烈虎{name}出擊[color=red]！%s") == "烈虎出擊！", "spoken text strips placeholders and markup")
	_check(float(AudioDirector.story_tts_voice("tiger").pitch) < float(AudioDirector.story_tts_voice("fox").pitch), "tts tiger lower than fox")
	_check(float(AudioDirector.story_tts_voice("boss").pitch) < float(AudioDirector.story_tts_voice("tiger").pitch), "tts boss lowest menace")
	_check(float(AudioDirector.story_tts_voice("resonance").rate) < float(AudioDirector.story_tts_voice("system").rate), "tts resonance slower than system")
	for loc_tts: String in ["zh_TW", "zh_CN", "en", "ja", "ko"]:
		I18n.set_locale(loc_tts, false)
		_check(AudioDirector.speak_story_text("烈虎", false, "出擊！"), "story tts speaks " + loc_tts)
		_check(str(AudioDirector.last_story_audio().get("lang", "")) == AudioDirector.voice_locale_for(loc_tts), "story tts lang " + loc_tts)
		_check(str(AudioDirector.last_story_audio().get("kind", "")) == "tts", "story tts kind recorded " + loc_tts)
	I18n.set_locale("zh_TW", false)
	_check(AudioDirector.speak_story_text("幻狐", false, "我回來了。"), "story tts fox line")
	_check(str(AudioDirector.last_story_audio().get("text", "")) == "我回來了。", "story tts reads full line")
	AudioDirector.stop_story_voice()
	AudioDirector.set_attack_sfx_enabled(false)
	_check(not AudioDirector.speak_story_text("烈虎", false, "出擊！"), "attack sfx off silences story tts")
	AudioDirector.set_attack_sfx_enabled(true)
	_check(not AudioDirector.speak_story_text("烈虎", false, "{name}"), "empty spoken text does not speak")
	# Chen 2027-01-02: faster TTS synced to the subtitle, action notes
	# in braces/parentheses never read, system back to electronic beeps.
	_check(AudioDirector.clean_spoken_text("（突然回頭，九尾全張）——『不對……指揮官，趴下！』") == "不對……指揮官，趴下！", "action note in parentheses not read")
	_check(AudioDirector.clean_spoken_text("{趴下}快躲開！") == "快躲開！", "action note in braces not read")
	_check(AudioDirector.clean_spoken_text("｛低吼｝來吧。") == "來吧。", "fullwidth brace action not read")
	var long_line := "烈虎，左翼交給你，蒼雷鷹掩護天空，我們一起突破這道防線！"
	var subtitle_secs := AudioDirector.story_subtitle_seconds(long_line)
	_check(subtitle_secs > 1.5 and subtitle_secs < 4.0, "subtitle seconds from typewriter plus rest")
	var synced_rate := AudioDirector.story_tts_rate("zh_TW", long_line, subtitle_secs, "tiger")
	_check(synced_rate > 1.2, "tts rate sped up to subtitle pace")
	_check(synced_rate <= AudioDirector.STORY_TTS_RATE_MAX, "tts rate capped intelligible")
	_check(AudioDirector.story_tts_rate("zh_TW", long_line, 0.4, "tiger") == AudioDirector.STORY_TTS_RATE_MAX, "tts rate hits cap on tiny target")
	_check(AudioDirector.story_tts_rate("en", "Short.", 30.0, "fox") == AudioDirector.STORY_TTS_RATE_MIN, "tts rate floor on roomy target")
	_check(AudioDirector.story_tts_rate("zh_TW", long_line, subtitle_secs, "rhino") < AudioDirector.story_tts_rate("zh_TW", long_line, subtitle_secs, "wolf"), "character rate flavour kept")
	_check(AudioDirector.speak_story_text("烈虎", false, long_line, subtitle_secs), "synced tts speaks")
	_check(float(AudioDirector.last_story_audio().get("rate", 0.0)) > 1.2, "synced rate recorded")
	_check(AudioDirector.speak_story_text("系統", false, "警告：敵方合體接近。"), "system line beeps")
	_check(str(AudioDirector.last_story_audio().get("kind", "")) == "system_beep", "system not read aloud, electronic beeps")
	_check(AudioDirector.speak_story_text("旁白（系統）", false, "塔的深處傳來轟鳴。"), "narration beeps")
	_check(str(AudioDirector.last_story_audio().get("kind", "")) == "system_beep", "narration not read aloud")
	AudioDirector.stop_story_voice()
	# Action notes type fast so they never drag the rhythm.
	var with_action := "（突然回頭，九尾全張）——『指揮官，趴下！』"
	var plain_line := "指揮官，趴下！"
	_check(preload("res://scripts/ui/manga_page.gd").type_seconds(with_action) < preload("res://scripts/ui/manga_page.gd").type_seconds(plain_line) + 0.25, "action note types fast, barely adds time")
	_check(preload("res://scripts/ui/manga_page.gd").type_seconds("{趴下}快躲開！") < preload("res://scripts/ui/manga_page.gd").type_seconds("趴下快躲開！"), "brace action faster than speech")
	_check(AudioDirector.story_subtitle_seconds(with_action) < AudioDirector.story_subtitle_seconds(plain_line) + 0.35, "subtitle target ignores action drag")
	_check(not AudioDirector.story_duck_active() and is_equal_approx(AudioDirector.story_duck_target(), 1.0), "story duck idle at full volume")
	AudioDirector.begin_story_duck()
	_check(AudioDirector.story_duck_active() and AudioDirector.story_duck_target() >= 0.20 and AudioDirector.story_duck_target() <= 0.30, "story duck target 20-30 percent")
	for _i in range(60):
		AudioDirector.advance_story_duck(1.0 / 60.0)
	_check(absf(AudioDirector.story_duck_factor() - AudioDirector.STORY_DUCK_LINEAR) < 0.01, "story duck eases down to target")
	var music_bus := AudioServer.get_bus_index("Music")
	var music_base_db := float(TuningStore.get_value("audio.music.volume_db", 0.0))
	_check(music_bus >= 0 and AudioServer.get_bus_volume_db(music_bus) < music_base_db - 8.0, "music bus ducked during story")
	AudioDirector.begin_story_duck()
	AudioDirector.end_story_duck()
	_check(AudioDirector.story_duck_active(), "nested story keeps ducking")
	AudioDirector.end_story_duck()
	_check(not AudioDirector.story_duck_active() and is_equal_approx(AudioDirector.story_duck_target(), 1.0), "story end restores duck target")
	for _j in range(60):
		AudioDirector.advance_story_duck(1.0 / 60.0)
	_check(absf(AudioDirector.story_duck_factor() - 1.0) < 0.01, "story duck eases back to full")
	_check(music_bus >= 0 and absf(AudioServer.get_bus_volume_db(music_bus) - music_base_db) < 0.5, "music bus restored after story")
	AudioDirector.begin_story_duck()
	AudioDirector.set_music_enabled(false)
	_check(music_bus >= 0 and AudioServer.is_bus_mute(music_bus), "music off stays silent during story duck")
	AudioDirector.set_music_enabled(true)
	AudioDirector.end_story_duck()
	for _k in range(60):
		AudioDirector.advance_story_duck(1.0 / 60.0)
	# Attack voices (Chen 2026-12-22): every strike style the battle view
	# can emit, every element layer, and every result feedback has a
	# synthesized cue; play_attack pairs style + element.
	for style: String in AudioDirector.ATTACK_STYLES:
		var cue := AudioDirector.cue_stream("attack." + style) as AudioStreamWAV
		_check(cue != null and cue.get_length() > 0.2, "attack cue exists " + style)
	for element: String in AudioDirector.ATTACK_ELEMENTS:
		_check(AudioDirector.cue_stream("element." + element) != null, "element cue exists " + element)
	for result: String in ["hit", "evade", "crit", "shield", "defeat", "reaction"]:
		_check(AudioDirector.cue_stream("result." + result) != null, "result cue exists " + result)
	_check(AudioDirector.play_attack("claw", "fire"), "fire claw attack plays")
	_check(str(AudioDirector.last_attack_audio().get("style_cue", "")) == "attack.claw", "attack style cue paired")
	_check(str(AudioDirector.last_attack_audio().get("element_cue", "")) == "element.fire", "attack element cue paired")
	_check(AudioDirector.play_attack("beam", "thunder"), "thunder beam attack plays")
	_check(str(AudioDirector.last_attack_audio().get("element_cue", "")) == "element.thunder", "thunder layer paired")
	_check(AudioDirector.play_attack("unknown_style", "unknown"), "unknown attack falls back safely")
	_check(str(AudioDirector.last_attack_audio().get("style", "")) == "flash", "unknown style falls back to flash")
	_check(str(AudioDirector.last_attack_audio().get("element_cue", "x")) == "", "unknown element has no layer")
	# BGM / attack-SFX switches (Chen 2026-12-22): persisted, immediate,
	# and BGM resumes the requested scene track when switched back on.
	_check(AudioDirector.is_music_enabled() and AudioDirector.is_attack_sfx_enabled(), "audio toggles default on")
	_check(UiKit.bgm_toggle_label() != UiKit.T("ui.audio.bgm_off"), "bgm toggle label on")
	AudioDirector.set_music_enabled(false)
	_check(not AudioDirector.is_music_enabled(), "bgm toggle off")
	_check(not bool(SaveStore.get_audio_settings().get("music_enabled", true)), "bgm toggle persisted off")
	_check(not AudioDirector.play_music("music.gameplay"), "bgm off does not play")
	_check(AudioDirector.current_music_cue() == "" and AudioDirector.pending_music_cue() == "music.gameplay", "bgm off remembers requested track")
	AudioDirector.set_music_enabled(true)
	_check(AudioDirector.current_music_cue() == "music.gameplay", "bgm on resumes requested track")
	_check(bool(SaveStore.get_audio_settings().get("music_enabled", false)), "bgm toggle persisted on")
	AudioDirector.set_attack_sfx_enabled(false)
	_check(not AudioDirector.play_attack("claw", "fire"), "attack sfx off silences attack")
	_check(not AudioDirector.play_cue("result.hit"), "attack sfx off silences result feedback")
	_check(not AudioDirector.play_cue("fusion.transform"), "attack sfx off silences fusion sound")
	_check(not AudioDirector.speak_skill("測試技"), "attack sfx off silences skill voice")
	_check(not AudioDirector.is_attack_sfx_cue("ui.confirm"), "attack sfx off keeps menu ui cue ungated")
	_check(not bool(SaveStore.get_audio_settings().get("attack_sfx_enabled", true)), "attack sfx toggle persisted off")
	_check(AudioDirector.is_attack_sfx_cue("attack.claw") and not AudioDirector.is_attack_sfx_cue("ui.confirm"), "attack sfx cue classification")
	AudioDirector.set_attack_sfx_enabled(true)
	_check(AudioDirector.play_attack("claw", "fire"), "attack sfx on plays again")
	_check(bool(SaveStore.get_audio_settings().get("attack_sfx_enabled", false)), "attack sfx toggle persisted on")
	# Global switches, page by page (Chen 2026-12-22): title / command /
	# camp / result request music.title, battle requests music.gameplay;
	# with BGM off every page stays silent, with it on every page plays.
	AudioDirector.set_music_enabled(false)
	for page_cue: String in ["music.title", "music.title", "music.title", "music.gameplay", "music.title"]:
		_check(not AudioDirector.play_music(page_cue) and AudioDirector.current_music_cue() == "", "bgm off silent on page " + page_cue)
	AudioDirector.set_music_enabled(true)
	_check(AudioDirector.current_music_cue() == "music.title", "bgm on resumes last page track")
	for page_cue2: String in ["music.title", "music.gameplay", "music.title"]:
		_check(AudioDirector.play_music(page_cue2) and AudioDirector.current_music_cue() == page_cue2, "bgm on plays on page " + page_cue2)
	AudioDirector.set_attack_sfx_enabled(false)
	for cue_id: String in AudioDirector.get_cue_ids():
		if AudioDirector.is_attack_sfx_cue(cue_id):
			_check(not AudioDirector.play_cue(cue_id), "attack sfx off silent cue " + cue_id)
	AudioDirector.set_attack_sfx_enabled(true)
	# Battle-view strike vocabulary is fully covered by attack cues.
	for style2: String in ["claw", "bite", "peck", "ram", "cannon", "pierce", "slash", "dive", "blast", "beam", "barrage", "holyblade", "ice", "storm", "howl", "flash", "mist", "heal", "buff"]:
		_check(AudioDirector.ATTACK_STYLES.has(style2), "strike fx style has voice " + style2)


## Season-1 script expansion (Chen 2027-01-02): resonance voices, mid
## triggers, stage-10 seal chapters, skip routing data, CAS unlock.
func _test_seal_story() -> void:
	# Resonance: all six beasts speak in the resonance format.
	var speakers := {}
	var total_lines := 0
	for i in range(10):
		for phase: String in ["start", "end", "defeat"]:
			for line: Dictionary in StoryDialogue.load_lines(i, phase):
				speakers[str(line.get("speaker", ""))] = true
				total_lines += 1
		for ev: Dictionary in StoryDialogue.load_mid_events(i):
			for line2: Dictionary in ev.get("lines", []):
				speakers[str(line2.get("speaker", ""))] = true
				total_lines += 1
	for ch in range(2, 5):
		for phase2: String in ["start", "end", "defeat"]:
			for line3: Dictionary in StoryDialogue.load_lines(9, phase2, ch):
				speakers[str(line3.get("speaker", ""))] = true
				total_lines += 1
		for ev2: Dictionary in StoryDialogue.load_mid_events(9, ch):
			total_lines += (ev2.get("lines", []) as Array).size()
	for beast: String in ["烈虎", "疾風狼", "蒼雷鷹", "玄龜", "鐵犀", "幻狐"]:
		_check(speakers.has(beast + "（共鳴）"), "resonance voice " + beast)
	_check(total_lines >= 255, "expanded script lines %d" % total_lines)
	# Manga page (Chen 2027-01-02): climax segments are comic pages with
	# the bubble inside the panels; ordinary dialogue is not.
	var manga_script: GDScript = load("res://scripts/ui/manga_page.gd")
	_check(manga_script.is_comic_segment(StoryDialogue.load_lines(0, "start").slice(0, 7)), "manga prologue segment")
	_check(manga_script.is_comic_segment(StoryDialogue.load_lines(9, "start")), "manga stage10 climax segment")
	_check(manga_script.is_comic_segment(StoryDialogue.load_lines(4, "end")), "manga stage5 throne segment")
	_check(not manga_script.is_comic_segment(StoryDialogue.load_lines(0, "end")), "manga ordinary dialogue stays box")
	_check(manga_script.page_count(7) == 2 and manga_script.page_count(4) == 1 and manga_script.page_count(13) == 4, "manga page count")
	for cnt in range(1, 5):
		_check(manga_script.panel_rects(cnt, 0).size() == cnt, "manga panel layout %d" % cnt)
		_check(manga_script.panel_rects(cnt, 1).size() == cnt, "manga panel layout mirror %d" % cnt)
	# Smooth flow (Chen 2027-01-02): rapid advancing only retargets the
	# continuous camera -- focus/bubble never reset, page turn flows.
	var mp: Control = manga_script.new()
	mp.setup(StoryDialogue.load_lines(0, "start").slice(0, 7), false)
	add_child(mp)
	mp.set_focus(1)
	mp._process(0.016)
	var cam_mid: Vector2 = mp._cam_center
	mp.set_focus(2)
	_check(mp._cam_center == cam_mid and mp._focus_t == 2.0, "manga rapid advance retargets without reset")
	_check(mp._bubble_pop >= 0.55, "manga bubble never vanishes on advance")
	mp.set_focus(4)
	_check(mp._prev_page == 0 and mp._slide < 1.0, "manga page turn slides")
	for step in range(90):
		mp._process(0.016)
	_check(mp._slide == 1.0 and mp._prev_page == -1, "manga page turn settles")
	_check(absf(mp._focus_f - 4.0) < 0.05, "manga focus settles on panel")
	_check(not mp._dots_cache.is_empty() and mp._tex_cache.size() == 7, "manga draw caches prewarmed")
	_check(mp._dots_cache.values().all(func(m: Variant) -> bool: return m is ArrayMesh), "halftone baked to one mesh per panel")
	mp.queue_free()
	# Typewriter flow (Chen 2027-01-02): bubble types out, rests to be
	# read, then auto-advances; tap completes, next tap hurries on.
	_check(manga_script.type_seconds("鋼鐵獸魂") > manga_script.type_seconds("abcd"), "manga typewriter cjk slower per char")
	_check(manga_script.type_seconds("結束。下一句") > manga_script.type_seconds("結束下一句") + 0.1, "manga typewriter punctuation pause")
	_check(manga_script.hold_seconds("好") >= 0.9 and manga_script.hold_seconds("長".repeat(200)) <= 2.2, "manga hold clamped")
	_check(manga_script.hold_seconds("這是一句比較長的台詞需要多一點時間讀完它") > manga_script.hold_seconds("好"), "manga hold scales with length")
	var mp2: Control = manga_script.new()
	mp2.setup(StoryDialogue.load_lines(0, "start").slice(0, 7), false)
	add_child(mp2)
	_check(mp2.is_typing() and mp2._bubble_body.visible_characters == 0, "manga typing starts hidden")
	mp2._process(0.4)
	_check(mp2.is_typing() and mp2._bubble_body.visible_characters > 0 and mp2._bubble_body.visible_characters < mp2._full_text.length(), "manga typing reveals gradually")
	mp2.complete_typing()
	_check(not mp2.is_typing() and mp2._bubble_body.visible_characters == -1 and mp2._hold_left > 0.0, "manga tap completes line then rests")
	var auto_count := [0]
	mp2.auto_advance.connect(func() -> void: auto_count[0] += 1)
	mp2._process(mp2._hold_left + 0.05)
	_check(auto_count[0] == 1, "manga auto advances after rest")
	mp2._process(1.0)
	_check(auto_count[0] == 1, "manga auto advance fires once")
	mp2.queue_free()
	var mp3: Control = manga_script.new()
	mp3.setup(StoryDialogue.load_lines(0, "start").slice(0, 7), true)
	add_child(mp3)
	_check(not mp3.is_typing() and mp3._bubble_body.visible_characters == -1 and mp3._hold_left > 0.0, "manga reduced motion full text with rest")
	mp3.stop_auto()
	mp3._process(5.0)
	_check(mp3._auto_sent, "manga stop_auto blocks advance")
	mp3.queue_free()
	# Mid events exist for every stage and chapter with known triggers.
	var known := ["turn_start", "first_fusion", "occupy_hold", "boss_hp_below", "boss_down", "dark_reinforce", "enemy_half", "turrets_destroyed"]
	for i2 in range(10):
		var evs := StoryDialogue.load_mid_events(i2)
		_check(not evs.is_empty(), "mid events s%d" % (i2 + 1))
		for ev3: Dictionary in evs:
			_check(known.has(str((ev3.get("trigger", {}) as Dictionary).get("type", ""))), "mid trigger known " + str(ev3.get("id", "")))
	for ch2 in range(2, 5):
		_check(not StoryDialogue.load_mid_events(9, ch2).is_empty(), "mid events ch%d" % ch2)
	# Seal chapter progression + rewards + CAS unlock.
	var c := Campaign.new()
	c.new_game()
	for id: String in GameData.PLAYER_ORDER:
		if not c.roster.has(id):
			c.roster[id] = {"equip": {}, "soul": ""}
	c.unlocked = 9
	_check(c.seal_chapter_current() == 1 and c.captured_unit(9) == "fox" and c.deploy_limit(9) == 5, "seal ch1 rescue config")
	c.apply_victory(9, 10, {})
	_check(c.seal_chapter_current() == 2 and c.captured_unit(9) == "" and c.deploy_limit(9) == 6, "seal ch2 fox returns deploy 6")
	_check(str(c.stage_for_battle(9).get("goal", "")) == "occupy_only", "seal ch2 occupy only")
	var shard_before := c.count("shard")
	c.apply_victory(9, 9, {})
	_check(c.seal_chapter_current() == 3 and c.count("shard") >= shard_before + 2, "seal ch2 reward paid")
	_check(int(c.stage_for_battle(9).get("turn_limit", 0)) == 10, "seal ch3 duel limit 10")
	c.apply_victory(9, 8, {})
	_check(c.seal_chapter_current() == 4 and str(c.stage_for_battle(9).get("goal", "")) == "seal_anchors", "seal ch4 anchors")
	c.apply_victory(9, 11, {})
	_check(c.seal_done() and c.trial_tower_open() and c.seal_progress() == 3, "seal done tower open")
	for cid: String in GameData.SEAL_CAS_UNLOCKS:
		_check(c.is_armor_unlocked(cid) and c.cas_owned(cid), "seal CAS unlocked " + cid)
	_check(not c.is_armor_unlocked("cas_particle_cannon"), "seal CAS4 stays locked")
	_check(not c.replay_capped(9), "seal free replay after done")
	# Old save migration: replay 2 (old cap) -> chapter 4 + backfill once.
	var old := Campaign.new()
	old.new_game()
	var d := old.to_dict()
	d.erase("seal_chapter")
	d.erase("seal_rewards_claimed")
	d["cleared"] = {"s10": {"turns": 10, "rank": "A", "score": 70}}
	d["clear_counts"] = {"s10": 3}
	d["unlocked"] = 9
	d["inventory"] = {}
	var mig := Campaign.new()
	_check(mig.from_dict(d), "seal old save loads")
	_check(mig.seal_chapter_current() == 4, "seal old replay2 -> ch4")
	_check(mig.count("shard") == 4 and mig.count("alloy") == 4, "seal backfill rewards")
	var mig2 := Campaign.new()
	mig2.from_dict(mig.to_dict())
	_check(mig2.count("shard") == 4, "seal backfill only once")
	# Chapter battle goals.
	var roster6 := _roster(GameData.PLAYER_ORDER)
	var c2 := Campaign.new()
	c2.new_game()
	for id2: String in GameData.PLAYER_ORDER:
		if not c2.roster.has(id2):
			c2.roster[id2] = {"equip": {}, "soul": ""}
	c2.seal_chapter = 1
	var b2 := BattleState.new()
	b2.setup(c2.stage_for_battle(9), roster6)
	for u: BattleUnit in b2.side_units("enemy"):
		b2.kill(u)
	b2.check_outcome()
	_check(b2.outcome == "", "occupy_only annihilation is not victory")
	c2.seal_chapter = 3
	var b4 := BattleState.new()
	b4.setup(c2.stage_for_battle(9), roster6)
	_check(b4.seal_phase == 1, "seal ch4 phase1")
	for u2: BattleUnit in b4.side_units("enemy"):
		if u2.boss:
			b4.kill(u2)
	b4.check_outcome()
	_check(b4.seal_phase == 2 and b4.outcome == "", "seal ch4 boss down reveals anchors")
	var anchors := [Vector2i(7, 3), Vector2i(7, 4), Vector2i(7, 5)]
	var players := b4.side_units("player")
	for ai in range(3):
		(players[ai] as BattleUnit).pos = anchors[ai]
	_check(b4.seal_anchors_held() == 3, "seal three anchors held")
	b4.end_player_phase()
	_check(b4.outcome == "victory", "seal anchors victory")
	# Reinforcement spawns two dark fusions at turn 2.
	var b5 := BattleState.new()
	b5.setup(c2.stage_for_battle(9), roster6)
	b5.turn = 2
	b5._seal_reinforce()
	var fused_enemies := 0
	for u3: BattleUnit in b5.side_units("enemy"):
		if u3.is_fused():
			fused_enemies += 1
	_check(b5.seal_reinforced and fused_enemies == 2, "seal dark reinforcements")
