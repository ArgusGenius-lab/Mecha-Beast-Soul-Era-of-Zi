class_name Campaign
extends RefCounted
## Persistent campaign state: roster, inventory, crafting, equipment, soul stones, progress.

const MAX_SQUAD := 6
const ROUTE_TABLE_SEED: Array[int] = [121, 218, 21, 236, 184, 67, 147, 239, 37, 177, 229, 70, 242, 206, 97]

var roster: Dictionary = {}          # unit id -> {"equip": {slot: id}, "soul": id}
var inventory: Dictionary = {}       # item id -> count
var known_recipes: Dictionary = {}   # "a|b" -> true (crafted at least once)
var cleared: Dictionary = {}         # stage id -> {"turns": n, "rank": "S/A/B", "score": n} (best)
var unlocked := 0                    # highest selectable stage index
var squad: Array = []                # ordered unit ids chosen to deploy
var codex_fusions: Dictionary = {}
var codex_reactions: Dictionary = {}
var seen_tips: Dictionary = {}
var unlocked_armors: Dictionary = {}  # CAS armor id -> true (tower rewards)
var codex_triple_advanced := false  # stage-10 reward: advanced triple-fusion codex
var clear_counts: Dictionary = {}    # stage id -> cumulative clears (AI alert)
var conqueror_badges: Dictionary = {}  # stage id -> true (alert Lv.2 clear)
var legacy_quad := false             # pre-pacing saves keep quad blueprints
var legacy_triples: Dictionary = {}  # triples unlocked before the 8-by-stage-10 trim; never confiscated

func new_game() -> void:
	roster.clear()
	inventory.clear()
	known_recipes.clear()
	cleared.clear()
	codex_fusions.clear()
	codex_reactions.clear()
	seen_tips.clear()
	unlocked_armors.clear()
	codex_triple_advanced = false
	clear_counts.clear()
	conqueror_badges.clear()
	legacy_quad = false
	legacy_triples.clear()
	unlocked = 0
	for id: String in ["tiger", "wolf", "eagle"]:
		roster[id] = {"equip": {}, "soul": ""}
	squad = ["tiger", "wolf", "eagle"]
	inventory = {"alloy": 4, "crystal": 2, "cell": 2}

# ---- inventory --------------------------------------------------------------------
func count(id: String) -> int:
	return int(inventory.get(id, 0))

func add_item(id: String, amount: int = 1) -> void:
	var n := count(id) + amount
	if n <= 0:
		inventory.erase(id)
	else:
		inventory[id] = n

func is_armor_unlocked(item_id: String) -> bool:
	return not GameData.equip_locked(item_id) or bool(unlocked_armors.get(item_id, false))

## Tower-clear reward API: unlock a CAS armor set and grant one copy.
func unlock_armor(item_id: String) -> bool:
	if not GameData.EQUIP.has(item_id) or not GameData.equip_locked(item_id):
		return false
	if bool(unlocked_armors.get(item_id, false)):
		return false
	unlocked_armors[item_id] = true
	add_item(item_id, 1)
	return true

func items_of_kind(kind: String) -> Array:
	var out: Array = []
	for id: String in inventory:
		if GameData.item_kind(id) == kind and count(id) > 0 and is_armor_unlocked(id):
			out.append(id)
	out.sort()
	return out

# ---- crafting ---------------------------------------------------------------------
static func recipe_key(a: String, b: String) -> String:
	return "%s|%s" % [a, b] if a <= b else "%s|%s" % [b, a]

func recipe_known(r: Dictionary) -> bool:
	return known_recipes.has(recipe_key(str(r.a), str(r.b)))

func recipe_visible(r: Dictionary) -> bool:
	return not bool(r.get("hidden", false)) or recipe_known(r)

func can_afford(a: String, b: String) -> bool:
	if a == b:
		return count(a) >= 2
	return count(a) >= 1 and count(b) >= 1

func craft(a: String, b: String) -> Dictionary:
	## Returns {"ok": bool, "out": id, "msg": key}
	var r := GameData.find_recipe(a, b)
	if r.is_empty():
		return {"ok": false, "out": "", "msg": "craft.fail"}
	if not can_afford(a, b):
		return {"ok": false, "out": "", "msg": "craft.lack"}
	add_item(a, -1)
	add_item(b, -1)
	add_item(str(r.out), 1)
	var fresh := not recipe_known(r)
	known_recipes[recipe_key(a, b)] = true
	return {"ok": true, "out": str(r.out), "msg": "craft.new" if fresh else "craft.ok", "new": fresh}

# ---- equipment --------------------------------------------------------------------
func equip(unit_id: String, item_id: String) -> bool:
	if not roster.has(unit_id) or not GameData.EQUIP.has(item_id) or count(item_id) <= 0 or not is_armor_unlocked(item_id):
		return false
	var slot: String = str((GameData.EQUIP[item_id] as Dictionary).slot)
	var entry: Dictionary = roster[unit_id]
	var eq: Dictionary = entry.equip
	var old := str(eq.get(slot, ""))
	if old != "":
		add_item(old, 1)
	add_item(item_id, -1)
	eq[slot] = item_id
	return true

## Battle fusion auto-detaches CAS: remove it from the roster unit and return
## exactly one copy to inventory (never duplicated, never lost).
func return_detached_cas(unit_id: String, item_id: String) -> bool:
	if not GameData.is_cas_item(item_id):
		return false
	if roster.has(unit_id):
		var eq: Dictionary = (roster[unit_id] as Dictionary).equip
		if str(eq.get("armor_set", "")) == item_id:
			eq.erase("armor_set")
			add_item(item_id, 1)
			return true
		if str(eq.get("armor_set", "")) != "":
			return false
	# Battle emits this once per detached leaf; return that equipped copy even
	# if spare copies are already in inventory.
	add_item(item_id, 1)
	return true

func unequip(unit_id: String, slot: String) -> bool:
	if not roster.has(unit_id):
		return false
	var eq: Dictionary = (roster[unit_id] as Dictionary).equip
	var old := str(eq.get(slot, ""))
	if old == "":
		return false
	add_item(old, 1)
	eq.erase(slot)
	return true

func attach_soul(unit_id: String, soul_id: String) -> bool:
	if not roster.has(unit_id) or not GameData.SOULS.has(soul_id) or count(soul_id) <= 0:
		return false
	var entry: Dictionary = roster[unit_id]
	var old := str(entry.soul)
	if old != "":
		add_item(old, 1)
	add_item(soul_id, -1)
	entry.soul = soul_id
	return true

func detach_soul(unit_id: String) -> bool:
	if not roster.has(unit_id):
		return false
	var entry: Dictionary = roster[unit_id]
	var old := str(entry.soul)
	if old == "":
		return false
	add_item(old, 1)
	entry.soul = ""
	return true

func set_bonus_of(unit_id: String) -> String:
	if not roster.has(unit_id):
		return ""
	var counts: Dictionary = {}
	for slot: String in GameData.SLOTS:
		var item_id := str(((roster[unit_id] as Dictionary).equip as Dictionary).get(slot, ""))
		if item_id != "" and GameData.EQUIP.has(item_id):
			var s := GameData.equip_series_id(item_id)
			if GameData.series_has_bonus(s):
				counts[s] = int(counts.get(s, 0)) + 1
	for s: String in counts:
		if int(counts[s]) >= GameData.series_resonance_pieces(s):
			return s
	return ""

# ---- pacing: recruits, blueprints, AI alert ---------------------------------------
## Grant the recruit scheduled before this stage (s5 turtle, s7 rhino,
## s9 fox). Returns the recruited id or "". Old saves keep every unit they
## already own; nothing is ever taken away.
func ensure_recruit(stage_index: int) -> String:
	var recruit := str(GameData.stage(stage_index).get("recruit_before", ""))
	if recruit != "" and not roster.has(recruit):
		roster[recruit] = {"equip": {}, "soul": ""}
		if not squad.has(recruit):
			squad.append(recruit)
		return recruit
	return ""

func highest_cleared_stage() -> int:
	var best := 0
	for i in range(GameData.stage_count()):
		if cleared.has(str(GameData.stage(i).id)):
			best = maxi(best, i + 1)
	return best

## Blueprint pacing over all 32 fusions; progress never rolls back.
func blueprint_unlocked(key: String) -> bool:
	if codex_fusions.has(key) or legacy_triples.has(key):
		return true
	var need := GameData.blueprint_unlock_stage(key)
	if need == 0:
		return legacy_quad
	return highest_cleared_stage() >= need

func unlocked_blueprints() -> Dictionary:
	var out: Dictionary = {}
	for key: String in GameData.FUSIONS:
		if blueprint_unlocked(key):
			out[key] = true
	return out

func clear_count(stage_index: int) -> int:
	return int(clear_counts.get(str(GameData.stage(stage_index).id), 0))

## Replay clears only: the first clear never counts toward AI alert
## (Chen playtest 2026-12-19). Old saves keep their cumulative counts and
## badges; the conversion is purely clear_count - 1, nothing rolls back.
func replay_count(stage_index: int) -> int:
	return maxi(0, clear_count(stage_index) - 1)

## AI alert level for the NEXT run: Lv.1 at 3 replays, Lv.2 at 5 replays
## (i.e. the 4th / 6th total clear triggers it).
func alert_level(stage_index: int) -> int:
	var n := replay_count(stage_index)
	return 2 if n >= 5 else (1 if n >= 3 else 0)

## Difficulty gradient (Chen 2026-12-19): first clear is eased so new
## players progress lightly; replays restore full strength and stack the
## AI alert bonus on top, so farming stays a real challenge.
func is_replay(stage_index: int) -> bool:
	return cleared.has(str(GameData.stage(stage_index).id))

func enemy_scale_for(stage_index: int) -> float:
	var st := GameData.stage(stage_index)
	if is_replay(stage_index):
		return float(st.get("replay_enemy_scale", st.get("enemy_scale", 1.0)))
	return float(st.get("enemy_scale", 1.0))

func has_badge(stage_index: int) -> bool:
	return bool(conqueror_badges.get(str(GameData.stage(stage_index).id), false))

# ---- squad ------------------------------------------------------------------------
## Unit captured for this stage (s10: fox joined at s9, then captured by the
## Swordmaster). It cannot deploy; it appears as the trapped ally instead.
## Same rule for old saves that already own the fox: no duplicate recruit,
## rescue reward is core shards (see apply_victory).
func captured_unit(stage_index: int) -> String:
	return str(GameData.stage(stage_index).get("captured", ""))

func deploy_limit(stage_index: int) -> int:
	return mini(MAX_SQUAD, int(GameData.stage(stage_index).get("deploy", 3)))

func toggle_squad(unit_id: String, stage_index: int) -> bool:
	if not roster.has(unit_id) or unit_id == captured_unit(stage_index):
		return false
	if squad.has(unit_id):
		if squad.size() <= 1:
			return false
		squad.erase(unit_id)
		return true
	if squad.size() >= deploy_limit(stage_index):
		return false
	squad.append(unit_id)
	return true

func trim_squad(stage_index: int) -> void:
	var limit := deploy_limit(stage_index)
	var captured := captured_unit(stage_index)
	var clean: Array = []
	var removed_captured := false
	for id: Variant in squad:
		if str(id) == captured:
			removed_captured = true
			continue
		if roster.has(str(id)) and clean.size() < limit:
			clean.append(str(id))
	if clean.is_empty() or removed_captured:
		for id: String in GameData.PLAYER_ORDER:
			if id != captured and roster.has(id) and not clean.has(id) and clean.size() < limit:
				clean.append(id)
	squad = clean

func battle_roster(stage_index: int) -> Array:
	ensure_recruit(stage_index)
	trim_squad(stage_index)
	var out: Array = []
	for id: Variant in squad:
		var entry: Dictionary = roster[str(id)]
		out.append({"id": str(id), "equip": (entry.equip as Dictionary).duplicate(), "soul": str(entry.soul)})
	return out

# ---- progress ---------------------------------------------------------------------
## Clear rank S/A/B (highest S, lowest B), 100 pts: speed 35 (turns vs
## stage par), survival 35 (damage taken vs deployed max HP, -5 per unit
## lost), technique 20 (fusions/combos/reactions), objective 10 (goal
## completion quality). S >= 85, A >= 60, else B. Calibrated so a typical
## first clear lands in A; S needs fast + healthy + technique together.
static func evaluate_rank(stage_index: int, turns: int, stats: Dictionary) -> Dictionary:
	var stage := GameData.stage(stage_index)
	var par := int(stage.get("par", 8 + stage_index))
	var speed := clampf(35.0 - maxf(0.0, float(turns - (par - 2))) * 3.5, 0.0, 35.0)
	var max_hp := maxi(1, int(stats.get("player_max_hp", 0)))
	var hp_ratio := clampf(1.0 - float(stats.get("damage_taken", 0)) / float(max_hp), 0.0, 1.0)
	var losses := int(stats.get("losses", 0))
	var survival := clampf(35.0 * pow(hp_ratio, 0.8) - 5.0 * float(losses), 0.0, 35.0)
	var fusions := int(stats.get("fusions", 0))
	var combos := int(stats.get("combos", 0))
	var reactions := int(stats.get("reactions", 0))
	var technique := 0.0
	if (stage.get("features", []) as Array).has("pair"):
		technique = minf(14.0, [0.0, 8.0, 12.0, 14.0][mini(fusions, 3)]) + minf(3.0, 1.5 * combos) + minf(3.0, 1.5 * reactions)
	else:
		technique = minf(10.0, 3.5 * combos) + minf(10.0, 3.5 * reactions)
	technique = minf(20.0, technique)
	var enemy_total := maxi(1, int(stats.get("enemy_total", 1)))
	var kill_ratio := clampf(float(stats.get("kills", 0)) / float(enemy_total), 0.0, 1.0)
	var objective := 10.0
	if str(stage.get("goal", "")) == "boss":
		objective = 6.0 + 4.0 * kill_ratio
	var score := int(round(speed + survival + technique + objective))
	var rank := "B"
	if score >= 85:
		rank = "S"
	elif score >= 60:
		rank = "A"
	# B-rank advice keys, weakest areas first (max 2 shown).
	var advice: Array = []
	if losses > 0 or hp_ratio < 0.45:
		advice.append("result.advice_survival")
	if turns > par + 2:
		advice.append("result.advice_speed")
	if technique < 8.0:
		advice.append("result.advice_technique" if (stage.get("features", []) as Array).has("pair") else "result.advice_combo")
	if objective < 8.0:
		advice.append("result.advice_objective")
	if advice.size() < 2:
		advice.append("result.advice_gear")
	return {"rank": rank, "score": score, "par": par, "speed": int(round(speed)),
		"survival": int(round(survival)), "technique": int(round(technique)),
		"objective": int(round(objective)), "hp_ratio": hp_ratio, "advice": advice.slice(0, 2)}

## First attempt at a stage = never cleared it. Defeat advice shows only
## then; replay defeats get no tips (Chen, 2026-12-20).
func is_first_attempt(stage_index: int) -> bool:
	return not cleared.has(str(GameData.stage(stage_index).id))

## Defeat advice keys (shared pool with B-rank advice), reason first:
## wipe / protected ally lost / turn limit, then weakest areas. Max 3 shown.
static func defeat_advice(stage_index: int, turns: int, stats: Dictionary) -> Array:
	var stage := GameData.stage(stage_index)
	var advice: Array = []
	var add := func(key: String) -> void:
		if not advice.has(key):
			advice.append(key)
	match str(stats.get("defeat_reason", "")):
		"protected":
			add.call("result.advice_protected")
		"timeout":
			add.call("result.advice_speed")
		_:
			add.call("result.advice_survival")
	var max_hp := maxi(1, int(stats.get("player_max_hp", 0)))
	var hp_ratio := clampf(1.0 - float(stats.get("damage_taken", 0)) / float(max_hp), 0.0, 1.0)
	if int(stats.get("losses", 0)) > 0 or hp_ratio < 0.45:
		add.call("result.advice_survival")
	if (stage.get("features", []) as Array).has("pair"):
		if int(stats.get("fusions", 0)) == 0:
			add.call("result.advice_technique")
	elif int(stats.get("combos", 0)) + int(stats.get("reactions", 0)) == 0:
		add.call("result.advice_combo")
	if turns > int(stage.get("par", 8)) + 2:
		add.call("result.advice_speed")
	add.call("result.advice_gear")
	return advice.slice(0, 3)

func apply_victory(stage_index: int, turns: int, discovered: Dictionary, stats: Dictionary = {}) -> Dictionary:
	var stage := GameData.stage(stage_index)
	var gained: Array = []
	var first := not cleared.has(str(stage.id))
	if first:
		var reward: Dictionary = stage.get("reward", {})
		for id: String in reward:
			add_item(id, int(reward[id]))
			gained.append([id, int(reward[id])])
	else:
		# Replays pay out a small amount of materials.
		add_item("alloy", 1)
		gained.append(["alloy", 1])
	# CAS armor is deferred to stage 11 / AI Trial Tower; stage rewards are
	# core shards now. Legacy saves keep CAS they already unlocked.
	var armor_unlocked := ""
	var codex_unlocked := ""
	if first and str(stage.get("codex_reward", "")) == "triple_advanced" and not codex_triple_advanced:
		codex_triple_advanced = true
		codex_unlocked = "triple_advanced"
	# Rescue reward: the captured unit is already on the roster (joined at
	# s9 / old save), so first clear pays core shards instead of a recruit.
	if first and str(stage.get("captured", "")) != "":
		add_item("shard", 3)
		gained.append(["shard", 3])
	var recruited := ensure_recruit(stage_index)
	var alert := alert_level(stage_index)
	var alert_shards := 0
	var badge_new := false
	if not first and alert > 0:
		var base_shards := maxi(2, int((stage.get("reward", {}) as Dictionary).get("shard", 2)))
		alert_shards = int(round(float(base_shards) * (0.6 if alert >= 2 else 0.3)))
		add_item("shard", alert_shards)
		gained.append(["shard", alert_shards])
		if alert >= 2 and not has_badge(stage_index):
			conqueror_badges[str(stage.id)] = true
			badge_new = true
	clear_counts[str(stage.id)] = clear_count(stage_index) + 1
	var eval := evaluate_rank(stage_index, turns, stats)
	var rank := str(eval.rank)
	# Keep the best evaluation per stage (old saves without score keep
	# their rank until a scored clear beats the legacy baseline).
	var prev: Dictionary = cleared.get(str(stage.id), {})
	var prev_score := int(prev.get("score", {"S": 85, "A": 60, "B": 0, "C": 0}.get(str(prev.get("rank", "B")), 0)))
	if prev.is_empty() or int(eval.score) >= prev_score:
		cleared[str(stage.id)] = {"turns": turns, "rank": rank, "score": int(eval.score)}
	unlocked = maxi(unlocked, mini(stage_index + 1, GameData.stage_count() - 1))
	for k: String in (discovered.get("fusion", {}) as Dictionary):
		codex_fusions[k] = true
	for k: String in (discovered.get("reaction", {}) as Dictionary):
		codex_reactions[k] = true
	return {"gained": gained, "recruited": recruited, "rank": rank, "eval": eval, "first": first, "armor_unlocked": armor_unlocked, "codex_unlocked": codex_unlocked, "alert_level": alert, "alert_shards": alert_shards, "badge_new": badge_new, "clear_count": clear_count(stage_index)}

func note_discoveries(discovered: Dictionary) -> void:
	for k: String in (discovered.get("fusion", {}) as Dictionary):
		codex_fusions[k] = true
	for k: String in (discovered.get("reaction", {}) as Dictionary):
		codex_reactions[k] = true

func all_cleared() -> bool:
	return cleared.size() >= GameData.stage_count()

func to_dict() -> Dictionary:
	return {
		"roster": roster.duplicate(true), "inventory": inventory.duplicate(true),
		"known_recipes": known_recipes.duplicate(true), "cleared": cleared.duplicate(true),
		"unlocked": unlocked, "squad": squad.duplicate(),
		"codex_fusions": codex_fusions.duplicate(true), "codex_reactions": codex_reactions.duplicate(true),
		"seen_tips": seen_tips.duplicate(true), "unlocked_armors": unlocked_armors.duplicate(true), "codex_triple_advanced": codex_triple_advanced,
		"clear_counts": clear_counts.duplicate(true), "conqueror_badges": conqueror_badges.duplicate(true), "legacy_quad": legacy_quad, "legacy_triples": legacy_triples.duplicate(true),
	}

func from_dict(d: Dictionary) -> bool:
	if d.is_empty():
		return false
	new_game()
	var ua: Variant = d.get("unlocked_armors", {})
	if ua is Dictionary:
		for id: String in ua:
			if GameData.equip_locked(id) and bool(ua[id]):
				unlocked_armors[id] = true
	var r: Variant = d.get("roster", {})
	if r is Dictionary and not (r as Dictionary).is_empty():
		roster.clear()
		for id: String in (r as Dictionary):
			if not GameData.UNITS.has(id):
				continue
			var e: Dictionary = (r as Dictionary)[id]
			var eq: Dictionary = {}
			for slot: String in (e.get("equip", {}) as Dictionary):
				var item_id := str((e.equip as Dictionary)[slot])
				if GameData.EQUIP.has(item_id) and GameData.SLOTS.has(slot) and is_armor_unlocked(item_id):
					eq[slot] = item_id
			var soul := str(e.get("soul", ""))
			roster[id] = {"equip": eq, "soul": soul if GameData.SOULS.has(soul) else ""}
	var inv: Variant = d.get("inventory", {})
	if inv is Dictionary:
		inventory.clear()
		for id: String in (inv as Dictionary):
			if GameData.item_kind(id) != "" and is_armor_unlocked(id):
				var n := int((inv as Dictionary)[id])
				if n > 0:
					inventory[id] = n
	for key: String in ["known_recipes", "cleared", "codex_fusions", "codex_reactions", "seen_tips"]:
		var v: Variant = d.get(key, {})
		if v is Dictionary:
			set(key, (v as Dictionary).duplicate(true))
	for id: String in cleared:
		var entry: Dictionary = cleared[id]
		if str(entry.get("rank", "B")) not in ["S", "A", "B"]:
			entry["rank"] = "B"  # legacy C rank folds into the S/A/B scale
			cleared[id] = entry
	codex_triple_advanced = bool(d.get("codex_triple_advanced", false))
	unlocked = clampi(int(d.get("unlocked", 0)), 0, GameData.stage_count() - 1)
	# Season-2 migration: old saves that cleared stage 5 (or later reward
	# stages) gain the newly added unlocks without replaying.
	if cleared.has("s5"):
		unlocked = maxi(unlocked, mini(5, GameData.stage_count() - 1))
	# CAS is deferred to stage 11 for new players; CAS already unlocked in an
	# old save is kept (never confiscated), but no new auto-unlock here.
	if cleared.has("s10"):
		codex_triple_advanced = true
	var cc: Variant = d.get("clear_counts", null)
	if cc is Dictionary:
		for id: String in cc:
			clear_counts[id] = maxi(0, int(cc[id]))
	else:
		# Legacy save without counts: each cleared stage counts once.
		for id: String in cleared:
			clear_counts[id] = 1
	var cb: Variant = d.get("conqueror_badges", {})
	if cb is Dictionary:
		conqueror_badges = (cb as Dictionary).duplicate(true)
	if d.has("legacy_triples"):
		var lt: Variant = d.get("legacy_triples", {})
		if lt is Dictionary:
			for key: String in lt:
				if GameData.TRIPLE_NAMES.has(key) and bool(lt[key]):
					legacy_triples[key] = true
	else:
		# Save from before the triple trim (2026-12-20): triples already
		# unlocked under the old pacing are kept, never confiscated --
		# old stage-8 clear keeps its 6, old stage-10 clear keeps all 13.
		if cleared.has("s10"):
			for key: String in GameData.TRIPLE_NAMES:
				legacy_triples[key] = true
		elif cleared.has("s8"):
			for key: String in ["tiger+rhino+fox", "rhino+turtle+fox", "tiger+wolf+rhino", "eagle+rhino+fox", "tiger+wolf+eagle", "tiger+rhino+turtle"]:
				legacy_triples[key] = true
	if d.has("legacy_quad"):
		legacy_quad = bool(d.get("legacy_quad", false))
	else:
		# Pre-pacing save: quad fusion was open from stage 5, keep it.
		legacy_quad = cleared.has("s5")
		for key: String in codex_fusions:
			if key.count("+") >= 3:
				legacy_quad = true
	# Recruits scheduled at or before the furthest unlocked stage join now,
	# so mid-game old saves are never missing a unit they should have.
	for i in range(unlocked + 1):
		ensure_recruit(i)
	var sq: Variant = d.get("squad", [])
	squad = []
	if sq is Array:
		for id: Variant in sq:
			if roster.has(str(id)) and not squad.has(str(id)):
				squad.append(str(id))
	trim_squad(unlocked)
	return true

func save() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var store: Node = tree.root.get_node_or_null("SaveStore")
	if store != null:
		store.set_campaign(to_dict())

static func load_saved() -> Campaign:
	var c := Campaign.new()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var store: Node = tree.root.get_node_or_null("SaveStore")
		if store != null and store.has_campaign() and c.from_dict(store.get_campaign()):
			return c
	c.new_game()
	return c
