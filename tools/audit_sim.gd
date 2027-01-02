extends Node
## Temporary audit simulator: greedy naked-roster player vs real enemy AI.

func _ready() -> void:
	call_deferred("_run")

func _roster(ids: Array, stage_index: int = 0, mode: int = 0) -> Array:
	# Reasonable crafted gear for the point in the campaign (not naked,
	# not endgame): tier1 by s3, tier2 by s5, full sets by s7+.
	var out: Array = []
	var souls := ["dragon_soul", "phoenix_soul", "qilin_soul", "tortoise_soul", "", ""]
	for i in range(ids.size()):
		var equip := {}
		if stage_index >= 2 or mode > 0:
			equip = {"weapon": "claw", "armor": "plate", "module": "repair"}
		if stage_index >= 4:
			equip = {"weapon": "flame_fang", "armor": "lava_armor", "module": "blast_core"} if i % 2 == 0 else {"weapon": "thunder_cannon", "armor": "arrester", "module": "arc_core"}
		if mode >= 4:
			equip = {"weapon": "dragon_fang", "armor": "dragon_scale", "module": "reactor"}
		elif stage_index >= 7 or mode >= 2:
			if i < 2:
				equip = {"weapon": "dragon_fang", "armor": "dragon_scale", "module": "reactor"}
		var soul := ""
		if stage_index >= 3 and i < souls.size():
			soul = souls[i]
		out.append({"id": str(ids[i]), "equip": equip, "soul": soul})
	return out

func _available(stage_index: int, mode: int) -> Array:
	# mode 0 first, 1 replay, 2 alert1, 3 alert2. Replay/alert use the
	# roster/blueprints a player could have immediately around that stage
	# (conservative: no equipment at all).
	var ids := ["tiger", "wolf", "eagle"]
	if stage_index >= 4:
		ids.append("turtle")
	if stage_index >= 6:
		ids.append("rhino")
	if stage_index >= 8 and stage_index != 9:
		ids.append("fox")
	if mode >= 4 and stage_index != 9:
		ids = ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]
	var deploy := int(GameData.stage(stage_index).get("deploy", 3))
	if mode >= 2 and stage_index < 6:
		deploy = maxi(deploy, 5)
	# Prefer a balanced squad when choice exists.
	var pref := ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]
	var squad: Array = []
	for id: String in pref:
		if ids.has(id) and squad.size() < deploy:
			squad.append(id)
	return squad

func _blueprints(stage_index: int, mode: int) -> Dictionary:
	var cleared_before := stage_index if mode == 0 else (10 if mode >= 4 else stage_index + 1)
	var out := {}
	for key: String in GameData.FUSIONS:
		var need := GameData.blueprint_unlock_stage(key)
		if need > 0 and cleared_before >= need:
			out[key] = true
	return out

func _danger(b: BattleState, u: BattleUnit, p: Vector2i) -> float:
	var d := 0.0
	for cell: Vector2i in b.occupied_cells(u, p):
		var t := b.terrain(cell)
		if t.has("hazard") and not u.flying and u.element != "fire":
			d += 14.0
		for z: Dictionary in b.zones_at(cell):
			var zd: Dictionary = GameData.ZONES.get(str(z.type), {})
			d += float(zd.get("dmg", 0)) + (5.0 if zd.has("status") else 0.0)
	# Enemy threat next turn (rough): reachable enemy attack range.
	for e: BattleUnit in b.side_units("enemy"):
		var dist := BattleState.footprint_dist(u.footprint, p, e.footprint, e.pos)
		if dist <= b.eff_rng(e):
			d += float(b.calc_damage(e, u, 1.0, e.element)) * 0.55
		elif dist <= b.eff_rng(e) + b.eff_mov(e):
			d += float(b.calc_damage(e, u, 1.0, e.element)) * 0.18
	return d

func _target_value(b: BattleState, u: BattleUnit, t: BattleUnit, dmg: int) -> float:
	var v := float(mini(dmg, t.hp)) * 2.2
	if dmg >= t.hp:
		v += 90.0
	if t.boss:
		v += 35.0
	if t.structure:
		v += 80.0  # raid value: squad EN + haste breaks the Lv.4 timeout
	# Protect the captive: kill things that can reach her.
	for a: BattleUnit in b.side_units("player"):
		if a.protected_ally and b.unit_dist(t, a) <= b.eff_rng(t) + b.eff_mov(t):
			v += 45.0
	v += (1.0 - t.hp_ratio()) * 25.0
	return v

func _best_action_from(b: BattleState, u: BattleUnit, from: Vector2i) -> Dictionary:
	var best := {"score": -1.0e9, "kind": "", "target": null, "skill": ""}
	# Basic attack
	for t: BattleUnit in b.targets_in_range(u, from, b.eff_rng(u)):
		var dmg := b.calc_damage(u, t, 1.0, u.element)
		var s := _target_value(b, u, t, dmg)
		if s > float(best.score):
			best = {"score": s, "kind": "attack", "target": t, "skill": ""}
	# Skills (only evaluate when actually at `from` for target legality;
	# caller moves first then re-evaluates, so here approximate by range).
	for sid: Variant in b.skill_list(u):
		var info := b.skill_info(u, str(sid))
		if info.is_empty() or u.en < int(info.get("cost", 0)):
			continue
		if b.silenced(u) or u.has_status("overheat"):
			continue
		var kind := str(info.get("kind", "attack"))
		var r := b.skill_range(u, str(sid))
		if kind == "heal":
			for a: BattleUnit in b.side_units("player"):
				if BattleState.footprint_dist(u.footprint, from, a.footprint, a.pos) <= r and a.hp_ratio() < 0.75:
					var s2 := (1.0 - a.hp_ratio()) * 130.0 + (60.0 if a.protected_ally else 0.0)
					if s2 > float(best.score):
						best = {"score": s2, "kind": "skill", "target": a, "skill": str(sid)}
			continue
		if kind == "buff":
			continue
		for t2: BattleUnit in b.side_units("enemy"):
			var d := BattleState.footprint_dist(u.footprint, from, t2.footprint, t2.pos)
			if d < 1 or d > r:
				continue
			var powv := float(info.get("pow", 1.0))
			if str(sid) == "fusion_strike":
				powv = 1.5 if u.part_count() == 2 else 1.4
			var dmg2 := b.calc_damage(u, t2, powv, str(info.get("element", u.element)), true, float(info.get("def_ignore", 0.0)))
			var hits := int(info.get("hits", 1))
			var s3 := _target_value(b, u, t2, dmg2 * hits)
			# Splash/shape bonus: count nearby enemies.
			if int(info.get("splash", 0)) > 0 or str(info.get("shape", "")) != "" or u.part_count() >= 3:
				for t3: BattleUnit in b.side_units("enemy"):
					if t3 != t2 and b.unit_dist(t2, t3) <= 1:
						s3 += 18.0
			if s3 > float(best.score):
				best = {"score": s3, "kind": "skill", "target": t2, "skill": str(sid)}
	return best

func _objective_tile(b: BattleState) -> Vector2i:
	if b.goal in ["occupy", "occupy_only"]:
		for y in range(b.rows.size()):
			for x in range(b.cols):
				if str(b.terrain(Vector2i(x, y)).id) == "base":
					return Vector2i(x, y)
	for a: BattleUnit in b.side_units("player"):
		if a.protected_ally:
			return a.pos
	var boss: BattleUnit = null
	for e: BattleUnit in b.side_units("enemy"):
		if e.boss:
			boss = e
	if boss != null:
		return boss.pos
	return Vector2i(b.cols - 1, b.rows.size() / 2)

func _act_unit(b: BattleState, u: BattleUnit) -> void:
	if not b.can_act(u):
		return
	var reach := b.reachable(u)
	if not reach.has(u.pos):
		reach[u.pos] = 0
	var obj := _objective_tile(b)
	var best_tile := u.pos
	var best_score := -1.0e9
	for p: Vector2i in reach:
		var act := _best_action_from(b, u, p)
		var s := float(act.score) if str(act.kind) != "" else 0.0
		# Advance toward nearest enemy / objective when no attack.
		var nearest := 999
		for e: BattleUnit in b.side_units("enemy"):
			nearest = mini(nearest, BattleState.footprint_dist(u.footprint, p, e.footprint, e.pos))
		if b.goal in ["occupy", "occupy_only"]:
			nearest = BattleState.dist(p, obj)
			if p == obj:
				s += 160.0
		if b.goal == "seal_anchors" and b.seal_phase == 2:
			var ad := 999
			for ap: Vector2i in b.seal_anchor_tiles():
				ad = mini(ad, BattleState.dist(p, ap))
				if p == ap:
					s += 500.0
			nearest = ad
		s -= float(nearest) * 7.0
		s -= _danger(b, u, p) * (1.4 if u.hp_ratio() < 0.45 else 0.8)
		# Stay near protected ally.
		for a: BattleUnit in b.side_units("player"):
			if a.protected_ally:
				s -= float(BattleState.footprint_dist(u.footprint, p, a.footprint, a.pos)) * 3.0
		if s > best_score:
			best_score = s
			best_tile = p
	if best_tile != u.pos:
		b.act_move(u, best_tile)
	if b.outcome != "" or not u.alive or u.acted:
		return
	var act2 := _best_action_from(b, u, u.pos)
	# Combo check: adjacent partner, target in range.
	if str(act2.kind) != "" and act2.target != null and not (act2.target as BattleUnit).protected_ally:
		var tgt: BattleUnit = act2.target
		if tgt.side == "enemy":
			# Combo spends two actions: only for a kill.
			if b.calc_damage(u, tgt, 1.0, u.element) < tgt.hp:
				for partner: BattleUnit in b.combo_partners(u):
					if b.act_combo(u, partner, tgt):
						return
		if str(act2.kind) == "skill" and b.act_skill(u, str(act2.skill), tgt):
			return
		if str(act2.kind) == "attack" and b.act_attack(u, tgt):
			return
	# Fallback: any skill/attack actually legal now.
	for sid: Variant in b.skill_list(u):
		if b.can_use_skill(u, str(sid)):
			for t: BattleUnit in b.skill_targets(u, str(sid)):
				if t.side == "enemy" and b.act_skill(u, str(sid), t):
					return
	for t2: BattleUnit in b.targets_in_range(u, u.pos, b.eff_rng(u)):
		if b.act_attack(u, t2):
			return
	b.act_wait(u)

func _try_fusion(b: BattleState) -> void:
	if b.goal == "seal_anchors" and b.seal_phase == 2:
		return  # three separate units must hold the anchors
	if b.fusion_cooldown > 0 or not b.has_feature("pair"):
		return
	# Fuse when enemies are close enough that the fused form can engage,
	# preferring the largest legal fusion among unacted adjacent units.
	var best_opt: Dictionary = {}
	var best_leader: BattleUnit = null
	for u: BattleUnit in b.side_units("player"):
		if u.protected_ally or u.acted:
			continue
		for opt: Dictionary in b.fusion_options(u):
			var near := false
			for e: BattleUnit in b.side_units("enemy"):
				if b.unit_dist(u, e) <= 7:
					near = true
			if not near:
				continue
			if (best_opt.is_empty() or int(opt.total) > int(best_opt.total)) and int(opt.total) <= 3:
				best_opt = opt
				best_leader = u
	if best_leader != null and b.act_fuse(best_leader, best_opt.partners):
		pass

func _simulate(stage_index: int, mode: int, seed_value: int) -> Dictionary:
	var stage := GameData.stage(stage_index)
	var seal_chapter := 0
	if mode >= 10:  # seal chapters 1..4 as modes 10..13
		seal_chapter = mode - 9
		var camp := Campaign.new()
		camp.new_game()
		camp.seal_chapter = seal_chapter - 1
		stage = camp.stage_for_battle(9)
	var b := BattleState.new()
	var alert := 0 if mode < 2 else mode - 1
	var scale := float(stage.enemy_scale) if mode == 0 or mode >= 10 else float(stage.replay_enemy_scale)
	var squad_ids: Array = _available(stage_index, mode)
	if seal_chapter >= 2:
		squad_ids = ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]
	elif seal_chapter == 1:
		squad_ids = ["tiger", "wolf", "eagle", "rhino", "turtle"]
	b.setup(stage, _roster(squad_ids, stage_index, 4 if seal_chapter > 0 else mode), seed_value, {
		"blueprints": _blueprints(stage_index, 4 if seal_chapter > 0 else mode),
		"alert_level": alert,
		"boss_cas": "cas_falcon_wing" if alert > 0 else "",
		"enemy_scale": scale,
		"first_clear": mode == 0 or seal_chapter > 0,
	})
	b.begin_turn("player")
	var guard := 0
	while b.outcome == "" and guard < 60:
		guard += 1
		_try_fusion(b)
		# Snapshot uids; units may fuse/split during the phase.
		var uids: Array = []
		for u: BattleUnit in b.side_units("player"):
			if not u.protected_ally:
				uids.append(u.uid)
		for uid: Variant in uids:
			if b.outcome != "":
				break
			var u := b.get_unit(int(uid))
			if u != null:
				_act_unit(b, u)
		if b.outcome != "":
			break
		b.end_player_phase()
		var steps := 0
		while b.phase == "enemy" and b.outcome == "" and steps < 100:
			steps += 1
			if not b.enemy_step():
				break
		if steps >= 100:
			return {"outcome": "enemy_loop", "turn": b.turn}
	if OS.has_environment("AUDIT_DEBUG"):
		var eh := []
		for e2: BattleUnit in b.side_units("enemy"):
			eh.append("%s@%s hp%d%s" % [e2.base_id, str(e2.pos), e2.hp, "S" if e2.structure else ""])
		var ph := []
		for p2: BattleUnit in b.side_units("player"):
			ph.append("%s@%s hp%d" % [p2.base_id, str(p2.pos), p2.hp])
		print("[debug] s%d mode%d outcome=%s turn=%d phase=%d held=%d players=%s enemies=%s" % [stage_index+1, mode, b.outcome, b.turn, b.seal_phase, b.seal_anchors_held(), str(ph), str(eh)])
	var alive := 0
	var hp := 0
	var maxhp := 0
	for u2: BattleUnit in b.side_units("player"):
		if not u2.protected_ally:
			alive += u2.part_count()
			hp += u2.hp
			maxhp += u2.max_hp
	return {"outcome": b.outcome if b.outcome != "" else "timeout60", "turn": b.turn,
		"alive_parts": alive, "hp_ratio": float(hp) / float(maxi(1, maxhp)),
		"reason": str(b.stats.get("defeat_reason", ""))}

func _run() -> void:
	I18n.set_locale("zh_TW", false)
	var seeds := 20
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		seeds = int(args[0])
	var only_mode := int(args[1]) if args.size() > 1 else -1
	var only_stage := int(args[2]) if args.size() > 2 else -1
	for mode in range(14):
		if only_mode >= 0 and mode != only_mode:
			continue
		var mode_name: String = ["first", "replay", "alert1", "alert2", "alert3", "alert4", "x", "x", "x", "x", "seal_ch1", "seal_ch2", "seal_ch3", "seal_ch4"][mode]
		for si in range(GameData.stage_count()):
			if only_stage >= 0 and si != only_stage:
				continue
			var wins := 0
			var turns := 0.0
			var hp := 0.0
			var reasons := {}
			for s in range(seeds):
				var r := _simulate(si, mode, 1000 + s * 37 + si * 101 + mode * 1009)
				if str(r.outcome) == "victory":
					wins += 1
					turns += float(r.turn)
					hp += float(r.hp_ratio)
				else:
					var key := str(r.outcome) + "/" + str(r.reason)
					reasons[key] = int(reasons.get(key, 0)) + 1
			print("[audit] %s s%d win %d/%d avg_turn %.1f avg_hp %.2f fail %s" % [
				mode_name, si + 1, wins, seeds,
				turns / float(maxi(1, wins)), hp / float(maxi(1, wins)), str(reasons)])
	get_tree().quit(0)
