class_name BattleState
extends RefCounted
## Pure battle logic (no nodes): grid, turns, damage, fusion, element reactions and enemy AI.
## The view listens to `event` and animates; state is always updated immediately.

signal event(kind: String, data: Dictionary)

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const FUSE_ATK := {2: 0.72, 3: 0.62, 4: 0.55}
const FUSE_DEF := {2: 0.65, 3: 0.6, 4: 0.55}
## Fusion limits are tiered by part count (Chen 2026-12-20): a pair is
## the flexible workhorse (longest duration, shortest cooldown), a triple
## trades time for power, and a quad is a short, expensive burst.
const FUSION_RULES := {
	2: {"duration": 4, "cooldown": 1},
	3: {"duration": 3, "cooldown": 2},
	4: {"duration": 2, "cooldown": 3},
}
const FUSE_TURNS := {2: 4, 3: 3, 4: 2}
## Split strain (Chen 2026-12-20): a part released outside the
## surrounding 3x3 (ring > 1) because no legal cell exists inside it
## takes this share of its max HP as strain damage, never lethal
## (always leaves at least 1 HP), like enemies spawning hurt.
const SPLIT_STRAIN_PCT := 0.10
const OVERHEAT_EVADE_PENALTY := 0.50
const OVERHEAT_DAMAGE_MULT := 1.25
## Destructible supply stations (Chen 2026-12-29): stage 8 alert Lv.4
## only (stage data "alert4_supply"), so first-clear/replay balance is
## untouched. Destroying one raids its cores: every player unit gains
## EN and haste (mov +1) for a few turns, breaking the Lv.4 timeout
## without raising the turn limit.
const SUPPLY_EN_GAIN := 3
const SUPPLY_HASTE_TURNS := 3
const SUPPLY_BLAST_PCT := 0.18  # core detonation: % of each enemy max HP

var stage: Dictionary = {}
var rows: Array = []
var cols := 0
var features: Array = []
var goal := "annihilate"
var units: Array = []
var zones: Dictionary = {}
var picked: Dictionary = {}
var crystals := 0
var turn := 1
var phase := "player"
var outcome := ""
var hold_turns := 0
var hold_uid := 0
var next_uid := 1
var enemy_queue: Array = []
var rngen := RandomNumberGenerator.new()
var stats := {"kills": 0, "losses": 0, "fusions": 0, "reactions": 0, "combos": 0, "turns": 1, "damage_taken": 0, "player_max_hp": 0, "enemy_total": 0, "defeat_reason": ""}
var discovered := {"fusion": {}, "reaction": {}, "enemy": {}}
## Player-side fusion cooldown: set from FUSION_RULES by part count after
## fusing or splitting, decremented at the start of each player turn.
## Enemy fusion is exempt.
var fusion_cooldown := 0
## Player units actually deployed this battle (protected ally excluded).
## Drives the simultaneous player-fusion cap (Chen 2026-12-22):
## <=4 deployed -> 1 fusion, >=5 deployed -> 2 fusions.
var deployed_player_count := 0
var detached_cas: Array = []  # [{unit_id, item_id, side}] CAS returned to inventory (Tier-3/4 fusion, owner down/absent)
var blueprints: Dictionary = {}  # unlocked fusion keys; empty = unrestricted (tests)
var alert_level := 0             # AI alert replay level 0..4
var first_clear := false         # stage not cleared yet (gentler enemy procs)
## Enemy probability scaling (Chen 2026-12-22): on a first-clear attempt
## enemy proc chances run at half strength (panther evade 35% -> ~18%,
## swordsman chase 65% -> ~33%); replays and any alert level restore
## the original 100%.
const ENEMY_FIRST_CLEAR_PROB_SCALE := 0.5
const BOSS_CHASE_CHANCE := 0.65
## Enemy-fusion burst guardrails (Chen balance 2026-12-22): the pool is
## 6 EN but starts at 3, so a fresh enemy fusion can fire ONE of
## Twin-Core Burst (3) / Fusion Strike (2), not both on back-to-back
## turns; +1 EN/turn means the second skill needs a player window.
## Effective range is capped at 5 so a turret fusion (base rng 5)
## plus CAS range bonuses can never become a map-wide sniper, and the
## alert boss-CAS carrier never fuses (CAS stays on the boss unit).
const ENEMY_FUSION_EN_MAX := 6
const ENEMY_FUSION_EN_START := 3
const ENEMY_FUSION_RNG_CAP := 5
var boss_cas := ""               # first CAS worn by the boss at alert Lv.1+
var boss_cas_list: Array = []    # all boss CAS sets (2 at alert Lv.4)
var dark_fusions_used := 0       # alert Lv.2+ dark pair fusions this battle
var alert_elites_upgraded := 0   # ordinary enemies promoted at alert Lv.3+
## Beginner strong guide (Chen 2026-12-29), stage 1 first attempt only:
## a wounded scout is placed exactly one move + one attack away from
## the guided unit so move -> attack -> kill always lands on turn 1,
## and the enemy phase of turn 1 advances without attacking so a
## zero-experience player is never hit before learning enemy ranges.
var tutorial_active := false
var tutorial_kind := ""  # "s1" beginner guide / "s2fusion" fusion guide
var tutorial_guided_uid := 0
var tutorial_target_uid := 0
var tutorial_dest := Vector2i(-1, -1)
var seal_phase := 0  # stage10 ch4: 1 = boss alive, 2 = anchors revealed
var seal_reinforced := false
var protected_lost := false      # trapped ally fell (kill() removes it from units)
var protected_focus_count := 0   # enemy attacks on protected ally this phase (focus cap)
var formation := ""  # squad formation judged once at setup; fusion keeps it
var formation_element := ""  # unipolar: the one empowered element
var _undo: Dictionary = {}

# ----------------------------------------------------------------------------
# Setup
# ----------------------------------------------------------------------------
func setup(stage_data: Dictionary, roster: Array, seed_value: int = 7, options: Dictionary = {}) -> void:
	stage = stage_data
	rows = stage_data.get("map", [])
	cols = GameData.map_width(rows)
	features = (stage_data.get("features", []) as Array).duplicate()
	goal = str(stage_data.get("goal", "annihilate"))
	rngen.seed = seed_value
	units.clear()
	zones.clear()
	picked.clear()
	crystals = 0
	turn = 1
	phase = "player"
	outcome = ""
	hold_turns = 0
	hold_uid = 0
	fusion_cooldown = 0
	deployed_player_count = 0
	detached_cas.clear()
	blueprints = (options.get("blueprints", {}) as Dictionary).duplicate()
	alert_level = clampi(int(options.get("alert_level", 0)), 0, 4)
	first_clear = bool(options.get("first_clear", false))
	boss_cas = str(options.get("boss_cas", ""))
	boss_cas_list = []
	for cid: Variant in (options.get("boss_cas_list", []) as Array):
		if GameData.is_cas_item(str(cid)) and not boss_cas_list.has(str(cid)):
			boss_cas_list.append(str(cid))
	if boss_cas_list.is_empty() and GameData.is_cas_item(boss_cas):
		boss_cas_list.append(boss_cas)
	if not boss_cas_list.is_empty():
		boss_cas = str(boss_cas_list[0])
	dark_fusions_used = 0
	alert_elites_upgraded = 0
	# Alert Lv.1+ farming on stages 1-6 deploys 5 units (Campaign) and
	# enables pair/triple fusion there so formations and triple forms can
	# be tested while farming; blueprint gating still applies.
	if alert_level >= 1 and str(stage_data.get("id", "")) in ["s1", "s2", "s3", "s4", "s5", "s6"]:
		for feat: String in ["pair", "triple"]:
			if not features.has(feat):
				features.append(feat)
	protected_lost = false
	seal_phase = 1 if goal == "seal_anchors" else 0
	seal_reinforced = false
	protected_focus_count = 0
	formation = ""
	formation_element = ""
	stats = {"kills": 0, "losses": 0, "fusions": 0, "reactions": 0, "combos": 0, "turns": 1, "damage_taken": 0, "player_max_hp": 0, "enemy_total": 0, "defeat_reason": ""}
	var spawns: Array = stage_data.get("spawns", [])
	deployed_player_count = mini(roster.size(), spawns.size())
	for i in range(mini(roster.size(), spawns.size())):
		var entry: Dictionary = roster[i]
		var u := BattleUnit.build(str(entry.get("id", "tiger")), "player", entry.get("equip", {}), str(entry.get("soul", "")), entry.get("cas_levels", {}))
		u.uid = next_uid
		next_uid += 1
		var sp: Array = spawns[i]
		u.pos = Vector2i(int(sp[0]), int(sp[1]))
		units.append(u)
	# Squad formation: judged once from deployed elements (protected
	# ally excluded), never cancelled by fusion (Chen 2026-12-21).
	var deployed_elements: Array = []
	for pu: BattleUnit in side_units("player"):
		deployed_elements.append(pu.element)
	formation = GameData.formation_for(deployed_elements)
	if formation == "unipolar":
		formation_element = GameData.formation_unipolar_element(deployed_elements)
	if formation != "":
		var bonus_en := int(GameData.formation_effect(formation, "initial_en"))
		var resonance_turns := int(GameData.formation_effect(formation, "resonance_turns"))
		for pu2: BattleUnit in side_units("player"):
			if bonus_en > 0:
				pu2.en = mini(pu2.max_en, pu2.en + bonus_en)
			# Unipolar opening resonance: only the empowered element starts
			# with it (Chen 2026-12-21), not the whole squad.
			if resonance_turns > 0 and pu2.element == formation_element:
				pu2.status["resonance"] = resonance_turns
	for u: BattleUnit in side_units("player"):
		stats.player_max_hp = int(stats.player_max_hp) + u.max_hp
	for a: Array in stage_data.get("allies", []):
		var al := BattleUnit.build(str(a[0]), "player")
		al.uid = next_uid
		next_uid += 1
		al.pos = Vector2i(int(a[1]), int(a[2]))
		al.protected_ally = true
		# Captured-ally tuning from stage data (s10 fox: moved closer to the
		# player line with a phantom shield so turn 1 is survivable).
		if a.size() > 3 and a[3] is Dictionary:
			var buff: Dictionary = a[3]
			if buff.has("hp"):
				al.max_hp = int(buff.hp)
				al.hp = al.max_hp
			if buff.has("def"):
				al.def = int(buff.def)
			al.shield_hp = int(buff.get("shield", 0))
			al.regen = int(buff.get("regen", 0))
		al.display_name = I18n.t("battle.protected_ally", {"name": al.display_name})
		units.append(al)
	var enemy_defs: Array = stage_data.get("enemies", [])
	var elite_replacements := _alert_elite_replacements(enemy_defs)
	for ei in range(enemy_defs.size()):
		var e: Array = enemy_defs[ei]
		var enemy_id := str(elite_replacements.get(ei, str(e[0])))
		var en := BattleUnit.build(enemy_id, "enemy")
		en.uid = next_uid
		next_uid += 1
		en.pos = Vector2i(int(e[1]), int(e[2]))
		if elite_replacements.has(ei):
			en.tint = Color("d9a0ff")
			alert_elites_upgraded += 1
		units.append(en)
	stats.enemy_total = side_units("enemy").size()
	var escale := float(options.get("enemy_scale", stage_data.get("enemy_scale", 1.0)))
	# Protected ally durability scales with replay/alert strength so the
	# rescue target does not become mathematically doomed on replays.
	var ally_mult := escale / maxf(0.01, float(stage_data.get("enemy_scale", 1.0)))
	if alert_level >= 2:
		ally_mult *= 1.25
	elif alert_level == 1:
		ally_mult *= 1.15
	if ally_mult > 1.0:
		for au: BattleUnit in side_units("player"):
			if au.protected_ally:
				au.max_hp = int(round(float(au.max_hp) * ally_mult))
				au.hp = au.max_hp
				au.shield_hp = int(round(float(au.shield_hp) * ally_mult))
				au.def = int(round(float(au.def) * ally_mult))
				au.regen = int(round(float(au.regen) * ally_mult))
	if escale != 1.0:
		for u: BattleUnit in side_units("enemy"):
			u.max_hp = maxi(1, int(round(float(u.max_hp) * escale)))
			u.hp = u.max_hp
			u.atk = maxi(1, int(round(float(u.atk) * escale)))
	var en_bonus := int(stage_data.get("player_en_bonus", 0))
	if en_bonus > 0:
		for pu3: BattleUnit in side_units("player"):
			if not pu3.protected_ally:
				pu3.en = mini(pu3.max_en, pu3.en + en_bonus)
	var boss_hp_mult := float(stage_data.get("boss_hp_mult", 1.0))
	var boss_atk_mult := float(stage_data.get("boss_atk_mult", 1.0))
	if boss_hp_mult != 1.0 or boss_atk_mult != 1.0:
		for bu: BattleUnit in side_units("enemy"):
			if bu.boss:
				bu.max_hp = maxi(1, int(round(float(bu.max_hp) * boss_hp_mult)))
				bu.hp = bu.max_hp
				bu.atk = maxi(1, int(round(float(bu.atk) * boss_atk_mult)))
				bu.def = maxi(1, int(round(float(bu.def) * boss_atk_mult)))
	_apply_alert()
	# Supply stations spawn after scaling/alert buffs: fixed HP, never
	# counted in enemy_total, never wear CAS, never act.
	if alert_level >= 4:
		for sp2: Array in stage_data.get("alert4_supply", []):
			var station := BattleUnit.build("supply_station", "enemy")
			station.uid = next_uid
			next_uid += 1
			station.pos = Vector2i(int(sp2[0]), int(sp2[1]))
			station.acted = true
			station.moved = true
			units.append(station)
	tutorial_active = false
	tutorial_kind = ""
	tutorial_guided_uid = 0
	tutorial_target_uid = 0
	tutorial_dest = Vector2i(-1, -1)
	if bool(options.get("tutorial", false)) and str(stage_data.get("id", "")) == "s1" and alert_level == 0:
		_setup_tutorial()
	elif bool(options.get("fusion_tutorial", false)) and str(stage_data.get("id", "")) == "s2" and alert_level == 0:
		_setup_fusion_tutorial()

## Place the guided kill: guided unit = tiger when deployed, else the
## hardest-hitting player unit; target = a hyena scout repositioned
## to guided.pos + (mov + rng) east (falling back to other offsets)
## with HP trimmed to exactly one basic attack, so the scripted
## move -> attack always destroys it. Only the first attempt with
## hints on ever sees this arrangement; replays/alerts are untouched.
func _setup_tutorial() -> void:
	var guided: BattleUnit = null
	for pu: BattleUnit in side_units("player"):
		if pu.protected_ally:
			continue
		if pu.base_id == "tiger":
			guided = pu
			break
		if guided == null or pu.atk > guided.atk:
			guided = pu
	var target: BattleUnit = null
	for eu: BattleUnit in side_units("enemy"):
		if eu.base_id == "hyena":
			target = eu
			break
	if guided == null or target == null:
		return
	# Search reachable destinations (eastward first, so the lesson
	# advances toward the enemy line) for one with a free adjacent
	# tile at attack range for the scout. Terrain costs mean a
	# straight mov+rng offset is not always reachable (stage 1 has a
	# forest on the tiger's row).
	var rng_value := eff_rng(guided)
	var dests: Array = reachable(guided).keys()
	dests.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.x != b.x:
			return a.x > b.x
		return absi(a.y - guided.pos.y) < absi(b.y - guided.pos.y))
	for dest: Vector2i in dests:
		if dest == guided.pos:
			continue
		for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0)]:
			var spot: Vector2i = dest + dir * rng_value
			if not in_bounds(spot) or bool(terrain(spot).block):
				continue
			var occ_spot := unit_at(spot)
			if occ_spot != null and occ_spot != target:
				continue
			var target_from := target.pos
			target.pos = spot
			if not reachable(guided).has(dest):
				target.pos = target_from
				continue
			tutorial_active = true
			tutorial_kind = "s1"
			tutorial_guided_uid = guided.uid
			tutorial_target_uid = target.uid
			tutorial_dest = dest
			target.hp = mini(target.hp, calc_damage(guided, target, 1.0, guided.element))
			return

## Stage-2 fusion guide (Chen 2026-12-29): place a basic-pair partner
## orthogonally next to the guided unit BEFORE anyone moves, so the
## lesson can fuse first and then move -- proving an unmoved pair's
## fusion can still move. Only the first attempt with hints on sees
## this arrangement; replays/alerts keep the normal layout. With fewer
## than two deployed units the guide falls back to explanation only
## (tutorial_active stays true, guided/target uid 0).
func _setup_fusion_tutorial() -> void:
	tutorial_active = true
	tutorial_kind = "s2fusion"
	var players: Array = []
	for pu: BattleUnit in side_units("player"):
		if not pu.protected_ally:
			players.append(pu)
	if players.size() < 2:
		return
	var guided: BattleUnit = null
	for pu2: BattleUnit in players:
		if pu2.base_id == "tiger":
			guided = pu2
			break
	if guided == null:
		guided = players[0]
	var partner: BattleUnit = null
	for pu3: BattleUnit in players:
		if pu3 == guided:
			continue
		var key := GameData.fusion_key([guided.base_id, pu3.base_id])
		if GameData.BLUEPRINT_BASIC_PAIRS.has(key) and (blueprints.is_empty() or blueprints.has(key)):
			partner = pu3
			break
	if partner == null:
		return
	# Move the partner next to the guided unit (east first) on a free,
	# legal tile; if already adjacent, keep the spawn layout.
	if unit_dist(guided, partner) != 1:
		var placed := false
		for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0)]:
			var spot: Vector2i = guided.pos + dir
			if not in_bounds(spot) or bool(terrain(spot).block) or unit_at(spot) != null:
				continue
			var from := partner.pos
			partner.pos = spot
			if fusion_options(guided).any(func(o: Dictionary) -> bool: return (o.partners as Array).has(partner) and int(o.total) == 2):
				placed = true
				break
			partner.pos = from
		if not placed:
			return
	tutorial_guided_uid = guided.uid
	tutorial_target_uid = partner.uid

## Alert Lv.3+: promote two ordinary enemies to elite types (one
## shadow panther, one aegis guard). Deterministic stage order, basic
## types first; a promotion is skipped when the elite form could not
## legally stand on that tile (e.g. a flyer parked over deep water).
func _alert_elite_replacements(enemy_defs: Array) -> Dictionary:
	var out: Dictionary = {}
	var wanted := int(GameData.alert_rule(alert_level).elite_upgrades)
	if wanted <= 0:
		return out
	var basic := ["hyena", "scorpion", "bear", "croc", "orbital_lancer", "storm_raptor"]
	for upgrade_id: String in GameData.ALERT_ELITE_UPGRADES:
		if out.size() >= wanted:
			break
		var best := -1
		var best_score := 99
		for i in range(enemy_defs.size()):
			if out.has(i):
				continue
			var e: Array = enemy_defs[i]
			var base_id := str(e[0])
			var def_data: Dictionary = GameData.unit_def(base_id)
			if bool(def_data.get("boss", false)) or base_id == upgrade_id:
				continue
			var fp: Array = def_data.get("footprint", [1, 1])
			if int(fp[0]) != 1 or int(fp[1]) != 1:
				continue
			var probe := BattleUnit.build(upgrade_id, "enemy")
			if not can_traverse_terrain(probe, Vector2i(int(e[1]), int(e[2]))):
				continue
			var score := 0 if basic.has(base_id) else 1
			if score < best_score:
				best_score = score
				best = i
		if best >= 0:
			out[best] = upgrade_id
	return out

## Replay AI evolution (Chen 2026-12-21 four tiers): atk/def and HP
## multipliers from GameData.ALERT_RULES; the boss (or strongest enemy)
## wears 1 CAS set from Lv.1 and 2 sets at Lv.4.
func _apply_alert() -> void:
	if alert_level <= 0:
		return
	var rule := GameData.alert_rule(alert_level)
	var mult := float(rule.atk_def_mult)
	var hp_mult := float(rule.hp_mult)
	# Rescue stages: alert attack growth is capped at the Lv.1 rate so a
	# trapped ally who cannot move/heal herself stays farmable; defence
	# growth, boss CAS and dark fusion still raise the challenge.
	var has_protected := false
	for pu: BattleUnit in side_units("player"):
		if pu.protected_ally:
			has_protected = true
	var atk_mult := 1.15 if has_protected else mult
	var boss_unit: BattleUnit = null
	for u: BattleUnit in side_units("enemy"):
		u.atk = int(round(float(u.atk) * atk_mult))
		u.def = int(round(float(u.def) * mult))
		if hp_mult != 1.0:
			u.max_hp = maxi(1, int(round(float(u.max_hp) * hp_mult)))
			u.hp = u.max_hp
		if boss_unit == null or (u.boss and not boss_unit.boss) or (u.boss == boss_unit.boss and u.max_hp > boss_unit.max_hp):
			boss_unit = u
	var cas_wanted := mini(int(rule.boss_cas), boss_cas_list.size())
	if boss_unit != null and cas_wanted > 0:
		var worn: Array = boss_cas_list.slice(0, cas_wanted)
		boss_unit.equip["armor_set"] = str(worn[0])
		boss_unit.cas_loadout.clear()
		for cid: Variant in worn:
			boss_unit.cas_loadout.append({"item_id": str(cid), "owner_id": boss_unit.base_id})
		BattleUnit.apply_cas_effects(boss_unit, worn)
		boss_unit.tint = Color("ff5ad2") if cas_wanted < 2 else Color("ffd24a")

## Alert Lv.2+: two adjacent enemy elites, either below 60% HP, dark-fuse
## into a high-tier beast (max 2 per battle, 3 at Lv.4). Returns true if fused.
func try_dark_fusion() -> bool:
	if alert_level < 2 or dark_fusions_used >= int(GameData.alert_rule(alert_level).dark_fusion_cap) or outcome != "":
		return false
	var list: Array = []
	for u: BattleUnit in side_units("enemy"):
		if not u.boss and not u.structure and u.cas_loadout.is_empty() and not u.is_fused() and u.alive and not u.has_status("stun") and not u.has_status("freeze") and not silenced(u):
			list.append(u)
	for i in range(list.size()):
		for j in range(i + 1, list.size()):
			var a: BattleUnit = list[i]
			var b: BattleUnit = list[j]
			if unit_dist(a, b) != 1:
				continue
			if not GameData.enemy_fusion_defined([a.base_id, b.base_id]):
				continue
			if a.hp_ratio() >= 0.6 and b.hp_ratio() >= 0.6:
				continue
			var anchor := fusion_anchor([a, b], a, [a, b], true)
			if anchor.x == -999:
				continue
			dark_fusions_used += 1
			var f := make_fused([a, b], a, true, [a, b])
			f.pos = anchor
			f.tint = Color("c44aff")
			f.acted = true
			f.moved = true
			units.erase(a)
			units.erase(b)
			units.append(f)
			var data := _fusion_event_data(f, [a, b], true)
			data["dark"] = true
			event.emit("fuse", data)
			say(I18n.t("battle.dark_fusion", {"name": f.display_name}))
			return true
	return false

func has_feature(name: String) -> bool:
	return features.has(name)

func say(text: String) -> void:
	event.emit("log", {"text": text})

func _tune(id: String, fallback: float) -> float:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return fallback
	var store: Node = tree.root.get_node_or_null("TuningStore")
	if store == null:
		return fallback
	return float(store.get_value(id, fallback))

# ----------------------------------------------------------------------------
# Queries
# ----------------------------------------------------------------------------
static func dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func unit_dist(a: BattleUnit, b: BattleUnit) -> int:
	var best := 1_000_000
	for ap: Vector2i in occupied_cells(a):
		for bp: Vector2i in occupied_cells(b):
			best = mini(best, dist(ap, bp))
	return best

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.x < cols and p.y >= 0 and p.y < rows.size()

func occupied_cells(u: BattleUnit, anchor: Vector2i = Vector2i(-999, -999)) -> Array:
	var origin := u.pos if anchor.x == -999 else anchor
	var out: Array = []
	for dy in range(u.footprint.y):
		for dx in range(u.footprint.x):
			out.append(origin + Vector2i(dx, dy))
	return out

func footprint_in_bounds(u: BattleUnit, anchor: Vector2i) -> bool:
	for p: Vector2i in occupied_cells(u, anchor):
		if not in_bounds(p):
			return false
	return true

## Every cell covered by a footprint anchored at `anchor` (anchor = top-left).
static func cells_for(footprint: Vector2i, anchor: Vector2i) -> Array:
	var out: Array = []
	for dy in range(maxi(1, footprint.y)):
		for dx in range(maxi(1, footprint.x)):
			out.append(anchor + Vector2i(dx, dy))
	return out

## Manhattan distance between two footprints (nearest occupied cells).
static func footprint_dist(a_fp: Vector2i, a_anchor: Vector2i, b_fp: Vector2i, b_anchor: Vector2i) -> int:
	var best := 1_000_000
	for ap: Vector2i in cells_for(a_fp, a_anchor):
		for bp: Vector2i in cells_for(b_fp, b_anchor):
			best = mini(best, dist(ap, bp))
	return best

func terrain(p: Vector2i) -> Dictionary:
	return GameData.terrain_at(rows, p.x, p.y)

func can_traverse_spec(access: Array, flying: bool, p: Vector2i, footprint: Vector2i = Vector2i.ONE) -> bool:
	if not in_bounds(p):
		return false
	var t := terrain(p)
	# Chen 2026-12-21: forbidden terrain (ruin/block) is no-standing for
	# EVERYONE -- 1x1 flyers and all-terrain units included (stage 6
	# screenshot: flying enemies parked on satellite ruins). Flight only
	# waives ordinary terrain access; flyers and 2x2 triple/quad bodies
	# may pass OVER a ruin in transit (see _footprint_passable) but never
	# end a move there. This one
	# predicate drives reachable/find_path/act_move, enemy AI, fusion
	# anchors, split landings, knockback/pull and attack stances.
	if bool(t.get("block", false)):
		return false
	if flying or access.has("all"):
		return true
	var tags: Array = t.get("tags", ["land"] if not bool(t.get("block", false)) else [])
	for tag: Variant in tags:
		if access.has(str(tag)):
			return true
	return false

func can_traverse_terrain(u: BattleUnit, p: Vector2i) -> bool:
	if u == null:
		return false
	return can_traverse_spec(u.terrain_access, u.flying, p, u.footprint)

## True when every footprint cell at `anchor` is in bounds, traversable for
## the given access/flying spec, and free of other alive units (`exclude`
## holds the units being merged, whose cells are being vacated).
func can_place_footprint(footprint: Vector2i, anchor: Vector2i, access: Array, flying: bool, exclude: Array = []) -> bool:
	for cell: Vector2i in cells_for(footprint, anchor):
		if not can_traverse_spec(access, flying, cell, footprint):
			return false
		var occ := unit_at(cell)
		if occ != null and not exclude.has(occ):
			return false
	return true

func footprint_free(u: BattleUnit, anchor: Vector2i, exclude: Array = []) -> bool:
	for cell: Vector2i in occupied_cells(u, anchor):
		if not in_bounds(cell):
			return false
		var occ := unit_at(cell)
		if occ != null and occ != u and not exclude.has(occ):
			return false
	return true

func unit_at(p: Vector2i) -> BattleUnit:
	for u: BattleUnit in units:
		if u.alive and occupied_cells(u).has(p):
			return u
	return null

func get_unit(uid: int) -> BattleUnit:
	for u: BattleUnit in units:
		if u.uid == uid:
			return u
	return null

func side_units(side: String) -> Array:
	var out: Array = []
	for u: BattleUnit in units:
		if u.side == side and u.alive:
			out.append(u)
	return out

func tiles_within(center: Vector2i, radius: int) -> Array:
	var out: Array = []
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			var p := center + Vector2i(dx, dy)
			if absi(dx) + absi(dy) <= radius and in_bounds(p):
				out.append(p)
	return out

## Terrain resonance attack bonus (single source: eff_atk and the
## aim-preview label both read this, so the shown +25% is the real value).
const RESONANCE_ATK_MULT := 1.25

func eff_atk(u: BattleUnit) -> float:
	var v := float(u.atk)
	if u.has_status("power"):
		v *= 1.3
	if u.has_status("weak"):
		v *= 0.7
	if u.has_status("resonance"):
		v *= RESONANCE_ATK_MULT
	if u.has_status("overdrive"):
		v *= 1.35
	v *= _awake_mult(u, "atk")
	return v

func eff_def(u: BattleUnit) -> float:
	var v := float(u.def) * _awake_mult(u, "def")
	if u.has_status("armor_break"):
		v *= 0.6
	return v

func _awake_mult(u: BattleUnit, key: String) -> float:
	if u.has_status("awake") and GameData.SOULS.has(u.soul):
		return float(((GameData.SOULS[u.soul] as Dictionary).awake as Dictionary).get(key, 1.0))
	return 1.0

func eff_mov(u: BattleUnit) -> int:
	if u.has_status("stun") or u.has_status("freeze"):
		return 0
	var v := u.mov
	if u.has_status("awake") and GameData.SOULS.has(u.soul):
		v += int(((GameData.SOULS[u.soul] as Dictionary).awake as Dictionary).get("mov", 0))
	if u.mov <= 0:
		return 0  # fixed turret never moves, even when slowed
	if u.has_status("haste"):
		v += 1
	if u.has_status("slow"):
		v -= 2
	return maxi(1, v)

func eff_rng(u: BattleUnit) -> int:
	if u.structure:
		return 0
	var v := u.rng
	if u.side == "enemy" and u.is_fused():
		v = mini(v, ENEMY_FUSION_RNG_CAP)
	if u.has_status("blind"):
		v -= 1
	return maxi(1, v)

func move_cost(u: BattleUnit, p: Vector2i) -> int:
	if u.flying or u.terrain_access.has("all"):
		return 1
	# A 2x2 body pays the worst terrain under any of its cells, except
	# mountains cost a triple/quad colossus only 2 (Chen balance pass).
	var worst := 1
	for cell: Vector2i in occupied_cells(u, p):
		# Passing over a ruin in transit costs no extra (its cost 99 is
		# the no-standing marker, not a movement price).
		if bool(terrain(cell).block) and u.footprint.x * u.footprint.y > 1:
			continue
		var c := int(terrain(cell).cost)
		if u.footprint.x * u.footprint.y > 1 and str(terrain(cell).id) == "mountain":
			c = mini(c, 2)
		worst = maxi(worst, c)
	return worst

func _path_field(u: BattleUnit) -> Dictionary:
	## Dijkstra over the same rules as reachable(), keeping parent links so a
	## concrete step-by-step orthogonal path can be reconstructed for animation.
	var best: Dictionary = {u.pos: 0}
	var parent: Dictionary = {}
	var open: Array = [u.pos]
	var limit := u.bonus_move_left if u.bonus_move_left > 0 else eff_mov(u)
	if limit <= 0:
		return {"best": best, "parent": parent}
	while not open.is_empty():
		var bi := 0
		for i in range(open.size()):
			if int(best[open[i]]) < int(best[open[bi]]):
				bi = i
		var cur: Vector2i = open[bi]
		open.remove_at(bi)
		for d: Vector2i in DIRS:
			var n := cur + d
			if not footprint_in_bounds(u, n):
				continue
			var terrain_ok := true
			for cell: Vector2i in occupied_cells(u, n):
				# Flyers and 2x2 triple/quad bodies may pass over forbidden
				# terrain in transit; reachable() never lets them stop there.
				if bool(terrain(cell).block) and _can_pass_over_ruin(u):
					continue
				if not can_traverse_terrain(u, cell):
					terrain_ok = false
					break
			if not terrain_ok:
				continue
			# Enemy units block passage through ANY cell of the footprint;
			# friendly units may be passed through but not stopped on.
			var blocked := false
			for cell3: Vector2i in occupied_cells(u, n):
				var occ := unit_at(cell3)
				if occ != null and occ != u and occ.side != u.side:
					blocked = true
					break
			if blocked:
				continue
			var nd := int(best[cur]) + move_cost(u, n)
			if nd > limit:
				continue
			if not best.has(n) or nd < int(best[n]):
				best[n] = nd
				parent[n] = cur
				if not open.has(n):
					open.append(n)
	return {"best": best, "parent": parent}

func reachable(u: BattleUnit) -> Dictionary:
	var best: Dictionary = _path_field(u).best
	var result: Dictionary = {}
	for p: Vector2i in best:
		var terrain_ok2 := true
		var occupied2 := false
		for cell2: Vector2i in occupied_cells(u, p):
			if not can_traverse_terrain(u, cell2):
				terrain_ok2 = false
				break
			var occ2 := unit_at(cell2)
			if occ2 != null and occ2 != u:
				occupied2 = true
		if not terrain_ok2 or occupied2:
			continue
		result[p] = best[p]
	return result

## Resolve a clicked cell to the move destination anchor (Chen
## 2026-12-22: 2x2 blue tiles felt stuck). The blue move marks are the
## UNION of every reachable anchor's footprint, so most blue cells are
## not anchors themselves; clicking one used to do nothing. Any cell a
## reachable footprint can cover now resolves to that anchor: exact
## anchor first, else the cheapest covering anchor (ties: anchor
## nearest the clicked cell, then nearest the unit). Returns
## Vector2i(-1, -1) when no reachable footprint covers the cell, and
## the unit's own pos when only its current footprint covers it
## (tap-self). 1x1 units are unaffected (cell == anchor).
func move_anchor_for_cell(u: BattleUnit, cell: Vector2i) -> Vector2i:
	if u == null or not in_bounds(cell):
		return Vector2i(-1, -1)
	var reach := reachable(u)
	if reach.has(cell):
		return cell
	var best := Vector2i(-1, -1)
	var best_key: Array = []
	for anchor: Vector2i in reach:
		if not occupied_cells(u, anchor).has(cell):
			continue
		var key := [int(reach[anchor]), dist(anchor, cell), dist(anchor, u.pos)]
		if best.x < 0 or key < best_key:
			best = anchor
			best_key = key
	return best

## Resolve a precise tap/hover point (in tile coordinates, e.g.
## Vector2(6.1, 3.2)) to a move destination (Chen 2026-12-22: 2x2
## bodies should move as a 2x2 block, tapped directly -- not by
## hunting the top-left anchor cell). Every reachable footprint is a
## block; the block whose CENTER is nearest the point wins, so
## tapping anywhere near the middle of the outlined 2x2 block lands
## the body exactly on that block. Ties: cheaper move, then nearer
## the unit. Falls back to the cell resolver when the point is
## outside every block (e.g. legacy tile-only clicks).
func move_anchor_for_point(u: BattleUnit, point: Vector2) -> Vector2i:
	if u == null:
		return Vector2i(-1, -1)
	if point.x < -100.0:
		return Vector2i(-1, -1)
	var reach := reachable(u)
	var best := Vector2i(-1, -1)
	var best_key: Array = []
	for anchor: Vector2i in reach:
		var rect := Rect2(Vector2(anchor), Vector2(u.footprint))
		if not rect.has_point(point):
			continue
		var center := Vector2(anchor) + Vector2(u.footprint) * 0.5
		var key := [point.distance_squared_to(center), int(reach[anchor]), dist(anchor, u.pos)]
		if best.x < 0 or key < best_key:
			best = anchor
			best_key = key
	if best.x >= 0:
		return best
	return move_anchor_for_cell(u, Vector2i(floori(point.x), floori(point.y)))

func find_path(u: BattleUnit, to: Vector2i) -> Array:
	## Orthogonal step-by-step path (start..to inclusive) following the same
	## movement rules as reachable(). Empty when `to` cannot be reached.
	if to == u.pos:
		return [u.pos]
	# Passing over forbidden terrain is allowed for flyers and 2x2
	# triple/quad bodies; stopping on it never is.
	if not _footprint_traversable(u, to) or not footprint_free(u, to):
		return []
	var field := _path_field(u)
	var parent: Dictionary = field.parent
	if not (field.best as Dictionary).has(to) or not parent.has(to):
		return []
	var path: Array = [to]
	var cur := to
	while cur != u.pos:
		cur = parent[cur]
		path.push_front(cur)
	return path

func targets_in_range(u: BattleUnit, from: Vector2i, rng_value: int, hostile: bool = true) -> Array:
	# A hypothetical attack stance must itself be a legal footprint:
	# every covered cell traversable (nobody stands on forbidden terrain)
	# and free of other units.
	if from != u.pos and (not _footprint_traversable(u, from) or not footprint_free(u, from)):
		return []
	var out: Array = []
	for t: BattleUnit in units:
		if not t.alive:
			continue
		if hostile and t.side == u.side:
			continue
		if not hostile and t.side != u.side:
			continue
		var d := unit_dist(u, t) if from == u.pos else footprint_dist(u.footprint, from, t.footprint, t.pos)
		if d >= 1 and d <= rng_value:
			out.append(t)
	return out

func silenced(u: BattleUnit) -> bool:
	return u.has_status("silence")

# ----------------------------------------------------------------------------
# Damage and status
# ----------------------------------------------------------------------------
func enemy_prob_scale() -> float:
	return ENEMY_FIRST_CLEAR_PROB_SCALE if first_clear and alert_level == 0 else 1.0

func chase_chance() -> float:
	return BOSS_CHASE_CHANCE * enemy_prob_scale()

func evade_chance(target: BattleUnit) -> float:
	var chance := target.evade
	if target.has_status("overheat"):
		chance -= OVERHEAT_EVADE_PENALTY
	chance = maxf(0.0, chance)
	if target.side == "enemy":
		chance *= enemy_prob_scale()
	return chance

func _evaded(att: BattleUnit, target: BattleUnit, sure_hit: bool = false) -> bool:
	if sure_hit or evade_chance(target) <= 0.0:
		return false
	if not target.evade_terrain.is_empty() and not target.evade_terrain.has(str(terrain(target.pos).id)):
		return false
	if rngen.randf() < evade_chance(target):
		event.emit("evade", {"uid": target.uid, "pos": target.pos})
		say(I18n.t("battle.evaded", {"name": target.display_name}))
		return true
	return false

func _crit_mult(att: BattleUnit) -> float:
	if att.first_crit and not att.first_strike_used:
		att.first_strike_used = true
		event.emit("crit", {"uid": att.uid, "pos": att.pos})
		return 1.5
	return 1.0

func calc_damage(att: BattleUnit, target: BattleUnit, power: float, element: String, skill: bool = false, def_ignore: float = 0.0) -> int:
	var raw := eff_atk(att) * power * GameData.element_mult(element, target.element)
	if skill:
		raw *= (1.0 + float(att.skill_pow) / 100.0) * att.skill_mult
	if target.has_status("overheat"):
		raw *= OVERHEAT_DAMAGE_MULT  # anchored: evasion -50pp and +25% damage taken
	var factor := 100.0 / (100.0 + eff_def(target) * (1.0 - clampf(def_ignore + att.def_ignore, 0.0, 1.0)) * 3.0)
	var dmg := maxi(1, int(round(raw * factor)))
	if att.side == "enemy":
		dmg = maxi(1, int(round(float(dmg) * _tune("gameplay.enemy.damage_multiplier", 1.0))))
	return dmg

const NEGATIVE_STATUSES: Array[String] = ["burn", "slow", "weak", "blind", "silence", "stun", "freeze", "armor_break", "overheat"]

func add_status(u: BattleUnit, name: String, turns: int) -> void:
	# Yinyang formation: 30% status resistance for player units.
	if u.side == "player" and formation == "yinyang" and NEGATIVE_STATUSES.has(name) \
			and rngen.randf() < GameData.formation_effect(formation, "status_resist"):
		event.emit("resist", {"uid": u.uid, "pos": u.pos})
		say(I18n.t("battle.formation_resist", {"name": u.display_name}))
		return
	if u.boss and name in ["stun", "silence", "freeze"]:
		# Boss control immunity converts to weak + armor_break for
		# 1 turn instead of doing nothing (Chen balance pass).
		event.emit("resist", {"uid": u.uid, "pos": u.pos})
		u.status["weak"] = maxi(int(u.status.get("weak", 0)), 1)
		u.status["armor_break"] = maxi(int(u.status.get("armor_break", 0)), 1)
		event.emit("status", {"uid": u.uid, "name": "weak", "pos": u.pos})
		event.emit("status", {"uid": u.uid, "name": "armor_break", "pos": u.pos})
		return
	u.status[name] = maxi(int(u.status.get(name, 0)), turns)
	event.emit("status", {"uid": u.uid, "name": name, "pos": u.pos})

const APEX_FINAL_SKILL := {"tiger+eagle+rhino+fox": "genesis_final", "wolf+rhino+turtle+fox": "abyss_final"}

func apply_damage(src: BattleUnit, target: BattleUnit, amount: int, is_reflect: bool = false) -> void:
	if not target.alive:
		return
	var remaining := amount
	if target.shield_hp > 0 and remaining > 0:
		var absorbed := mini(target.shield_hp, remaining)
		target.shield_hp -= absorbed
		remaining -= absorbed
		event.emit("shield_absorb", {"uid": target.uid, "amount": absorbed, "pos": target.pos})
		if target.shield_hp <= 0:
			target.status.erase("shield")
	if target.side == "player" and not target.protected_ally:
		stats.damage_taken = int(stats.damage_taken) + mini(remaining, maxi(0, target.hp))
	target.hp -= remaining
	event.emit("damage", {"uid": target.uid, "amount": remaining, "pos": target.pos, "side": target.side, "footprint": target.footprint})
	# Genbu resonance reflect: 25% of damage taken back to the attacker,
	# never chains into another reflect.
	var reflect_dmg := int(round(float(remaining) * target.reflect_pct)) if not is_reflect and src != null and src != target and src.alive and target.reflect_pct > 0.0 else 0
	if target.hp <= 0:
		_on_zero(target, src)
	else:
		_maybe_overdrive(target)
	if reflect_dmg > 0 and src.alive:
		event.emit("reflect", {"uid": target.uid, "target_uid": src.uid, "amount": reflect_dmg, "pos": src.pos})
		say(I18n.t("battle.reflect", {"name": target.display_name, "amount": reflect_dmg}))
		apply_damage(target, src, reflect_dmg, true)

## Tier-4 apex red-HP burst: once per battle at HP<=30%, resets action
## and unlocks the final skill. Battle-local state only, never saved.
func final_skill_id(u: BattleUnit) -> String:
	return str(APEX_FINAL_SKILL.get(u.fusion_key, "quad_final"))

func _maybe_overdrive(u: BattleUnit) -> void:
	if u.overdrive_used or u.fusion_tier < 4:
		return
	if u.hp_ratio() > 0.3:
		return
	u.overdrive_used = true
	u.overdrive_unlocked = true
	u.status["overdrive"] = 99
	u.acted = false
	u.moved = false
	event.emit("overdrive", {"uid": u.uid, "pos": u.pos, "name": u.display_name, "skill_id": final_skill_id(u)})
	say(I18n.t("battle.overdrive", {"name": u.display_name, "skill": GameData.skill_name(final_skill_id(u))}))

func heal(target: BattleUnit, amount: int) -> void:
	var before := target.hp
	target.hp = mini(target.max_hp, target.hp + amount)
	if target.hp > before:
		event.emit("heal", {"uid": target.uid, "amount": target.hp - before, "pos": target.pos})

func _on_zero(target: BattleUnit, src: BattleUnit) -> void:
	if target.is_fused() and target.side == "player":
		split(target, true)
		return
	kill(target, src)

func kill(u: BattleUnit, _src: BattleUnit = null) -> void:
	if not u.alive:
		return
	u.alive = false
	# Suzaku resonance: killer restores EN.
	if _src != null and _src.alive and _src.kill_en > 0 and _src.side != u.side:
		_src.en = mini(_src.max_en, _src.en + _src.kill_en)
		event.emit("kill_en", {"uid": _src.uid, "amount": _src.kill_en, "pos": _src.pos})
	if u.protected_ally:
		protected_lost = true
	units.erase(u)
	for entry: Dictionary in u.cas_loadout:
		_record_cas_detached(str(entry.owner_id), str(entry.item_id), u.side, u.pos, u.display_name)
	u.cas_loadout.clear()
	if u.structure:
		# Raided supply station: no kill credit, no codex entry. Only a
		# player-caused destruction grants the raid bonus.
		if _src != null and _src.side == "player":
			for pu: BattleUnit in side_units("player"):
				if pu.protected_ally:
					continue
				pu.en = mini(pu.max_en, pu.en + SUPPLY_EN_GAIN)
				pu.status["haste"] = maxi(int(pu.status.get("haste", 0)), SUPPLY_HASTE_TURNS)
				pu.status["power"] = maxi(int(pu.status.get("power", 0)), SUPPLY_HASTE_TURNS)
			# The station core detonates through the enemy power grid:
			# every hostile unit (not other stations) takes blast damage.
			for eu: BattleUnit in side_units("enemy"):
				if not eu.structure and eu.alive:
					apply_damage(_src, eu, maxi(1, int(round(float(eu.max_hp) * SUPPLY_BLAST_PCT))))
			event.emit("supply_destroyed", {"pos": u.pos, "en": SUPPLY_EN_GAIN, "turns": SUPPLY_HASTE_TURNS})
			say(I18n.t("battle.supply_destroyed", {"en": SUPPLY_EN_GAIN, "turns": SUPPLY_HASTE_TURNS}))
	elif u.side == "enemy":
		stats.kills = int(stats.kills) + u.part_count()
		# Enemy codex: recorded on defeat, granted only on victory
		# (Campaign.apply_victory); a lost battle records nothing.
		discovered.enemy[u.fusion_key if u.is_fused() else u.base_id] = true
	else:
		stats.losses = int(stats.losses) + u.part_count()
	if u.fusing_with != 0:
		var partner := get_unit(u.fusing_with)
		if partner != null:
			partner.fusing_with = 0
			partner.fusing_turns = 0
		event.emit("fuse_interrupted", {"pos": partner.pos if partner != null else u.pos})
		say(I18n.t("battle.enemy_fusion_interrupted"))
	event.emit("defeat", {"uid": u.uid, "pos": u.pos, "name": u.display_name, "side": u.side, "tex": u.tex, "scale": u.scale, "tint": u.tint, "fusion_art": u.fusion_art, "fusion_tier": u.fusion_tier, "footprint": u.footprint, "boss": u.boss})
	say(I18n.t("battle.defeated", {"name": u.display_name}))

# ----------------------------------------------------------------------------
# Zones and element reactions
# ----------------------------------------------------------------------------
## Zones stack on a tile (Chen): each effect keeps its own duration
## and owning side; a second base element still triggers its reaction,
## but neither the old nor the new effect is consumed.
func zones_at(p: Vector2i) -> Array:
	return zones.get(p, [])

func _add_zone(p: Vector2i, type: String, turns: int, side: String) -> void:
	var stack: Array = zones.get(p, [])
	for z: Dictionary in stack:
		if str(z.type) == type and str(z.get("side", "")) == side:
			z.turns = maxi(int(z.turns), turns)
			zones[p] = stack
			return
	stack.append({"type": type, "turns": turns, "side": side})
	zones[p] = stack

func place_zone(center: Vector2i, element: String, radius: int, turns: int, source: BattleUnit) -> void:
	place_zone_tiles(tiles_within(center, radius), element, turns, source, center)

## Element zones on an explicit tile set (Chen 2026-12-22 unified 2x2
## hit rules): a shaped skill seeds every legal floor tile its shape
## covers, independent of unit-hit deduplication; block terrain is
## skipped and at most one reaction triggers per cast.
func place_zone_tiles(tiles: Array, element: String, turns: int, source: BattleUnit, center: Vector2i) -> void:
	var side := source.side if source != null else "player"
	var reaction_key := ""
	var reaction_at := center
	var seen: Dictionary = {}
	for p: Vector2i in tiles:
		if seen.has(p):
			continue
		seen[p] = true
		if bool(terrain(p).block):
			continue
		if reaction_key == "":
			for cur: Dictionary in zones_at(p):
				var ctype: String = str(cur.type)
				var base: bool = bool((GameData.ZONES.get(ctype, {}) as Dictionary).get("base", false))
				if base and ctype != element and GameData.ELEMENT_ORDER.has(ctype):
					var key := GameData.pair_key(ctype, element)
					if GameData.REACTIONS.has(key):
						reaction_key = key
						reaction_at = p
						break
		_add_zone(p, element, turns, side)
	if reaction_key != "":
		var atk_value := eff_atk(source) if source != null else 20.0
		trigger_reaction(reaction_key, reaction_at, source, atk_value, side)
	event.emit("zone", {"center": center, "element": element})

## Element zones belong to the side that created them (Chen): own-side
## zones never damage or debuff their creator's side, only the foe.
static func zone_hostile_to(zone: Dictionary, unit_side: String) -> bool:
	return str(zone.get("side", "")) != "" and str(zone.get("side", "")) != unit_side

func trigger_reaction(key: String, center: Vector2i, source: BattleUnit, atk_value: float, side: String) -> void:
	var r: Dictionary = GameData.REACTIONS[key]
	discovered.reaction[key] = true
	stats.reactions = int(stats.reactions) + 1
	event.emit("reaction", {"key": key, "name": GameData.reaction_name(key), "center": center, "color": r.color, "radius": int(r.aoe)})
	say(I18n.t("battle.reaction", {"name": GameData.reaction_name(key)}))
	var reacted: Array = []
	for p: Vector2i in tiles_within(center, int(r.aoe)):
		var t := unit_at(p)
		if t == null or t.side == side or reacted.has(t):
			continue
		reacted.append(t)
		var factor := 100.0 / (100.0 + eff_def(t) * 3.0)
		var reaction_mult := GameData.formation_effect(formation, "reaction_mult", 1.0) if side == "player" else 1.0
		var dmg := maxi(1, int(round(atk_value * float(r.dmg) * reaction_mult * factor)))
		apply_damage(source, t, dmg)
		if t.alive and bool(r.get("cleanse", false)):
			for good: String in ["power", "resonance", "awake", "shield"]:
				t.status.erase(good)
			t.shield_hp = 0
		if t.alive and r.has("status"):
			add_status(t, str(r.status), int(r.get("status_turns", 1)))
	if r.has("zone") and has_feature("zones"):
		for p: Vector2i in tiles_within(center, int(r.get("zone_r", 0))):
			if not bool(terrain(p).block):
				_add_zone(p, str(r.zone), int(r.get("zone_turns", 2)), side)
		event.emit("zone", {"center": center, "element": str(r.zone)})

# ----------------------------------------------------------------------------
# Turn flow
# ----------------------------------------------------------------------------
func begin_turn(side: String) -> void:
	if side == "player" and fusion_cooldown > 0:
		fusion_cooldown -= 1
	if side == "enemy":
		resolve_enemy_fusions()
	# Passive regen + aura healing combined cap: 20% max HP per unit
	# per turn, however many sources stack (Chen balance pass).
	var passive_healed: Dictionary = {}
	var passive_heal := func(target: BattleUnit, pct: int) -> void:
		if pct <= 0 or not target.alive:
			return
		var cap := int(ceil(float(target.max_hp) * 0.20))
		var used := int(passive_healed.get(target.uid, 0))
		var amount := mini(cap - used, int(ceil(float(target.max_hp) * float(pct) / 100.0)))
		if amount > 0:
			passive_healed[target.uid] = used + amount
			heal(target, amount)
	for u: BattleUnit in side_units(side):
		if not u.alive:
			continue
		u.acted = false
		u.moved = false
		u.bonus_move_left = 0
		_undo.erase(u.uid)
		if u.max_en > 0:
			u.en = mini(u.max_en, u.en + 1 + int(_tune("gameplay.energy.regen_bonus", 0.0)))
		passive_heal.call(u, u.regen)
		if u.aura_heal > 0:
			for ally: BattleUnit in side_units(side):
				if ally.alive and ally != u and unit_dist(u, ally) <= 1:
					passive_heal.call(ally, u.aura_heal)
		# Genbu resonance: refresh shield to 10% max HP each own turn
		# (refresh, never stacks above the larger existing shield).
		if u.turn_shield_pct > 0 and u.alive:
			u.shield_hp = maxi(u.shield_hp, int(ceil(float(u.max_hp) * float(u.turn_shield_pct) / 100.0)))
		# Zone / hazard effects apply once even when several footprint
		# cells of a 2x2 unit stand in them.
		var zone_dmg := 0
		var zone_statuses: Array[String] = []
		var seen_zones := {}
		var hazard_dmg := 0
		for cell: Vector2i in occupied_cells(u):
			for z: Dictionary in zones_at(cell):
				var zkey := str(z.type) + "|" + str(z.get("side", ""))
				if seen_zones.has(zkey) or not zone_hostile_to(z, side):
					continue
				seen_zones[zkey] = true
				var zd: Dictionary = GameData.ZONES.get(str(z.type), {})
				zone_dmg += int(zd.get("dmg", 0))
				if zd.has("status") and str(zd.status) not in zone_statuses:
					zone_statuses.append(str(zd.status))
			var ct := terrain(cell)
			if ct.has("hazard") and not u.flying and u.element != "fire":
				hazard_dmg = maxi(hazard_dmg, int(ct.hazard))
		if zone_dmg > 0:
			apply_damage(null, u, zone_dmg)
		for zone_status: String in zone_statuses:
			if u.alive:
				add_status(u, zone_status, 1)
		if not u.alive:
			continue
		if hazard_dmg > 0:
			apply_damage(null, u, hazard_dmg)
		if u.alive and u.has_status("burn"):
			apply_damage(null, u, 6)
		if not u.alive:
			continue
		if u.has_status("overheat"):
			say(I18n.t("battle.overheat_active", {"name": u.display_name}))
		if u.has_status("stun") or u.has_status("freeze") or u.has_status("overheat"):
			u.acted = true
			u.moved = true
		if u.is_fused() and side == "player":
			u.fuse_turns -= 1
			if u.fuse_turns <= 0:
				split(u, false, true)
				say(I18n.t("battle.fusion_expired"))
			elif u.fuse_turns == 1:
				say(fusion_split_warning(u))

func end_turn(side: String) -> void:
	for u: BattleUnit in side_units(side):
		for k: String in u.status.keys():
			u.status[k] = int(u.status[k]) - 1
			if int(u.status[k]) <= 0:
				u.status.erase(k)
				if k == "shield":
					u.shield_hp = 0  # timed shield expires with its status
	if side == "enemy":
		for p: Vector2i in zones.keys():
			var stack: Array = zones[p]
			for i in range(stack.size() - 1, -1, -1):
				var z: Dictionary = stack[i]
				z.turns = int(z.turns) - 1
				if int(z.turns) <= 0:
					stack.remove_at(i)
			if stack.is_empty():
				zones.erase(p)
			else:
				zones[p] = stack

## Stage10 ch4 phase 2: distinct player units standing on anchor (B)
## tiles; a fusion counts as one unit even if it covers two anchors.
func seal_anchor_tiles() -> Array:
	var anchors: Array = []
	for y in range(rows.size()):
		for x in range(cols):
			if str(terrain(Vector2i(x, y)).id) == "base":
				anchors.append(Vector2i(x, y))
	return anchors

func seal_anchors_held() -> int:
	var anchors := seal_anchor_tiles()
	var held := 0
	var used: Dictionary = {}
	for a: Vector2i in anchors:
		for u: BattleUnit in side_units("player"):
			if u.protected_ally or used.has(u.uid):
				continue
			if occupied_cells(u).has(a):
				used[u.uid] = true
				held += 1
				break
	return held

## Stage10 ch4 turn-2 dark-fusion reinforcements (script mid-1): two
## pre-fused enemy pairs arrive; effect applies before dialogue plays.
func _seal_reinforce() -> void:
	if seal_reinforced or not bool(stage.get("seal_reinforce", false)):
		return
	seal_reinforced = true
	var pairs := [["aegis_guard", "defense_turret", Vector2i(12, 1)], ["orbital_lancer", "storm_raptor", Vector2i(12, 6)]]
	for spec: Array in pairs:
		var parts: Array = []
		for i in range(2):
			var part := BattleUnit.build(str(spec[i]), "enemy")
			part.uid = next_uid
			next_uid += 1
			part.pos = (spec[2] as Vector2i) + Vector2i(0, i)
			units.append(part)
			parts.append(part)
		var f := make_fused(parts, parts[0], true, parts)
		f.pos = spec[2]
		f.tint = Color("c44aff")
		f.acted = false
		f.moved = false
		units.erase(parts[0])
		units.erase(parts[1])
		units.append(f)
		var data := _fusion_event_data(f, parts, true)
		data["dark"] = true
		event.emit("fuse", data)
		say(I18n.t("battle.dark_fusion", {"name": f.display_name}))
	stats.enemy_total = int(stats.enemy_total) + 2

func end_player_phase() -> void:
	if phase != "player" or outcome != "":
		return
	if goal == "seal_anchors" and seal_phase >= 2:
		if seal_anchors_held() >= 3:
			_finish("victory")
			return
	if goal in ["occupy", "occupy_only"]:
		# Same unit must hold the base two consecutive turns (five-language
		# goal text); death or swapping holder resets the count.
		var holder: BattleUnit = null
		for u: BattleUnit in side_units("player"):
			if u.protected_ally:
				continue
			for cell: Vector2i in occupied_cells(u):
				if str(terrain(cell).id) == "base":
					holder = u
		if holder == null:
			hold_turns = 0
			hold_uid = 0
		elif holder.uid == hold_uid:
			hold_turns += 1
		else:
			hold_uid = holder.uid
			hold_turns = 1
		if holder != null:
			say(I18n.t("battle.occupying", {"count": hold_turns}))
		if hold_turns >= 2:
			_finish("victory")
			return
	end_turn("player")
	protected_focus_count = 0
	phase = "enemy"
	event.emit("phase", {"phase": "enemy", "turn": turn})
	begin_turn("enemy")
	try_dark_fusion()
	if check_outcome():
		return
	enemy_queue.clear()
	for u: BattleUnit in side_units("enemy"):
		if not u.structure:
			enemy_queue.append(u.uid)

## Run one enemy action. Returns true while the enemy phase is still running.
func enemy_step() -> bool:
	if phase != "enemy" or outcome != "":
		return false
	while not enemy_queue.is_empty():
		var uid: int = enemy_queue.pop_front()
		var u := get_unit(uid)
		if u == null or not u.alive or u.acted:
			continue
		_ai_act(u)
		if check_outcome():
			return false
		return true
	_finish_enemy_phase()
	return false

func _finish_enemy_phase() -> void:
	plan_enemy_fusion()
	end_turn("enemy")
	turn += 1
	stats.turns = turn
	var limit := int(stage.get("turn_limit", 0))
	if limit > 0 and turn > limit:
		say(I18n.t("battle.time_out"))
		stats.defeat_reason = "timeout"
		_finish("defeat")
		return
	phase = "player"
	event.emit("phase", {"phase": "player", "turn": turn})
	begin_turn("player")
	if turn >= 2:
		_seal_reinforce()
	check_outcome()

func check_outcome() -> bool:
	if outcome != "":
		return true
	var ally_down := protected_lost
	for u: BattleUnit in units:
		if u.protected_ally and not u.alive:
			ally_down = true
	if ally_down:
		say(I18n.t("battle.protected_ally_lost"))
		stats.defeat_reason = "protected"
		_finish("defeat")
		return true
	# Mutual destruction (Chen 2026-12-26): judged by the stage goal.
	# Annihilate / boss stages: if the final blow wipes the enemy (or
	# downs the boss) the same beat our last unit falls, it is a hard-won
	# victory -- so goal completion is checked BEFORE the player wipe.
	# Protect stages are the exception handled above: a fallen protected
	# ally is defeat even if every enemy died with it. Occupy only wins
	# here via total annihilation (holding the base is end_player_phase);
	# an unmet occupy goal plus a wipe falls through to defeat, no soft-lock.
	if goal == "seal_anchors" and seal_phase == 1:
		var boss_alive2 := false
		for bu2: BattleUnit in side_units("enemy"):
			if bu2.boss:
				boss_alive2 = true
		if not boss_alive2:
			seal_phase = 2
			say(I18n.t("battle.seal_anchors_revealed"))
			event.emit("seal_phase", {"phase": 2})
	match goal:
		"occupy", "annihilate":
			# Structures never block victory: a surviving supply
			# station does not keep the stage running.
			var hostiles_left := 0
			for eu: BattleUnit in side_units("enemy"):
				if not eu.structure:
					hostiles_left += 1
			if hostiles_left == 0:
				_finish("victory")
				return true
		"boss":
			var boss_alive := false
			for u: BattleUnit in side_units("enemy"):
				if u.boss:
					boss_alive = true
			if not boss_alive:
				_finish("victory")
				return true
	var controllable := 0
	for pu: BattleUnit in side_units("player"):
		if not pu.protected_ally:
			controllable += 1
	if controllable == 0:
		stats.defeat_reason = "wipe"
		_finish("defeat")
		return true
	return false

func _finish(result: String) -> void:
	outcome = result
	phase = "over"
	event.emit("outcome", {"result": result})

# ----------------------------------------------------------------------------
# Player actions
# ----------------------------------------------------------------------------
func can_act(u: BattleUnit) -> bool:
	return u != null and u.alive and phase == "player" and u.side == "player" and not u.protected_ally and not u.acted and outcome == ""

func _move_unit(u: BattleUnit, to: Vector2i) -> void:
	var from := u.pos
	var path := find_path(u, to)
	u.pos = to
	u.moved = true
	_undo[u.uid] = {"pos": from, "ok": true}
	event.emit("move", {"uid": u.uid, "from": from, "to": to, "path": path})
	_on_arrive(u)

func _on_arrive(u: BattleUnit) -> void:
	if not has_feature("terrain"):
		return
	for cell: Vector2i in occupied_cells(u):
		var t := terrain(cell)
		if str(t.element) != "" and str(t.element) == u.element and not u.has_status("resonance"):
			# Unipolar Assault extends the empowered element's terrain
			# resonance from 3 to 5 turns (Chen 2026-12-21).
			var turns := 3
			if formation == "unipolar" and u.side == "player" and u.element == formation_element:
				turns = int(GameData.formation_effect(formation, "resonance_turns", 3.0))
			u.status["resonance"] = turns
			_undo_lock(u)
			event.emit("resonance", {"uid": u.uid, "pos": cell, "element": u.element})
			say(I18n.t("battle.terrain_resonance", {"name": u.display_name}))
		if str(t.id) == "crystal" and u.side == "player" and not picked.has(cell):
			picked[cell] = true
			crystals += 1
			_undo_lock(u)
			event.emit("crystal", {"pos": cell, "total": crystals})
			say(I18n.t("battle.crystal_gained", {"count": crystals}))

func _undo_lock(u: BattleUnit) -> void:
	if _undo.has(u.uid):
		(_undo[u.uid] as Dictionary).ok = false

## May move now: normal unmoved action, or seiryu hit-and-run bonus
## move pending after attacking/using a skill.
func can_move(u: BattleUnit) -> bool:
	if u == null or not u.alive or phase != "player" or u.side != "player" or u.protected_ally or outcome != "":
		return false
	return u.bonus_move_left > 0 or (not u.acted and not u.moved)

func act_move(u: BattleUnit, to: Vector2i) -> bool:
	if not can_move(u):
		return false
	if not reachable(u).has(to) or to == u.pos:
		return false
	var was_bonus := u.bonus_move_left > 0
	_move_unit(u, to)
	if was_bonus:
		u.bonus_move_left = 0
		u.moved = true
		_undo.erase(u.uid)  # hit-and-run move cannot be undone into a second action
	return true

func can_undo(u: BattleUnit) -> bool:
	return can_act(u) and u.moved and _undo.has(u.uid) and bool((_undo[u.uid] as Dictionary).ok) and footprint_free(u, (_undo[u.uid] as Dictionary).pos) and _footprint_traversable(u, (_undo[u.uid] as Dictionary).pos)

func act_undo_move(u: BattleUnit) -> bool:
	if not can_undo(u):
		return false
	var from: Vector2i = (_undo[u.uid] as Dictionary).pos
	var cur := u.pos
	var path := find_path(u, from)
	u.pos = from
	u.moved = false
	_undo.erase(u.uid)
	event.emit("move", {"uid": u.uid, "from": cur, "to": from, "path": path})
	return true

func act_wait(u: BattleUnit) -> bool:
	if not can_act(u):
		return false
	u.acted = true
	u.moved = true
	return true

## Unified multi-tile hit rule (Chen 2026-12-22): a 2x2 unit is hit
## when ANY of its occupied cells overlaps the effect tiles, and it
## settles exactly once per cast/splash no matter how many of its
## cells are covered (deduplicated by uid). Every range effect --
## line/fan/cross/box/radius shapes, pierce and splash -- resolves
## its victims through this one helper.
func units_overlapping(tiles: Array, hostile_to: BattleUnit) -> Array:
	var tile_set: Dictionary = {}
	for p: Vector2i in tiles:
		tile_set[p] = true
	var seen: Dictionary = {}
	var out: Array = []
	for t: BattleUnit in units:
		if not t.alive or t.side == hostile_to.side or seen.has(t.uid):
			continue
		for cell: Vector2i in occupied_cells(t):
			if tile_set.has(cell):
				seen[t.uid] = true
				out.append(t)
				break
	return out

## Splash area around a (possibly 2x2) primary target: union of the
## radius around EVERY occupied cell, so a unit hugging the far side
## of a 2x2 body is splashed exactly like one beside the anchor.
func splash_tiles(center: Vector2i, radius: int, center_unit: BattleUnit = null) -> Array:
	var origins: Array = occupied_cells(center_unit) if center_unit != null else [center]
	var seen: Dictionary = {}
	var out: Array = []
	for origin: Vector2i in origins:
		for p: Vector2i in tiles_within(origin, radius):
			if not seen.has(p):
				seen[p] = true
				out.append(p)
	return out

func _splash(src: BattleUnit, center: Vector2i, radius: int, power: float, element: String, skip: BattleUnit) -> void:
	for t: BattleUnit in units_overlapping(splash_tiles(center, radius, skip), src):
		if t == skip:
			continue
		apply_damage(src, t, calc_damage(src, t, power, element))

func _attack_effects(att: BattleUnit, target: BattleUnit) -> void:
	if not target.alive:
		return
	match att.set_id:
		"flare":
			add_status(target, "burn", 2)
		"storm":
			add_status(target, "slow", 1)
	if att.has_status("awake") and has_feature("zones") and GameData.SOULS.has(att.soul):
		place_zone(target.pos, str((GameData.SOULS[att.soul] as Dictionary).element), 1, 3, att)

func _credit_effective_fusion(u: BattleUnit) -> void:
	if u.side == "player" and u.fusion_credit_pending:
		u.fusion_credit_pending = false
		stats.fusions = int(stats.fusions) + 1

## End a unit's action; seiryu resonance grants a hit-and-run bonus
## move (player units; enemy AI simply does not spend it).
func _finish_action(u: BattleUnit) -> void:
	u.acted = true
	u.moved = true
	if u.alive and u.post_action_move > 0:
		u.bonus_move_left = u.post_action_move
		event.emit("bonus_move", {"uid": u.uid, "amount": u.post_action_move, "pos": u.pos})

func act_attack(u: BattleUnit, target: BattleUnit) -> bool:
	if not can_act(u) or target == null or not target.alive or target.side == u.side:
		return false
	var d := unit_dist(u, target)
	if d < 1 or d > eff_rng(u):
		return false
	_credit_effective_fusion(u)
	event.emit("attack", {"uid": u.uid, "from": u.pos, "to": target.pos, "unit_id": u.base_id, "element": u.element, "side": u.side, "fused": u.is_fused()})
	var pos := target.pos
	if not _evaded(u, target):
		apply_damage(u, target, int(round(float(calc_damage(u, target, 1.0, u.element)) * _crit_mult(u))))
	if u.aoe > 0:
		_splash(u, pos, u.aoe, 0.65, u.element, target)
	_attack_effects(u, target)
	_finish_action(u)
	check_outcome()
	return true

func skill_list(u: BattleUnit) -> Array:
	var out := u.skills.duplicate()
	if u.overdrive_unlocked and u.fusion_tier >= 4:
		var fid := final_skill_id(u)
		if not out.has(fid):
			out.append(fid)
	return out

func skill_info(u: BattleUnit, id: String) -> Dictionary:
	if id == "fusion_strike":
		var n := u.part_count()
		return {"name": I18n.t("skill.fusion_strike"), "element": u.element, "cost": 2, "rng": eff_rng(u), "pow": 1.5 if n == 2 else 1.4, "kind": "fusion",
			"splash_pow": 0.9 if n >= 3 else 0.0, "splash_radius": 1 if n == 3 else 2, "desc": I18n.t("skill.fusion_strike.desc")}
	var def_data := GameData.skill_def(id).duplicate()
	if id in ["fusion_core_burst", "colossus_slam", "beast_god_judgment", "twinfang_overdrive"]:
		def_data["element"] = u.element
	if bool(def_data.get("full_en", false)):
		def_data["cost"] = maxi(1, u.max_en)
	if u.overdrive_unlocked and id == final_skill_id(u):
		def_data["cost"] = 0
	return def_data

## Localized reason a skill is unavailable ("" when usable). UI shows this
## next to the disabled button so restrictions are never silent.
func skill_block_reason(u: BattleUnit, id: String) -> String:
	var s := skill_info(u, id)
	if s.is_empty() or not skill_list(u).has(id):
		return I18n.t("battle.skill_unavailable")
	if u.has_status("overheat"):
		return I18n.t("battle.overheat_active", {"name": u.display_name})
	if silenced(u):
		return I18n.t("battle.skill_silenced")
	var limit := int(s.get("battle_limit", 0))
	if limit > 0 and int(u.skill_uses.get(id, 0)) >= limit:
		return I18n.t("battle.ammo_exhausted")
	if bool(s.get("requires_unmoved", false)) and u.moved:
		return I18n.t("battle.skill_requires_unmoved")
	if bool(s.get("full_en", false)) and (u.max_en <= 0 or u.en < u.max_en):
		return I18n.t("battle.skill_requires_full_en", {"en": u.en, "max_en": u.max_en})
	if u.en < int(s.get("cost", 0)):
		return I18n.t("battle.skill_not_enough_en", {"cost": int(s.get("cost", 0)), "en": u.en})
	if u.side == "player":
		if not can_act(u):
			return I18n.t("battle.skill_unavailable")
	elif not u.alive or u.acted or outcome != "" or phase != "enemy":
		return I18n.t("battle.skill_unavailable")
	return ""

func can_use_skill(u: BattleUnit, id: String) -> bool:
	return skill_block_reason(u, id) == ""

func skill_range(u: BattleUnit, id: String) -> int:
	var s := skill_info(u, id)
	if id == "fusion_strike":
		return eff_rng(u)
	return maxi(1, int(s.get("rng", 1)) - (1 if u.has_status("blind") else 0))

func skill_targets(u: BattleUnit, id: String) -> Array:
	var s := skill_info(u, id)
	var kind := str(s.get("kind", "attack"))
	var r := skill_range(u, id)
	if kind == "heal" or kind == "buff":
		var out: Array = []
		for t: BattleUnit in side_units(u.side):
			if unit_dist(u, t) <= r:
				out.append(t)
		return out
	if str(s.get("shape", "")) == "radius":
		var out2: Array = skill_shape_targets(u, id, u.pos)
		if out2.is_empty():
			out2.append(u)  # self-cast for the ally shield
		return out2
	if str(s.get("shape", "")) != "":
		# Only targets the shape actually covers when aimed at them.
		var out3: Array = []
		for t: BattleUnit in targets_in_range(u, u.pos, r):
			if skill_shape_targets(u, id, skill_aim_pos(u, id, t)).has(t):
				out3.append(t)
		return out3
	if bool(s.get("pierce", false)):
		# Only targets the straight pierce line actually crosses (any
		# occupied cell), never a diagonal body the line would miss.
		var out4: Array = []
		for t2: BattleUnit in targets_in_range(u, u.pos, r):
			if units_overlapping(pierce_tiles(u, t2), u).has(t2):
				out4.append(t2)
		return out4
	return targets_in_range(u, u.pos, r)

## Cells a skill can be aimed at (cast range, Chen 2026-12-22 skill
## confirm flow): every cell within skill range of any footprint cell.
## Hostile skills exclude the caster's own cells; heal/buff keep them
## (self is a legal target). Radius skills aim at the caster, so their
## cast range is the shape itself.
func skill_cast_tiles(u: BattleUnit, id: String) -> Array:
	var s := skill_info(u, id)
	if str(s.get("shape", "")) == "radius":
		return skill_shape_tiles(u, id, u.pos)
	var kind := str(s.get("kind", "attack"))
	var own := occupied_cells(u)
	var seen: Dictionary = {}
	var out: Array = []
	for cell: Vector2i in own:
		for q: Vector2i in tiles_within(cell, skill_range(u, id)):
			if seen.has(q):
				continue
			if kind not in ["heal", "buff"] and own.has(q):
				continue
			seen[q] = true
			out.append(q)
	return out

## Cells a skill will actually hit when aimed at `target` (hit range
## preview; mirrors act_skill exactly so the preview never lies):
## shaped skills use their shape tiles, pierce is the full straight
## line, splash/fusion-strike add their splash radius around the
## target, everything else is the target's footprint.
func skill_hit_tiles(u: BattleUnit, id: String, target: BattleUnit) -> Array:
	if target == null:
		return []
	var s := skill_info(u, id)
	var kind := str(s.get("kind", "attack"))
	if kind in ["heal", "buff"]:
		return occupied_cells(target)
	if str(s.get("shape", "")) != "":
		return skill_shape_tiles(u, id, skill_aim_pos(u, id, target))
	if bool(s.get("pierce", false)):
		return pierce_tiles(u, target)
	var splash_r := int(s.get("splash", 0))
	if kind == "fusion":
		var n := u.part_count()
		splash_r = maxi(splash_r, 1 if n == 3 else (2 if n >= 4 else 0))
	if splash_r > 0:
		return splash_tiles(target.pos, splash_r, target)
	return occupied_cells(target)

## Click-to-inspect enemy ranges (Chen 2026-12-22). `move` is every cell
## the enemy footprint can stop on next enemy turn (reachable() already
## applies terrain access/cost, deep water, ruin no-standing, occupancy
## and 2x2 footprint rules); `attack` is the threat zone: basic attacks
## after moving (plus basic splash) and offensive skills the enemy AI
## can actually cast from its current position next turn (AI casts
## skills before moving), including shaped/pierce/splash skills and
## next-turn EN regen. Stun/freeze/overheat means it will not act.
func enemy_range_preview(u: BattleUnit) -> Dictionary:
	var move_cells: Dictionary = {}
	var attack_cells: Dictionary = {}
	var anchors: Dictionary = {}
	if u == null or not u.alive or u.side != "enemy" or u.structure:
		return {"move": move_cells, "attack": attack_cells, "anchors": anchors, "controlled": false}
	for cell: Vector2i in occupied_cells(u):
		move_cells[cell] = true
	if u.has_status("stun") or u.has_status("freeze") or u.has_status("overheat"):
		return {"move": move_cells, "attack": attack_cells, "anchors": anchors, "controlled": true}
	anchors = reachable(u)
	var basic_cells: Dictionary = {}
	for anchor: Vector2i in anchors:
		var body := occupied_cells(u, anchor)
		for cell2: Vector2i in body:
			move_cells[cell2] = true
			for q: Vector2i in tiles_within(cell2, eff_rng(u)):
				if not body.has(q):
					basic_cells[q] = true
	for q2: Vector2i in basic_cells:
		attack_cells[q2] = true
		if u.aoe > 0:
			for splash_cell: Vector2i in tiles_within(q2, u.aoe):
				attack_cells[splash_cell] = true
	# Offensive skills from the current stance. EN regenerates +1 at the
	# start of the enemy turn, so preview what will be castable then.
	var next_en := mini(u.max_en, u.en + 1) if u.max_en > 0 else 0
	if not silenced(u):
		for sid_v: Variant in skill_list(u):
			var sid := str(sid_v)
			var s := skill_info(u, sid)
			var kind := str(s.get("kind", "attack"))
			if kind not in ["attack", "fusion"] or float(s.get("pow", 0.0)) <= 0.0:
				continue
			var limit := int(s.get("battle_limit", 0))
			if limit > 0 and int(u.skill_uses.get(sid, 0)) >= limit:
				continue
			if bool(s.get("full_en", false)) and (u.max_en <= 0 or next_en < u.max_en):
				continue
			if next_en < int(s.get("cost", 0)):
				continue
			var skill_cells: Dictionary = {}
			if bool(s.get("pierce", false)):
				# Straight full-map lines from the footprint edge, as
				# act_skill fires them (2 rows for a 2x2 caster).
				for dir: Vector2i in DIRS:
					for p: Vector2i in pierce_tiles_dir(u, dir):
						skill_cells[p] = true
			elif str(s.get("shape", "")) == "radius":
				for p2: Vector2i in skill_shape_tiles(u, sid, u.pos):
					skill_cells[p2] = true
			elif str(s.get("shape", "")) in ["line", "fan"]:
				var center := u.pos + Vector2i(u.footprint.x / 2, u.footprint.y / 2)
				for dir2: Vector2i in DIRS:
					for p3: Vector2i in skill_shape_tiles(u, sid, center + dir2 * maxi(1, skill_range(u, sid))):
						skill_cells[p3] = true
			elif str(s.get("shape", "")) != "":
				var aim_cells: Dictionary = {}
				for cell3: Vector2i in occupied_cells(u):
					for aim: Vector2i in tiles_within(cell3, skill_range(u, sid)):
						aim_cells[aim] = true
				for aim2: Vector2i in aim_cells:
					for p4: Vector2i in skill_shape_tiles(u, sid, aim2):
						skill_cells[p4] = true
			else:
				var own := occupied_cells(u)
				for cell4: Vector2i in own:
					for q3: Vector2i in tiles_within(cell4, skill_range(u, sid)):
						if not own.has(q3):
							skill_cells[q3] = true
			var splash_r := int(s.get("splash", 0))
			if kind == "fusion" and u.part_count() >= 3:
				splash_r = maxi(splash_r, 1 if u.part_count() == 3 else 2)
			for p5: Vector2i in skill_cells:
				attack_cells[p5] = true
				if splash_r > 0:
					for splash_cell2: Vector2i in tiles_within(p5, splash_r):
						attack_cells[splash_cell2] = true
	return {"move": move_cells, "attack": attack_cells, "anchors": anchors, "controlled": false}

## --- Apex ultimate shapes (data-driven via skill "shape") -----------------
func _shape_dir(u: BattleUnit, target_pos: Vector2i) -> Vector2i:
	# Direction from the caster BODY (footprint rectangle) to the aim
	# point, not from an arbitrary center cell to the target anchor.
	# Chen 2026-12-22 stage 10: a 2x2 triple at (2,2) aiming at the 2x2
	# boss anchored at (4,1) -- bodies touch along the east edge (boss
	# cell (4,2) beside caster cell (3,2)), but center-to-anchor delta
	# (1,-2) read as NORTH, so the 2-row charge fired up the wrong
	# columns and the boss was not even a legal target. Rectangle
	# distance gives dx=1, dy=-1 -> east, matching the touching edge.
	var dx := target_pos.x - clampi(target_pos.x, u.pos.x, u.pos.x + u.footprint.x - 1)
	var dy := target_pos.y - clampi(target_pos.y, u.pos.y, u.pos.y + u.footprint.y - 1)
	if dx == 0 and dy == 0:
		var c := u.pos + Vector2i(u.footprint.x / 2, u.footprint.y / 2)
		var d := target_pos - c
		dx = d.x
		dy = d.y
	if absi(dx) >= absi(dy):
		return Vector2i(signi(dx) if dx != 0 else 1, 0)
	return Vector2i(0, signi(dy) if dy != 0 else 1)

## Occupied cell of `target` nearest the caster body (anchor wins
## ties). Directional skills aim at this cell, never blindly at the
## top-left anchor of a 2x2 body (Chen 2026-12-22).
func nearest_cell(u: BattleUnit, target: BattleUnit) -> Vector2i:
	var best := target.pos
	var best_score := 1_000_000
	for cell: Vector2i in occupied_cells(target):
		var score := 1_000_000
		for own: Vector2i in occupied_cells(u):
			score = mini(score, dist(own, cell))
		if cell == target.pos:
			score -= 1
		if score < best_score:
			best_score = score
			best = cell
	return best

## Pierce line tiles in a cardinal direction: from every leading-edge
## cell of the caster footprint (2 rows for a 2x2 caster, matching
## line/fan width), straight to the board edge.
func pierce_tiles_dir(u: BattleUnit, dir: Vector2i) -> Array:
	var bases: Array = []
	var best := -999
	for cell: Vector2i in occupied_cells(u):
		best = maxi(best, cell.x * dir.x + cell.y * dir.y)
	for cell2: Vector2i in occupied_cells(u):
		if cell2.x * dir.x + cell2.y * dir.y == best:
			bases.append(cell2)
	var out: Array = []
	for base: Vector2i in bases:
		var p := base + dir
		while in_bounds(p):
			if not out.has(p):
				out.append(p)
			p += dir
	return out

## Pierce tiles aimed at `target`: direction from the caster body to
## the target's nearest occupied cell.
func pierce_tiles(u: BattleUnit, target: BattleUnit) -> Array:
	return pierce_tiles_dir(u, _shape_dir(u, nearest_cell(u, target)))

## Aim cell for a shaped skill against `target`: line/fan skills may
## aim at ANY cell of a multi-tile target's footprint (the cell the
## shape actually covers), not only its top-left anchor. Preview,
## cast, knockback direction and FX all read this same cell, so a
## 2x2 boss standing diagonally adjacent is targetable exactly when
## the 2-row shape reaches its body. Cross/box center on the nearest
## occupied cell; radius aims at the caster itself.
func skill_aim_pos(u: BattleUnit, id: String, target: BattleUnit) -> Vector2i:
	if target == null:
		return u.pos
	var shape := str(skill_info(u, id).get("shape", ""))
	if shape == "radius":
		return u.pos
	if shape in ["cross", "box"]:
		return nearest_cell(u, target)
	if shape not in ["line", "fan"]:
		return target.pos
	var best := target.pos
	var best_score := 1_000_000
	for cell: Vector2i in occupied_cells(target):
		if not skill_shape_targets(u, id, cell).has(target):
			continue
		var score := 1_000_000
		for own: Vector2i in occupied_cells(u):
			score = mini(score, dist(own, cell))
		if cell == target.pos:
			score -= 1  # prefer the anchor when it already works
		if score < best_score:
			best_score = score
			best = cell
	return best

## Tiles hit by a shaped skill aimed at target_pos. Lines/fans anchor
## from the footprint leading edge; data-driven "shape_width" (Chen
## 2026-12-22) lets 2x2 triple/quad ultimates strike 2 rows wide, as
## wide as the body -- player or enemy alike: the caster footprint is
## the width floor, so an enemy triple/quad line/charge/fan ultimate
## (or overdrive final) is 2 rows even if its def omits shape_width.
## Preview highlight and cast FX read this same function, so they
## always show every hit tile. Numbers/effects are untouched.
func skill_shape_tiles(u: BattleUnit, id: String, target_pos: Vector2i) -> Array:
	var s := skill_info(u, id)
	var shape := str(s.get("shape", ""))
	var out: Array = []
	if shape == "":
		return [target_pos]
	var length := int(s.get("shape_len", 1))
	match shape:
		"line", "fan":
			var dir := _shape_dir(u, target_pos)
			var perp := Vector2i(dir.y, dir.x)
			var body_width := u.footprint.y if dir.x != 0 else u.footprint.x
			var width := maxi(maxi(1, int(s.get("shape_width", 1))), body_width)
			var edge := u.pos
			var best := -999
			for cell: Vector2i in occupied_cells(u):
				var score := cell.x * dir.x + cell.y * dir.y
				if score > best:
					best = score
					edge = cell
			var bases: Array = [edge]
			if width > 1:
				bases.clear()
				for cell2: Vector2i in occupied_cells(u):
					if cell2.x * dir.x + cell2.y * dir.y == best:
						bases.append(cell2)
				bases.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
					return a.x * perp.x + a.y * perp.y < b.x * perp.x + b.y * perp.y)
				var grow := 1
				while bases.size() < width:
					bases.append((bases[bases.size() - 1] as Vector2i) + perp * grow)
					grow += 1
			for step in range(1, length + 1):
				var half := 0 if shape == "line" else step - 1
				for base: Vector2i in bases:
					var center := base + dir * step
					for off in range(-half, half + 1):
						var p := center + perp * off
						if in_bounds(p) and not out.has(p):
							out.append(p)
		"radius":
			var own := occupied_cells(u)
			for cell2: Vector2i in own:
				for p2: Vector2i in tiles_within(cell2, length):
					if not own.has(p2) and not out.has(p2):
						out.append(p2)
		"cross":
			for p3: Vector2i in [target_pos, target_pos + Vector2i(1, 0), target_pos + Vector2i(-1, 0), target_pos + Vector2i(0, 1), target_pos + Vector2i(0, -1)]:
				if in_bounds(p3):
					out.append(p3)
		"box":
			for dx in range(-length, length + 1):
				for dy in range(-length, length + 1):
					var p4 := target_pos + Vector2i(dx, dy)
					if in_bounds(p4):
						out.append(p4)
	return out

func skill_shape_targets(u: BattleUnit, id: String, target_pos: Vector2i) -> Array:
	return units_overlapping(skill_shape_tiles(u, id, target_pos), u)

func _displace(u: BattleUnit, t: BattleUnit, dir: Vector2i, steps: int) -> bool:
	## Knockback/pull with collision: stops before walls/units; returns
	## true when blocked early (for stun-on-block).
	var blocked := false
	for i in range(steps):
		var next := t.pos + dir
		if not footprint_free(t, next) or not _footprint_traversable(t, next):
			blocked = true
			break
		var from := t.pos
		t.pos = next
		event.emit("move", {"uid": t.uid, "from": from, "to": next, "path": [from, next]})
	return blocked

func _footprint_traversable(u: BattleUnit, anchor: Vector2i) -> bool:
	for cell: Vector2i in occupied_cells(u, anchor):
		if not can_traverse_terrain(u, cell):
			return false
	return true

## Who may cross OVER forbidden terrain mid-move (Chen 2026-12-20/21):
## any flyer, and any 2x2 triple/quad body -- player or enemy, flying
## or not. Crossing is transit only; stopping there is never legal.
func _can_pass_over_ruin(u: BattleUnit) -> bool:
	return u.flying or u.footprint.x * u.footprint.y > 1

## Transit-only legality for path/cost fields: flyers and 2x2 bodies
## may cross over forbidden terrain mid-move, but reachable()/
## find_path() destinations still require _footprint_traversable,
## so nobody stops on a ruin.
func _footprint_passable(u: BattleUnit, anchor: Vector2i) -> bool:
	for cell: Vector2i in occupied_cells(u, anchor):
		if can_traverse_terrain(u, cell):
			continue
		if _can_pass_over_ruin(u) and bool(terrain(cell).block):
			continue
		return false
	return true

func _do_shaped_skill(u: BattleUnit, id: String, s: Dictionary, target: BattleUnit) -> void:
	var aim := skill_aim_pos(u, id, target)
	var dir := _shape_dir(u, aim)
	var victims := skill_shape_targets(u, id, aim)
	var crit := _crit_mult(u)
	for t: BattleUnit in victims:
		if not t.alive:
			continue
		if _evaded(u, t, bool(s.get("sure_hit", false))):
			continue
		apply_damage(u, t, int(round(float(calc_damage(u, t, float(s.pow), str(s.element), true, float(s.get("def_ignore", 0.0)))) * crit)))
		if not t.alive:
			continue
		if bool(s.get("stun", false)):
			add_status(t, "stun", 1)
		if s.has("status"):
			add_status(t, str(s.status), int(s.get("turns", 1)))
		if s.has("status2"):
			add_status(t, str(s.status2), int(s.get("turns", 1)))
		if float(s.get("freeze_chance", 0.0)) > 0.0 and rngen.randf() < float(s.freeze_chance):
			add_status(t, "freeze", 1)
		if int(s.get("knockback", 0)) > 0:
			var blocked := _displace(u, t, dir, int(s.knockback))
			if blocked and bool(s.get("stun_on_block", false)):
				add_status(t, "stun", 1)
		if bool(s.get("pull", false)):
			# Pull toward the fan center line / caster front.
			var near := nearest_cell(u, t)
			var to_center := Vector2i(signi(aim.x - near.x), signi(aim.y - near.y))
			if to_center != Vector2i.ZERO and unit_dist(u, t) > 1:
				_displace(u, t, to_center, 1)
	if float(s.get("ally_shield", 0.0)) > 0.0:
		for ally: BattleUnit in side_units(u.side):
			var amount := int(ceil(float(ally.max_hp) * float(s.ally_shield)))
			ally.shield_hp = maxi(ally.shield_hp, amount)
			add_status(ally, "shield", 2)
			event.emit("shield", {"uid": ally.uid, "amount": amount, "pos": ally.pos})
	if has_feature("zones") and bool(s.get("zone", false)):
		# Every legal floor tile the shape covers seeds the element
		# zone (resonance widens by one ring), even where a 2x2 victim
		# was deduplicated to a single damage settlement.
		var zone_tiles := skill_shape_tiles(u, id, aim)
		if u.has_status("resonance"):
			var widened: Dictionary = {}
			for zp: Vector2i in zone_tiles:
				for zq: Vector2i in tiles_within(zp, 1):
					widened[zq] = true
			zone_tiles = widened.keys()
		place_zone_tiles(zone_tiles, str(s.element), 2, u, aim)
	_attack_effects(u, target)
	say(I18n.t("battle.skill_used", {"user": u.display_name, "skill": GameData.skill_name(id)}))


func act_skill(u: BattleUnit, id: String, target: BattleUnit) -> bool:
	if not can_use_skill(u, id) or target == null or not target.alive:
		return false
	if not skill_targets(u, id).has(target):
		return false
	var s := skill_info(u, id)
	var kind := str(s.get("kind", "attack"))
	_credit_effective_fusion(u)
	u.en -= int(s.cost)
	if int(s.get("battle_limit", 0)) > 0:
		u.skill_uses[id] = int(u.skill_uses.get(id, 0)) + 1
	event.emit("skill", {"uid": u.uid, "name": GameData.skill_name(id), "skill_id": id, "unit_name": u.display_name, "side": u.side, "from": u.pos, "to": target.pos, "aim": skill_aim_pos(u, id, target), "element": s.element, "kind": kind})
	match kind:
		"heal":
			heal(target, int(ceil(float(target.max_hp) * float(s.heal))))
			for k: String in ["burn", "slow", "weak", "blind", "silence", "stun", "freeze", "armor_break"]:
				target.status.erase(k)
			say(I18n.t("battle.skill_heal", {"user": u.display_name, "skill": GameData.skill_name(id), "target": target.display_name}))
		"buff":
			add_status(target, str(s.status), int(s.get("turns", 2)))
			say(I18n.t("battle.skill_buff", {"user": u.display_name, "skill": str(s.name), "target": target.display_name}))
		"fusion":
			_do_fusion_strike(u, target)
		_:
			var pos := target.pos
			var hits := int(s.get("hits", 1))
			var crit := _crit_mult(u)
			var hit := true
			if str(s.get("shape", "")) != "":
				_do_shaped_skill(u, id, s, target)
			elif bool(s.get("pierce", false)):
				# Straight line toward the nearest occupied cell, never
				# diagonal; any-cell overlap hits, each unit once.
				hit = false
				for t: BattleUnit in units_overlapping(pierce_tiles(u, target), u):
					if not _evaded(u, t, bool(s.get("sure_hit", false))):
						if t == target:
							hit = true
						apply_damage(u, t, int(round(float(calc_damage(u, t, float(s.pow), str(s.element), true, float(s.get("def_ignore", 0.0)))) * crit)))
			elif true:
				hit = not _evaded(u, target, bool(s.get("sure_hit", false)))
				for i in range(hits if hit else 0):
					if target.alive:
						apply_damage(u, target, int(round(float(calc_damage(u, target, float(s.pow), str(s.element), true)) * crit)))
				if hit and int(s.get("splash", 0)) > 0:
					_splash(u, pos, int(s.splash), float(s.pow) * 0.65, str(s.element), target)
			if str(s.get("shape", "")) == "" and bool(s.get("overheat", false)):
				# 2 ticks: survives this side's end-of-turn decrement, so it
				# covers the enemy phase and the unit's whole next turn.
				add_status(u, "overheat", 2)
				say(I18n.t("battle.overheat_started", {"name": u.display_name}))
			if hit and str(s.get("shape", "")) == "" and target.alive and bool(s.get("stun", false)):
				add_status(target, "stun", 1)
			if hit and str(s.get("shape", "")) == "" and target.alive and s.has("status"):
				add_status(target, str(s.status), int(s.get("turns", 1)))
			if hit and str(s.get("shape", "")) == "" and target.alive and s.has("status2"):
				add_status(target, str(s.status2), int(s.get("turns", 1)))
			if hit and str(s.get("shape", "")) == "" and has_feature("zones") and bool(s.get("zone", false)):
				var radius := 1 if u.has_status("resonance") else 0
				place_zone(pos, str(s.element), radius, 2, u)
			if hit and str(s.get("shape", "")) == "":
				_attack_effects(u, target)
			if str(s.get("shape", "")) == "":
				say(I18n.t("battle.skill_used", {"user": u.display_name, "skill": GameData.skill_name(id)}))
	if u.overdrive_unlocked and id == final_skill_id(u):
		u.overdrive_unlocked = false  # final art fires once per overdrive
	_finish_action(u)
	check_outcome()
	return true

func _do_fusion_strike(u: BattleUnit, target: BattleUnit) -> void:
	var n := u.part_count()
	var pos := target.pos
	if _evaded(u, target):
		say(I18n.t("battle.fusion_skill", {"name": u.display_name}))
		return
	apply_damage(u, target, calc_damage(u, target, 1.5 if n == 2 else 1.4, u.element, true))
	if n >= 3:
		_splash(u, pos, 1 if n == 3 else 2, 0.9, u.element, target)
	var elems: Array = u.leaf_elements()
	var done := {}
	for i in range(elems.size()):
		for j in range(i + 1, elems.size()):
			var a: String = str(elems[i])
			var b: String = str(elems[j])
			var key := GameData.pair_key(a, b)
			if a != b and GameData.REACTIONS.has(key) and not done.has(key):
				done[key] = true
				trigger_reaction(key, pos, u, eff_atk(u), u.side)
	if has_feature("zones"):
		place_zone(pos, u.element, 1, 2, u)
	say(I18n.t("battle.fusion_skill", {"name": u.display_name}))

# ---- aim preview labels (Chen 2026-12-26) ------------------------------------
## What the aim cursor promises must be what casting does: these helpers
## mirror place_zone_tiles / act_skill / _do_fusion_strike exactly --
## same tiles, same first-reaction scan, same zone stacking -- and a
## reaction that only fires on a hit is previewed only when the hit
## cannot be evaded. Returns [{kind:"reaction", key} |
## {kind:"resonance", pct}] for the UI to localize.

func _can_evade(target: BattleUnit, sure_hit: bool) -> bool:
	if sure_hit or evade_chance(target) <= 0.0:
		return false
	return target.evade_terrain.is_empty() or target.evade_terrain.has(str(terrain(target.pos).id))

func _zone_reaction_key(tiles: Array, element: String) -> String:
	var seen: Dictionary = {}
	for p: Vector2i in tiles:
		if seen.has(p):
			continue
		seen[p] = true
		if bool(terrain(p).block):
			continue
		for cur: Dictionary in zones_at(p):
			var ctype: String = str(cur.type)
			var base: bool = bool((GameData.ZONES.get(ctype, {}) as Dictionary).get("base", false))
			if base and ctype != element and GameData.ELEMENT_ORDER.has(ctype):
				var key := GameData.pair_key(ctype, element)
				if GameData.REACTIONS.has(key):
					return key
	return ""

func _resonance_label(units_to_check: Array) -> Array:
	for u: BattleUnit in units_to_check:
		if u != null and u.has_status("resonance"):
			return [{"kind": "resonance", "pct": int(round((RESONANCE_ATK_MULT - 1.0) * 100.0))}]
	return []

func skill_preview_labels(u: BattleUnit, id: String, target: BattleUnit) -> Array:
	if u == null or target == null or not target.alive:
		return []
	var s := skill_info(u, id)
	var kind := str(s.get("kind", "attack"))
	if kind in ["heal", "buff"]:
		return []
	var out: Array = []
	if kind == "fusion":
		if not _can_evade(target, false):
			var elems: Array = u.leaf_elements()
			var done := {}
			for i in range(elems.size()):
				for j in range(i + 1, elems.size()):
					var a: String = str(elems[i])
					var b: String = str(elems[j])
					var key := GameData.pair_key(a, b)
					if a != b and GameData.REACTIONS.has(key) and not done.has(key):
						done[key] = true
						out.append({"kind": "reaction", "key": key})
		out.append_array(_resonance_label([u]))
		return out
	if has_feature("zones") and bool(s.get("zone", false)):
		var key2 := ""
		if str(s.get("shape", "")) != "":
			# Shaped skills seed zones whether or not victims evade.
			var zone_tiles := skill_shape_tiles(u, id, skill_aim_pos(u, id, target))
			if u.has_status("resonance"):
				var widened: Dictionary = {}
				for zp: Vector2i in zone_tiles:
					for zq: Vector2i in tiles_within(zp, 1):
						widened[zq] = true
				zone_tiles = widened.keys()
			key2 = _zone_reaction_key(zone_tiles, str(s.element))
		elif not _can_evade(target, bool(s.get("sure_hit", false))):
			var radius := 1 if u.has_status("resonance") else 0
			key2 = _zone_reaction_key(tiles_within(target.pos, radius), str(s.element))
		if key2 != "":
			out.append({"kind": "reaction", "key": key2})
	out.append_array(_resonance_label([u]))
	return out

func combo_preview_labels(u: BattleUnit, p: BattleUnit, target: BattleUnit) -> Array:
	if u == null or p == null or target == null or not target.alive:
		return []
	var out: Array = []
	var info := combo_preview(u, p)
	if info.has("reaction") and not _can_evade(target, false):
		out.append({"kind": "reaction", "key": str(info.reaction)})
	out.append_array(_resonance_label([u, p]))
	return out

## Moving onto matching-element terrain grants resonance on arrival
## (_on_arrive); preview that at the hovered destination.
func move_resonance_preview(u: BattleUnit, anchor: Vector2i) -> Array:
	if u == null or not has_feature("terrain") or u.has_status("resonance"):
		return []
	for cell: Vector2i in occupied_cells(u, anchor):
		var t := terrain(cell)
		if str(t.element) != "" and str(t.element) == u.element:
			return [{"kind": "resonance", "pct": int(round((RESONANCE_ATK_MULT - 1.0) * 100.0))}]
	return []

# ---- combo --------------------------------------------------------------------
func combo_partners(u: BattleUnit) -> Array:
	var out: Array = []
	if not has_feature("combo") or not can_act(u) or u.is_fused() or silenced(u) or u.en < 1:
		return out
	for p: BattleUnit in side_units(u.side):
		if p != u and not p.is_fused() and not p.protected_ally and not p.acted and not p.is_fused() and unit_dist(p, u) == 1 and p.en >= 1 and not silenced(p) and not p.has_status("stun") and not p.has_status("freeze") and not p.has_status("overheat"):
				out.append(p)
	return out

func combo_preview(u: BattleUnit, p: BattleUnit) -> Dictionary:
	var a := u.element
	var b := p.element
	if a == b:
		return {"name": I18n.t("combo.same.name"), "mult": 1.3 + GameData.formation_effect(formation, "combo_add"), "desc": I18n.t("combo.same.desc")}
	if a == "light" or b == "light":
		var lk := GameData.pair_key(a, b)
		return {"name": GameData.reaction_name(lk), "mult": 1.0 + GameData.formation_effect(formation, "combo_add"), "desc": GameData.reaction_desc(lk), "reaction": lk}
	var key := GameData.pair_key(a, b)
	return {"name": GameData.reaction_name(key), "mult": 1.0 + GameData.formation_effect(formation, "combo_add"), "desc": GameData.reaction_desc(key), "reaction": key}

func act_combo(u: BattleUnit, p: BattleUnit, target: BattleUnit) -> bool:
	if not combo_partners(u).has(p) or target == null or not target.alive or target.side == u.side:
		return false
	var d := unit_dist(u, target)
	if d < 1 or d > eff_rng(u):
		return false
	var info := combo_preview(u, p)
	event.emit("combo", {"uid": u.uid, "partner": p.uid, "from": u.pos, "to": target.pos, "name": info.name})
	u.en -= 1
	p.en -= 1
	var base := (eff_atk(u) + eff_atk(p)) * 0.75
	var em := maxf(GameData.element_mult(u.element, target.element), GameData.element_mult(p.element, target.element))
	var factor := 100.0 / (100.0 + eff_def(target) * 3.0)
	var dmg := maxi(1, int(round(base * em * float(info.mult) * factor)))
	var pos := target.pos
	say(I18n.t("battle.combo_used", {"user": u.display_name, "partner": p.display_name, "name": info.name}))
	if _evaded(u, target):
		u.acted = true
		u.moved = true
		p.acted = true
		p.moved = true
		stats.combos = int(stats.combos) + 1
		check_outcome()
		return true
	apply_damage(u, target, dmg)
	if info.has("reaction"):
		trigger_reaction(str(info.reaction), pos, u, base, u.side)
	elif u.element == p.element and has_feature("zones"):
		place_zone(pos, u.element, 1, 2, u)
	elif u.element == "light" or p.element == "light":
		pass  # handled as holy purification reaction above
	_attack_effects(u, target)
	_finish_action(u)
	_finish_action(p)
	stats.combos = int(stats.combos) + 1
	check_outcome()
	return true

# ---- fusion -------------------------------------------------------------------
func _leaves(u: BattleUnit) -> Array:
	return u.parts.duplicate() if u.is_fused() else [u]

static func fusion_rule(count: int) -> Dictionary:
	return FUSION_RULES.get(clampi(count, 2, 4), FUSION_RULES[2])

static func fusion_duration(count: int) -> int:
	return int(fusion_rule(count).duration)

static func fusion_cooldown_for(count: int) -> int:
	return int(fusion_rule(count).cooldown)

## Strain damage for a part landing outside the 3x3: 10% of max HP,
## at least 1, capped so the part always survives with 1 HP.
static func split_strain_damage(max_hp: int, hp: int) -> int:
	if hp <= 1:
		return 0
	return clampi(int(round(float(max_hp) * SPLIT_STRAIN_PCT)), 1, hp - 1)

## True when splitting here next turn would be awkward or harmful: some
## part has no safe legal landing cell inside the surrounding 3x3 (deep
## water for a land part, ruins, crowding), or the body stands on hazard
## terrain / a damaging element zone. Drives the red last-turn warning.
func fusion_split_danger(u: BattleUnit) -> bool:
	if u == null or not u.is_fused():
		return false
	var body := occupied_cells(u)
	for cell: Vector2i in body:
		if terrain(cell).has("hazard"):
			return true
		for z: Dictionary in zones_at(cell):
			if zone_hostile_to(z, u.side):
				var zd: Dictionary = GameData.ZONES.get(str(z.type), {})
				if int(zd.get("dmg", 0)) > 0 or zd.has("status"):
					return true
	var safe_cells := 0
	for y in range(rows.size()):
		for x in range(cols):
			var p := Vector2i(x, y)
			if _split_ring(p, body) > 1 or bool(terrain(p).block) or terrain(p).has("hazard"):
				continue
			var occ := unit_at(p)
			if occ != null and occ != u:
				continue
			safe_cells += 1
	if safe_cells < u.part_count():
		return true
	for leaf: BattleUnit in u.parts:
		var ok := false
		for y in range(rows.size()):
			for x in range(cols):
				var p := Vector2i(x, y)
				if _split_ring(p, body) <= 1 and not bool(terrain(p).block) \
						and not terrain(p).has("hazard") and can_traverse_terrain(leaf, p):
					var occ := unit_at(p)
					if occ == null or occ == u:
						ok = true
		if not ok:
			return true
	return false

## Last-turn split warning for the UI/log: "" when not on the final turn.
func fusion_split_warning(u: BattleUnit) -> String:
	if u == null or not u.is_fused() or u.side != "player" or u.fuse_turns != 1:
		return ""
	if fusion_split_danger(u):
		return I18n.t("battle.fusion_split_warning_danger", {"name": u.display_name})
	return I18n.t("battle.fusion_split_warning", {"name": u.display_name})

func _max_parts() -> int:
	if has_feature("quad"):
		return 4
	for key: String in blueprints:
		if key.count("+") >= 3:
			return 4
	if has_feature("triple"):
		return 3
	if has_feature("pair"):
		return 2
	return 1

## Simultaneous player-fusion cap by deployed count (Chen 2026-12-22).
func player_fusion_limit() -> int:
	return 2 if deployed_player_count >= 5 else 1

func active_player_fusions(exclude: BattleUnit = null) -> Array:
	var out: Array = []
	for u: BattleUnit in side_units("player"):
		if u != exclude and u.alive and u.is_fused() and not u.protected_ally:
			out.append(u)
	return out

func _other_player_colossus(u: BattleUnit) -> bool:
	for f: BattleUnit in active_player_fusions(u):
		if f.footprint == Vector2i(2, 2) or f.part_count() >= 3:
			return true
	return false

## Localized reason fusion is capped for this unit, "" when uncapped.
## A pair beside a 2x2 colossus may stay fused but cannot chain up.
func fusion_limit_reason(u: BattleUnit) -> String:
	if u == null or u.side != "player":
		return ""
	if not u.is_fused() and active_player_fusions().size() >= player_fusion_limit():
		return I18n.t("ui.fusion_limit.desc", {"active": active_player_fusions().size(), "limit": player_fusion_limit()})
	if _other_player_colossus(u) and u.part_count() <= 2:
		return I18n.t("ui.fusion_colossus_limit")
	return ""

func fusion_options(u: BattleUnit) -> Array:
	var out: Array = []
	if not can_act(u) or silenced(u) or _max_parts() < 2:
		return out
	if u.side == "player" and fusion_cooldown > 0:
		return out
	# Cap simultaneous player fusions by deployed count. Chain-fusing
	# the existing fusion does not add a second body, so it stays legal
	# under the cap; forming a new fusion at the cap does not.
	if u.side == "player" and not u.is_fused() and active_player_fusions().size() >= player_fusion_limit():
		return out
	var other_colossus := u.side == "player" and _other_player_colossus(u)
	var cands: Array = []
	for p: BattleUnit in side_units(u.side):
		if p != u and not p.protected_ally and not p.acted and not silenced(p) and not p.has_status("stun") and not p.has_status("freeze") and not p.has_status("overheat"):
			cands.append(p)
	var n := cands.size()
	for mask in range(1, 1 << n):
		var chosen: Array = []
		for i in range(n):
			if mask & (1 << i):
				chosen.append(cands[i])
		var total := u.part_count()
		for c: BattleUnit in chosen:
			total += c.part_count()
		if total < 2 or total > _max_parts():
			continue
		# At most one player 2x2 colossus (triple/quad) at a time: beside
		# one, the second fusion may only be a 1x1 pair and that pair may
		# not chain up to triple. Upgrading the colossus itself (u is the
		# 2x2, excluded above) and making the sole colossus beside a pair
		# both stay legal.
		if other_colossus and total >= 3:
			continue
		var ids: Array = _leaves(u).map(func(x: BattleUnit) -> String: return x.base_id)
		var unique := true
		for c: BattleUnit in chosen:
			for l: BattleUnit in _leaves(c):
				if ids.has(l.base_id):
					unique = false
				ids.append(l.base_id)
		if not unique or not _connected(u, chosen):
			continue
		if u.side == "player" and not blueprints.is_empty() and GameData.FUSIONS.has(GameData.fusion_key(ids)) and not blueprints.has(GameData.fusion_key(ids)):
			continue
		if u.side == "player" and not blueprints.is_empty() and total >= 3 and not GameData.FUSIONS.has(GameData.fusion_key(ids)):
			continue
		# A 2x2 colossus needs a legal landing footprint near the leader;
		# combinations without one are simply not offered.
		var leaves: Array = _leaves(u)
		var exclude: Array = [u]
		for c: BattleUnit in chosen:
			leaves.append_array(_leaves(c))
			exclude.append(c)
		var anchor := fusion_anchor(leaves, u, exclude, u.side == "enemy")
		if anchor.x == -999:
			continue
		var spec := GameData.fusion_spec(ids, u.side == "enemy")
		var cas_preview := fusion_cas_preview([u] + chosen, total)
		out.append({"partners": chosen, "name": GameData.fusion_name(ids), "total": total, "ids": ids,
			"anchor": anchor, "fusion_tier": int(spec.get("fusion_tier", total)),
			"footprint": _spec_footprint(spec),
			"duration": fusion_duration(total), "cooldown": fusion_cooldown_for(total),
			"cas_inherit": cas_preview.inherit, "cas_detach": cas_preview.detach})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.total) < int(b.total))
	return out

func _connected(u: BattleUnit, others: Array) -> bool:
	var group: Array = [u]
	group.append_array(others)
	var seen: Array = [u]
	var stack: Array = [u]
	while not stack.is_empty():
		var cur: BattleUnit = stack.pop_back()
		for g: BattleUnit in group:
			if not seen.has(g) and unit_dist(g, cur) == 1:
				seen.append(g)
				stack.append(g)
	return seen.size() == group.size()

static func _spec_footprint(spec: Dictionary) -> Vector2i:
	var fp: Array = spec.get("footprint", [1, 1])
	return Vector2i(maxi(1, int(fp[0])), maxi(1, int(fp[1])))

## Landing anchor for a fusion of `leaves` led by `leader`, or
## Vector2i(-999, -999) when no legal footprint exists nearby. Candidates
## are tried in order: the leader's own cell, the left / up / left-up
## offsets (the other anchors whose 2x2 body still covers the leader),
## then expanding rings around the leader. A candidate is legal when the
## whole footprint is in bounds, on traversable terrain for the fused
## form, and free of units other than the ones being merged (`exclude`).
func fusion_anchor(leaves: Array, leader: BattleUnit, exclude: Array, enemy: bool = false) -> Vector2i:
	var ids: Array = leaves.map(func(x: BattleUnit) -> String: return x.base_id)
	var spec := GameData.fusion_spec(ids, enemy)
	var fp := _spec_footprint(spec)
	var access: Array = spec.get("terrain_access", ["land"])
	var flying := bool(spec.get("flying", false))
	var offsets: Array = [Vector2i.ZERO, Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]
	var rest: Array = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var off := Vector2i(dx, dy)
			if not offsets.has(off):
				rest.append(off)
	rest.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := absi(a.x) + absi(a.y)
		var db := absi(b.x) + absi(b.y)
		if da != db:
			return da < db
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x)
	offsets.append_array(rest)
	for off: Vector2i in offsets:
		var anchor := leader.pos + off
		if can_place_footprint(fp, anchor, access, flying, exclude):
			return anchor
	return Vector2i(-999, -999)

## CAS armor sets fit Tier-1 single units and Tier-2 pair fusions only.
## A pair fusion inherits each source unit's CAS set (at most CAS_MAX_SLOTS
## sets, effects stacking via BattleUnit.apply_cas_effects) and splitting
## returns each set to its original owner. Tier-3/4 fusions - including a
## pair chaining up to three - auto-detach every CAS set back to inventory
## with no stacking. The same rule applies to enemy fusions.
const CAS_MAX_SLOTS := 2

## CAS slots by form: single 1, pair fusion 2, Tier-3/4 none.
func cas_capacity(u: BattleUnit) -> int:
	if u == null:
		return 0
	if u.part_count() <= 1:
		return 1
	return CAS_MAX_SLOTS if u.part_count() == 2 else 0

func can_equip_cas(u: BattleUnit, item_id: String) -> bool:
	return u != null and GameData.is_cas_item(item_id) and u.cas_count() < cas_capacity(u)

func cas_equip_block_reason(u: BattleUnit) -> String:
	if u == null:
		return ""
	if u.part_count() >= 3:
		return I18n.t("battle.cas_fusion_forbidden")
	if u.cas_count() >= cas_capacity(u):
		return I18n.t("battle.cas_slots_full")
	return ""

## CAS sets a fusion of `sources` (pre-fusion units) over `leaves` would
## carry: inherited loadouts of a pair being chained plus each leaf's own
## equipped set, as [{item_id, owner_id, side}]. One per source unit, so a
## pair naturally carries at most CAS_MAX_SLOTS.
func _cas_entries(sources: Array, leaves: Array) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for src: BattleUnit in sources:
		for entry: Dictionary in src.cas_loadout:
			var key := str(entry.get("owner_id", "")) + "|" + str(entry.get("item_id", ""))
			if GameData.is_cas_item(str(entry.get("item_id", ""))) and not seen.has(key):
				seen[key] = true
				out.append({"item_id": str(entry.item_id), "owner_id": str(entry.owner_id), "side": src.side, "level": int(entry.get("level", 0))})
	for leaf: BattleUnit in leaves:
		var item_id := str(leaf.equip.get("armor_set", ""))
		var key := leaf.base_id + "|" + item_id
		if GameData.is_cas_item(item_id) and not seen.has(key):
			seen[key] = true
			out.append({"item_id": item_id, "owner_id": leaf.base_id, "side": leaf.side, "level": leaf.cas_level})
	return out

## CAS item ids a fusion option would inherit (pair) or detach (Tier-3/4),
## for the fusion menu hints.
func fusion_cas_preview(units_in: Array, total: int) -> Dictionary:
	var leaves: Array = []
	for u: BattleUnit in units_in:
		leaves.append_array(_leaves(u))
	var items: Array = []
	for entry: Dictionary in _cas_entries(units_in, leaves):
		items.append(str(entry.item_id))
	if total == 2:
		return {"inherit": items.slice(0, CAS_MAX_SLOTS), "detach": items.slice(CAS_MAX_SLOTS)}
	return {"inherit": [], "detach": items}

func _cas_item_names(items: Array) -> String:
	var names: Array = []
	for item_id: Variant in items:
		names.append(GameData.item_name(str(item_id)))
	return " + ".join(PackedStringArray(names))

## Record a CAS set leaving the field back to inventory. BattleScreen
## listens for the player-side event and returns it via
## Campaign.return_detached_cas, keeping roster/inventory/save consistent.
func _record_cas_detached(owner_id: String, item_id: String, side: String, pos: Vector2i, owner_name: String) -> void:
	detached_cas.append({"unit_id": owner_id, "item_id": item_id, "side": side})
	event.emit("cas_detached", {"unit_id": owner_id, "item_id": item_id, "side": side, "pos": pos})
	say(I18n.t("battle.cas_auto_detached", {"name": owner_name, "item": GameData.item_name(item_id)}))

## Rebuild a leaf's stats from a (possibly CAS-less) equip map, preserving
## HP/EN ratios. Shared by CAS strip and restore so effects never linger
## or double-count in fusion stat sums.
func _rebuild_leaf_stats(leaf: BattleUnit, equip: Dictionary) -> void:
	var hp_ratio := leaf.hp_ratio()
	var en_ratio := clampf(float(leaf.en) / float(maxi(1, leaf.max_en)), 0.0, 1.0) if leaf.max_en > 0 else 0.0
	var plain := BattleUnit.build(leaf.base_id, leaf.side, equip, leaf.soul, {str(equip.get("armor_set", "")): leaf.cas_level})
	leaf.equip = equip
	leaf.skills = plain.skills.duplicate()
	leaf.flying = plain.flying
	leaf.terrain_access = plain.terrain_access.duplicate()
	leaf.evade = plain.evade
	leaf.evade_terrain = plain.evade_terrain.duplicate()
	leaf.first_crit = plain.first_crit
	leaf.aura_heal = plain.aura_heal
	leaf.set_id = plain.set_id
	leaf.skill_pow = plain.skill_pow
	leaf.regen = plain.regen
	leaf.fuse_bonus = plain.fuse_bonus
	leaf.skill_mult = plain.skill_mult
	leaf.kill_en = plain.kill_en
	leaf.reflect_pct = plain.reflect_pct
	leaf.turn_shield_pct = plain.turn_shield_pct
	leaf.post_action_move = plain.post_action_move
	leaf.def_ignore = plain.def_ignore
	leaf.cas_level = plain.cas_level
	leaf.atk = plain.atk
	leaf.def = plain.def
	leaf.mov = plain.mov
	leaf.rng = plain.rng
	leaf.max_hp = plain.max_hp
	leaf.hp = clampi(int(round(float(leaf.max_hp) * hp_ratio)), 1, leaf.max_hp)
	leaf.max_en = plain.max_en
	leaf.en = clampi(int(round(float(leaf.max_en) * en_ratio)), 0, leaf.max_en)

## Strip a leaf's equipped CAS (stats/skills/effects) without touching
## inventory: the set is either inherited by the pair fusion or recorded
## as detached by the caller.
func _strip_cas_from_leaf(leaf: BattleUnit) -> void:
	if not GameData.is_cas_item(str(leaf.equip.get("armor_set", ""))):
		return
	var equip := leaf.equip.duplicate()
	equip.erase("armor_set")
	_rebuild_leaf_stats(leaf, equip)

## Re-equip a CAS set onto its original owner when a pair fusion splits.
func _restore_cas_to_leaf(leaf: BattleUnit, item_id: String) -> void:
	var equip := leaf.equip.duplicate()
	equip["armor_set"] = item_id
	_rebuild_leaf_stats(leaf, equip)
	event.emit("cas_returned", {"unit_id": leaf.base_id, "item_id": item_id, "side": leaf.side, "pos": leaf.pos})
	say(I18n.t("battle.cas_returned", {"name": leaf.display_name, "item": GameData.item_name(item_id)}))

## Build a fused unit from `leaves`. `sources` are the pre-fusion units
## (a pair being chained carries its inherited CAS loadout there); when
## omitted, the leaves themselves are the sources. Pair fusions inherit
## up to CAS_MAX_SLOTS CAS sets; Tier-3/4 detach them all to inventory.
func make_fused(leaves: Array, leader: BattleUnit, enemy: bool, sources: Array = []) -> BattleUnit:
	var src_units: Array = sources if not sources.is_empty() else leaves
	var cas_entries := _cas_entries(src_units, leaves)
	# Strip CAS from leaves first so fusion stat sums never double-count
	# it; inherited effects are applied once, on the fused unit below.
	for leaf: BattleUnit in leaves:
		_strip_cas_from_leaf(leaf)
	var n := leaves.size()
	var f := BattleUnit.new()
	var ids: Array = leaves.map(func(x: BattleUnit) -> String: return x.base_id)
	f.uid = next_uid
	next_uid += 1
	f.side = leader.side
	f.base_id = "fusion:%s" % GameData.fusion_key(ids)
	f.element = leader.element
	f.tex = leader.tex
	f.pos = leader.pos
	f.parts = leaves.duplicate()
	# Movement inheritance (Chen 2026-12-20): a fusion may move only if
	# none of its source units has moved this turn. Check the sources,
	# not the leaves, so chain fusion inherits a moved pair's state.
	for src: BattleUnit in src_units:
		f.moved = f.moved or src.moved
	f.fusion_key = GameData.fusion_key(ids)
	f.is_fusion_unit = true
	f.display_name = GameData.fusion_name(ids, enemy)
	f.fusion_name = f.display_name
	var sum_hp := 0
	var sum_max := 0
	var sum_atk := 0
	var sum_def := 0
	var min_mov := 99
	var max_rng := 0
	var sum_en := 0
	var sum_max_en := 0
	var all_fly := true
	var fb := 0
	for l: BattleUnit in leaves:
		sum_hp += l.hp
		sum_max += l.max_hp
		sum_atk += l.atk
		sum_def += l.def
		min_mov = mini(min_mov, l.mov)
		max_rng = maxi(max_rng, l.rng)
		sum_en += l.en
		sum_max_en += l.max_en
		all_fly = all_fly and l.flying
		fb += l.fuse_bonus
		f.skill_pow = maxi(f.skill_pow, l.skill_pow)
		f.regen = maxi(f.regen, l.regen)
		f.skill_mult = maxf(f.skill_mult, l.skill_mult)
		f.kill_en = maxi(f.kill_en, l.kill_en)
		f.reflect_pct = maxf(f.reflect_pct, l.reflect_pct)
		f.turn_shield_pct = maxi(f.turn_shield_pct, l.turn_shield_pct)
		f.post_action_move = maxi(f.post_action_move, l.post_action_move)
		f.def_ignore = maxf(f.def_ignore, l.def_ignore)
		if l.has_status("resonance"):
			f.status["resonance"] = maxi(int(f.status.get("resonance", 0)), int(l.status.get("resonance", 0)))
	# HP/EN inheritance: average of the source units' current ratios,
	# applied to the new unit's own maxima.
	# Weight by source part count and read the sources' CURRENT hp, so a
	# damaged pair chain-fusing cannot wash away damage via stale leaves.
	var hp_ratio_sum := 0.0
	for src2: BattleUnit in src_units:
		hp_ratio_sum += clampf(float(src2.hp) / float(maxi(1, src2.max_hp)), 0.0, 1.0) * float(src2.part_count())
	var avg_hp_ratio := hp_ratio_sum / float(maxi(1, n))
	sum_en = 0
	sum_max_en = 0
	for src3: BattleUnit in src_units:
		sum_en += src3.en
		sum_max_en += src3.max_en
	# Transform into a brand-new unit defined by its fusion spec (dedicated
	# art/name/icon, exclusive skill set, fresh stats and mobility).
	var spec := GameData.fusion_spec(ids, enemy)
	if not enemy and GameData.FUSIONS.has(GameData.fusion_key(ids)):
		f.display_name = str(spec.get("name", f.display_name))
		f.fusion_name = f.display_name
	f.element = str(spec.get("element", f.element))
	if str(spec.get("art", "")) not in ["", "fusion_emblem"] and not enemy:
		f.tex = str(spec.get("tex", f.tex))
	f.fusion_art = str(spec.get("art", ""))
	f.fusion_color = spec.get("color", Color("ffd24a"))
	f.fusion_ring = str(spec.get("ring", "double"))
	f.fusion_emblem = str(spec.get("emblem", ""))
	var spec_fp: Array = spec.get("footprint", [1, 1])
	f.footprint = Vector2i(maxi(1, int(spec_fp[0])), maxi(1, int(spec_fp[1])))
	f.fusion_tier = clampi(int(spec.get("fusion_tier", GameData.fusion_tier_for_count(n))), 1, 4)
	f.form = str(spec.get("form", GameData.form_for_count(n)))
	f.scale = float(spec.get("scale", 1.22))
	f.skills = (spec.get("skills", ["fusion_strike"]) as Array).duplicate()
	f.aoe = int(spec.get("aoe", 0))
	f.mov = int(spec.get("mov", 4))
	f.rng = int(spec.get("rng", max_rng))
	f.terrain_access.clear()
	for tag: Variant in (spec.get("terrain_access", ["land"]) as Array):
		f.terrain_access.append(str(tag))
	f.flying = bool(spec.get("flying", all_fly))
	f.max_hp = int(round(float(sum_max) * float(spec.get("hp_mult", 1.25))))
	f.hp = maxi(1, int(round(float(f.max_hp) * avg_hp_ratio)))
	f.atk = int(round(float(sum_atk) * float(spec.get("atk_mult", 0.78))))
	f.def = int(round(float(sum_def) * float(spec.get("def_mult", 0.70))))
	f.max_en = sum_max_en
	# Fused EN is the sources' current EN summed, capped at fused max.
	f.en = mini(sum_en, f.max_en)
	if enemy:
		# Enemy leaves have no EN pool; give the fusion one so its
		# generated skills are usable by the AI, but start at half
		# pool (burst guardrail above): one big skill immediately,
		# the next only after EN regen gives the player a window.
		f.max_en = maxi(f.max_en, ENEMY_FUSION_EN_MAX)
		f.en = clampi(maxi(f.en, ENEMY_FUSION_EN_START), 0, f.max_en)
	if enemy:
		f.fuse_turns = 0
	else:
		f.fuse_turns = fusion_duration(n) + mini(fb, 2) + int(_tune("gameplay.fusion.duration_bonus", 0.0))
	# Per-battle CAS limits travel with the form: full-salvo ammo and the
	# cloak's first-strike crit must not reset by fusing or splitting.
	for src: BattleUnit in src_units:
		for skill_id: String in src.skill_uses:
			f.skill_uses[skill_id] = maxi(int(f.skill_uses.get(skill_id, 0)), int(src.skill_uses[skill_id]))
		f.first_strike_used = f.first_strike_used or src.first_strike_used
		f.overdrive_used = f.overdrive_used or src.overdrive_used
	if n == 2:
		var kept: Array = cas_entries.slice(0, CAS_MAX_SLOTS)
		for entry: Dictionary in kept:
			f.cas_loadout.append({"item_id": str(entry.item_id), "owner_id": str(entry.owner_id), "level": int(entry.get("level", 0))})
		var cas_levels_map: Dictionary = {}
		for entry2: Dictionary in kept:
			cas_levels_map[str(entry2.item_id)] = int(entry2.get("level", 0))
		BattleUnit.apply_cas_effects(f, f.cas_items(), cas_levels_map)
		if not enemy:
			# Total fuse_bonus from every source caps at +2 turns.
			f.fuse_turns += mini(f.fuse_bonus, maxi(0, 2 - mini(fb, 2)))
		if not kept.is_empty():
			event.emit("cas_inherited", {"uid": f.uid, "pos": f.pos, "side": f.side,
				"items": f.cas_items()})
			say(I18n.t("battle.cas_inherited", {"name": f.display_name, "items": _cas_item_names(f.cas_items())}))
		# Defensive: a pair can naturally carry at most 2 sets (one per
		# source); anything beyond the slot cap returns to inventory.
		for entry: Dictionary in cas_entries.slice(CAS_MAX_SLOTS):
			_record_cas_detached(str(entry.owner_id), str(entry.item_id), str(entry.side),
				leader.pos, _leaf_name(leaves, str(entry.owner_id), leader))
	else:
		for entry: Dictionary in cas_entries:
			_record_cas_detached(str(entry.owner_id), str(entry.item_id), str(entry.side),
				leader.pos, _leaf_name(leaves, str(entry.owner_id), leader))
	return f

func _leaf_name(leaves: Array, base_id: String, fallback: BattleUnit) -> String:
	for leaf: BattleUnit in leaves:
		if leaf.base_id == base_id:
			return leaf.display_name
	return fallback.display_name

func _fusion_event_data(f: BattleUnit, leaves: Array, enemy: bool) -> Dictionary:
	var parts: Array = []
	for l: BattleUnit in leaves:
		parts.append({"tex": l.tex, "pos": l.pos, "base_id": l.base_id, "element": l.element})
	return {"uid": f.uid, "pos": f.pos, "name": f.display_name, "count": leaves.size(),
		"ids": leaves.map(func(x: BattleUnit) -> String: return x.base_id),
		"parts": parts, "enemy": enemy, "fusion_art": f.fusion_art, "footprint": f.footprint}

func act_fuse(u: BattleUnit, partners: Array) -> bool:
	if not can_act(u):
		return false
	var valid := false
	var anchor := Vector2i(-999, -999)
	for opt: Dictionary in fusion_options(u):
		var ps: Array = opt.partners
		if ps.size() == partners.size():
			var same := true
			for p: Variant in partners:
				if not ps.has(p) or partners.count(p) != 1:
					same = false
			if same:
				valid = true
				anchor = opt.get("anchor", u.pos)
	if not valid or anchor.x == -999:
		# No legal landing footprint: fail without consuming the action,
		# the cooldown, or detaching any CAS.
		return false
	var leaves: Array = _leaves(u)
	for p: BattleUnit in partners:
		leaves.append_array(_leaves(p))
	var f := make_fused(leaves, u, false, [u] + partners)
	f.pos = anchor
	units.erase(u)
	for p: BattleUnit in partners:
		units.erase(p)
	units.append(f)
	_undo.erase(u.uid)
	f.fusion_credit_pending = true
	fusion_cooldown = fusion_cooldown_for(leaves.size())
	var key := GameData.fusion_key(leaves.map(func(x: BattleUnit) -> String: return x.base_id))
	discovered.fusion[key] = true
	event.emit("fuse", _fusion_event_data(f, leaves, false))
	say(I18n.t("battle.fusion_success", {"name": f.display_name}))
	_on_arrive(f)
	check_outcome()
	return true

func _free_tile_near(origin: Vector2i, taken: Array) -> Vector2i:
	for r in range(0, 6):
		for p: Vector2i in tiles_within(origin, r):
			if bool(terrain(p).block) or taken.has(p):
				continue
			var occ := unit_at(p)
			if occ == null:
				return p
	return origin

## Chebyshev ring distance from a cell to the fused unit's footprint:
## 0 = inside the body, 1 = the surrounding 3x3 (for a 1x1 fusion),
## then expanding square rings.
func _split_ring(p: Vector2i, body: Array) -> int:
	var best := 1_000_000
	for c: Vector2i in body:
		best = mini(best, maxi(absi(p.x - c.x), absi(p.y - c.y)))
	return best

## How many legal landing cells a leaf has inside the 3x3 around the
## fusion. Fewer options = more constrained (a land-only leaf over deep
## water), so split() places those parts first and lets flying / water
## parts take whatever remains instead of stealing the only shore cell.
func _split_options(leaf: BattleUnit, f: BattleUnit) -> int:
	var body := occupied_cells(f)
	var count := 0
	for y in range(rows.size()):
		for x in range(cols):
			var p := Vector2i(x, y)
			if _split_ring(p, body) <= 1 and unit_at(p) == null \
					and not bool(terrain(p).block) and can_traverse_terrain(leaf, p):
				count += 1
	return count

## Split placement for one leaf: the fused unit's own footprint cells
## first (a 2x2 colossus releases its parts inside its body), then the
## surrounding 3x3, then expanding rings until a legal cell exists.
## Legal = traversable for that leaf (land parts never land in deep
## water or other terrain they cannot enter; flying / water parts may)
## and not blocking terrain (nobody is released inside a ruin). Within
## a ring, hazard-free cells win. Only when no legal cell exists
## anywhere on the map does it fall back to any free non-blocking
## cell, then the anchor itself.
func _split_spot(leaf: BattleUnit, f: BattleUnit, taken: Array) -> Vector2i:
	var cells: Array = []
	for y in range(rows.size()):
		for x in range(cols):
			cells.append(Vector2i(x, y))
	var body := occupied_cells(f)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var ra := _split_ring(a, body)
		var rb := _split_ring(b, body)
		if ra != rb:
			return ra < rb
		var ha := 1 if terrain(a).has("hazard") else 0
		var hb := 1 if terrain(b).has("hazard") else 0
		if ha != hb:
			return ha < hb
		var da := 1_000_000
		var db := 1_000_000
		for c: Vector2i in body:
			da = mini(da, dist(a, c))
			db = mini(db, dist(b, c))
		if da != db:
			return da < db
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x)
	for pass_i in range(2):
		for p: Vector2i in cells:
			if taken.has(p) or unit_at(p) != null:
				continue
			if bool(terrain(p).block):
				continue
			if pass_i == 0 and not can_traverse_terrain(leaf, p):
				continue
			return p
	return f.pos

func split(f: BattleUnit, forced: bool, auto: bool = false) -> void:
	if not f.is_fused():
		return
	var carried_status: Dictionary = {}
	for k: String in ["burn", "stun", "freeze", "weak", "blind", "silence", "slow", "armor_break", "overheat"]:
		if f.has_status(k):
			carried_status[k] = int(f.status[k])
	var was_controlled := f.has_status("stun") or f.has_status("freeze") or f.has_status("overheat")
	if f.side == "player":
		# Global cooldown: splitting one of two fusions starts it, but
		# never shortens a longer cooldown already running.
		fusion_cooldown = maxi(fusion_cooldown, fusion_cooldown_for(f.part_count()))
	# Per-battle CAS limits spent in fused form stay spent on the leaves.
	for leaf: BattleUnit in f.parts:
		for skill_id: String in f.skill_uses:
			leaf.skill_uses[skill_id] = maxi(int(leaf.skill_uses.get(skill_id, 0)), int(f.skill_uses[skill_id]))
		leaf.first_strike_used = leaf.first_strike_used or f.first_strike_used
		leaf.overdrive_used = leaf.overdrive_used or f.overdrive_used
	# Inherited CAS returns to its original owner; if that owner is not
	# among the restored parts, is down, or already carries a set, the
	# set goes back to inventory instead of being lost or duplicated.
	for entry: Dictionary in f.cas_loadout:
		var owner: BattleUnit = null
		for leaf: BattleUnit in f.parts:
			if leaf.base_id == str(entry.owner_id):
				owner = leaf
		if owner != null and owner.alive and str(owner.equip.get("armor_set", "")) == "":
			_restore_cas_to_leaf(owner, str(entry.item_id))
		else:
			_record_cas_detached(str(entry.owner_id), str(entry.item_id), f.side, f.pos,
				owner.display_name if owner != null else f.display_name)
	f.cas_loadout.clear()
	var ratio := 1.0 if f.max_hp <= 0 else clampf(float(f.hp) / float(f.max_hp), 0.0, 1.0)
	units.erase(f)
	# Assign landing cells most-constrained part first (CAS is already
	# restored above, so a part that regained flight counts as flying):
	# a land-only part claims the shore cell inside the 3x3 before a
	# flying / water part that could legally stay over deep water.
	# Manual split, timeout expiry and forced split all come through
	# here, so every path places parts by the same rule.
	var order: Array = f.parts.duplicate()
	order.sort_custom(func(a: BattleUnit, b: BattleUnit) -> bool:
		var oa := _split_options(a, f)
		var ob := _split_options(b, f)
		if oa != ob:
			return oa < ob
		return f.parts.find(a) < f.parts.find(b))
	var taken: Array = []
	var spot_of: Dictionary = {}
	var body := occupied_cells(f)
	for l: BattleUnit in order:
		var spot := _split_spot(l, f, taken)
		taken.append(spot)
		spot_of[l] = spot
	var en_share := int(floor(float(f.en) / float(f.parts.size())))
	var strains: Array = []
	var idx := 0
	for l: BattleUnit in f.parts:
		l.alive = true
		l.pos = spot_of[l]
		if forced:
			l.hp = 1
			l.status["stun"] = 1
		else:
			l.hp = maxi(1, int(round(float(l.max_hp) * minf(1.0, ratio))))
			# Landing outside the surrounding 3x3 (no legal cell inside
			# it) strains the part: 10% max HP, never lethal. Forced
			# split already leaves parts at 1 HP, so no extra strain.
			if _split_ring(l.pos, body) > 1:
				var strain := split_strain_damage(l.max_hp, l.hp)
				if strain > 0:
					l.hp -= strain
					if l.side == "player" and not l.protected_ally:
						stats.damage_taken = int(stats.damage_taken) + strain
					strains.append({"uid": l.uid, "pos": l.pos, "amount": strain, "side": l.side, "name": l.display_name})
		l.en = mini(l.max_en, en_share + (1 if idx == 0 else 0))
		for k2: String in carried_status:
			l.status[k2] = maxi(int(l.status.get(k2, 0)), int(carried_status[k2]))
		l.acted = f.acted or forced or not auto
		l.moved = l.acted
		if auto and f.side == "player" and not was_controlled:
			l.acted = false
			l.moved = false
		units.append(l)
		idx += 1
	f.alive = false
	# Snapshot the fused form so the view can stage the HP-zero explosion
	# (forced split) before the released parts appear; manual/auto splits
	# carry the same data but play the plain separation ring instead.
	var part_uids: Array = []
	for leaf2: BattleUnit in f.parts:
		part_uids.append(leaf2.uid)
	event.emit("split", {"pos": f.pos, "forced": forced, "name": f.display_name, "strains": strains,
		"uid": f.uid, "side": f.side, "tex": f.tex, "scale": f.scale, "tint": f.tint,
		"fusion_art": f.fusion_art, "fusion_tier": f.fusion_tier, "footprint": f.footprint,
		"boss": f.boss, "part_uids": part_uids})
	for st: Dictionary in strains:
		say(I18n.t("battle.fusion_split_strain", {"name": str(st.name), "amount": int(st.amount)}))
	if forced:
		say(I18n.t("battle.fusion_broken", {"name": f.display_name}))

func act_split(f: BattleUnit) -> bool:
	if not can_act(f) or not f.is_fused():
		return false
	split(f, false, false)
	return true

# ---- awaken / crystal -----------------------------------------------------------
func can_awaken(u: BattleUnit) -> bool:
	return has_feature("awaken") and can_act(u) and not u.is_fused() and u.soul != "" and not u.has_status("awake") \
		and u.en >= 2 and not silenced(u)

func act_awaken(u: BattleUnit) -> bool:
	if not can_awaken(u):
		return false
	u.en -= 2
	u.status["awake"] = 3
	event.emit("awaken", {"uid": u.uid, "pos": u.pos, "soul": u.soul})
	say(I18n.t("battle.soul_released", {"name": u.display_name, "soul": GameData.item_name(u.soul)}))
	return true

func can_infuse(u: BattleUnit) -> bool:
	return has_feature("terrain") and can_act(u) and crystals >= 2

func act_infuse(u: BattleUnit) -> bool:
	if not can_infuse(u):
		return false
	crystals -= 2
	u.atk += 4 * u.part_count()
	heal(u, int(ceil(float(u.max_hp) * 0.3)))
	u.acted = true
	u.moved = true
	event.emit("infuse", {"uid": u.uid, "pos": u.pos})
	say(I18n.t("battle.crystal_infused", {"name": u.display_name}))
	return true

# ----------------------------------------------------------------------------
# Enemy fusion
# ----------------------------------------------------------------------------
func plan_enemy_fusion() -> void:
	if not has_feature("enemy_fusion") or outcome != "":
		return
	var fused_count := 0
	for u: BattleUnit in side_units("enemy"):
		if u.fusing_with != 0:
			return
		if u.is_fused():
			fused_count += 1
	if fused_count >= int(GameData.alert_rule(alert_level).enemy_fusion_cap):
		return
	var list: Array = []
	for u: BattleUnit in side_units("enemy"):
		if not u.boss and not u.structure and u.cas_loadout.is_empty() and not u.is_fused() and u.hp_ratio() > 0.4 and not u.has_status("stun") and not u.has_status("freeze") and not silenced(u):
			list.append(u)
	for i in range(list.size()):
		for j in range(i + 1, list.size()):
			var a: BattleUnit = list[i]
			var b: BattleUnit = list[j]
			if unit_dist(a, b) == 1 and GameData.enemy_fusion_defined([a.base_id, b.base_id]) and fusion_anchor([a, b], a, [a, b], true).x != -999:
				a.fusing_with = b.uid
				b.fusing_with = a.uid
				a.fusing_turns = 1
				b.fusing_turns = 1
				event.emit("fusing", {"a": a.pos, "b": b.pos})
				say(I18n.t("battle.fusion_warning", {"a": a.display_name, "b": b.display_name}))
				return

func resolve_enemy_fusions() -> void:
	var done: Dictionary = {}
	for u: BattleUnit in side_units("enemy"):
		if u.fusing_with == 0 or done.has(u.uid):
			continue
		var p := get_unit(u.fusing_with)
		done[u.uid] = true
		if p == null or not p.alive or u.has_status("stun") or p.has_status("stun") or u.has_status("freeze") or p.has_status("freeze") or silenced(u) or silenced(p) or unit_dist(u, p) != 1:
			u.fusing_with = 0
			u.fusing_turns = 0
			if p != null:
				p.fusing_with = 0
				p.fusing_turns = 0
				done[p.uid] = true
			event.emit("fuse_interrupted", {"pos": u.pos})
			say(I18n.t("battle.enemy_fusion_interrupted"))
			continue
		done[p.uid] = true
		var anchor := fusion_anchor([u, p], u, [u, p], true)
		u.fusing_with = 0
		p.fusing_with = 0
		if anchor.x == -999:
			event.emit("fuse_interrupted", {"pos": u.pos})
			say(I18n.t("battle.enemy_fusion_interrupted"))
			continue
		var f := make_fused([u, p], u, true, [u, p])
		f.pos = anchor
		units.erase(u)
		units.erase(p)
		units.append(f)
		event.emit("fuse", _fusion_event_data(f, [u, p], true))
		say(I18n.t("battle.enemy_fusion_done", {"name": f.display_name}))

# ----------------------------------------------------------------------------
# Enemy AI
# ----------------------------------------------------------------------------
func _cost_field(sources: Array, u: BattleUnit) -> Dictionary:
	var best: Dictionary = {}
	var open: Array = []
	for s: Vector2i in sources:
		best[s] = 0
		open.append(s)
	while not open.is_empty():
		var bi := 0
		for i in range(open.size()):
			if int(best[open[i]]) < int(best[open[bi]]):
				bi = i
		var cur: Vector2i = open[bi]
		open.remove_at(bi)
		for d: Vector2i in DIRS:
			var n := cur + d
			if not in_bounds(n):
				continue
			if not _footprint_passable(u, n):
				continue
			var nd := int(best[cur]) + move_cost(u, n)
			if not best.has(n) or nd < int(best[n]):
				best[n] = nd
				if not open.has(n):
					open.append(n)
	return best

func _tile_danger(u: BattleUnit, p: Vector2i) -> float:
	var danger := 0.0
	for cell: Vector2i in occupied_cells(u, p):
		var t := terrain(cell)
		if t.has("hazard") and not u.flying and u.element != "fire":
			danger = maxf(danger, 12.0)
		var cell_danger := 0.0
		for z: Dictionary in zones_at(cell):
			if zone_hostile_to(z, u.side):
				var zd: Dictionary = GameData.ZONES.get(str(z.type), {})
				cell_danger += float(zd.get("dmg", 0)) + (4.0 if zd.has("status") else 0.0)
		danger = maxf(danger, cell_danger)
	return danger

func _ai_act(u: BattleUnit) -> void:
	# Tutorial turn 1 (Chen 2026-12-29): enemies advance toward the
	# player line but stop outside their own attack range and never
	# attack, so the beginner's first enemy phase cannot hit anyone
	# before they have learned to read the orange/red danger zone.
	if tutorial_active and turn == 1:
		var players0 := side_units("player")
		var sources0: Array = []
		for t0: BattleUnit in players0:
			for cell0: Vector2i in occupied_cells(t0):
				sources0.append(cell0)
		var field0 := _cost_field(sources0, u)
		var goal0 := u.pos
		var goal_cost0 := 1.0e9
		for p0: Vector2i in reachable(u):
			var safe := true
			for t1: BattleUnit in players0:
				if footprint_dist(u.footprint, p0, t1.footprint, t1.pos) <= eff_rng(u):
					safe = false
					break
			if not safe:
				continue
			var c0: float = float(field0.get(p0, 999))
			if c0 < goal_cost0:
				goal_cost0 = c0
				goal0 = p0
		if goal0 != u.pos:
			_move_unit(u, goal0)
		u.acted = true
		u.moved = true
		return
	# Enemy fusions / CAS boss fire their skills when a target is in range
	# (shaped or not); a failed cast falls through to move/attack.
	for sid: Variant in skill_list(u):
		var info := skill_info(u, str(sid))
		if str(info.get("kind", "attack")) != "attack" or not can_use_skill(u, str(sid)):
			continue
		if bool(info.get("full_en", false)) and u.en < u.max_en:
			continue
		var tgts := skill_targets(u, str(sid))
		var best_tgt: BattleUnit = null
		var best_tgt_score := -1.0e9
		for t0: BattleUnit in tgts:
			if t0.side == u.side:
				continue
			var tscore := float(calc_damage(u, t0, float(info.get("pow", 1.0)), str(info.get("element", u.element)), true))
			if t0.protected_ally:
				# Same anti-focus rule as basic attacks, plus splash check.
				tscore -= 60.0 + float(protected_focus_count) * 30.0
			if int(info.get("splash", 0)) > 0:
				for t1: BattleUnit in side_units("player"):
					if t1.protected_ally and unit_dist(t0, t1) <= int(info.splash):
						tscore -= 60.0
			if tscore > best_tgt_score:
				best_tgt_score = tscore
				best_tgt = t0
		if best_tgt != null:
			if best_tgt.protected_ally:
				protected_focus_count += 1
			if act_skill(u, str(sid), best_tgt):
				return
	var reach := reachable(u)
	var best_score := -1.0e9
	var best_tile := u.pos
	var best_target: BattleUnit = null
	var players := side_units("player")
	var rng_value := eff_rng(u)
	for p: Vector2i in reach:
		var danger := _tile_danger(u, p)
		for t: BattleUnit in players:
			var d := footprint_dist(u.footprint, p, t.footprint, t.pos)
			if d < 1 or d > rng_value:
				continue
			var dmg := calc_damage(u, t, 1.0, u.element)
			var score := float(dmg) + (1.0 - t.hp_ratio()) * (45.0 if alert_level >= 2 else 25.0) - danger * 1.5
			if alert_level >= 2 and (t.skills.has("heal_wave") or t.skills.has("blessing")):
				score += 18.0
			if t.protected_ally:
				# No alert focus bonus on the trapped ally: she cannot move
				# or defend herself, so alert AI pressures the rescue squad
				# instead. Each prior attacker this phase further
				# discourages focus fire (farmability cap, Chen audit).
				score -= 16.0 if alert_level >= 2 else (8.0 if alert_level == 1 else 0.0)
				score -= float(protected_focus_count) * 30.0
			if dmg >= t.hp:
				score += 60.0
			if rng_value > 1 and d == rng_value:
				score += 4.0
			if t.is_fused():
				score += 8.0
			if goal == "occupy_only":
				for cell2: Vector2i in occupied_cells(t):
					if str(terrain(cell2).id) == "base":
						score += 55.0
						break
			if score > best_score:
				best_score = score
				best_tile = p
				best_target = t
	if best_target != null:
		if best_target.protected_ally:
			protected_focus_count += 1
		if best_tile != u.pos:
			_move_unit(u, best_tile)
		event.emit("attack", {"uid": u.uid, "from": u.pos, "to": best_target.pos, "unit_id": u.base_id, "element": u.element, "side": u.side, "fused": u.is_fused()})
		var pos := best_target.pos
		if not _evaded(u, best_target):
			apply_damage(u, best_target, int(round(float(calc_damage(u, best_target, 1.0, u.element)) * _crit_mult(u))))
		if u.aoe > 0:
			_splash(u, pos, u.aoe, 0.65, u.element, best_target)
		_attack_effects(u, best_target)
		for _i in range(maxi(0, u.chase_strikes - 1)):
			if best_target.alive and outcome == "" and rngen.randf() < chase_chance():
				say(I18n.t("battle.chase_strike", {"name": u.display_name}))
				event.emit("attack", {"uid": u.uid, "from": u.pos, "to": best_target.pos, "unit_id": u.base_id, "element": u.element, "side": u.side, "fused": u.is_fused()})
				if not _evaded(u, best_target):
					apply_damage(u, best_target, int(round(float(calc_damage(u, best_target, 0.65, u.element)))))
		u.acted = true
		u.moved = true
		return
	# No target reachable: advance toward the nearest player along terrain cost.
	var sources: Array = []
	for t2: BattleUnit in players:
		for cell: Vector2i in occupied_cells(t2):
			sources.append(cell)
	var field := _cost_field(sources, u)
	var goal_tile := u.pos
	var goal_cost := 1.0e9
	for p2: Vector2i in reach:
		var c: float = float(field.get(p2, 999)) + _tile_danger(u, p2) * 0.5
		if c < goal_cost:
			goal_cost = c
			goal_tile = p2
	if goal_tile != u.pos:
		_move_unit(u, goal_tile)
	u.acted = true
	u.moved = true
