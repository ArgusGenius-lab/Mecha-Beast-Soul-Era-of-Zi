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
var structure := false  # destructible facility (supply station): no AI, no victory/codex weight
var protected_ally := false
var chase_strikes := 0
var aoe := 0
var scale := 1.0
var tint := Color.WHITE
var skills: Array = []
var skill_uses: Dictionary = {}  # skill id -> uses this battle (ammo limits)
var equip: Dictionary = {}
## CAS sets inherited by a Tier-2 pair fusion: [{"item_id", "owner_id"}],
## at most 2 (one per source unit). Empty on single units (their CAS lives
## in equip.armor_set) and on Tier-3/4 fusions (CAS auto-detaches there).
var cas_loadout: Array = []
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
var skill_mult := 1.0  # sacred-beast resonance: skill damage multiplier
var kill_en := 0  # EN restored on kill (suzaku resonance)
var reflect_pct := 0.0  # damage reflected to attacker (genbu resonance)
var turn_shield_pct := 0  # shield % of max HP each own turn (genbu)
var post_action_move := 0  # bonus move after attack/skill (seiryu)
var bonus_move_left := 0  # pending hit-and-run move budget this turn
var def_ignore := 0.0  # armor penetration from weapon (genbu breaker)
var cas_level := 0  # enhancement level of equipped CAS set
var fusion_key := ""
var fusion_art := ""
var fusion_tier := 1  # 1 single, 2 pair (1x1), 3 triple / 4 quad colossus (2x2)
var form := ""  # "" single, "beast_evolution" pair, "prehistoric" triple, "humanoid" quad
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
var shield_hp := 0  # absorb shield from apex ultimates
var overdrive_used := false  # red-HP burst, once per battle (tier-4 apex)
var overdrive_unlocked := false  # final skill unlocked after overdrive
var fusion_credit_pending := false  # technique score: counts once it attacks/uses a skill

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

## Primary CAS set: the inherited one on a pair fusion, else the equipped
## armor_set slot of a single unit. "" when carrying no CAS.
func cas_item() -> String:
	if not cas_loadout.is_empty():
		return str((cas_loadout[0] as Dictionary).get("item_id", ""))
	var item_id := str(equip.get("armor_set", ""))
	return item_id if GameData.is_cas_item(item_id) else ""

## Every CAS set currently active on this unit (1 on a single unit,
## up to 2 inherited on a pair fusion, none on Tier-3/4).
func cas_items() -> Array:
	var out: Array = []
	for entry: Dictionary in cas_loadout:
		var item_id := str(entry.get("item_id", ""))
		if GameData.is_cas_item(item_id):
			out.append(item_id)
	if out.is_empty():
		var single := str(equip.get("armor_set", ""))
		if GameData.is_cas_item(single):
			out.append(single)
	return out

func cas_count() -> int:
	return cas_items().size()

func has_cas(item_id: String) -> bool:
	return cas_items().has(item_id)

## Apply CAS effects on top of a unit's existing stats (pair-fusion
## inheritance). Stacking follows the same conventions as build():
## flat stats (atk/def/hp/mov/rng/en) add up across sets, while
## percentage multipliers (hp_mult/def_mult), evasion and aura heal
## take the strongest single set instead of compounding; flying,
## evade terrain, first-crit and granted skills union. Current HP
## keeps its ratio across the max-HP change; move/range floor at 1.
static func apply_cas_effects(u: BattleUnit, item_ids: Array, levels: Dictionary = {}) -> void:
	var flat: Dictionary = {}
	var hp_mult := 1.0
	var def_mult := 1.0
	for raw_id: Variant in item_ids:
		var item_id := str(raw_id)
		if not GameData.is_cas_item(item_id):
			continue
		var item: Dictionary = GameData.EQUIP[item_id]
		var enh: Dictionary = GameData.cas_enhance_stats(item_id, int(levels.get(item_id, 0)))
		for ek: String in enh:
			flat[ek] = float(flat.get(ek, 0.0)) + float(enh[ek])
		for k: String in (item.get("stats", {}) as Dictionary):
			var v := float((item.stats as Dictionary)[k])
			if k == "hp_mult":
				hp_mult = maxf(hp_mult, v)
			elif k == "def_mult":
				def_mult = maxf(def_mult, v)
			else:
				flat[k] = float(flat.get(k, 0.0)) + v
		if bool(item.get("flying", false)):
			u.flying = true
			if not u.terrain_access.has("all"):
				u.terrain_access.append("all")
		u.evade = maxf(u.evade, float(item.get("evade", 0.0)))
		for tg: Variant in (item.get("evade_terrain", []) as Array):
			if not u.evade_terrain.has(str(tg)):
				u.evade_terrain.append(str(tg))
		u.first_crit = u.first_crit or bool(item.get("first_crit", false))
		u.aura_heal = maxi(u.aura_heal, int(item.get("aura_heal", 0)))
		var gs := str(item.get("grants_skill", ""))
		if gs != "" and not u.skills.has(gs):
			u.skills.append(gs)
	var ratio := u.hp_ratio()
	u.atk += int(round(float(flat.get("atk", 0.0))))
	u.mov = maxi(1, u.mov + int(round(float(flat.get("mov", 0.0)))))
	u.rng = maxi(1, u.rng + int(round(float(flat.get("rng", 0.0)))))
	u.max_en = maxi(0, u.max_en + int(round(float(flat.get("en", 0.0)))))
	u.regen += int(round(float(flat.get("regen", 0.0))))
	u.skill_pow += int(round(float(flat.get("skill_pow", 0.0))))
	u.fuse_bonus += int(round(float(flat.get("fuse_bonus", 0.0))))
	u.max_hp = maxi(1, int(round((float(u.max_hp) + float(flat.get("hp", 0.0))) * hp_mult)))
	u.hp = clampi(int(round(float(u.max_hp) * ratio)), 1, u.max_hp)
	u.def = int(round((float(u.def) + float(flat.get("def", 0.0))) * def_mult))

func has_status(name: String) -> bool:
	return int(status.get(name, 0)) > 0

func hp_ratio() -> float:
	return float(hp) / float(maxi(1, max_hp))

## Build a unit from a definition id, optional equipment and soul stone.
static func build(id: String, side_name: String, equip_map: Dictionary = {}, soul_id: String = "", cas_levels: Dictionary = {}) -> BattleUnit:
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
	u.form = str(def_data.get("form", ""))
	u.boss = bool(def_data.get("boss", false))
	u.structure = bool(def_data.get("structure", false))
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
		if GameData.is_cas_item(item_id):
			u.cas_level = clampi(int(cas_levels.get(item_id, 0)), 0, GameData.CAS_ENHANCE_MAX)
			var enh2: Dictionary = GameData.cas_enhance_stats(item_id, u.cas_level)
			for ek2: String in enh2:
				bonus[ek2] = float(bonus.get(ek2, 0.0)) + float(enh2[ek2])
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
		u.def_ignore = maxf(u.def_ignore, float(ed.get("def_ignore", 0.0)))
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
	u.skill_mult = float(fx.get("skill_mult", 1.0))
	u.kill_en = int(fx.get("kill_en", 0))
	u.reflect_pct = float(fx.get("reflect_pct", 0.0))
	u.turn_shield_pct = int(fx.get("turn_shield_pct", 0))
	u.post_action_move = int(fx.get("post_action_move", 0))
	u.max_hp = int(round(hp_v))
	u.hp = u.max_hp
	u.atk = int(round(atk_v))
	u.def = int(round(def_v))
	u.mov = int(round(mov_v))
	u.rng = int(round(rng_v))
	u.max_en = int(round(en_v))
	u.en = mini(u.max_en, 3) if side_name == "player" else 0
	return u
