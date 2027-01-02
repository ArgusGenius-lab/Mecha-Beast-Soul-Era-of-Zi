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
var codex_enemies: Dictionary = {}  # enemy codex keys (base id / fusion key) -> true; independent of blueprints/unlocks
var seen_tips: Dictionary = {}
var unlocked_armors: Dictionary = {}  # CAS armor id -> true (tower rewards)
var codex_triple_advanced := false  # stage-10 reward: advanced triple-fusion codex
var clear_counts: Dictionary = {}    # stage id -> cumulative clears (AI alert)
var conqueror_badges: Dictionary = {}  # stage id -> true (alert Lv.2 clear)
var zi_overlord_badges: Dictionary = {}  # stage id -> true (alert Lv.4 clear)
var legacy_quad := false             # pre-pacing saves keep quad blueprints
var legacy_triples: Dictionary = {}  # triples unlocked before the 8-by-stage-10 trim; never confiscated
var rank_rewards_claimed: Dictionary = {}  # stage id -> best rank tier already paid ("B"/"A"/"S")
var cas_levels: Dictionary = {}  # CAS item id -> enhancement level 0..5
## Stage-10 seal chapters (Chen 2027-01-02): 0=ch1 rescue pending,
## 1=ch2 anchor, 2=ch3 duel, 3=ch4 triple resonance, 4=all open.
var seal_chapter := 0
var seal_rewards_claimed: Dictionary = {}  # chapter -> true (paid once)
var s10_free_mode := 4  # after all chapters: freely chosen replay mode
## AI Firewall Breach strategic state. Keys are region indices as strings.
## Each region stores cleared node ids, the last node, disabled boss parts,
## support discoveries and an AI response counter.
var trial_tower: Dictionary = {}

func new_game() -> void:
	roster.clear()
	inventory.clear()
	known_recipes.clear()
	cleared.clear()
	codex_fusions.clear()
	codex_reactions.clear()
	codex_enemies.clear()
	seen_tips.clear()
	unlocked_armors.clear()
	codex_triple_advanced = false
	clear_counts.clear()
	conqueror_badges.clear()
	zi_overlord_badges.clear()
	legacy_quad = false
	legacy_triples.clear()
	rank_rewards_claimed.clear()
	cas_levels.clear()
	seal_chapter = 0
	seal_rewards_claimed.clear()
	s10_free_mode = 4
	trial_tower.clear()
	for region in range(GameData.TRIAL_TOWER.size()):
		trial_tower[str(region)] = {"cleared": {}, "last": -1, "disabled": {}, "supports": [], "ai_alert": 0, "terminal": false, "guardian": false}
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

## CAS fragment enhancement (Chen 2026-12-21): +5 max, cost table and
## per-level stats are data-driven in GameData. Only unlocked CAS sets
## the player owns (inventory or equipped) can be enhanced.
func cas_level(item_id: String) -> int:
	return clampi(int(cas_levels.get(item_id, 0)), 0, GameData.CAS_ENHANCE_MAX)

func cas_owned(item_id: String) -> bool:
	if count(item_id) > 0:
		return true
	for entry: Dictionary in roster.values():
		if str((entry.equip as Dictionary).get("armor_set", "")) == item_id:
			return true
	return false

func can_enhance_cas(item_id: String) -> bool:
	if not GameData.is_cas_item(item_id) or not is_armor_unlocked(item_id) or not cas_owned(item_id):
		return false
	var cost := GameData.cas_enhance_cost(item_id, cas_level(item_id))
	if cost.is_empty():
		return false
	for id: String in cost:
		if count(id) < int(cost[id]):
			return false
	return true

func enhance_cas(item_id: String) -> bool:
	if not can_enhance_cas(item_id):
		return false
	var cost := GameData.cas_enhance_cost(item_id, cas_level(item_id))
	for id: String in cost:
		add_item(id, -int(cost[id]))
	cas_levels[item_id] = cas_level(item_id) + 1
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

## Stage-gated recipes (Chen 2026-12-22: stage 8 opens the full Dragon
## Emperor recipe book) become visible once that stage is cleared.
## Derived from `cleared`, so old saves that already cleared the stage
## get them automatically and no save-format change is needed.
func recipe_stage_unlocked(r: Dictionary) -> bool:
	var stage_no := int(r.get("unlock_stage", 0))
	return stage_no > 0 and cleared.has("s%d" % stage_no)

func recipe_visible(r: Dictionary) -> bool:
	return not bool(r.get("hidden", false)) or recipe_known(r) or recipe_stage_unlocked(r)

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
	# Unknown owner / already returned: never duplicate the set.
	return false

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
		if not squad.has(recruit) and squad.size() < MAX_SQUAD:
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

## AI alert level for the NEXT run (Chen 2026-12-21): stages 1-9 use
## four tiers at 3 / 5 / 7 / 10 replays; stage 10 stays capped at Lv.2
## with its 2-replay limit until the next story beat.
func alert_level(stage_index: int) -> int:
	return GameData.alert_level_for_replays(replay_count(stage_index), stage_index)

## Current stage-10 chapter to play (1..4). After all chapters the
## player freely replays any mode without story or chapter rewards.
func seal_chapter_current() -> int:
	if seal_chapter >= 4:
		return clampi(s10_free_mode, 1, 4)
	return seal_chapter + 1

func seal_progress() -> int:
	return clampi(seal_chapter - 1, 0, 3) if seal_chapter >= 1 else 0

func seal_done() -> bool:
	return seal_chapter >= 4

func trial_tower_open() -> bool:
	return seal_done()

func _trial_region(region: int) -> Dictionary:
	var key := str(clampi(region, 0, GameData.TRIAL_TOWER.size() - 1))
	if not trial_tower.has(key) or not trial_tower[key] is Dictionary:
		trial_tower[key] = {"cleared": {}, "last": -1, "disabled": {}, "supports": [], "ai_alert": 0, "terminal": false, "guardian": false}
	return trial_tower[key] as Dictionary

func trial_node_cleared(region: int, node: int) -> bool:
	return bool((_trial_region(region).get("cleared", {}) as Dictionary).get(str(node), false))

func trial_node_adjacent(region: int, node: int) -> bool:
	var last := int(_trial_region(region).get("last", -1))
	if last < 0:
		return true
	return absi((last % 3) - (node % 3)) <= 1 and absi((last / 3) - (node / 3)) <= 1 and last != node

func trial_node_available(region: int, node: int) -> bool:
	return node >= 0 and node < 9 and (trial_node_cleared(region, node) or trial_node_adjacent(region, node))

func trial_cleared_count(region: int) -> int:
	return (_trial_region(region).get("cleared", {}) as Dictionary).size()

func trial_disabled_parts(region: int) -> Array:
	var out: Array = []
	for id: Variant in (_trial_region(region).get("disabled", {}) as Dictionary):
		if bool((_trial_region(region).get("disabled", {}) as Dictionary)[id]):
			out.append(str(id))
	return out

func trial_disabled_count(region: int) -> int:
	return trial_disabled_parts(region).size()

func trial_supports(region: int) -> Array:
	return (_trial_region(region).get("supports", []) as Array).duplicate()

func trial_terminal_ready(region: int) -> bool:
	return bool(_trial_region(region).get("terminal", false))

func trial_line_count(region: int) -> int:
	var cleared := _trial_region(region).get("cleared", {}) as Dictionary
	var lines := 0
	for y in range(3):
		if cleared.has(str(y * 3)) and cleared.has(str(y * 3 + 1)) and cleared.has(str(y * 3 + 2)):
			lines += 1
	for x in range(3):
		if cleared.has(str(x)) and cleared.has(str(x + 3)) and cleared.has(str(x + 6)):
			lines += 1
	if cleared.has("0") and cleared.has("4") and cleared.has("8"):
		lines += 1
	if cleared.has("2") and cleared.has("4") and cleared.has("6"):
		lines += 1
	return lines

func trial_guardian_available(region: int) -> bool:
	return trial_line_count(region) > 0

func trial_guardian_cleared(region: int) -> bool:
	return bool(_trial_region(region).get("guardian", false))

## Regions unlock in order: region 2/3 open only after the previous
## guardian falls, so CAS rewards land in sequence.
func trial_region_unlocked(region: int) -> bool:
	return region <= 0 or trial_guardian_cleared(region - 1)

## Trial victories settle here, never through apply_victory: node and
## guardian clears must not touch campaign clear counts, ranks, alert
## levels or seal chapters of the mapped stage.
func apply_trial_victory(context: Dictionary, discovered: Dictionary) -> Dictionary:
	var region := clampi(int(context.get("region", 0)), 0, GameData.TRIAL_TOWER.size() - 1)
	var node := int(context.get("node", -1))
	var guardian := bool(context.get("guardian", false))
	var gained: Array = []
	var first := false
	var armor_unlocked := ""
	if guardian:
		first = not trial_guardian_cleared(region)
		if first:
			var state := _trial_region(region)
			state.guardian = true
			trial_tower[str(region)] = state
			var cas_id := str(GameData.TRIAL_TOWER[region].get("cas_reward", ""))
			if cas_id != "" and unlock_armor(cas_id):
				armor_unlocked = cas_id
			add_item("shard", 3)
			gained.append(["shard", 3])
		else:
			add_item("alloy", 2)
			gained.append(["alloy", 2])
	else:
		first = not trial_node_cleared(region, node)
		complete_trial_node(region, node)
		if first:
			add_item("alloy", 2)
			gained.append(["alloy", 2])
			add_item("shard", 1)
			gained.append(["shard", 1])
		else:
			add_item("alloy", 1)
			gained.append(["alloy", 1])
	for k: String in (discovered.get("fusion", {}) as Dictionary):
		codex_fusions[k] = true
	for k2: String in (discovered.get("reaction", {}) as Dictionary):
		codex_reactions[k2] = true
	for k3: String in (discovered.get("enemy", {}) as Dictionary):
		codex_enemies[k3] = true
	return {"gained": gained, "rank_gained": [], "best_rank": "", "recruited": "", "rank": "S", "eval": {}, "first": first, "armor_unlocked": armor_unlocked, "codex_unlocked": "", "alert_level": 0, "alert_shards": 0, "badge_new": false, "overlord_badge_new": false, "seal": {}, "trial": true}

func complete_trial_node(region: int, node: int) -> bool:
	if not trial_node_available(region, node) or trial_node_cleared(region, node):
		return false
	var state := _trial_region(region)
	var data: Dictionary = GameData.TRIAL_TOWER[clampi(region, 0, GameData.TRIAL_TOWER.size() - 1)]
	var node_data: Dictionary = data.nodes[node]
	(state.cleared as Dictionary)[str(node)] = true
	state.last = node
	(state.disabled as Dictionary)[str(node_data.get("part", "core"))] = true
	var type_key := str(node_data.get("type_key", ""))
	if type_key in ["trial.node.relay", "trial.node.supply", "trial.node.signal"]:
		if not (state.supports as Array).has(type_key):
			(state.supports as Array).append(type_key)
	if type_key == "trial.node.terminal":
		state.terminal = true
	# AI firewall response is persistent but never invalidates the player's
	# chosen path: adjacent nodes become alerted instead of silently locked.
	state.ai_alert = int(state.get("ai_alert", 0)) + 1
	trial_tower[str(region)] = state
	return true

## Stage data with the seal-chapter override applied (stage 10 only).
func stage_for_battle(stage_index: int) -> Dictionary:
	var stage := GameData.stage(stage_index).duplicate(true)
	if stage_index == 9:
		var chapter := seal_chapter_current()
		if chapter > 1 and GameData.SEAL_CHAPTERS.has(chapter):
			for k: String in (GameData.SEAL_CHAPTERS[chapter] as Dictionary):
				if k != "reward":
					stage[k] = (GameData.SEAL_CHAPTERS[chapter] as Dictionary)[k]
	return stage

## Pay a chapter's guaranteed reward once; returns gained pairs.
func _pay_seal_reward(chapter: int) -> Array:
	var gained: Array = []
	if seal_rewards_claimed.has(str(chapter)):
		return gained
	seal_rewards_claimed[str(chapter)] = true
	var cfg: Dictionary = GameData.SEAL_CHAPTERS.get(chapter, {})
	for id: String in (cfg.get("reward", {}) as Dictionary):
		var n := int((cfg.reward as Dictionary)[id])
		add_item(id, n)
		gained.append([id, n])
	if chapter >= 4:
		for cid: String in GameData.SEAL_CAS_UNLOCKS:
			if unlock_armor(cid):
				gained.append([cid, 1])
	return gained

## Replay cap after first clear (Chen 2026-12-21: stage 10 may be
## replayed only twice for now, more opens later). Data-driven via the
## stage's "replay_limit" (-1/absent = unlimited). Old saves already
## past the cap keep their counts/badges/alert -- they are simply
## paused until the cap is raised; nothing rolls back.
func replay_limit(stage_index: int) -> int:
	return int(GameData.stage(stage_index).get("replay_limit", -1))

func replays_remaining(stage_index: int) -> int:
	var limit := replay_limit(stage_index)
	return -1 if limit < 0 else maxi(0, limit - replay_count(stage_index))

func replay_capped(stage_index: int) -> bool:
	if stage_index == 9 and seal_done():
		return false  # all chapters open: free mode replay
	return is_replay(stage_index) and replay_limit(stage_index) >= 0 \
		and replay_count(stage_index) >= replay_limit(stage_index)

func can_play_stage(stage_index: int) -> bool:
	return stage_index >= 0 and stage_index < GameData.stage_count() \
		and stage_index <= unlocked and not replay_capped(stage_index)

## Best rank ever on a stage ("" when never cleared).
func best_rank(stage_index: int) -> String:
	return str((cleared.get(str(GameData.stage(stage_index).id), {}) as Dictionary).get("rank", ""))

func rank_reward_claimed(stage_index: int) -> String:
	return str(rank_rewards_claimed.get(str(GameData.stage(stage_index).id), ""))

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

func has_overlord_badge(stage_index: int) -> bool:
	return bool(zi_overlord_badges.get(str(GameData.stage(stage_index).id), false))

# ---- squad ------------------------------------------------------------------------
## Unit captured for this stage (s10: fox joined at s9, then captured by the
## Swordmaster). It cannot deploy; it appears as the trapped ally instead.
## Same rule for old saves that already own the fox: no duplicate recruit,
## rescue reward is core shards (see apply_victory).
func captured_unit(stage_index: int) -> String:
	return str(stage_for_battle(stage_index).get("captured", ""))

func deploy_limit(stage_index: int) -> int:
	var limit := int(stage_for_battle(stage_index).get("deploy", 3))
	# Alert Lv.1+ on stages 1-6 unlocks a 5-unit deployment so farming
	# can test formations and triple fusion (Chen 2026-12-21).
	if stage_index < 6 and alert_level(stage_index) >= 1:
		limit = maxi(limit, 5)
	return mini(MAX_SQUAD, limit)

## Switching stages starts deployment selection from 0/limit (Chen
## 2026-12-22): the previous stage's squad and its spawn numbering are
## not carried over, so units are numbered in fresh selection order.
func clear_squad() -> void:
	squad = []

func toggle_squad(unit_id: String, stage_index: int) -> bool:
	if not roster.has(unit_id):
		return false
	if squad.has(unit_id):
		# Chen 2026-12-22: the squad may be cleared to 0/limit; sortie
		# itself requires at least 1 deployed unit (see can_sortie).
		squad.erase(unit_id)
		return true
	if unit_id == captured_unit(stage_index):
		return false
	# Cap selection at this stage's deploy limit so every selected unit
	# gets a spawn number; selecting past the limit used to leave
	# unnumbered chips that silently did not deploy.
	if deployment_for(stage_index).size() >= deploy_limit(stage_index):
		return false
	squad.append(unit_id)
	return true

## Deployment for one stage, derived from the player's intended squad
## without mutating it: browsing a low-deploy stage never cuts the squad,
## and the captured unit is excluded without force-filling the squad.
func deployment_for(stage_index: int) -> Array:
	var limit := deploy_limit(stage_index)
	var captured := captured_unit(stage_index)
	var clean: Array = []
	for id: Variant in squad:
		if str(id) == captured:
			continue
		if roster.has(str(id)) and not clean.has(str(id)) and clean.size() < limit:
			clean.append(str(id))
	# No auto-fill: an intentionally cleared squad stays 0/limit, and a
	# squad holding only the captured unit deploys nobody this stage.
	return clean

## Sortie gate (Chen 2026-12-22): clearing the squad to 0 is allowed,
## but starting a stage requires at least 1 deployed unit.
func can_sortie(stage_index: int) -> bool:
	return can_play_stage(stage_index) and not deployment_for(stage_index).is_empty()

## Starting tile per deployed unit, in the exact order battle spawns
## them (deployment order -> stage spawns), for the sortie preview.
func deployment_positions(stage_index: int) -> Dictionary:
	var out: Dictionary = {}
	var spawns: Array = stage_for_battle(stage_index).get("spawns", [])
	var deployed := deployment_for(stage_index)
	for i in range(mini(deployed.size(), spawns.size())):
		var sp: Array = spawns[i]
		out[str(deployed[i])] = Vector2i(int(sp[0]), int(sp[1]))
	return out

func trim_squad(stage_index: int) -> void:
	# Back-compat no-op: deployment limits apply at sortie time only.
	pass

func battle_roster(stage_index: int) -> Array:
	ensure_recruit(stage_index)
	var out: Array = []
	for id: Variant in deployment_for(stage_index):
		var entry: Dictionary = roster[str(id)]
		out.append({"id": str(id), "equip": (entry.equip as Dictionary).duplicate(), "soul": str(entry.soul), "cas_levels": cas_levels.duplicate()})
	return out

## Formation the current deployment would trigger (sortie preview).
func formation_for_stage(stage_index: int) -> String:
	var elements: Array = []
	for id: Variant in deployment_for(stage_index):
		elements.append(str(GameData.unit_def(str(id)).get("element", "")))
	return GameData.formation_for(elements)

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
		# Effective fusions only (attacked/used a skill); full fusion
		# credit needs 2, combos/reactions carry more weight now.
		technique = [0.0, 5.0, 10.0, 10.0][mini(fusions, 3)] + minf(5.0, 2.5 * combos) + minf(5.0, 2.5 * reactions)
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

## Defeat-story advice lines (Chen, 2026-12-22): shown in the defeat
## dialogue only before the first clear (same gate as defeat_advice).
## Reason-specific tip first (protected ally / timeout), then the
## stage-specific terrain/enemy/fusion tip. Keys are translation keys
## rendered by StoryDialogue through UiKit.T.
static func defeat_story_tips(stage_index: int, stats: Dictionary) -> Array:
	var tips: Array = []
	match str(stats.get("defeat_reason", "")):
		"protected":
			tips.append("result.advice_protected")
		"timeout":
			tips.append("result.advice_speed")
	var stage_tip := "result.defeat_tip_s%d" % (stage_index + 1)
	if not tips.has(stage_tip):
		tips.append(stage_tip)
	return tips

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
		# Replay alloy scales by stage band, plus one guaranteed
		# random material so farming never feels empty.
		var alloy_n := 1 if stage_index < 4 else (2 if stage_index < 8 else 3)
		add_item("alloy", alloy_n)
		gained.append(["alloy", alloy_n])
		var pool := ["crystal", "cell", "shard"]
		var bonus_id: String = pool[randi() % pool.size()]
		add_item(bonus_id, 1)
		gained.append([bonus_id, 1])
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
	var overlord_badge_new := false
	if not first and alert > 0:
		var base_shards := maxi(2, int((stage.get("reward", {}) as Dictionary).get("shard", 2)))
		alert_shards = int(round(float(base_shards) * float(GameData.alert_rule(alert).shard_mult)))
		add_item("shard", alert_shards)
		gained.append(["shard", alert_shards])
		if alert >= 2 and not has_badge(stage_index):
			conqueror_badges[str(stage.id)] = true
			badge_new = true
		if alert >= 4 and not has_overlord_badge(stage_index):
			zi_overlord_badges[str(stage.id)] = true
			overlord_badge_new = true
	# Seal chapter advance (stage 10): each clear moves one chapter,
	# defeat never rolls back, chapter rewards pay exactly once.
	var seal_info := {}
	if stage_index == 9 and seal_chapter < 4:
		var played := seal_chapter + 1
		seal_chapter = mini(4, seal_chapter + 1)
		var seal_gained := _pay_seal_reward(played) if played > 1 else []
		for g3: Array in seal_gained:
			gained.append(g3)
		seal_info = {"chapter_cleared": played, "progress": seal_progress(), "done": seal_done(), "cas_unlocked": GameData.SEAL_CAS_UNLOCKS.duplicate() if played >= 4 else []}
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
	# Enemy codex (Chen 2026-12-22): enemies defeated this battle are
	# recorded only because the stage was cleared.
	for k2: String in (discovered.get("enemy", {}) as Dictionary):
		codex_enemies[k2] = true
	# Rank rewards (Chen 2026-12-21): paid for the best rank ever reached
	# on this stage, whenever it is reached -- improving B->A->S pays only
	# the difference, and an old save whose best rank predates this system
	# claims its full entitlement on its next clear of the stage.
	var best := best_rank(stage_index)
	var claimed := rank_reward_claimed(stage_index)
	var rank_gained: Array = []
	if GameData.RANK_ORDER.find(best) > GameData.RANK_ORDER.find(claimed):
		var total := GameData.rank_reward_total(stage_index, best)
		var paid := GameData.rank_reward_total(stage_index, claimed)
		for id2: String in total:
			var diff := int(total[id2]) - int(paid.get(id2, 0))
			if diff > 0:
				add_item(id2, diff)
				rank_gained.append([id2, diff])
			rank_rewards_claimed[str(stage.id)] = best
	return {"gained": gained, "rank_gained": rank_gained, "best_rank": best, "recruited": recruited, "rank": rank, "eval": eval, "first": first, "armor_unlocked": armor_unlocked, "codex_unlocked": codex_unlocked, "alert_level": alert, "alert_shards": alert_shards, "badge_new": badge_new, "overlord_badge_new": overlord_badge_new, "clear_count": clear_count(stage_index), "seal": seal_info}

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
		"codex_fusions": codex_fusions.duplicate(true), "codex_reactions": codex_reactions.duplicate(true), "codex_enemies": codex_enemies.duplicate(true),
		"seen_tips": seen_tips.duplicate(true), "unlocked_armors": unlocked_armors.duplicate(true), "codex_triple_advanced": codex_triple_advanced,
		"clear_counts": clear_counts.duplicate(true), "conqueror_badges": conqueror_badges.duplicate(true), "zi_overlord_badges": zi_overlord_badges.duplicate(true), "legacy_quad": legacy_quad, "legacy_triples": legacy_triples.duplicate(true), "rank_rewards_claimed": rank_rewards_claimed.duplicate(true), "cas_levels": cas_levels.duplicate(true),
			"seal_chapter": seal_chapter, "seal_rewards_claimed": seal_rewards_claimed.duplicate(true), "s10_free_mode": s10_free_mode,
			"trial_tower": trial_tower.duplicate(true),
	}

func from_dict(d: Dictionary) -> bool:
	if d.is_empty():
		return false
	new_game()
	# Defensive migration: every field is type-checked so a corrupt or
	# very old save degrades field-by-field instead of aborting and
	# resetting progress. Nothing a player owns is confiscated.
	var ua: Variant = d.get("unlocked_armors", {})
	if ua is Dictionary:
		for id: Variant in ua:
			if GameData.equip_locked(str(id)) and bool(ua[id]):
				unlocked_armors[str(id)] = true
	# CAS already owned in an old save (equipped or in inventory) counts
	# as unlocked even without an unlocked_armors record.
	var roster_scan: Variant = d.get("roster", {})
	if roster_scan is Dictionary:
		for entry_v: Variant in (roster_scan as Dictionary).values():
			if entry_v is Dictionary:
				var equip_scan: Variant = (entry_v as Dictionary).get("equip", {})
				if equip_scan is Dictionary:
					for item_v: Variant in (equip_scan as Dictionary).values():
						if GameData.equip_locked(str(item_v)):
							unlocked_armors[str(item_v)] = true
	var inv_scan: Variant = d.get("inventory", {})
	if inv_scan is Dictionary:
		for id2: Variant in inv_scan:
			if GameData.equip_locked(str(id2)):
				unlocked_armors[str(id2)] = true
	var r: Variant = d.get("roster", {})
	if r is Dictionary and not (r as Dictionary).is_empty():
		var loaded_roster: Dictionary = {}
		var used_items: Dictionary = {}
		for id3: Variant in r:
			var uid := str(id3)
			if not GameData.PLAYER_ORDER.has(uid):
				continue
			var e: Variant = (r as Dictionary)[id3]
			if not e is Dictionary:
				e = {}
			var eq: Dictionary = {}
			var eq_in: Variant = (e as Dictionary).get("equip", {})
			if eq_in is Dictionary:
				for slot: Variant in eq_in:
					var item_id := str((eq_in as Dictionary)[slot])
					if not GameData.EQUIP.has(item_id):
						continue
					if str((GameData.EQUIP[item_id] as Dictionary).get("slot", "")) != str(slot):
						continue
					if used_items.has(item_id):
						continue  # one physical item, one wearer
					used_items[item_id] = true
					eq[str(slot)] = item_id
			var soul := str((e as Dictionary).get("soul", ""))
			if soul != "" and used_items.has(soul):
				soul = ""
			elif soul != "":
				used_items[soul] = true
			loaded_roster[uid] = {"equip": eq, "soul": soul if GameData.SOULS.has(soul) else ""}
		if not loaded_roster.is_empty():
			roster = loaded_roster
	var inv: Variant = d.get("inventory", null)
	if inv is Dictionary:
		inventory.clear()
		for id4: Variant in inv:
			if GameData.item_kind(str(id4)) != "":
				var n := int((inv as Dictionary)[id4]) if (inv as Dictionary)[id4] is int or (inv as Dictionary)[id4] is float else 0
				if n > 0:
					inventory[str(id4)] = n
	for key: String in ["known_recipes", "codex_fusions", "codex_reactions", "codex_enemies", "seen_tips"]:
		var v: Variant = d.get(key, {})
		if v is Dictionary:
			set(key, (v as Dictionary).duplicate(true))
	var cleared_in: Variant = d.get("cleared", {})
	cleared.clear()
	if cleared_in is Dictionary:
		for i in range(GameData.stage_count()):
			var sid := str(GameData.stage(i).id)
			if not (cleared_in as Dictionary).has(sid):
				continue
			var entry: Variant = (cleared_in as Dictionary)[sid]
			if not entry is Dictionary:
				entry = {}
			var rank := str((entry as Dictionary).get("rank", "B"))
			cleared[sid] = {"turns": int((entry as Dictionary).get("turns", 0)) if (entry as Dictionary).get("turns", 0) is int or (entry as Dictionary).get("turns", 0) is float else 0,
				"rank": rank if rank in ["S", "A", "B"] else "B",
				"score": int((entry as Dictionary).get("score", 0)) if (entry as Dictionary).get("score", 0) is int or (entry as Dictionary).get("score", 0) is float else 0}
	# Enemy codex backfill: old saves predate the tab, so every enemy
	# rostered in an already-cleared stage counts as recorded. Enemy
	# fusions cannot be derived and stay ??? until defeated + cleared.
	for i3 in range(GameData.stage_count()):
		var st3 := GameData.stage(i3)
		if cleared.has(str(st3.id)):
			for e3: Array in st3.get("enemies", []):
				codex_enemies[str(e3[0])] = true
	var rrc: Variant = d.get("rank_rewards_claimed", {})
	rank_rewards_claimed.clear()
	if rrc is Dictionary:
		for sid3: Variant in rrc:
			if str(rrc[sid3]) in ["B", "A", "S"]:
				rank_rewards_claimed[str(sid3)] = str(rrc[sid3])
	var cl: Variant = d.get("cas_levels", {})
	cas_levels.clear()
	if cl is Dictionary:
		for id8: Variant in cl:
			if GameData.is_cas_item(str(id8)) and ((cl as Dictionary)[id8] is int or (cl as Dictionary)[id8] is float):
				cas_levels[str(id8)] = clampi(int((cl as Dictionary)[id8]), 0, GameData.CAS_ENHANCE_MAX)
	codex_triple_advanced = bool(d.get("codex_triple_advanced", false))
	var unlocked_in: Variant = d.get("unlocked", 0)
	unlocked = clampi(int(unlocked_in) if unlocked_in is int or unlocked_in is float else 0, 0, GameData.stage_count() - 1)
	# Progress never rolls back: derive unlocks from clears too.
	unlocked = maxi(unlocked, mini(highest_cleared_stage(), GameData.stage_count() - 1))
	if cleared.has("s5"):
		unlocked = maxi(unlocked, mini(5, GameData.stage_count() - 1))
	if cleared.has("s10"):
		codex_triple_advanced = true
	var cc: Variant = d.get("clear_counts", null)
	clear_counts.clear()
	if cc is Dictionary:
		for id5: Variant in cc:
			if (cc as Dictionary)[id5] is int or (cc as Dictionary)[id5] is float:
				clear_counts[str(id5)] = maxi(0, int((cc as Dictionary)[id5]))
	for sid2: String in cleared:
		clear_counts[sid2] = maxi(1, int(clear_counts.get(sid2, 0)))
	# Seal chapters migration: old saves derive the chapter from s10
	# clear count (replay 1 = chapter 2 done, replay 2 = chapter 3
	# done) and receive skipped chapter rewards exactly once.
	seal_rewards_claimed.clear()
	var src_in: Variant = d.get("seal_rewards_claimed", {})
	if src_in is Dictionary:
		for k9: Variant in src_in:
			if bool(src_in[k9]):
				seal_rewards_claimed[str(k9)] = true
	var seal_stored := clampi(int(d.seal_chapter), 0, 4) if d.has("seal_chapter") and (d.seal_chapter is int or d.seal_chapter is float) else 0
	seal_chapter = clampi(maxi(seal_stored, mini(clear_count(9), 4)), 0, 4)
	s10_free_mode = clampi(int(d.get("s10_free_mode", 4)) if d.get("s10_free_mode", 4) is int or d.get("s10_free_mode", 4) is float else 4, 1, 4)
	trial_tower.clear()
	var trial_in: Variant = d.get("trial_tower", {})
	if trial_in is Dictionary:
		for region_key: Variant in trial_in:
			if not str(region_key).is_valid_int():
				continue
			var region_value: Variant = (trial_in as Dictionary)[region_key]
			if region_value is Dictionary:
				var clean_state := {"cleared": {}, "last": int((region_value as Dictionary).get("last", -1)), "disabled": {}, "supports": [], "ai_alert": maxi(0, int((region_value as Dictionary).get("ai_alert", 0))), "terminal": bool((region_value as Dictionary).get("terminal", false)), "guardian": bool((region_value as Dictionary).get("guardian", false))}
				for field: String in ["cleared", "disabled"]:
					var field_value: Variant = (region_value as Dictionary).get(field, {})
					if field_value is Dictionary:
						for entry_key: Variant in field_value:
							if bool(field_value[entry_key]):
								(clean_state[field] as Dictionary)[str(entry_key)] = true
				var support_value: Variant = (region_value as Dictionary).get("supports", [])
				if support_value is Array:
					for support: Variant in support_value:
						if str(support) != "" and not (clean_state.supports as Array).has(str(support)):
							(clean_state.supports as Array).append(str(support))
				trial_tower[str(region_key)] = clean_state
	for region in range(GameData.TRIAL_TOWER.size()):
		_trial_region(region)
	for ch_done in range(2, seal_chapter + 1):
		_pay_seal_reward(ch_done)
	var cb: Variant = d.get("conqueror_badges", {})
	if cb is Dictionary:
		conqueror_badges = (cb as Dictionary).duplicate(true)
	# Old saves predate the Lv.4 badge: absent field = none earned yet,
	# existing conqueror badges/counts are untouched.
	var ob: Variant = d.get("zi_overlord_badges", {})
	zi_overlord_badges.clear()
	if ob is Dictionary:
		for sid4: Variant in ob:
			if bool(ob[sid4]):
				zi_overlord_badges[str(sid4)] = true
	if d.has("legacy_triples"):
		var lt: Variant = d.get("legacy_triples", {})
		if lt is Dictionary:
			for key2: Variant in lt:
				if GameData.TRIPLE_NAMES.has(str(key2)) and bool(lt[key2]):
					legacy_triples[str(key2)] = true
	else:
		if cleared.has("s10"):
			for key3: String in GameData.TRIPLE_NAMES:
				legacy_triples[key3] = true
		elif cleared.has("s8"):
			for key4: String in ["tiger+rhino+fox", "rhino+turtle+fox", "tiger+wolf+rhino", "eagle+rhino+fox", "tiger+wolf+eagle", "tiger+rhino+turtle"]:
				legacy_triples[key4] = true
	if d.has("legacy_quad"):
		legacy_quad = bool(d.get("legacy_quad", false))
	else:
		legacy_quad = cleared.has("s5")
		for key5: String in codex_fusions:
			if key5.count("+") >= 3:
				legacy_quad = true
	for i2 in range(unlocked + 1):
		ensure_recruit(i2)
	var sq: Variant = d.get("squad", [])
	squad = []
	if sq is Array:
		for id6: Variant in sq:
			if roster.has(str(id6)) and not squad.has(str(id6)) and squad.size() < MAX_SQUAD:
				squad.append(str(id6))
	# An explicitly saved empty squad is intentional (Chen 2026-12-22:
	# clearing to 0/limit is allowed) and must survive reload; only a
	# missing/corrupt squad field falls back to the full roster.
	if squad.is_empty() and not (sq is Array and (sq as Array).is_empty()):
		for id7: String in GameData.PLAYER_ORDER:
			if roster.has(id7) and squad.size() < MAX_SQUAD:
				squad.append(id7)
	return true

func save() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var store: Node = tree.root.get_node_or_null("SaveStore")
	if store != null:
		return bool(store.set_campaign(to_dict()))
	return false

static func load_saved() -> Campaign:
	var c := Campaign.new()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var store: Node = tree.root.get_node_or_null("SaveStore")
		if store != null and store.has_campaign() and c.from_dict(store.get_campaign()):
			return c
	c.new_game()
	return c
