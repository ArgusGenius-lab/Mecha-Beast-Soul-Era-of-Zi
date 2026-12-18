class_name BattleUnit
extends RefCounted
## One piece on the battlefield: either a single mecha or a fusion of several.

var uid := 0
var side := "player"
var base_id := ""
var display_name := ""
var element := "fire"
var tex := ""
var pos := Vector2i.ZERO
var footprint := Vector2i.ONE
var hp := 1
var max_hp := 1
var atk := 1
var def := 0
var mov := 3
var rng := 1
var en := 0
var max_en := 0
var flying := false
var terrain_access: Array[String] = ["land"]
var boss := false
var protected_ally := false
var chase_strikes := 0
var aoe := 0
var scale := 1.0
var tint := Color.WHITE
var skills: Array = []
var skill_uses: Dictionary = {}  # skill id -> uses this battle (ammo limits)
var equip: Dictionary = {}
var soul := ""
var set_id := ""
var skill_pow := 0
var regen := 0
var fuse_bonus := 0
var evade := 0.0
var evade_terrain: Array = []
var first_crit := false
var first_strike_used := false
var aura_heal := 0
var fusion_key := ""
var fusion_art := ""
var fusion_tier := 1  # 1 single, 2 pair (1x1), 3 triple / 4 quad colossus (2x2)
var is_fusion_unit := false
var acted := false
var moved := false
var status: Dictionary = {}
var parts: Array = []      # saved leaf BattleUnits for restoration; never permanent visual parts
var fuse_turns := 0
var fusing_with := 0       # enemy telegraph: uid of the partner
var fusing_turns := 0
var fusion_name := ""
var fusion_color := Color("ffd24a")
var fusion_ring := "double"
var fusion_emblem := ""
var alive := true

func is_fused() -> bool:
	return is_fusion_unit and parts.size() >= 2

func part_count() -> int:
	return maxi(1, parts.size())

func leaf_ids() -> Array:
	if not is_fusion_unit:
		return [base_id]
	var out: Array = []
	for p: BattleUnit in parts:
		out.append(p.base_id)
	return out

func leaf_elements() -> Array:
	if not is_fusion_unit:
		return [element]
	var out: Array = []
	for p: BattleUnit in parts:
		out.append(p.element)
	return out

func cas_item() -> String:
	var item_id := str(equip.get("armor_set", ""))
	return item_id if GameData.is_cas_item(item_id) else ""

func has_status(name: String) -> bool:
	return int(status.get(name, 0)) > 0

func hp_ratio() -> float:
	return float(hp) / float(maxi(1, max_hp))

## Build a unit from a definition id, optional equipment and soul stone.
static func build(id: String, side_name: String, equip_map: Dictionary = {}, soul_id: String = "") -> BattleUnit:
	var def_data: Dictionary = GameData.unit_def(id)
	var u := BattleUnit.new()
	u.side = side_name
	u.base_id = id
	u.display_name = GameData.unit_name(id)
	u.element = str(def_data.get("element", "fire"))
	u.tex = str(def_data.get("tex", ""))
	u.flying = bool(def_data.get("flying", false))
	var fp: Array = def_data.get("footprint", [1, 1])
	u.footprint = Vector2i(maxi(1, int(fp[0])), maxi(1, int(fp[1])))
	var access: Array = def_data.get("terrain_access", ["land"])
	u.terrain_access.clear()
	for tag: Variant in access:
		u.terrain_access.append(str(tag))
	u.fusion_tier = clampi(int(def_data.get("fusion_tier", 1)), 1, 4)
	u.boss = bool(def_data.get("boss", false))
	u.chase_strikes = int(def_data.get("chase_strikes", 0))
	u.evade = float(def_data.get("evade", 0.0))
	u.evade_terrain = (def_data.get("evade_terrain", []) as Array).duplicate()
	u.aoe = int(def_data.get("aoe", 0))
	u.scale = float(def_data.get("scale", 1.0))
	u.tint = def_data.get("tint", Color.WHITE)
	u.skills = (def_data.get("skills", []) as Array).duplicate()
	var hp_v: float = float(def_data.get("hp", 50))
	var atk_v: float = float(def_data.get("atk", 10))
	var def_v: float = float(def_data.get("def", 5))
	var mov_v: float = float(def_data.get("mov", 3))
	var rng_v: float = float(def_data.get("rng", 1))
	var en_v: float = float(def_data.get("en", 0))
	u.equip = equip_map.duplicate()
	u.soul = soul_id
	var bonus: Dictionary = {}
	var set_counts: Dictionary = {}
	for slot: String in GameData.SLOTS:
		var item_id: String = str(equip_map.get(slot, ""))
		if item_id == "" or not GameData.EQUIP.has(item_id):
			continue
		var item: Dictionary = GameData.EQUIP[item_id]
		for k: String in (item.get("stats", {}) as Dictionary):
			bonus[k] = float(bonus.get(k, 0.0)) + float((item.stats as Dictionary)[k])
		var set_name: String = GameData.equip_series_id(item_id)
		if GameData.series_has_bonus(set_name):
			set_counts[set_name] = int(set_counts.get(set_name, 0)) + 1
	if soul_id != "" and GameData.SOULS.has(soul_id):
		var soul_def: Dictionary = GameData.SOULS[soul_id]
		for k: String in (soul_def.stats as Dictionary):
			bonus[k] = float(bonus.get(k, 0.0)) + float((soul_def.stats as Dictionary)[k])
	hp_v += float(bonus.get("hp", 0.0))
	atk_v += float(bonus.get("atk", 0.0))
	def_v += float(bonus.get("def", 0.0))
	mov_v += float(bonus.get("mov", 0.0))
	rng_v += float(bonus.get("rng", 0.0))
	en_v += float(bonus.get("en", 0.0))
	for slot2: String in GameData.SLOTS:
		var iid: String = str(equip_map.get(slot2, ""))
		if iid == "" or not GameData.EQUIP.has(iid):
			continue
		var ed: Dictionary = GameData.EQUIP[iid]
		if bool(ed.get("flying", false)):
			u.flying = true
			if not u.terrain_access.has("all"):
				u.terrain_access.append("all")
		u.evade = maxf(u.evade, float(ed.get("evade", 0.0)))
		for tg: Variant in (ed.get("evade_terrain", []) as Array):
			if not u.evade_terrain.has(str(tg)):
				u.evade_terrain.append(str(tg))
		u.first_crit = u.first_crit or bool(ed.get("first_crit", false))
		u.aura_heal = maxi(u.aura_heal, int(ed.get("aura_heal", 0)))
		var gs := str(ed.get("grants_skill", ""))
		if gs != "" and not u.skills.has(gs):
			u.skills.append(gs)
	hp_v *= float(bonus.get("hp_mult", 1.0)) if bonus.has("hp_mult") else 1.0
	def_v *= float(bonus.get("def_mult", 1.0)) if bonus.has("def_mult") else 1.0
	u.regen = int(bonus.get("regen", 0.0))
	u.skill_pow = int(bonus.get("skill_pow", 0.0))
	u.fuse_bonus = int(bonus.get("fuse_bonus", 0.0))
	for set_name: String in set_counts:
		if int(set_counts[set_name]) >= GameData.series_resonance_pieces(set_name):
			u.set_id = set_name
	var fx: Dictionary = GameData.series_resonance(u.set_id).get("effects", {}) if u.set_id != "" else {}
	hp_v *= float(fx.get("hp_mult", 1.0))
	atk_v *= float(fx.get("atk_mult", 1.0))
	def_v *= float(fx.get("def_mult", 1.0))
	mov_v += float(fx.get("mov_add", 0))
	u.fuse_bonus += int(fx.get("fuse_bonus_add", 0))
	u.max_hp = int(round(hp_v))
	u.hp = u.max_hp
	u.atk = int(round(atk_v))
	u.def = int(round(def_v))
	u.mov = int(round(mov_v))
	u.rng = int(round(rng_v))
	u.max_en = int(round(en_v))
	u.en = mini(u.max_en, 3) if side_name == "player" else 0
	return u
