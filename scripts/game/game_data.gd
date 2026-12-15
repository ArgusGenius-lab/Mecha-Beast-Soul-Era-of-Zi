class_name GameData
extends RefCounted
## Static design data for the beast-mecha fusion tactics game: units, elements,
## equipment, crafting recipes, fusion recipes and element reactions.

const TILE := 64
const COLS := 12
const ROWS := 9

# --------------------------------------------------------------------------
# Elements
# --------------------------------------------------------------------------
const ELEMENT_ORDER: Array[String] = ["fire", "water", "wind", "thunder", "earth", "light"]
const ELEMENTS := {
	"fire": {"name": "火", "color": Color("ff6a2b")},
	"water": {"name": "水", "color": Color("3aa0ff")},
	"wind": {"name": "風", "color": Color("57e0a0")},
	"thunder": {"name": "雷", "color": Color("ffd93b")},
	"earth": {"name": "地", "color": Color("c9954f")},
	"light": {"name": "光", "color": Color("f2ecff")},
}
# attacker element -> element it is strong against
const ELEMENT_BEATS := {"fire": "wind", "wind": "earth", "earth": "thunder", "thunder": "water", "water": "fire"}

static func element_mult(attacker: String, defender: String) -> float:
	if ELEMENT_BEATS.get(attacker, "") == defender:
		return 1.25
	if ELEMENT_BEATS.get(defender, "") == attacker:
		return 0.8
	return 1.0

static func element_name(id: String) -> String:
	var fallback := str((ELEMENTS.get(id, {}) as Dictionary).get("name", "?"))
	return I18n.t("element." + id) if I18n.has_key("element." + id) else fallback

static func element_color(id: String) -> Color:
	return (ELEMENTS.get(id, {"color": Color.WHITE}) as Dictionary).get("color", Color.WHITE)

static func pair_key(a: String, b: String) -> String:
	var ia: int = ELEMENT_ORDER.find(a)
	var ib: int = ELEMENT_ORDER.find(b)
	return "%s+%s" % [a, b] if ia <= ib else "%s+%s" % [b, a]

# --------------------------------------------------------------------------
# Units
# --------------------------------------------------------------------------
const PLAYER_ORDER: Array[String] = ["tiger", "wolf", "eagle", "rhino", "turtle", "fox"]

const UNITS := {
	"tiger": {"name": "烈虎", "element": "fire", "role": "突擊型", "hp": 100, "atk": 30, "def": 12, "mov": 4, "rng": 1, "en": 5,
		"flying": false, "terrain_access": ["land"], "tex": "u_tiger", "skills": ["flame_claw"], "desc": "以灼熱利爪撕裂敵陣的近戰主力,無法通過水域。"},
	"wolf": {"name": "疾風狼", "element": "wind", "role": "機動型", "hp": 80, "atk": 26, "def": 9, "mov": 6, "rng": 1, "en": 5,
		"flying": false, "terrain_access": ["land"], "tex": "u_wolf", "skills": ["gale_slash"], "desc": "移動力最高,擅長連斬與繞後。"},
	"eagle": {"name": "蒼雷鷹", "element": "thunder", "role": "空戰型", "hp": 70, "atk": 24, "def": 8, "mov": 5, "rng": 2, "en": 5,
		"flying": true, "terrain_access": ["all"], "tex": "u_eagle", "skills": ["thunder_dive"], "desc": "飛行單位,可在任何地形格移動並遠距離雷擊。"},
		"rhino": {"name": "鐵犀", "element": "earth", "role": "重裝型", "hp": 150, "atk": 26, "def": 22, "mov": 3, "rng": 1, "en": 4,
			"flying": false, "terrain_access": ["land"], "tex": "u_rhino", "skills": ["quake_ram"], "desc": "裝甲極厚的前線盾牌,衝撞造成震盪。"},
	"turtle": {"name": "玄龜", "element": "water", "role": "支援型", "hp": 120, "atk": 18, "def": 18, "mov": 3, "rng": 2, "en": 6,
		"flying": false, "terrain_access": ["land", "water"], "tex": "u_turtle", "skills": ["tide_cannon", "heal_wave"], "desc": "可穿越水域,背負水炮與修復裝置的後勤要塞。"},
	"fox": {"name": "幻狐", "element": "light", "role": "干擾型", "hp": 75, "atk": 20, "def": 10, "mov": 5, "rng": 2, "en": 6,
		"flying": false, "terrain_access": ["land"], "tex": "u_fox", "skills": ["dazzle", "blessing"], "desc": "以幻光削弱敵人並強化友軍。"},
	# --- enemies ---
	"hyena": {"name": "暗影鬣狗", "element": "wind", "role": "敵・突擊", "hp": 70, "atk": 24, "def": 8, "mov": 5, "rng": 1, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "e_hyena", "skills": [], "desc": ""},
	"scorpion": {"name": "劇毒蠍", "element": "earth", "role": "敵・砲擊", "hp": 62, "atk": 28, "def": 8, "mov": 3, "rng": 3, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "e_scorpion", "skills": [], "desc": ""},
	"bear": {"name": "暴走熊", "element": "fire", "role": "敵・重裝", "hp": 160, "atk": 28, "def": 20, "mov": 3, "rng": 1, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "e_bear", "skills": [], "desc": ""},
	"croc": {"name": "沼澤鱷", "element": "water", "role": "敵・突擊", "hp": 120, "atk": 26, "def": 16, "mov": 4, "rng": 1, "en": 0,
		"flying": false, "terrain_access": ["land", "water"], "tex": "e_croc", "skills": [], "desc": ""},
	"boss_croc": {"name": "鋼牙鱷王", "element": "water", "role": "首領", "hp": 340, "atk": 34, "def": 22, "mov": 3, "rng": 1, "en": 0,
		"flying": false, "terrain_access": ["land", "water"], "footprint": [2, 2], "tex": "e_croc", "skills": [], "boss": true, "aoe": 1, "scale": 1.35, "tint": Color("9fffe0"),
		"desc": ""},
	"boss_bear": {"name": "暴君熊皇", "element": "fire", "role": "首領", "hp": 520, "atk": 38, "def": 26, "mov": 3, "rng": 2, "en": 0,
		"flying": false, "terrain_access": ["land"], "footprint": [2, 2], "tex": "e_bear", "skills": [], "boss": true, "aoe": 1, "scale": 1.45, "tint": Color("d9a0ff"),
		"desc": ""},
	}

# Fusion units are independent units; source units are retained only for restoration.
const FUSIONS := {
		"tiger+wolf": {"name": "雙牙獵王", "element": "fire", "tex": "fusion_twinfang_king", "art": "fusion_twinfang_king", "footprint": [1, 1], "scale": 1.25, "hp_mult": 1.32, "atk_mult": 1.28, "def_mult": 1.22, "mov": 5, "rng": 2, "terrain_access": ["land", "water"], "skills": ["twinfang_overdrive", "fusion_strike"], "aoe": 1},
	}

static func fusion_def(ids: Array) -> Dictionary:
	return FUSIONS.get(fusion_key(ids), {})

## Every fusion is a brand-new unit with its own spec: dedicated skill set,
## fresh stats and mobility. Explicit FUSIONS entries win; all other
## combinations (pair/triple/quad, player or enemy) get a generated spec
## derived from the source units so no fusion is a mere stat buff.
static func fusion_spec(ids: Array, enemy: bool = false) -> Dictionary:
	var key := fusion_key(ids)
	if not enemy and FUSIONS.has(key):
		return (FUSIONS[key] as Dictionary).duplicate()
	var n := clampi(ids.size(), 2, 4)
	var canon := canon_sort(ids)
	var first: Dictionary = unit_def(str(canon[0]))
	var mov_sum := 0
	var rng_max := 1
	var access: Array = []
	var flying := false
	for id: Variant in ids:
		var d := unit_def(str(id))
		mov_sum += int(d.get("mov", 3))
		rng_max = maxi(rng_max, int(d.get("rng", 1)))
		flying = flying or bool(d.get("flying", false))
		for tag: Variant in (d.get("terrain_access", ["land"]) as Array):
			if not access.has(str(tag)):
				access.append(str(tag))
	if flying and not access.has("all"):
		access.append("all")
	var avg_mov := float(mov_sum) / float(maxi(1, ids.size()))
	var mov := clampi(int(round(avg_mov)) + (1 if n == 2 else 0), 4, 6)
	if n == 3:
		mov = clampi(mov, 4, 5)
	elif n >= 4:
		mov = 4
	var skill_id := "fusion_core_burst" if n == 2 else ("colossus_slam" if n == 3 else "beast_god_judgment")
	return {
		"name": fusion_name(ids, enemy),
		"element": str(first.get("element", "fire")),
		"tex": str(first.get("tex", "")),
		"art": "fusion_emblem",
		"footprint": [1, 1],
		"scale": 1.22 if n == 2 else (1.38 if n == 3 else 1.55),
		"hp_mult": 1.25 if n == 2 else (1.35 if n == 3 else 1.45),
		"atk_mult": (0.72 if enemy else 0.78) if n == 2 else (0.68 if n == 3 else 0.60),
		"def_mult": (0.62 if enemy else 0.70) if n == 2 else (0.65 if n == 3 else 0.60),
		"mov": mov,
		"rng": rng_max + 1,
		"terrain_access": access,
		"flying": flying,
		"skills": [skill_id, "fusion_strike"],
		"aoe": 0 if n == 2 else 1,
	}

static func unit_def(id: String) -> Dictionary:
	return UNITS.get(id, {})

static func unit_name(id: String) -> String:
	var fallback := str(unit_def(id).get("name", id))
	return I18n.t("unit." + id) if I18n.has_key("unit." + id) else fallback

static func unit_role(id: String) -> String:
	var d := unit_def(id)
	var key := "unit." + id + ".role"
	return I18n.t(key) if I18n.has_key(key) else str(d.get("role", ""))

static func unit_desc(id: String) -> String:
	var d := unit_def(id)
	var key := "unit." + id + ".desc"
	return I18n.t(key) if I18n.has_key(key) else str(d.get("desc", ""))

# --------------------------------------------------------------------------
# Skills
# --------------------------------------------------------------------------
const SKILLS := {
	"fusion_core_burst": {"name": "雙核爆裂", "element": "light", "cost": 3, "rng": 2, "pow": 1.7, "kind": "attack", "zone": true,
		"desc": "雙機合體專屬技,雙核心同時爆發並在目標格留下元素。"},
	"colossus_slam": {"name": "巨像崩擊", "element": "earth", "cost": 3, "rng": 2, "pow": 1.6, "kind": "attack", "stun": true, "zone": true,
		"desc": "三機巨像專屬技,以壓倒性質量崩擊目標並使其暈眩。"},
	"beast_god_judgment": {"name": "獸神裁決", "element": "light", "cost": 4, "rng": 3, "pow": 2.0, "kind": "attack", "stun": true, "zone": true,
		"desc": "四機獸神專屬技,四象之力匯聚的裁決一擊。"},
	"twinfang_overdrive": {"name": "雙牙裂界", "element": "fire", "cost": 3, "rng": 2, "pow": 1.85, "kind": "attack", "stun": true, "zone": true,
		"desc": "雙牙獵王的專屬必殺,以雙核心撕裂目標並使其暈眩。"},
	"flame_claw": {"name": "烈焰爪擊", "element": "fire", "cost": 2, "rng": 1, "pow": 1.5, "kind": "attack", "zone": true,
		"desc": "強力的火焰一擊,並在目標格留下火焰元素。"},
	"gale_slash": {"name": "疾風連斬", "element": "wind", "cost": 2, "rng": 1, "pow": 0.85, "hits": 2, "kind": "attack", "zone": true,
		"desc": "連續斬擊兩次,並留下風元素。"},
	"thunder_dive": {"name": "雷霆俯衝", "element": "thunder", "cost": 2, "rng": 3, "pow": 1.3, "kind": "attack", "zone": true,
		"desc": "遠距離雷擊,並留下雷元素。"},
	"quake_ram": {"name": "地裂衝撞", "element": "earth", "cost": 2, "rng": 1, "pow": 1.35, "kind": "attack", "zone": true, "stun": true,
		"desc": "震盪敵人使其暈眩一回合,並留下地元素。"},
	"tide_cannon": {"name": "潮汐水炮", "element": "water", "cost": 2, "rng": 3, "pow": 1.1, "kind": "attack", "zone": true,
		"desc": "遠距離水炮,並留下水元素。"},
	"heal_wave": {"name": "修復波", "element": "water", "cost": 2, "rng": 2, "pow": 0.0, "kind": "heal", "heal": 0.35,
		"desc": "回復友軍 35% 最大耐久並解除異常。"},
	"dazzle": {"name": "幻光迷霧", "element": "light", "cost": 2, "rng": 3, "pow": 0.6, "kind": "attack", "status": "weak", "turns": 2,
		"desc": "造成傷害並使目標攻擊力下降兩回合。"},
	"blessing": {"name": "光之加護", "element": "light", "cost": 2, "rng": 3, "pow": 0.0, "kind": "buff", "status": "power", "turns": 2,
		"desc": "友軍攻擊力提升 30%,持續兩回合。"},
}

static func skill_def(id: String) -> Dictionary:
	return SKILLS.get(id, {})

static func skill_name(id: String) -> String:
	var fallback := str(skill_def(id).get("name", id))
	return I18n.t("skill." + id) if I18n.has_key("skill." + id) else fallback

static func skill_desc(id: String) -> String:
	var key := "skill." + id + ".desc"
	return I18n.t(key) if I18n.has_key(key) else str(skill_def(id).get("desc", ""))

static func terrain_name(terrain: Dictionary) -> String:
	var id := str(terrain.get("id", ""))
	var fallback := str(terrain.get("name", id))
	return I18n.t("terrain." + id) if I18n.has_key("terrain." + id) else fallback

# --------------------------------------------------------------------------
# Equipment & materials
# --------------------------------------------------------------------------
const MATERIALS := {
	"alloy": {"name": "合金", "desc": "基礎金屬材料。", "color": Color("b8c4d8")},
	"crystal": {"name": "晶石", "desc": "蘊含能量的藍色晶體。", "color": Color("52d6ff")},
	"cell": {"name": "能源核", "desc": "高密度能量電池。", "color": Color("d6ff4a")},
	"shard": {"name": "獸魂碎片", "desc": "從首領機體取得的稀有碎片。", "color": Color("d46bff")},
}

# slot: weapon / armor / module
const EQUIP := {
	"claw": {"name": "利爪刃", "slot": "weapon", "tier": 1, "stats": {"atk": 5}, "glyph": "claw", "color": Color("c8d4e8"), "desc": "攻擊力 +5"},
	"cannon": {"name": "電磁炮", "slot": "weapon", "tier": 1, "stats": {"atk": 3, "rng": 1}, "glyph": "cannon", "color": Color("66b6ff"), "desc": "攻擊力 +3,射程 +1"},
	"flame_fang": {"name": "烈焰牙", "slot": "weapon", "tier": 2, "stats": {"atk": 9}, "set": "flare", "glyph": "claw", "color": Color("ff7a33"), "desc": "攻擊力 +9"},
	"thunder_cannon": {"name": "雷鳴炮", "slot": "weapon", "tier": 2, "stats": {"atk": 7, "rng": 1}, "set": "storm", "glyph": "cannon", "color": Color("ffd93b"), "desc": "攻擊力 +7,射程 +1"},
	"dragon_fang": {"name": "破天龍牙", "slot": "weapon", "tier": 3, "stats": {"atk": 15}, "set": "dragon", "glyph": "fang", "color": Color("ffcc33"), "desc": "攻擊力 +15"},
	"plate": {"name": "鋼甲", "slot": "armor", "tier": 1, "stats": {"def": 4, "hp": 12}, "glyph": "plate", "color": Color("9aa7bd"), "desc": "防禦 +4,耐久 +12"},
	"crystal_shield": {"name": "晶盾", "slot": "armor", "tier": 1, "stats": {"def": 3, "hp": 8}, "glyph": "shield", "color": Color("52d6ff"), "desc": "防禦 +3,耐久 +8"},
	"lava_armor": {"name": "熔岩甲", "slot": "armor", "tier": 2, "stats": {"def": 8, "hp": 20}, "set": "flare", "glyph": "plate", "color": Color("ff6a2b"), "desc": "防禦 +8,耐久 +20"},
	"arrester": {"name": "避雷盾", "slot": "armor", "tier": 2, "stats": {"def": 8, "hp": 18}, "set": "storm", "glyph": "shield", "color": Color("ffe45c"), "desc": "防禦 +8,耐久 +18"},
	"dragon_scale": {"name": "龍鱗甲", "slot": "armor", "tier": 3, "stats": {"def": 13, "hp": 40}, "set": "dragon", "glyph": "scale", "color": Color("3de08a"), "desc": "防禦 +13,耐久 +40"},
	"thruster": {"name": "推進器", "slot": "module", "tier": 1, "stats": {"mov": 1}, "glyph": "thruster", "color": Color("ff9d3b"), "desc": "移動力 +1"},
	"sensor": {"name": "感應器", "slot": "module", "tier": 1, "stats": {"en": 2}, "glyph": "sensor", "color": Color("46e0ff"), "desc": "最大能量 +2"},
	"repair": {"name": "修復模組", "slot": "module", "tier": 1, "stats": {"regen": 8}, "glyph": "repair", "color": Color("5be38a"), "desc": "每回合回復 8% 耐久"},
	"blast_core": {"name": "爆燃核心", "slot": "module", "tier": 2, "stats": {"skill_pow": 25}, "set": "flare", "glyph": "core", "color": Color("ff5a2b"), "desc": "技能威力 +25%"},
	"arc_core": {"name": "電弧核心", "slot": "module", "tier": 2, "stats": {"skill_pow": 15, "mov": 1}, "set": "storm", "glyph": "core", "color": Color("ffe033"), "desc": "技能威力 +15%,移動力 +1"},
	"reactor": {"name": "融合反應爐", "slot": "module", "tier": 3, "stats": {"fuse_bonus": 2, "atk": 4, "def": 3}, "set": "dragon", "glyph": "reactor", "color": Color("ff4fd8"), "desc": "合體持續 +2 回合,攻擊 +4,防禦 +3"},
}

const SETS := {
	"flare": {"name": "烈焰", "bonus": "全裝合體【烈焰共鳴】:攻擊力 +15%,攻擊使敵人灼燒。", "color": Color("ff6a2b")},
	"storm": {"name": "雷霆", "bonus": "全裝合體【雷霆共鳴】:移動力 +1,攻擊使敵人減速。", "color": Color("ffd93b")},
	"dragon": {"name": "龍皇", "bonus": "全裝合體【龍皇共鳴】:全能力 +12%,合體持續 +1 回合。", "color": Color("3de08a")},
}

static func set_name(id: String) -> String:
	var d: Dictionary = SETS.get(id, {})
	var key := "set." + id
	if I18n.has_key(key):
		var value := I18n.t(key)
		if value != "" and value != "<null>":
			return value
	return str(d.get("name", id))

static func set_bonus(id: String, fallback: String = "") -> String:
	var key := "set." + id + ".bonus"
	return I18n.t(key) if I18n.has_key(key) else (str(SETS.get(id, {}).get("bonus", fallback)))

const SLOT_NAMES := {"weapon": "武裝", "armor": "裝甲", "module": "模組"}
const SLOTS: Array[String] = ["weapon", "armor", "module"]

static func slot_name(id: String) -> String:
	var key := "slot." + id
	return I18n.t(key) if I18n.has_key(key) else str(SLOT_NAMES.get(id, id))

# --------------------------------------------------------------------------
# Soul stones
# --------------------------------------------------------------------------
const SOULS := {
	"dragon_soul": {"name": "龍魂", "element": "fire", "stats": {"atk": 6, "hp": 20}, "color": Color("ff5a3b"),
		"awake": {"atk": 1.4, "mov": 1}, "desc": "炎龍之魂。融合後攻擊 +6、耐久 +20,可解放為炎龍形態。"},
	"phoenix_soul": {"name": "鳳魂", "element": "wind", "stats": {"mov": 1, "atk": 4}, "color": Color("57e0a0"),
		"awake": {"atk": 1.3, "mov": 2}, "desc": "鳳凰之魂。融合後移動 +1、攻擊 +4,解放後極速飛翔。"},
	"qilin_soul": {"name": "麒麟魂", "element": "earth", "stats": {"def": 8, "hp": 30}, "color": Color("e6b34a"),
		"awake": {"atk": 1.25, "def": 1.5}, "desc": "麒麟之魂。融合後防禦 +8、耐久 +30,解放後如山堅固。"},
	"tortoise_soul": {"name": "玄武魂", "element": "water", "stats": {"def": 6, "regen": 6}, "color": Color("4aa8ff"),
		"awake": {"atk": 1.25, "def": 1.4}, "desc": "玄武之魂。融合後防禦 +6、每回合回復 6%,解放後水幕守護。"},
	"yellow_dragon_soul": {"name": "黃龍魂", "element": "earth", "stats": {"atk": 10, "def": 8, "hp": 40}, "color": Color("ffd24a"),
		"awake": {"atk": 1.6, "def": 1.3, "mov": 1}, "desc": "龍與麒麟的融合魂石。大幅強化全能力。"},
	"taiji_soul": {"name": "太極魂", "element": "light", "stats": {"mov": 1, "def": 8, "regen": 8, "atk": 6}, "color": Color("e8e0ff"),
		"awake": {"atk": 1.5, "def": 1.4, "mov": 2}, "desc": "鳳與玄武的融合魂石。兼具機動與再生。"},
}

# --------------------------------------------------------------------------
# Crafting recipes (two ingredients -> one result). hidden recipes stay "???" until made.
# --------------------------------------------------------------------------
const RECIPES: Array = [
	{"a": "alloy", "b": "alloy", "out": "claw"},
	{"a": "claw", "b": "cell", "out": "cannon"},
	{"a": "alloy", "b": "crystal", "out": "plate"},
	{"a": "crystal", "b": "crystal", "out": "crystal_shield"},
	{"a": "cell", "b": "cell", "out": "thruster"},
	{"a": "crystal", "b": "cell", "out": "sensor"},
	{"a": "alloy", "b": "cell", "out": "repair"},
	{"a": "claw", "b": "shard", "out": "flame_fang"},
	{"a": "cannon", "b": "crystal", "out": "thunder_cannon"},
	{"a": "plate", "b": "shard", "out": "lava_armor"},
	{"a": "crystal_shield", "b": "cell", "out": "arrester"},
	{"a": "thruster", "b": "shard", "out": "blast_core"},
	{"a": "sensor", "b": "thruster", "out": "arc_core"},
	{"a": "flame_fang", "b": "thunder_cannon", "out": "dragon_fang", "hidden": true},
	{"a": "lava_armor", "b": "arrester", "out": "dragon_scale", "hidden": true},
	{"a": "blast_core", "b": "arc_core", "out": "reactor", "hidden": true},
	{"a": "dragon_soul", "b": "qilin_soul", "out": "yellow_dragon_soul", "hidden": true},
	{"a": "phoenix_soul", "b": "tortoise_soul", "out": "taiji_soul", "hidden": true},
]

static func find_recipe(a: String, b: String) -> Dictionary:
	for r: Dictionary in RECIPES:
		if (r.a == a and r.b == b) or (r.a == b and r.b == a):
			return r
	return {}

static func item_name(id: String) -> String:
	var key := "item." + id
	if I18n.has_key(key):
		return I18n.t(key)
	if MATERIALS.has(id):
		return str((MATERIALS[id] as Dictionary).name)
	if EQUIP.has(id):
		return str((EQUIP[id] as Dictionary).name)
	if SOULS.has(id):
		return str((SOULS[id] as Dictionary).name)
	return id

static func item_desc(id: String) -> String:
	var key := "item." + id + ".desc"
	if I18n.has_key(key):
		return I18n.t(key)
	for table: Dictionary in [MATERIALS, EQUIP, SOULS]:
		if table.has(id):
			return str((table[id] as Dictionary).get("desc", ""))
	return ""

static func item_color(id: String) -> Color:
	for table: Dictionary in [MATERIALS, EQUIP, SOULS]:
		if table.has(id):
			return (table[id] as Dictionary).get("color", Color.WHITE)
	return Color.WHITE

static func item_kind(id: String) -> String:
	if MATERIALS.has(id):
		return "material"
	if EQUIP.has(id):
		return "equip"
	if SOULS.has(id):
		return "soul"
	return ""

# --------------------------------------------------------------------------
# Fusion recipes
# --------------------------------------------------------------------------
const PAIR_NAMES := {
	"tiger+wolf": "雙牙獵王", "tiger+eagle": "炎翼天虎", "tiger+rhino": "熔岩重獸", "tiger+turtle": "蒸汽鐵獸", "tiger+fox": "九尾炎虎",
	"wolf+eagle": "嵐翼雷狼", "wolf+rhino": "沙暴戰狼", "wolf+turtle": "冰霜浪狼", "wolf+fox": "幻影疾狼",
	"eagle+rhino": "磁暴雷犀", "eagle+turtle": "雷潮鷹龜", "eagle+fox": "聖雷天鷹",
	"rhino+turtle": "玄武岩壘", "rhino+fox": "光岩守護者", "turtle+fox": "月潮靈狐",
}
const TRIPLE_NAMES := {
	"tiger+wolf+eagle": "天翔獸王", "tiger+rhino+turtle": "玄炎山嶽", "wolf+eagle+fox": "嵐光神獸",
	"wolf+rhino+turtle": "蒼嶽狼王", "eagle+turtle+fox": "聖潮天翼", "tiger+eagle+fox": "紅蓮聖雀",
}
const QUAD_NAMES := {"tiger+wolf+eagle+rhino": "四象獸神"}
const ENEMY_PAIR_NAMES := {
	"hyena+hyena": "雙頭暗影犬", "hyena+scorpion": "毒牙鬣蠍", "bear+hyena": "狂暴鬣熊", "scorpion+scorpion": "雙尾毒蠍王",
	"bear+scorpion": "重砲熊蠍", "croc+hyena": "沼澤獵犬", "croc+scorpion": "劇毒鱷蠍", "bear+bear": "雙熊巨獸", "bear+croc": "鋼鐵熊鱷", "croc+croc": "雙顎鱷王",
}

static func canon_sort(ids: Array) -> Array:
	var out: Array = ids.duplicate()
	out.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ia: int = PLAYER_ORDER.find(str(a))
		var ib: int = PLAYER_ORDER.find(str(b))
		if ia == -1 and ib == -1:
			return str(a) < str(b)
		if ia == -1:
			return false
		if ib == -1:
			return true
		return ia < ib)
	return out

static func fusion_key(ids: Array) -> String:
	return "+".join(PackedStringArray(canon_sort(ids)))

static func fusion_name(ids: Array, enemy: bool = false) -> String:
	var key: String = fusion_key(ids)
	if not enemy and I18n.has_key("fusion." + key):
		return I18n.t("fusion." + key)
	if enemy:
		if ids.size() == 2:
			return I18n.t("fusion.enemy." + key) if I18n.has_key("fusion.enemy." + key) else I18n.t("fusion.enemy_generic", {"name": unit_name(str(ids[0]))})
		return I18n.t("fusion.enemy_unknown")
	if ids.size() == 2:
		return I18n.t("fusion." + key) if I18n.has_key("fusion." + key) else I18n.t("雙機合體")
	if ids.size() == 3:
		if TRIPLE_NAMES.has(key):
			return I18n.t("fusion." + key) if I18n.has_key("fusion." + key) else str(TRIPLE_NAMES[key])
		return I18n.t("fusion.colossus", {"element": element_name(str(unit_def(str(canon_sort(ids)[0])).get("element", "fire")))})
	return I18n.t("fusion." + key) if I18n.has_key("fusion." + key) else I18n.t("fusion.quad_generic")

# --------------------------------------------------------------------------
# Element reactions (zone synthesis + combo attacks share this table)
# --------------------------------------------------------------------------
# aoe: radius of immediate effect; zone: reaction zone left behind (zone_r radius, zone_turns)
const REACTIONS := {
	"fire+water": {"name": "蒸氣爆發", "aoe": 1, "dmg": 0.5, "zone": "steam", "zone_r": 1, "zone_turns": 2, "desc": "爆炸並產生蒸氣,範圍內敵人攻擊下降。", "color": Color("d9e6f2")},
	"fire+wind": {"name": "烈焰風暴", "aoe": 1, "dmg": 0.9, "status": "burn", "status_turns": 2, "zone": "fire", "zone_r": 1, "zone_turns": 2, "desc": "火勢隨風擴散,灼燒範圍內的敵人。", "color": Color("ff8a3b")},
	"fire+thunder": {"name": "爆燃", "aoe": 0, "dmg": 1.4, "status": "stun", "status_turns": 1, "desc": "引爆目標,造成大傷害並使其暈眩。", "color": Color("ffb43b")},
	"fire+earth": {"name": "熔岩噴發", "aoe": 0, "dmg": 0.8, "zone": "lava", "zone_r": 0, "zone_turns": 3, "desc": "地面化為熔岩,持續灼傷站在上面的單位。", "color": Color("ff4a1c")},
	"water+wind": {"name": "冰霜凍結", "aoe": 1, "dmg": 0.4, "status": "stun", "status_turns": 1, "desc": "冰霜凍結範圍內的敵人一回合。", "color": Color("a8f0ff")},
	"water+thunder": {"name": "感電領域", "aoe": 1, "dmg": 0.6, "status": "slow", "status_turns": 2, "zone": "shock", "zone_r": 1, "zone_turns": 2, "desc": "水導電形成感電區,持續傷害並減速。", "color": Color("62d0ff")},
	"water+earth": {"name": "泥沼陷阱", "aoe": 1, "dmg": 0.3, "zone": "mud", "zone_r": 1, "zone_turns": 3, "desc": "地面泥濘,站上去的單位移動力大減。", "color": Color("8a6a3a")},
	"wind+thunder": {"name": "雷暴", "aoe": 2, "dmg": 0.7, "desc": "雷雲席捲,大範圍雷擊。", "color": Color("c8ff6a")},
	"wind+earth": {"name": "沙塵暴", "aoe": 1, "dmg": 0.4, "zone": "sand", "zone_r": 1, "zone_turns": 2, "desc": "沙塵遮蔽視野,範圍內單位射程 -1。", "color": Color("d9b878")},
	"thunder+earth": {"name": "磁暴", "aoe": 1, "dmg": 0.5, "status": "silence", "status_turns": 1, "zone": "magnet", "zone_r": 1, "zone_turns": 2, "desc": "磁場紊亂,封鎖範圍內單位的技能。", "color": Color("b48cff")},
}

static func reaction_for(a: String, b: String) -> Dictionary:
	return REACTIONS.get(pair_key(a, b), {})

static func reaction_name(key: String) -> String:
	var data: Dictionary = REACTIONS.get(key, {})
	var fallback := str(data.get("name", key))
	return I18n.t("reaction." + key + ".name") if I18n.has_key("reaction." + key + ".name") else fallback

static func reaction_desc(key: String) -> String:
	var data: Dictionary = REACTIONS.get(key, {})
	var fallback := str(data.get("desc", ""))
	return I18n.t("reaction." + key + ".desc") if I18n.has_key("reaction." + key + ".desc") else fallback

# zone id -> {name, color, dmg per turn, status applied}
const ZONES := {
	"fire": {"name": "火焰", "color": Color("ff6a2b"), "dmg": 6, "base": true},
	"water": {"name": "積水", "color": Color("3aa0ff"), "base": true},
	"wind": {"name": "旋風", "color": Color("57e0a0"), "base": true},
	"thunder": {"name": "雷場", "color": Color("ffd93b"), "base": true},
	"earth": {"name": "岩場", "color": Color("c9954f"), "base": true},
	"steam": {"name": "蒸氣", "color": Color("d9e6f2"), "status": "weak"},
	"lava": {"name": "熔岩", "color": Color("ff4a1c"), "dmg": 12},
	"shock": {"name": "感電", "color": Color("62d0ff"), "dmg": 8, "status": "slow"},
	"mud": {"name": "泥沼", "color": Color("8a6a3a"), "status": "slow"},
	"sand": {"name": "沙塵", "color": Color("d9b878"), "status": "blind"},
	"magnet": {"name": "磁場", "color": Color("b48cff"), "status": "silence"},
}

static func status_name(id: String) -> String:
	var fallback := str(STATUS_NAMES.get(id, id))
	return I18n.t("status." + id) if I18n.has_key("status." + id) else fallback

static func status_short(id: String) -> String:
	var fallback := str(STATUS_SHORT.get(id, id))
	return I18n.t("status." + id + ".short") if I18n.has_key("status." + id + ".short") else fallback

static func zone_name(id: String) -> String:
	var data: Dictionary = ZONES.get(id, {})
	var fallback := str(data.get("name", id))
	return I18n.t("zone." + id) if I18n.has_key("zone." + id) else fallback

const STATUS_SHORT := {
"stun": "暈", "slow": "緩", "weak": "弱", "blind": "盲", "silence": "封", "burn": "燒",
"power": "強", "resonance": "共", "awake": "醒",
}
const STATUS_GOOD: Array[String] = ["power", "resonance", "awake"]

const STATUS_NAMES := {
	"stun": "暈眩", "slow": "減速", "weak": "弱化", "blind": "視障", "silence": "封技", "burn": "灼燒",
	"power": "強化", "resonance": "地形共鳴", "awake": "魂石解放",
}

# --------------------------------------------------------------------------
# Terrain
# --------------------------------------------------------------------------
# glyph -> terrain
const TERRAIN := {
	".": {"id": "plain", "name": "平原", "cost": 1, "block": false, "tags": ["land"], "element": "", "color": Color("6b6a45")},
	"f": {"id": "forest", "name": "森林", "cost": 2, "block": false, "tags": ["land"], "element": "wind", "color": Color("2f6b3a")},
	"w": {"id": "water", "name": "水域", "cost": 2, "block": false, "tags": ["water"], "element": "water", "color": Color("2a6fb0")},
	"p": {"id": "bridge", "name": "能量浮橋", "cost": 1, "block": false, "tags": ["land", "water"], "element": "thunder", "color": Color("4f9fc4")},
	"l": {"id": "lava", "name": "岩漿", "cost": 2, "block": false, "tags": ["land"], "element": "fire", "color": Color("c4421c"), "hazard": 8},
	"m": {"id": "mountain", "name": "山地", "cost": 3, "block": false, "tags": ["land"], "element": "earth", "color": Color("6a5b4a")},
	"c": {"id": "crystal", "name": "能量晶", "cost": 1, "block": false, "tags": ["land"], "element": "thunder", "color": Color("3a4f8a")},
	"#": {"id": "ruin", "name": "廢墟", "cost": 99, "block": true, "tags": ["land"], "element": "", "color": Color("3a3f4a")},
	"B": {"id": "base", "name": "據點", "cost": 1, "block": false, "tags": ["land"], "element": "light", "color": Color("55607a")},
}

# --------------------------------------------------------------------------
# Stages
# --------------------------------------------------------------------------
const STAGES: Array = [
	{
		"id": "s1", "name": "荒原遭遇", "goal": "annihilate", "deploy": 3,
		"summary": "在荒原與叛軍的偵察部隊交戰。學習基本操作與【連攜合體技】。",
		"goal_text": "殲滅所有敵機",
		"features": ["combo"],
		"map": [
			"............",
			"..f.....f...",
			"....##......",
			"..f.........",
			"......m.....",
			"...f......f.",
			"......##....",
			"..f.......f.",
			"............",
		],
		"spawns": [[1, 3], [1, 5], [2, 4], [1, 4], [0, 2], [0, 6]],
		"enemies": [["hyena", 8, 2], ["hyena", 9, 4], ["hyena", 8, 6], ["scorpion", 10, 4]],
			"reward": {"alloy": 3, "crystal": 1, "cell": 1},
			"recruit": "turtle",
		"tips": ["相鄰的兩台友軍可以發動【連攜】,兩機同時出擊,並引發元素反應。", "屬性相剋:火>風>地>雷>水>火,傷害 +25%。"],
	},
	{
		"id": "s2", "name": "蒸氣峽谷", "goal": "annihilate", "deploy": 4,
		"summary": "峽谷中有水與岩漿交錯。解鎖【雙機合體】與【戰場元素合成】。",
		"goal_text": "殲滅所有敵機",
		"features": ["combo", "pair", "zones", "bridge"],
		"map": [
			"....w...l...",
			"..f.ww..ll..",
			"....w....l..",
			".m..ww..#...",
			"....pp......",
			".m..ww..#...",
			"....w....l..",
			"..f.ww..ll..",
			"....w...l...",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [1, 2], [1, 6], [0, 4]],
		"enemies": [["hyena", 9, 2], ["hyena", 10, 6], ["scorpion", 10, 3], ["scorpion", 10, 5], ["bear", 11, 4]],
			"reward": {"alloy": 2, "crystal": 2, "cell": 2, "shard": 1, "dragon_soul": 1},
			"recruit": "rhino",
		"tips": ["技能會在目標格留下元素;兩種不同元素重疊就會產生【元素反應】。", "中央的【能量浮橋】是所有陸行機體都能通過的安全路線;水域則保留給玄龜與蒼雷鷹作為捷徑。", "選擇相鄰友軍再按【合體】,兩機合為一體,數值大幅提升。"],
	},
	{
		"id": "s3", "name": "晶石高地", "goal": "occupy", "deploy": 5,
		"summary": "佔領高地據點。解鎖【地形融合】、能量晶注入與【魂石解放】。",
		"goal_text": "讓任一機體連續兩回合停留在據點(發光平台)上",
		"features": ["combo", "pair", "zones", "terrain", "awaken"],
		"turn_limit": 14,
		"map": [
			"c...f...m...c..",
			"..m...ff..c..f.",
			"....#...w....c.",
			"f..c..m.....f..",
			"...#.B..#...c..",
			"f..c..m.....f..",
			"....#...w....c.",
			"..m...ff..c..f.",
			"c...f...m...c..",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [0, 4], [1, 2], [1, 6]],
		"enemies": [["hyena", 5, 2], ["hyena", 5, 6], ["scorpion", 7, 3], ["scorpion", 7, 5], ["croc", 9, 4], ["bear", 9, 2], ["hyena", 10, 6]],
		"reward": {"alloy": 2, "crystal": 2, "cell": 3, "shard": 1, "phoenix_soul": 1, "qilin_soul": 1},
		"recruit": "fox",
		"tips": ["站在與自己屬性相同的地形上,會獲得【地形共鳴】:攻擊力 +25%。", "踩上能量晶可獲得能量晶;兩顆可為機體注入強化。", "營地可將魂石融合到機體,戰鬥中使用【解放】進入強化形態。"],
	},
	{
		"id": "s4", "name": "鐵顎沼澤", "goal": "boss", "deploy": 5,
		"summary": "鋼牙鱷王盤踞沼澤。解鎖【三機合體】,敵人也會發動【敵方合體】!",
		"goal_text": "擊破首領「鋼牙鱷王」",
		"features": ["combo", "pair", "triple", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": [
			"....ww..f...",
			".f..ww....f.",
			"....w..m..w.",
			"ww.....#..ww",
			"ww..f.....w.",
			"ww.....#..ww",
			"....w..m..w.",
			".f..ww....f.",
			"....ww..f...",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [0, 4], [1, 2], [1, 6]],
		"enemies": [["boss_croc", 10, 4], ["hyena", 7, 2], ["hyena", 7, 6], ["scorpion", 8, 3], ["scorpion", 8, 5], ["bear", 9, 3], ["croc", 9, 5]],
		"reward": {"alloy": 3, "crystal": 2, "cell": 2, "shard": 2, "tortoise_soul": 1},
		"tips": ["敵人頭上出現【合體中】標記時,在下一回合前擊破或暈眩其中一台就能打斷。", "三台以上友軍相鄰即可組成巨像,攻擊會波及周圍。"],
	},
	{
		"id": "s5", "name": "暴君王座", "goal": "boss", "deploy": 6,
		"summary": "最終決戰。全部合體系統解放,包含四機合體【究極獸神】。",
		"goal_text": "擊破首領「暴君熊皇」",
		"features": ["combo", "pair", "triple", "quad", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": [
			"c..l..B..l..c.....",
			"..m.#..#.m..f.....",
			"f....ww....f..c...",
			"..#.......#.m.....",
			"l...........l.....",
			"..#.......#.m.....",
			"f....ww....f..c...",
			"..m.#..#.m..f.....",
			"c..l....l..c......",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [0, 4], [1, 2], [1, 6]],
		"enemies": [["boss_bear", 10, 4], ["bear", 8, 2], ["bear", 8, 6], ["croc", 7, 3], ["croc", 7, 5], ["scorpion", 9, 1], ["scorpion", 9, 7], ["hyena", 6, 4], ["hyena", 6, 2]],
		"reward": {"alloy": 4, "crystal": 3, "cell": 3, "shard": 3},
		"tips": ["四台機體相鄰可組成究極獸神。", "裝備整套同系列可啟動【全裝合體】,先在營地合成吧。"],
	},
]

static func stage_count() -> int:
	return STAGES.size()

static func stage(index: int) -> Dictionary:
	return STAGES[clampi(index, 0, STAGES.size() - 1)]

static func stage_name(stage_data: Dictionary) -> String:
	var id := str(stage_data.get("id", ""))
	var fallback := str(stage_data.get("name", id))
	return I18n.t("stage." + id + ".name") if I18n.has_key("stage." + id + ".name") else fallback

static func stage_summary(stage_data: Dictionary) -> String:
	var id := str(stage_data.get("id", ""))
	var fallback := str(stage_data.get("summary", ""))
	return I18n.t("stage." + id + ".summary") if I18n.has_key("stage." + id + ".summary") else fallback

static func stage_goal(stage_data: Dictionary) -> String:
	var id := str(stage_data.get("id", ""))
	var fallback := str(stage_data.get("goal_text", ""))
	return I18n.t("stage." + id + ".goal") if I18n.has_key("stage." + id + ".goal") else fallback

static func stage_tip(stage_id: String, index: int, fallback: String) -> String:
	var key := "stage." + stage_id + ".tip." + str(index)
	return I18n.t(key) if I18n.has_key(key) else fallback

static func map_width(rows: Array) -> int:
	var width := 0
	for row: Variant in rows:
		width = maxi(width, str(row).length())
	return width

static func map_height(rows: Array) -> int:
	return rows.size()

static func stage_width(stage_data: Dictionary) -> int:
	return map_width(stage_data.get("map", []))

static func stage_height(stage_data: Dictionary) -> int:
	return map_height(stage_data.get("map", []))

static func terrain_at(rows: Array, x: int, y: int) -> Dictionary:
	if y < 0 or y >= rows.size():
		return TERRAIN["#"]
	var row: String = str(rows[y])
	if x < 0 or x >= row.length():
		return TERRAIN["#"]
	return TERRAIN.get(row[x], TERRAIN["."])
