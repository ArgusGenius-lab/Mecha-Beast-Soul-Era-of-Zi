class_name Campaign
extends RefCounted
## Persistent campaign state: roster, inventory, crafting, equipment, soul stones, progress.

const MAX_SQUAD := 6

var roster: Dictionary = {}          # unit id -> {"equip": {slot: id}, "soul": id}
var inventory: Dictionary = {}       # item id -> count
var known_recipes: Dictionary = {}   # "a|b" -> true (crafted at least once)
var cleared: Dictionary = {}         # stage id -> {"turns": n, "rank": "S"}
var unlocked := 0                    # highest selectable stage index
var squad: Array = []                # ordered unit ids chosen to deploy
var codex_fusions: Dictionary = {}
var codex_reactions: Dictionary = {}
var seen_tips: Dictionary = {}
var unlocked_armors: Dictionary = {}  # CAS armor id -> true (tower rewards)
var codex_triple_advanced := false  # stage-10 reward: advanced triple-fusion codex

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

# ---- squad ------------------------------------------------------------------------
func deploy_limit(stage_index: int) -> int:
	return mini(MAX_SQUAD, int(GameData.stage(stage_index).get("deploy", 3)))

func toggle_squad(unit_id: String, stage_index: int) -> bool:
	if not roster.has(unit_id):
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
	var clean: Array = []
	for id: Variant in squad:
		if roster.has(str(id)) and clean.size() < limit:
			clean.append(str(id))
	if clean.is_empty():
		for id: String in GameData.PLAYER_ORDER:
			if roster.has(id) and clean.size() < limit:
				clean.append(id)
	squad = clean

func battle_roster(stage_index: int) -> Array:
	trim_squad(stage_index)
	var out: Array = []
	for id: Variant in squad:
		var entry: Dictionary = roster[str(id)]
		out.append({"id": str(id), "equip": (entry.equip as Dictionary).duplicate(), "soul": str(entry.soul)})
	return out

# ---- progress ---------------------------------------------------------------------
func apply_victory(stage_index: int, turns: int, discovered: Dictionary) -> Dictionary:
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
	var armor_reward := str(stage.get("armor_reward", ""))
	var armor_unlocked := ""
	if first and armor_reward != "" and unlock_armor(armor_reward):
		armor_unlocked = armor_reward
	var codex_unlocked := ""
	if first and str(stage.get("codex_reward", "")) == "triple_advanced" and not codex_triple_advanced:
		codex_triple_advanced = true
		codex_unlocked = "triple_advanced"
	var recruit := str(stage.get("recruit", ""))
	var recruited := ""
	if first and recruit != "" and not roster.has(recruit):
		roster[recruit] = {"equip": {}, "soul": ""}
		recruited = recruit
	var rank := "C"
	var par := int(stage.get("par", 8 + stage_index * 2))
	if turns <= par:
		rank = "S"
	elif turns <= par + 3:
		rank = "A"
	elif turns <= par + 7:
		rank = "B"
	var prev: Dictionary = cleared.get(str(stage.id), {})
	if prev.is_empty() or turns < int(prev.get("turns", 999)):
		cleared[str(stage.id)] = {"turns": turns, "rank": rank}
	unlocked = maxi(unlocked, mini(stage_index + 1, GameData.stage_count() - 1))
	for k: String in (discovered.get("fusion", {}) as Dictionary):
		codex_fusions[k] = true
	for k: String in (discovered.get("reaction", {}) as Dictionary):
		codex_reactions[k] = true
	return {"gained": gained, "recruited": recruited, "rank": rank, "first": first, "armor_unlocked": armor_unlocked, "codex_unlocked": codex_unlocked}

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
	codex_triple_advanced = bool(d.get("codex_triple_advanced", false))
	unlocked = clampi(int(d.get("unlocked", 0)), 0, GameData.stage_count() - 1)
	# Season-2 migration: old saves that cleared stage 5 (or later reward
	# stages) gain the newly added unlocks without replaying.
	if cleared.has("s5"):
		unlocked = maxi(unlocked, mini(5, GameData.stage_count() - 1))
	for pair: Array in [["s7", "cas_falcon_wing"], ["s8", "cas_twin_cannon"], ["s9", "cas_shadow_cloak"]]:
		if cleared.has(str(pair[0])) and not bool(unlocked_armors.get(str(pair[1]), false)):
			unlock_armor(str(pair[1]))
	if cleared.has("s10"):
		codex_triple_advanced = true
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
