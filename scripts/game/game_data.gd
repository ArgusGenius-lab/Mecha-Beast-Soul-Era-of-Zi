class_name GameData
extends RefCounted
## Static design data for the beast-mecha fusion tactics game: units, elements,
## equipment, crafting recipes, fusion recipes and element reactions.

const TILE := 64
const COLS := 12
const ROWS := 9
const AMBIENT_GLOW_SEED: Array[int] = [187, 103, 141, 163, 52, 235, 240, 77, 210, 156, 70, 215, 192, 53, 234]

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
		"flying": true, "terrain_access": ["all"], "tex": "u_eagle", "skills": ["thunder_dive"], "desc": "飛行單位,可穿越水域與廢墟上空(廢墟不可停留)並遠距離雷擊。"},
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
	"orbital_lancer": {"name": "空降槍騎", "element": "thunder", "role": "敵・空降突擊", "hp": 125, "atk": 34, "def": 16, "mov": 5, "rng": 2, "en": 0,
		"flying": true, "terrain_access": ["all"], "tex": "enemy_orbital_lancer", "fallback_tex": "e_hyena", "skills": [], "desc": ""},
	"storm_raptor": {"name": "風暴機械鳥", "element": "wind", "role": "敵・飛行騷擾", "hp": 95, "atk": 32, "def": 12, "mov": 6, "rng": 3, "en": 0,
		"flying": true, "terrain_access": ["all"], "tex": "enemy_storm_raptor", "fallback_tex": "e_hyena", "skills": [], "desc": ""},
	"defense_turret": {"name": "自動防禦砲塔", "element": "earth", "role": "敵・固定砲台", "hp": 170, "atk": 38, "def": 26, "mov": 0, "rng": 4, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "enemy_defense_turret", "fallback_tex": "e_scorpion", "skills": [], "desc": ""},
	"aegis_guard": {"name": "重裝盾衛", "element": "earth", "role": "敵・重裝防線", "hp": 240, "atk": 34, "def": 34, "mov": 3, "rng": 1, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "enemy_aegis_guard", "fallback_tex": "e_bear", "skills": [], "desc": ""},
	"shadow_panther": {"name": "光學迷彩機械豹", "element": "light", "role": "敵・暗殺伏擊", "hp": 130, "atk": 40, "def": 16, "mov": 6, "rng": 1, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "enemy_shadow_panther", "fallback_tex": "e_hyena", "skills": [], "evade": 0.35, "evade_terrain": ["forest", "mountain"], "desc": ""},
	"boss_swordsman": {"name": "雙刀劍豪機神", "element": "light", "role": "守層領主", "hp": 780, "atk": 46, "def": 30, "mov": 5, "rng": 2, "en": 0,
		"flying": false, "terrain_access": ["land"], "footprint": [2, 2], "tex": "enemy_boss_swordsman", "fallback_tex": "e_hyena", "skills": [], "boss": true, "aoe": 1, "scale": 1.5, "chase_strikes": 2,
		"desc": ""},
	"boss_bear": {"name": "暴君熊皇", "element": "fire", "role": "首領", "hp": 520, "atk": 38, "def": 26, "mov": 3, "rng": 2, "en": 0,
		"flying": false, "terrain_access": ["land"], "footprint": [2, 2], "tex": "e_bear", "skills": [], "boss": true, "aoe": 1, "scale": 1.45, "tint": Color("d9a0ff"),
		"desc": ""},
	# Destructible supply station (Chen 2026-12-29): only fielded on
	# stage 8 alert Lv.4. A structure, not a combat unit: excluded from
	# victory, enemy AI/fusion and the enemy codex; destroying it grants
	# the player squad EN + haste (see BattleState).
	"supply_station": {"name": "敵方補給站", "element": "earth", "role": "敵・補給設施", "hp": 100, "atk": 0, "def": 8, "mov": 0, "rng": 0, "en": 0,
		"flying": false, "terrain_access": ["land"], "tex": "enemy_defense_turret", "fallback_tex": "e_scorpion", "skills": [], "structure": true, "desc": ""},
	}

# Fusion units are independent units; source units are retained only for restoration.
const FUSIONS := {
	"tiger+wolf": {"name": "雙牙獵王", "role": "突擊爆發型", "form": "beast_evolution", "element": "fire", "tex": "u_tiger", "art": "fusion_twinfang_king", "art_path": "res://assets/ai/fusion_twinfang_king.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.25, "hp_mult": 1.32, "atk_mult": 0.92, "def_mult": 0.78, "mov": 5, "rng": 2, "terrain_access": ["land", "water"], "flying": false, "skills": ["twinfang_overdrive", "fusion_strike"], "aoe": 0, "color": Color("ff7a33"), "ring": "double", "emblem": "牙"},
	"tiger+eagle": {"name": "炎翼天虎", "role": "空戰爆發型", "form": "beast_evolution", "element": "fire", "tex": "u_tiger", "art": "fusion_flamewing_tiger", "art_path": "res://assets/fusion_flamewing_tiger.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.28, "hp_mult": 1.22, "atk_mult": 0.84, "def_mult": 0.66, "mov": 6, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["flamewing_dive", "fusion_strike"], "aoe": 0, "color": Color("ff9a3b"), "ring": "spiked", "emblem": "翼"},
	"tiger+rhino": {"name": "熔岩重獸", "role": "熔岩重裝型", "form": "beast_evolution", "element": "fire", "tex": "u_tiger", "art": "fusion_magma_beast", "art_path": "res://assets/fusion_magma_beast.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.34, "hp_mult": 1.42, "atk_mult": 0.82, "def_mult": 0.88, "mov": 3, "rng": 2, "terrain_access": ["land"], "flying": false, "skills": ["magma_siege", "fusion_strike"], "aoe": 1, "color": Color("ff4a1c"), "ring": "double", "emblem": "岩"},
	"tiger+turtle": {"name": "蒸汽鐵獸", "role": "蒸汽坦克型", "form": "beast_evolution", "element": "water", "tex": "u_tiger", "art": "fusion_steam_iron_beast", "art_path": "res://assets/fusion_steam_iron_beast.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.3, "hp_mult": 1.38, "atk_mult": 0.78, "def_mult": 0.84, "mov": 4, "rng": 3, "terrain_access": ["land", "water"], "flying": false, "skills": ["steam_blast", "fusion_strike"], "aoe": 0, "color": Color("9fd8e8"), "ring": "wave", "emblem": "汽"},
	"tiger+fox": {"name": "九尾炎虎", "role": "幻炎干擾型", "form": "beast_evolution", "element": "light", "tex": "u_tiger", "art": "fusion_nine_tail_flame_tiger", "art_path": "res://assets/fusion_nine_tail_flame_tiger.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.24, "hp_mult": 1.2, "atk_mult": 0.86, "def_mult": 0.64, "mov": 5, "rng": 2, "terrain_access": ["land"], "flying": false, "skills": ["nine_tail_inferno", "fusion_strike"], "aoe": 0, "color": Color("ff5a8a"), "ring": "orbit", "emblem": "尾"},
	"wolf+eagle": {"name": "嵐翼雷狼", "role": "嵐翼機動型", "form": "beast_evolution", "element": "thunder", "tex": "u_wolf", "art": "fusion_stormwing_thunder_wolf", "art_path": "res://assets/fusion_stormwing_thunder_wolf.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.26, "hp_mult": 1.18, "atk_mult": 0.8, "def_mult": 0.62, "mov": 7, "rng": 2, "terrain_access": ["all"], "flying": true, "skills": ["stormwing_rend", "fusion_strike"], "aoe": 0, "color": Color("57e0a0"), "ring": "spiked", "emblem": "嵐"},
	"wolf+rhino": {"name": "沙暴戰狼", "role": "沙暴突擊型", "form": "beast_evolution", "element": "earth", "tex": "u_wolf", "art": "fusion_sandstorm_war_wolf", "art_path": "res://assets/fusion_sandstorm_war_wolf.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.3, "hp_mult": 1.34, "atk_mult": 0.8, "def_mult": 0.82, "mov": 5, "rng": 1, "terrain_access": ["land"], "flying": false, "skills": ["sandstorm_charge", "fusion_strike"], "aoe": 0, "color": Color("d9b878"), "ring": "wave", "emblem": "砂"},
	"wolf+turtle": {"name": "冰霜浪狼", "role": "冰霜控場型", "form": "beast_evolution", "element": "water", "tex": "u_wolf", "art": "fusion_frostwave_wolf", "art_path": "res://assets/fusion_frostwave_wolf.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.27, "hp_mult": 1.3, "atk_mult": 0.74, "def_mult": 0.78, "mov": 5, "rng": 3, "terrain_access": ["land", "water"], "flying": false, "skills": ["frostwave_howl", "heal_wave", "fusion_strike"], "aoe": 0, "color": Color("a8f0ff"), "ring": "wave", "emblem": "霜"},
	"wolf+fox": {"name": "幻影疾狼", "role": "幻影機動型", "form": "beast_evolution", "element": "light", "tex": "u_wolf", "art": "fusion_phantom_swift_wolf", "art_path": "res://assets/fusion_phantom_swift_wolf.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.22, "hp_mult": 1.16, "atk_mult": 0.82, "def_mult": 0.6, "mov": 7, "rng": 2, "terrain_access": ["land"], "flying": false, "skills": ["phantom_fang", "fusion_strike"], "aoe": 0, "color": Color("c9a0ff"), "ring": "orbit", "emblem": "幻"},
	"eagle+rhino": {"name": "磁暴雷犀", "role": "磁暴重砲型", "form": "beast_evolution", "element": "thunder", "tex": "u_eagle", "art": "fusion_magnetic_thunder_rhino", "art_path": "res://assets/fusion_magnetic_thunder_rhino.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.34, "hp_mult": 1.36, "atk_mult": 0.8, "def_mult": 0.86, "mov": 4, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["magnetic_siege", "fusion_strike"], "aoe": 1, "color": Color("b48cff"), "ring": "double", "emblem": "磁"},
	"eagle+turtle": {"name": "雷潮鷹龜", "role": "雷潮狙擊型", "form": "beast_evolution", "element": "thunder", "tex": "u_eagle", "art": "fusion_thundertide_sky_turtle", "art_path": "res://assets/fusion_thundertide_sky_turtle.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.28, "hp_mult": 1.24, "atk_mult": 0.86, "def_mult": 0.7, "mov": 5, "rng": 4, "terrain_access": ["all"], "flying": true, "skills": ["thundertide_lance", "fusion_strike"], "aoe": 0, "color": Color("62d0ff"), "ring": "spiked", "emblem": "潮"},
	"eagle+fox": {"name": "聖雷天鷹", "role": "聖雷狙擊型", "form": "beast_evolution", "element": "light", "tex": "u_eagle", "art": "fusion_holy_thunder_eagle", "art_path": "res://assets/fusion_holy_thunder_eagle.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.26, "hp_mult": 1.18, "atk_mult": 0.84, "def_mult": 0.62, "mov": 6, "rng": 4, "terrain_access": ["all"], "flying": true, "skills": ["holy_thunder_fall", "fusion_strike"], "aoe": 0, "color": Color("ffe45c"), "ring": "orbit", "emblem": "聖"},
	"rhino+turtle": {"name": "玄武岩壘", "role": "玄武要塞型", "form": "beast_evolution", "element": "water", "tex": "u_rhino", "art": "fusion_basalt_bastion", "art_path": "res://assets/fusion_basalt_bastion.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.36, "hp_mult": 1.48, "atk_mult": 0.72, "def_mult": 0.95, "mov": 3, "rng": 3, "terrain_access": ["land", "water"], "flying": false, "skills": ["basalt_bastion", "heal_wave", "fusion_strike"], "aoe": 1, "color": Color("4aa8ff"), "ring": "double", "emblem": "壘"},
	"rhino+fox": {"name": "光岩守護者", "role": "光岩守護型", "form": "beast_evolution", "element": "light", "tex": "u_rhino", "art": "fusion_radiant_rock_guardian", "art_path": "res://assets/fusion_radiant_rock_guardian.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.32, "hp_mult": 1.4, "atk_mult": 0.76, "def_mult": 0.9, "mov": 4, "rng": 2, "terrain_access": ["land"], "flying": false, "skills": ["radiant_ram", "blessing", "fusion_strike"], "aoe": 0, "color": Color("e6e0a8"), "ring": "orbit", "emblem": "守"},
	"turtle+fox": {"name": "月潮靈狐", "role": "月潮支援型", "form": "beast_evolution", "element": "water", "tex": "u_turtle", "art": "fusion_moontide_spirit_fox", "art_path": "res://assets/fusion_moontide_spirit_fox.png", "fusion_tier": 2, "footprint": [1, 1], "scale": 1.25, "hp_mult": 1.26, "atk_mult": 0.7, "def_mult": 0.76, "mov": 5, "rng": 3, "terrain_access": ["land", "water"], "flying": false, "skills": ["moontide_mist", "heal_wave", "blessing", "fusion_strike"], "aoe": 0, "color": Color("8ad8ff"), "ring": "wave", "emblem": "月"},
	"tiger+wolf+eagle": {"name": "劍齒天翔虎皇", "role": "史前巨獸・天翔突擊型", "form": "prehistoric", "element": "fire", "tex": "u_tiger", "art": "fusion_skysoaring_beastking", "art_path": "res://assets/fusion_skysoaring_beastking.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.42, "hp_mult": 1.38, "atk_mult": 0.76, "def_mult": 0.68, "mov": 6, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["skysoaring_rend", "fusion_strike"], "aoe": 1, "color": Color("ffb43b"), "ring": "spiked", "emblem": "劍"},
	"tiger+rhino+turtle": {"name": "熔岩甲龍皇", "role": "史前巨獸・熔岩要塞型", "form": "prehistoric", "element": "earth", "tex": "u_tiger", "art": "fusion_obsidian_flame_mountain", "art_path": "res://assets/fusion_obsidian_flame_mountain.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.48, "hp_mult": 1.55, "atk_mult": 0.74, "def_mult": 0.92, "mov": 3, "rng": 3, "terrain_access": ["land", "water"], "flying": false, "skills": ["obsidian_eruption", "fusion_strike"], "aoe": 1, "color": Color("c4421c"), "ring": "double", "emblem": "甲"},
	"wolf+eagle+fox": {"name": "始祖光翼鳥皇", "role": "史前巨獸・光翼幻舞型", "form": "prehistoric", "element": "light", "tex": "u_wolf", "art": "fusion_stormlight_divine_beast", "art_path": "res://assets/fusion_stormlight_divine_beast.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.4, "hp_mult": 1.3, "atk_mult": 0.78, "def_mult": 0.64, "mov": 7, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["stormlight_mirage", "fusion_strike"], "aoe": 0, "color": Color("a8ffc8"), "ring": "orbit", "emblem": "翼"},
	"wolf+rhino+turtle": {"name": "太古恐狼皇", "role": "史前巨獸・恐狼重裝型", "form": "prehistoric", "element": "earth", "tex": "u_wolf", "art": "fusion_azure_peak_wolf_king", "art_path": "res://assets/fusion_azure_peak_wolf_king.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.46, "hp_mult": 1.52, "atk_mult": 0.76, "def_mult": 0.9, "mov": 4, "rng": 2, "terrain_access": ["land", "water"], "flying": false, "skills": ["azure_peak_crush", "fusion_strike"], "aoe": 1, "color": Color("7ab8d8"), "ring": "double", "emblem": "狼"},
	"eagle+turtle+fox": {"name": "海翼蛇頸龍皇", "role": "史前巨獸・海翼支援型", "form": "prehistoric", "element": "water", "tex": "u_eagle", "art": "fusion_sacred_tide_sky_wing", "art_path": "res://assets/fusion_sacred_tide_sky_wing.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.42, "hp_mult": 1.36, "atk_mult": 0.72, "def_mult": 0.74, "mov": 5, "rng": 4, "terrain_access": ["all"], "flying": true, "skills": ["sacred_tide_rain", "heal_wave", "fusion_strike"], "aoe": 0, "color": Color("9fffe0"), "ring": "wave", "emblem": "海"},
	"tiger+eagle+fox": {"name": "紅蓮小盜龍皇", "role": "史前巨獸・紅蓮空戰型", "form": "prehistoric", "element": "fire", "tex": "u_tiger", "art": "fusion_crimson_lotus_phoenix", "art_path": "res://assets/fusion_crimson_lotus_phoenix.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.44, "hp_mult": 1.34, "atk_mult": 0.82, "def_mult": 0.66, "mov": 6, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["crimson_lotus_bloom", "fusion_strike"], "aoe": 1, "color": Color("ff4a6a"), "ring": "spiked", "emblem": "爪"},
	"tiger+wolf+turtle": {"name": "霧牙巨鬣獸皇", "role": "史前巨獸・霧牙機動型", "form": "prehistoric", "element": "water", "tex": "u_tiger", "art": "fusion_mistfang_hunter_king", "art_path": "res://assets/fusion_mistfang_hunter_king.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.42, "hp_mult": 1.44, "atk_mult": 0.78, "def_mult": 0.82, "mov": 5, "rng": 2, "terrain_access": ["land", "water"], "flying": false, "skills": ["mistfang_rend", "fusion_strike"], "aoe": 0, "color": Color("b8e6f2"), "ring": "wave", "emblem": "霧"},
	"tiger+eagle+turtle": {"name": "天雷棘龍皇", "role": "史前巨獸・天雷要塞型", "form": "prehistoric", "element": "thunder", "tex": "u_tiger", "art": "fusion_sky_thunder_flame_bastion", "art_path": "res://assets/fusion_sky_thunder_flame_bastion.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.46, "hp_mult": 1.46, "atk_mult": 0.78, "def_mult": 0.84, "mov": 4, "rng": 4, "terrain_access": ["all"], "flying": true, "skills": ["skyforge_barrage", "fusion_strike"], "aoe": 1, "color": Color("ffd93b"), "ring": "double", "emblem": "雷"},
	"wolf+eagle+turtle": {"name": "嵐潮巨鯊皇", "role": "史前巨獸・嵐潮控場型", "form": "prehistoric", "element": "water", "tex": "u_wolf", "art": "fusion_stormtide_sky_wolf", "art_path": "res://assets/fusion_stormtide_sky_wolf.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.42, "hp_mult": 1.38, "atk_mult": 0.74, "def_mult": 0.72, "mov": 6, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["stormtide_howl", "fusion_strike"], "aoe": 0, "color": Color("57c8e0"), "ring": "wave", "emblem": "鯊"},
	"tiger+wolf+eagle+rhino": {"name": "Zi・四象聖騎士", "role": "人型騎士・四象聖騎型", "form": "humanoid", "element": "light", "tex": "u_tiger", "art": "fusion_four_beast_god", "art_path": "res://assets/fusion_four_beast_god.png", "fusion_tier": 4, "footprint": [2, 2], "scale": 1.58, "hp_mult": 1.6, "atk_mult": 0.66, "def_mult": 0.72, "mov": 4, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["beast_god_judgment", "fusion_strike"], "aoe": 1, "color": Color("ffd24a"), "ring": "double", "emblem": "騎"},
	"tiger+wolf+eagle+turtle": {"name": "Zi・蒼穹天騎士", "role": "人型騎士・蒼穹天騎型", "form": "humanoid", "element": "light", "tex": "u_tiger", "art": "fusion_celestial_beast_god", "art_path": "res://assets/fusion_celestial_beast_god.png", "fusion_tier": 4, "footprint": [2, 2], "scale": 1.56, "hp_mult": 1.52, "atk_mult": 0.7, "def_mult": 0.68, "mov": 5, "rng": 4, "terrain_access": ["all"], "flying": true, "skills": ["celestial_judgment", "fusion_strike"], "aoe": 1, "color": Color("c8e6ff"), "ring": "orbit", "emblem": "穹"},
	# --- top-tier apex forms (tier 3/4, 2x2 footprint) ---
	"tiger+rhino+fox": {"name": "太古滅世暴龍皇", "role": "滅世重炮型", "form": "prehistoric", "element": "fire", "tex": "u_tiger", "art": "fusion_primordial_tyrant_king", "art_path": "res://assets/fusion_primordial_tyrant_king.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.52, "hp_mult": 1.58, "atk_mult": 0.86, "def_mult": 0.88, "mov": 4, "rng": 3, "terrain_access": ["land"], "flying": false, "skills": ["primordial_tyrant_cannon", "fusion_strike"], "aoe": 1, "color": Color("ff2a1a"), "ring": "double", "emblem": "皇"},
	"rhino+turtle+fox": {"name": "極地冰河猛獁神", "role": "冰河要塞型", "form": "prehistoric", "element": "water", "tex": "u_rhino", "art": "fusion_glacial_mammoth_god", "art_path": "res://assets/fusion_glacial_mammoth_god.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.54, "hp_mult": 1.62, "atk_mult": 0.8, "def_mult": 0.95, "mov": 3, "rng": 2, "terrain_access": ["land", "water"], "flying": false, "skills": ["glacial_mammoth_rampart", "fusion_strike"], "aoe": 1, "color": Color("7ad8ff"), "ring": "wave", "emblem": "象"},
	"tiger+wolf+rhino": {"name": "重裝三角戰車龍", "role": "攻城衝鋒型", "form": "prehistoric", "element": "earth", "tex": "u_tiger", "art": "fusion_triceratops_siege_dragon", "art_path": "res://assets/fusion_triceratops_siege_dragon.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.5, "hp_mult": 1.56, "atk_mult": 0.84, "def_mult": 0.92, "mov": 4, "rng": 2, "terrain_access": ["land"], "flying": false, "skills": ["triceratops_siege_charge", "fusion_strike"], "aoe": 1, "color": Color("d98a3b"), "ring": "double", "emblem": "角"},
	"eagle+rhino+fox": {"name": "蒼穹風神翼龍王", "role": "風神空戰型", "form": "prehistoric", "element": "wind", "tex": "u_eagle", "art": "fusion_sky_pterosaur_king", "art_path": "res://assets/fusion_sky_pterosaur_king.png", "fusion_tier": 3, "footprint": [2, 2], "scale": 1.5, "hp_mult": 1.48, "atk_mult": 0.88, "def_mult": 0.7, "mov": 7, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["sky_pterosaur_tempest", "fusion_strike"], "aoe": 1, "color": Color("57e0a0"), "ring": "spiked", "emblem": "風"},
	"tiger+eagle+rhino+fox": {"name": "Zi・創世聖騎士", "role": "創世聖騎型", "form": "humanoid", "element": "light", "tex": "u_tiger", "art": "fusion_zi_genesis_paladin", "art_path": "res://assets/fusion_zi_genesis_paladin.png", "fusion_tier": 4, "footprint": [2, 2], "scale": 1.62, "hp_mult": 1.68, "atk_mult": 0.74, "def_mult": 0.82, "mov": 5, "rng": 3, "terrain_access": ["all"], "flying": true, "skills": ["genesis_paladin_blade", "fusion_strike"], "aoe": 1, "color": Color("ffeeb0"), "ring": "orbit", "emblem": "騎"},
	"wolf+rhino+turtle+fox": {"name": "Zi・深淵龍騎戰神", "role": "深淵龍騎型", "form": "humanoid", "element": "earth", "tex": "u_wolf", "art": "fusion_zi_abyss_dragoon", "art_path": "res://assets/fusion_zi_abyss_dragoon.png", "fusion_tier": 4, "footprint": [2, 2], "scale": 1.64, "hp_mult": 1.72, "atk_mult": 0.72, "def_mult": 0.86, "mov": 4, "rng": 3, "terrain_access": ["land", "water"], "flying": false, "skills": ["abyss_dragoon_halberd", "fusion_strike"], "aoe": 1, "color": Color("6a4aff"), "ring": "double", "emblem": "淵"},
}

## Battlefield size tier for a fusion of `count` source units:
## 1 = single unit, 2 = pair (1x1), 3/4 = triple/quad colossus (2x2).
static func fusion_tier_for_count(count: int) -> int:
	return clampi(count, 1, 4)

static func footprint_for_tier(tier: int) -> Vector2i:
	return Vector2i(2, 2) if tier >= 3 else Vector2i.ONE

static func form_for_count(count: int) -> String:
	return "beast_evolution" if count <= 2 else ("prehistoric" if count == 3 else "humanoid")

static func fusion_form(ids: Array) -> String:
	return str((FUSIONS.get(fusion_key(ids), {}) as Dictionary).get("form", form_for_count(ids.size())))

static func fusion_def(ids: Array) -> Dictionary:
	return FUSIONS.get(fusion_key(ids), {})

## Every fusion is a brand-new unit with its own spec: dedicated skill set,
## fresh stats and mobility. Explicit FUSIONS entries win; all other
## combinations (pair/triple/quad, player or enemy) get a generated spec
## derived from the source units so no fusion is a mere stat buff.
static func fusion_spec(ids: Array, enemy: bool = false) -> Dictionary:
	var key := fusion_key(ids)
	if not enemy and FUSIONS.has(key):
		var spec: Dictionary = (FUSIONS[key] as Dictionary).duplicate()
		spec["name"] = fusion_name(ids)
		spec["role"] = fusion_role(ids)
		if not spec.has("form"):
			spec["form"] = form_for_count(ids.size())
		if not spec.has("fusion_tier"):
			spec["fusion_tier"] = fusion_tier_for_count(ids.size())
		if not spec.has("footprint"):
			var fp := footprint_for_tier(int(spec["fusion_tier"]))
			spec["footprint"] = [fp.x, fp.y]
		return spec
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
	var enemy_art := enemy_fusion_art(ids) if enemy else ""
	return {
		"name": fusion_name(ids, enemy),
		"element": str(first.get("element", "fire")),
		"tex": str(first.get("tex", "")),
		"art": enemy_art if enemy_art != "" else "fusion_emblem",
		"fusion_tier": fusion_tier_for_count(n),
		"form": form_for_count(n),
		"footprint": [1, 1] if n == 2 else [2, 2],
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
		"color": Color("c44aff") if enemy else Color("ffd24a"),
		"ring": "spiked" if enemy else "double",
		"emblem": "骷" if enemy else "",
		"role": "",
		"art_path": ("res://assets/units/%s.png" % enemy_art) if enemy_art != "" else "",
	}

static func fusion_role(ids: Array) -> String:
	var key := "fusion." + fusion_key(ids) + ".role"
	if I18n.has_key(key):
		return I18n.t(key)
	return str((FUSIONS.get(fusion_key(ids), {}) as Dictionary).get("role", ""))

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
		"desc": "三機史前巨獸專屬技,以壓倒性質量崩擊目標並使其暈眩。"},
	"beast_god_judgment": {"name": "獸神裁決", "element": "light", "cost": 4, "rng": 3, "pow": 2.0, "kind": "attack", "stun": true, "zone": true,
		"desc": "四機人型騎士專屬技,四象之力匯聚的裁決一擊。"},
	"flamewing_dive": {"name": "炎翼天翔", "element": "fire", "cost": 3, "rng": 3, "pow": 1.75, "kind": "attack", "stun": true, "zone": true,
		"desc": "炎翼天虎專屬技，自高空俯衝並使目標暈眩，留下火焰。"},
	"magma_siege": {"name": "熔岩攻城", "element": "fire", "cost": 3, "rng": 1, "pow": 1.55, "kind": "attack", "status": "burn", "turns": 2, "zone": true,
		"desc": "熔岩重獸專屬技，以熔岩重擊灼燒目標並留下熔岩地帶。"},
	"steam_blast": {"name": "蒸汽爆鳴", "element": "water", "cost": 3, "rng": 3, "pow": 1.45, "kind": "attack", "status": "weak", "turns": 2, "zone": true,
		"desc": "蒸汽鐵獸專屬技，高壓蒸汽爆發使目標弱化，留下水元素。"},
	"nine_tail_inferno": {"name": "九尾炎舞", "element": "fire", "cost": 3, "rng": 2, "pow": 0.65, "kind": "attack", "hits": 3, "zone": true,
		"desc": "九尾炎虎專屬技，九條炎尾連續三擊並留下火焰。"},
	"stormwing_rend": {"name": "嵐翼裂空", "element": "thunder", "cost": 3, "rng": 2, "pow": 0.8, "kind": "attack", "hits": 2, "zone": true,
		"desc": "嵐翼雷狼專屬技，雷翼雙斬撕裂天空並留下雷元素。"},
	"sandstorm_charge": {"name": "沙暴衝鋒", "element": "earth", "cost": 2, "rng": 1, "pow": 1.5, "kind": "attack", "status": "slow", "turns": 2, "zone": true,
		"desc": "沙暴戰狼專屬技，捲起沙暴衝鋒使目標減速，留下地元素。"},
	"frostwave_howl": {"name": "冰霜狼嚎", "element": "water", "cost": 3, "rng": 3, "pow": 1.2, "kind": "attack", "stun": true, "zone": true,
		"desc": "冰霜浪狼專屬技，凍結的狼嚎使目標暈眩，留下水元素。"},
	"phantom_fang": {"name": "幻影牙", "element": "light", "cost": 3, "rng": 2, "pow": 0.7, "kind": "attack", "hits": 2, "status": "weak", "turns": 2,
		"desc": "幻影疾狼專屬技，殘影雙牙連擊並使目標弱化。"},
	"magnetic_siege": {"name": "磁暴鎮壓", "element": "thunder", "cost": 3, "rng": 3, "pow": 1.35, "kind": "attack", "status": "silence", "turns": 1, "zone": true,
		"desc": "磁暴雷犀專屬技，磁場鎮壓封鎖目標技能，留下雷元素。"},
	"thundertide_lance": {"name": "雷潮貫槍", "element": "thunder", "cost": 3, "rng": 4, "pow": 1.8, "kind": "attack", "zone": true,
		"desc": "雷潮鷹龜專屬技，超遠距離雷潮貫槍，留下雷元素。"},
	"holy_thunder_fall": {"name": "聖雷天罰", "element": "light", "cost": 3, "rng": 4, "pow": 1.6, "kind": "attack", "status": "blind", "turns": 2, "zone": true,
		"desc": "聖雷天鷹專屬技，聖雷自天而降使目標視障，留下光元素。"},
	"basalt_bastion": {"name": "玄武鎮壘", "element": "water", "cost": 3, "rng": 2, "pow": 1.3, "kind": "attack", "stun": true, "zone": true,
		"desc": "玄武岩壘專屬技，以岩壘重壓使目標暈眩，留下水元素。"},
	"radiant_ram": {"name": "光岩衝角", "element": "light", "cost": 2, "rng": 1, "pow": 1.4, "kind": "attack", "zone": true,
		"desc": "光岩守護者專屬技，光岩衝角撞擊目標並留下光元素。"},
	"moontide_mist": {"name": "月潮幻霧", "element": "water", "cost": 2, "rng": 3, "pow": 0.9, "kind": "attack", "status": "blind", "status2": "weak", "turns": 2, "zone": true,
		"desc": "月潮靈狐專屬技，月潮幻霧使目標視障並弱化。"},
	"skysoaring_rend": {"name": "天翔裂界", "element": "fire", "cost": 4, "rng": 3, "pow": 1.9, "kind": "attack", "stun": true, "zone": true,
		"desc": "劍齒天翔虎皇專屬技，自蒼穹裂界一擊使目標暈眩，留下火焰。"},
	"obsidian_eruption": {"name": "玄炎噴發", "element": "earth", "cost": 4, "rng": 2, "pow": 1.7, "kind": "attack", "status": "burn", "turns": 2, "zone": true,
		"desc": "熔岩甲龍皇專屬技，山嶽噴發灼燒目標並留下熔岩。"},
	"stormlight_mirage": {"name": "嵐光幻舞", "element": "light", "cost": 4, "rng": 3, "pow": 0.75, "kind": "attack", "hits": 3, "status": "weak", "turns": 2,
		"desc": "始祖光翼鳥皇專屬技，嵐光三連幻舞並使目標弱化。"},
	"azure_peak_crush": {"name": "蒼嶽崩擊", "element": "earth", "cost": 4, "rng": 2, "pow": 1.85, "kind": "attack", "stun": true, "zone": true,
		"desc": "太古恐狼皇專屬技，蒼嶽之重崩擊目標並使其暈眩。"},
	"sacred_tide_rain": {"name": "聖潮天雨", "element": "water", "cost": 3, "rng": 4, "pow": 1.4, "kind": "attack", "status": "blind", "turns": 2, "zone": true,
		"desc": "海翼蛇頸龍皇專屬技，聖潮之雨使目標視障，留下水元素。"},
	"crimson_lotus_bloom": {"name": "紅蓮綻放", "element": "fire", "cost": 4, "rng": 3, "pow": 2.0, "kind": "attack", "status": "burn", "turns": 2, "zone": true,
		"desc": "紅蓮小盜龍皇專屬技，紅蓮綻放的爆炎灼燒目標，留下火焰。"},
	"mistfang_rend": {"name": "霧牙裂潮", "element": "water", "cost": 3, "rng": 2, "pow": 1.7, "kind": "attack", "status": "weak", "turns": 2, "zone": true,
		"desc": "霧牙巨鬣獸皇專屬技，霧中雙牙裂潮並使目標弱化，留下水元素。"},
	"skyforge_barrage": {"name": "天雷齊射", "element": "thunder", "cost": 4, "rng": 4, "pow": 1.65, "kind": "attack", "stun": true, "zone": true,
		"desc": "天雷棘龍皇專屬技，天雷齊射使目標暈眩，留下雷元素。"},
	"stormtide_howl": {"name": "嵐潮天嚎", "element": "water", "cost": 3, "rng": 3, "pow": 1.5, "kind": "attack", "status": "slow", "turns": 2, "zone": true,
		"desc": "嵐潮巨鯊皇專屬技，嵐潮天嚎使目標減速，留下水元素。"},
	"celestial_judgment": {"name": "蒼穹裁決", "element": "light", "cost": 4, "rng": 4, "pow": 2.1, "kind": "attack", "stun": true, "zone": true,
		"desc": "Zi・蒼穹天騎士專屬技，蒼穹之力裁決目標並使其暈眩，留下光元素。"},
	"primordial_tyrant_cannon": {"name": "太古・滅世荷電粒子炮", "element": "fire", "cost": 4, "rng": 6, "pow": 2.0, "kind": "attack", "shape": "line", "shape_len": 6, "shape_width": 2, "def_ignore": 0.4, "status": "armor_break", "turns": 2, "zone": true,
		"desc": "太古滅世暴龍皇大絕招，前方2×6格直線貫穿光柱，無視40%防禦並破甲2回合。"},
	"glacial_mammoth_rampart": {"name": "極地・絕對零度大地震", "element": "water", "cost": 4, "rng": 2, "pow": 1.7, "kind": "attack", "shape": "radius", "shape_len": 2, "freeze_chance": 0.75, "ally_shield": 0.2, "zone": true,
		"desc": "極地冰河猛獁神大絕招，周圍2格敵軍冰爆，高機率凍結定身1回合，友軍獲得護盾。"},
	"triceratops_siege_charge": {"name": "太古・三犄角大地衝鋒", "element": "earth", "cost": 4, "rng": 4, "pow": 1.9, "kind": "attack", "shape": "line", "shape_len": 4, "shape_width": 2, "knockback": 2, "stun_on_block": true, "zone": true,
		"desc": "重裝三角戰車龍大絕招，2排寬直線突進4格貫穿並擊退敵軍2格，撞擊障礙追加暈眩。"},
	"sky_pterosaur_tempest": {"name": "蒼穹・天罰雷暴轟炸", "element": "wind", "cost": 4, "rng": 5, "pow": 1.8, "kind": "attack", "shape": "cross", "sure_hit": true, "zone": true,
		"desc": "蒼穹風神翼龍王大絕招，遠程十字5格空襲，無視地形遮蔽與閃避。"},
	"genesis_paladin_blade": {"name": "聖裁・天穹創世光翼斬", "element": "light", "cost": 4, "rng": 4, "pow": 2.1, "kind": "attack", "shape": "box", "shape_len": 1, "stun": true, "zone": true,
		"desc": "Zi・創世聖騎士大絕招，飛躍鎖定3×3九宮格聖光巨劍審判。"},
	"abyss_dragoon_halberd": {"name": "深淵・魔龍終末全彈掃蕩", "element": "earth", "cost": 4, "rng": 3, "pow": 1.85, "kind": "attack", "shape": "fan", "shape_len": 3, "shape_width": 2, "pull": true, "zone": true,
		"desc": "Zi・深淵龍騎戰神大絕招，前方2排寬超廣角扇形全彈齊射並向中心牽引敵軍。"},
	"genesis_final": {"name": "終焉・原核創世斬", "element": "light", "cost": 5, "rng": 5, "pow": 2.8, "kind": "attack", "shape": "box", "shape_len": 2, "def_ignore": 0.5, "stun": true, "zone": true,
		"desc": "獸魂過載最終奧義，5×5原核創世斬審判全域，無視50%防禦。"},
	"abyss_final": {"name": "終焉・深淵魔龍滅世戟", "element": "earth", "cost": 5, "rng": 4, "pow": 2.6, "kind": "attack", "shape": "fan", "shape_len": 4, "shape_width": 2, "pull": true, "def_ignore": 0.3, "zone": true,
		"desc": "獸魂過載最終奧義，2排寬超廣角滅世戟掃蕩並牽引敵軍至中心。"},
	"quad_final": {"name": "終焉・四象原核爆發", "element": "light", "cost": 5, "rng": 5, "pow": 2.7, "kind": "attack", "shape": "box", "shape_len": 2, "def_ignore": 0.4, "stun": true, "zone": true,
		"desc": "獸魂過載最終奧義，5×5原核爆發審判全域。"},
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
	"fan_sweep": {"name": "扇形掃射", "element": "thunder", "cost": 3, "rng": 3, "pow": 1.1, "kind": "attack", "splash": 1, "zone": true,
		"desc": "CAS邦聯雙管重炮專屬技,扇形火力掃射目標與周圍敵軍。"},
	"charged_particle_cannon": {"name": "荷電粒子炮", "element": "light", "cost": 0, "full_en": true, "requires_unmoved": true, "rng": 99, "pow": 2.4, "kind": "attack", "pierce": true, "def_ignore": 0.3, "overheat": true, "zone": true,
		"desc": "CAS猩紅荷電粒子炮專屬技:本回合未移動且EN全滿才可施放,消耗全部EN,直線貫穿全圖敵軍,無視30%防禦;下回合過熱定身且閃避-50%。"},
	"full_salvo": {"name": "全彈齊射", "element": "fire", "cost": 4, "battle_limit": 1, "rng": 3, "pow": 1.25, "kind": "attack", "splash": 1, "sure_hit": true, "zone": true,
		"desc": "CAS泰坦全彈發射倉專屬技,必中範圍齊射目標與周圍敵軍;每場戰鬥限用1次。"},
	"tactical_overclock": {"name": "戰術超頻", "element": "light", "cost": 2, "rng": 3, "pow": 0.0, "kind": "buff", "status": "power", "turns": 2,
		"desc": "CAS原核奈米修復矩陣專屬技,友軍攻擊力提升30%,持續兩回合。"},
	"blessing": {"name": "光之加護", "element": "light", "cost": 2, "rng": 3, "pow": 0.0, "kind": "buff", "status": "power", "turns": 2,
		"desc": "友軍攻擊力提升 30%,持續兩回合。"},
}

static func skill_def(id: String) -> Dictionary:
	return SKILLS.get(id, {})

static func skill_name(id: String) -> String:
	var fallback := str(skill_def(id).get("name", id))
	return I18n.t("skill." + id) if I18n.has_key("skill." + id) else fallback

static func skill_desc(id: String, info: Dictionary = {}) -> String:
	var key := "skill." + id + ".desc"
	var base := I18n.t(key) if I18n.has_key(key) else str(skill_def(id).get("desc", ""))
	var eff := skill_effect_text(id, info)
	return base + ("\n" + eff if eff != "" else "")

## Numeric effect line generated from the same data battle.gd executes,
## so the description can never drift from the real effect.
static func skill_effect_text(id: String, info: Dictionary = {}) -> String:
	var s: Dictionary = info if not info.is_empty() else skill_def(id)
	if s.is_empty():
		return ""
	var parts: Array[String] = []
	var pow_v := float(s.get("pow", 0.0))
	if pow_v > 0.0:
		var hits := int(s.get("hits", 1))
		if hits > 1:
			parts.append(I18n.t("ui.skill_effect.damage_hits", {"pow": int(round(pow_v * 100.0)), "hits": hits, "total": int(round(pow_v * hits * 100.0))}))
		else:
			parts.append(I18n.t("ui.skill_effect.damage", {"pow": int(round(pow_v * 100.0))}))
	if float(s.get("heal", 0.0)) > 0.0:
		parts.append(I18n.t("ui.skill_effect.heal", {"pct": int(round(float(s.heal) * 100.0))}))
	var shape := str(s.get("shape", ""))
	var slen := int(s.get("shape_len", 1))
	match shape:
		"line":
			parts.append(I18n.t("ui.skill_effect.shape_line", {"len": slen, "width": int(s.get("shape_width", 1))}))
		"fan":
			parts.append(I18n.t("ui.skill_effect.shape_fan", {"len": slen, "width": int(s.get("shape_width", 1))}))
		"radius":
			parts.append(I18n.t("ui.skill_effect.shape_radius", {"len": slen}))
		"cross":
			parts.append(I18n.t("ui.skill_effect.shape_cross"))
		"box":
			parts.append(I18n.t("ui.skill_effect.shape_box", {"size": slen * 2 + 1}))
	if bool(s.get("pierce", false)):
		parts.append(I18n.t("ui.skill_effect.pierce"))
	if int(s.get("splash", 0)) > 0:
		parts.append(I18n.t("ui.skill_effect.splash", {"radius": int(s.splash)}))
	if float(s.get("splash_pow", 0.0)) > 0.0:
		parts.append(I18n.t("ui.skill_effect.splash_pow", {"radius": int(s.get("splash_radius", 1)), "pow": int(round(float(s.splash_pow) * 100.0))}))
	if bool(s.get("sure_hit", false)):
		parts.append(I18n.t("ui.skill_effect.sure_hit"))
	if float(s.get("def_ignore", 0.0)) > 0.0:
		parts.append(I18n.t("ui.skill_effect.def_ignore", {"pct": int(round(float(s.def_ignore) * 100.0))}))
	for st_key: String in ["status", "status2"]:
		if s.has(st_key):
			parts.append(I18n.t("ui.skill_effect.status", {"status": status_name(str(s[st_key])), "detail": status_detail(str(s[st_key])), "turns": int(s.get("turns", 1))}))
	if bool(s.get("stun", false)):
		parts.append(I18n.t("ui.skill_effect.stun"))
	if float(s.get("freeze_chance", 0.0)) > 0.0:
		parts.append(I18n.t("ui.skill_effect.freeze", {"pct": int(round(float(s.freeze_chance) * 100.0))}))
	if int(s.get("knockback", 0)) > 0:
		parts.append(I18n.t("ui.skill_effect.knockback", {"tiles": int(s.knockback)}))
	if bool(s.get("pull", false)):
		parts.append(I18n.t("ui.skill_effect.pull"))
	if float(s.get("ally_shield", 0.0)) > 0.0:
		parts.append(I18n.t("ui.skill_effect.ally_shield", {"pct": int(round(float(s.ally_shield) * 100.0))}))
	if bool(s.get("zone", false)):
		parts.append(I18n.t("ui.skill_effect.zone", {"element": element_name(str(s.get("element", "")))}))
	if bool(s.get("overheat", false)):
		parts.append(I18n.t("ui.skill_effect.overheat"))
	if int(s.get("battle_limit", 0)) > 0:
		parts.append(I18n.t("ui.skill_effect.battle_limit", {"n": int(s.battle_limit)}))
	if bool(s.get("full_en", false)):
		parts.append(I18n.t("ui.skill_effect.full_en"))
	return I18n.t("ui.skill_effect.prefix") + "；".join(parts) if not parts.is_empty() else ""

## What each status actually does, in numbers (mirrors battle.gd).
static func status_detail(id: String) -> String:
	var key := "ui.status_detail." + id
	return I18n.t(key) if I18n.has_key(key) else ""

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
	"claw": {"name": "利爪刃", "slot": "weapon", "tier": 1, "stats": {"atk": 5}, "series": "general", "glyph": "claw", "color": Color("c8d4e8"), "desc": "攻擊力 +5"},
	"cannon": {"name": "電磁炮", "slot": "weapon", "tier": 1, "stats": {"atk": 3, "rng": 1}, "series": "general", "glyph": "cannon", "color": Color("66b6ff"), "desc": "攻擊力 +3,射程 +1"},
	"flame_fang": {"name": "烈焰牙", "slot": "weapon", "tier": 2, "stats": {"atk": 9}, "series": "flare", "glyph": "claw", "color": Color("ff7a33"), "desc": "攻擊力 +9"},
	"thunder_cannon": {"name": "雷鳴炮", "slot": "weapon", "tier": 2, "stats": {"atk": 7, "rng": 1}, "series": "storm", "glyph": "cannon", "color": Color("ffd93b"), "desc": "攻擊力 +7,射程 +1"},
	"dragon_fang": {"name": "破天龍牙", "slot": "weapon", "tier": 3, "stats": {"atk": 15}, "series": "dragon", "glyph": "fang", "color": Color("ffcc33"), "desc": "攻擊力 +15"},
	"plate": {"name": "鋼甲", "slot": "armor", "tier": 1, "stats": {"def": 4, "hp": 12}, "series": "general", "glyph": "plate", "color": Color("9aa7bd"), "desc": "防禦 +4,耐久 +12"},
	"crystal_shield": {"name": "晶盾", "slot": "armor", "tier": 1, "stats": {"def": 3, "hp": 8}, "series": "general", "glyph": "shield", "color": Color("52d6ff"), "desc": "防禦 +3,耐久 +8"},
	"lava_armor": {"name": "熔岩甲", "slot": "armor", "tier": 2, "stats": {"def": 8, "hp": 20}, "series": "flare", "glyph": "plate", "color": Color("ff6a2b"), "desc": "防禦 +8,耐久 +20"},
	"arrester": {"name": "避雷盾", "slot": "armor", "tier": 2, "stats": {"def": 8, "hp": 18}, "series": "storm", "glyph": "shield", "color": Color("ffe45c"), "desc": "防禦 +8,耐久 +18"},
	"dragon_scale": {"name": "龍鱗甲", "slot": "armor", "tier": 3, "stats": {"def": 13, "hp": 40}, "series": "dragon", "glyph": "scale", "color": Color("3de08a"), "desc": "防禦 +13,耐久 +40"},
	"thruster": {"name": "推進器", "slot": "module", "tier": 1, "stats": {"mov": 1}, "series": "general", "glyph": "thruster", "color": Color("ff9d3b"), "desc": "移動力 +1"},
	"sensor": {"name": "感應器", "slot": "module", "tier": 1, "stats": {"en": 2}, "series": "general", "glyph": "sensor", "color": Color("46e0ff"), "desc": "最大能量 +2"},
	"repair": {"name": "修復模組", "slot": "module", "tier": 1, "stats": {"regen": 8}, "series": "general", "glyph": "repair", "color": Color("5be38a"), "desc": "每回合回復 8% 耐久"},
	"blast_core": {"name": "爆燃核心", "slot": "module", "tier": 2, "stats": {"skill_pow": 25}, "series": "flare", "glyph": "core", "color": Color("ff5a2b"), "desc": "技能威力 +25%"},
	"arc_core": {"name": "電弧核心", "slot": "module", "tier": 2, "stats": {"skill_pow": 15, "mov": 1}, "series": "storm", "glyph": "core", "color": Color("ffe033"), "desc": "技能威力 +15%,移動力 +1"},
	"reactor": {"name": "融合反應爐", "slot": "module", "tier": 3, "stats": {"fuse_bonus": 2, "atk": 4, "def": 3}, "series": "dragon", "glyph": "reactor", "color": Color("ff4fd8"), "desc": "合體持續 +2 回合,攻擊 +4,防禦 +3"},
	# Sacred-beast Tier-3 sets (Chen 2026-12-21): locked until stage 11 /
	# AI Trial Tower, hidden from codex/warehouse/forge until unlocked via
	# Campaign.unlock_armor (same gate as CAS). No recipes yet.
	"suzaku_blade": {"locked": true, "name": "朱雀炎刃", "slot": "weapon", "tier": 3, "stats": {"atk": 14}, "series": "suzaku", "glyph": "claw", "color": Color("ff4a3b"), "desc": "攻擊力 +14"},
	"suzaku_plume": {"locked": true, "name": "朱雀羽甲", "slot": "armor", "tier": 3, "stats": {"def": 10, "hp": 30}, "series": "suzaku", "glyph": "plate", "color": Color("ff7a4a"), "desc": "防禦 +10,耐久 +30"},
	"suzaku_core": {"locked": true, "name": "朱雀爆炎核", "slot": "module", "tier": 3, "stats": {"skill_pow": 30}, "series": "suzaku", "glyph": "core", "color": Color("ffb03b"), "desc": "技能威力 +30%"},
	"genbu_breaker": {"locked": true, "name": "玄武破甲錘", "slot": "weapon", "tier": 3, "stats": {"atk": 10}, "series": "genbu", "glyph": "cannon", "color": Color("4aa8ff"), "def_ignore": 0.2, "desc": "攻擊力 +10,攻擊無視 20% 防禦"},
	"genbu_shell": {"locked": true, "name": "玄武重殼", "slot": "armor", "tier": 3, "stats": {"def": 16, "hp": 50}, "series": "genbu", "glyph": "shield", "color": Color("3b7aff"), "desc": "防禦 +16,耐久 +50"},
	"genbu_matrix": {"locked": true, "name": "玄武再生矩陣", "slot": "module", "tier": 3, "stats": {"regen": 10}, "series": "genbu", "glyph": "repair", "color": Color("4dffb8"), "desc": "每回合回復 10% 耐久"},
	"seiryu_lance": {"locked": true, "name": "青龍疾風槍", "slot": "weapon", "tier": 3, "stats": {"atk": 12, "rng": 1}, "series": "seiryu", "glyph": "fang", "color": Color("57e0a0"), "desc": "攻擊力 +12,射程 +1"},
	"seiryu_scale": {"locked": true, "name": "青龍風鱗", "slot": "armor", "tier": 3, "stats": {"def": 10}, "series": "seiryu", "glyph": "scale", "color": Color("3bd6c8"), "evade": 0.15, "desc": "防禦 +10,閃避 +15%"},
	"seiryu_thruster": {"locked": true, "name": "青龍蒼嵐推進器", "slot": "module", "tier": 3, "stats": {"mov": 2}, "series": "seiryu", "glyph": "thruster", "color": Color("8affd6"), "desc": "移動力 +2"},
	"cas_falcon_wing": {"locked": true, "art_path": "res://assets/ai/armor/cas_falcon_wing.png", "name": "獵鷹高機動翼", "slot": "armor_set", "tier": 4, "stats": {"mov": 2}, "series": "cas", "glyph": "thruster", "color": Color("66ccff"), "flying": true, "style": "高機動空中突襲", "desc": "飛行適性(無視深水與障礙),移動力 +2"},
	"cas_twin_cannon": {"locked": true, "art_path": "res://assets/ai/armor/cas_twin_cannon.png", "name": "邦聯雙管重炮", "slot": "armor_set", "tier": 4, "stats": {"atk": 10, "rng": 2, "mov": -1}, "series": "cas", "glyph": "cannon", "color": Color("8fb7ff"), "grants_skill": "fan_sweep", "style": "遠程火力壓制", "desc": "攻擊力 +10,射程 +2,移動力 -1,解鎖【扇形掃射】"},
	"cas_shadow_cloak": {"locked": true, "art_path": "res://assets/ai/armor/cas_shadow_cloak.png", "name": "暗影光學披風", "slot": "armor_set", "tier": 4, "stats": {"def": 6, "hp": 15}, "series": "cas", "glyph": "shield", "color": Color("7a5cff"), "evade": 0.35, "evade_terrain": ["forest", "mountain"], "first_crit": true, "style": "隱形暗殺刺客", "desc": "森林/山地閃避 +35%,首擊必定暴擊"},
	"cas_particle_cannon": {"locked": true, "art_path": "res://assets/ai/armor/cas_particle_cannon.png", "name": "猩紅荷電粒子炮", "slot": "armor_set", "tier": 4, "stats": {"atk": 14}, "series": "cas", "glyph": "cannon", "color": Color("ff3355"), "grants_skill": "charged_particle_cannon", "style": "毀滅級貫穿砲擊", "desc": "攻擊力 +14,解鎖【荷電粒子炮】:未移動且滿EN施放,全圖直線貫穿,下回合過熱定身"},
	"cas_titan_launcher": {"locked": true, "art_path": "res://assets/ai/armor/cas_titan_launcher.png", "name": "泰坦全彈發射倉", "slot": "armor_set", "tier": 4, "stats": {"def_mult": 1.25, "hp_mult": 1.2, "mov": -1}, "series": "cas", "glyph": "plate", "color": Color("ffb03b"), "grants_skill": "full_salvo", "style": "重武裝移動堡壘", "desc": "防禦 +25%,耐久 +20%,移動力 -1,解鎖必中【全彈齊射】(每場限用1次)"},
	"cas_nano_matrix": {"locked": true, "art_path": "res://assets/ai/armor/cas_nano_matrix.png", "name": "原核奈米修復矩陣", "slot": "armor_set", "tier": 4, "stats": {"en": 2}, "series": "cas", "glyph": "core", "color": Color("4dffb8"), "aura_heal": 15, "grants_skill": "tactical_overclock", "style": "戰術醫療支援", "desc": "周圍友軍每回合回復 15% 耐久,解鎖【戰術超頻】"},
}

# Equipment series are data-driven: add one entry here plus series.<id>.name /
# series.<id>.desc rows in data/translations.csv and the codex + filter UI pick
# it up automatically. "bonus" series grant Full-Set Fusion at 3 pieces;
# "effects" are applied generically by BattleUnit. See docs/equipment-series.md.
const SERIES := {
	"general": {"name": "通用", "desc": "基礎通用武裝,不屬於任何套裝系列。", "color": Color("9fb4cc"), "glyph": "plate", "order": 0, "enabled": true, "bonus": false, "resonance": {}},
	"flare": {"name": "烈焰", "desc": "全裝合體【烈焰共鳴】:攻擊力 +15%,攻擊使敵人灼燒。", "color": Color("ff6a2b"), "glyph": "claw", "order": 10, "enabled": true, "bonus": true, "resonance": {"pieces": 3, "effects": {"atk_mult": 1.15}}},
	"storm": {"name": "雷霆", "desc": "全裝合體【雷霆共鳴】:移動力 +1,攻擊使敵人減速。", "color": Color("ffd93b"), "glyph": "cannon", "order": 20, "enabled": true, "bonus": true, "resonance": {"pieces": 3, "effects": {"mov_add": 1}}},
	"dragon": {"name": "龍皇", "desc": "全裝合體【龍皇共鳴】:全能力 +12%,合體持續 +1 回合。", "color": Color("3de08a"), "glyph": "fang", "order": 30, "enabled": true, "bonus": true, "resonance": {"pieces": 3, "effects": {"hp_mult": 1.12, "atk_mult": 1.12, "def_mult": 1.12, "fuse_bonus_add": 1}}},
	"suzaku": {"name": "朱雀", "desc": "全裝合體【朱雀共鳴】:技能傷害 +15%,擊殺目標回復 2 EN。", "color": Color("ff4a3b"), "glyph": "claw", "order": 32, "enabled": true, "bonus": true, "locked": true, "resonance": {"pieces": 3, "effects": {"skill_mult": 1.15, "kill_en": 2}}},
	"genbu": {"name": "玄武", "desc": "全裝合體【玄武共鳴】:受擊反彈 25% 傷害,每回合獲得最大耐久 10% 護盾。", "color": Color("4aa8ff"), "glyph": "shield", "order": 34, "enabled": true, "bonus": true, "locked": true, "resonance": {"pieces": 3, "effects": {"reflect_pct": 0.25, "turn_shield_pct": 10}}},
	"seiryu": {"name": "青龍", "desc": "全裝合體【青龍共鳴】:移動力 +1,攻擊或技能後可再移動 2 格。", "color": Color("57e0a0"), "glyph": "fang", "order": 36, "enabled": true, "bonus": true, "locked": true, "resonance": {"pieces": 3, "effects": {"mov_add": 1, "post_action_move": 2}}},
	"cas": {"name": "CAS外掛武裝", "desc": "外掛換裝武裝系列:每件賦予專屬戰術效果或技能。", "color": Color("66ccff"), "glyph": "cannon", "order": 40, "enabled": true, "bonus": false, "resonance": {}},
}
const DEFAULT_SERIES := "general"
# Back-compat alias for older callers/tests.
const SETS := SERIES

static func series_def(id: String) -> Dictionary:
	var d: Dictionary = SERIES.get(id, {})
	return d if not d.is_empty() and bool(d.get("enabled", true)) else SERIES[DEFAULT_SERIES]

static func series_id(id: String) -> String:
	# Unknown / empty / disabled ids fall back to the general series, never null.
	var d: Dictionary = SERIES.get(id, {})
	return id if not d.is_empty() and bool(d.get("enabled", true)) else DEFAULT_SERIES

static func series_list() -> Array:
	var ids: Array = []
	for id: String in SERIES:
		if bool((SERIES[id] as Dictionary).get("enabled", true)):
			ids.append(id)
	ids.sort_custom(func(a: String, b: String) -> bool: return int((SERIES[a] as Dictionary).get("order", 999)) < int((SERIES[b] as Dictionary).get("order", 999)))
	return ids

static func equip_series_id(item_id: String) -> String:
	if not EQUIP.has(item_id):
		return DEFAULT_SERIES
	var e: Dictionary = EQUIP[item_id]
	# "series" is canonical; legacy "set" still honoured for old data/saves.
	return series_id(str(e.get("series", e.get("set", ""))))

static func _series_text(id: String, suffix: String, fallback: String) -> String:
	for key: String in ["series." + id + suffix, "set." + id + (".bonus" if suffix == ".desc" else "")]:
		if I18n.has_key(key):
			var value := I18n.t(key)
			if value != "" and value != "<null>" and value.to_lower() != "null":
				return value
	return fallback

static func series_name(id: String) -> String:
	var sid := series_id(id)
	return _series_text(sid, ".name", str(series_def(sid).get("name", "通用")))

static func series_desc(id: String) -> String:
	var sid := series_id(id)
	return _series_text(sid, ".desc", str(series_def(sid).get("desc", "")))

static func series_color(id: String) -> Color:
	return series_def(id).get("color", Color("9fb4cc"))

static func series_resonance(id: String) -> Dictionary:
	return series_def(id).get("resonance", {}) if series_id(id) == id else {}

static func series_has_bonus(id: String) -> bool:
	return not series_resonance(id).is_empty()

static func series_resonance_pieces(id: String) -> int:
	return int(series_resonance(id).get("pieces", 3))

# CAS fragment enhancement +5 (Chen 2026-12-21; alloy sink added same day): cost to go from level
# N to N+1 is CAS_ENHANCE_COSTS[N]. Assault profile per level: atk+1,
# def+1, hp+5; support profile (nano matrix): hp+8, def+1.
const CAS_ENHANCE_MAX := 5
const CAS_ENHANCE_COSTS: Array = [
	{"shard": 2, "alloy": 2},
	{"shard": 3, "crystal": 2, "alloy": 2},
	{"shard": 4, "cell": 2, "alloy": 3},
	{"shard": 5, "crystal": 2, "cell": 2, "alloy": 4},
	{"shard": 6, "crystal": 3, "cell": 3, "alloy": 5},
]
const CAS_SUPPORT := ["cas_nano_matrix"]

static func cas_enhance_cost(item_id: String, level: int) -> Dictionary:
	if not is_cas_item(item_id) or level < 0 or level >= CAS_ENHANCE_MAX:
		return {}
	return (CAS_ENHANCE_COSTS[level] as Dictionary).duplicate()

## Cumulative stat bonus of a CAS set enhanced to `level`.
static func cas_enhance_stats(item_id: String, level: int) -> Dictionary:
	var lv := clampi(level, 0, CAS_ENHANCE_MAX)
	if lv <= 0 or not is_cas_item(item_id):
		return {}
	if CAS_SUPPORT.has(item_id):
		return {"hp": 8 * lv, "def": lv}
	return {"atk": lv, "def": lv, "hp": 5 * lv}

# Squad formations (Chen 2026-12-21): judged once at battle start from
# the deployed elements; fusion does not cancel the formation. Priority
# wuxing > yinyang > unipolar so one formation applies at a time.
const FORMATIONS := {
	"wuxing": {"name": "五行輪轉", "desc": "五種基礎屬性齊聚:元素反應傷害 +25%,初始 EN +1。", "reaction_mult": 1.25, "initial_en": 1},
	"yinyang": {"name": "陰陽調和", "desc": "光屬性與三種以上基礎屬性調和:連攜倍率 +0.15,狀態抵抗 +30%。", "combo_add": 0.15, "status_resist": 0.3},
	"unipolar": {"name": "單極強襲", "desc": "同屬性兩台以上:該屬性機體開戰自帶地形共鳴,且共鳴持續 5 回合。", "resonance_turns": 5, "unipolar_min": 2},
}
const BASE_ELEMENTS: Array[String] = ["fire", "water", "wind", "thunder", "earth"]

# AI alert tiers (Chen 2026-12-21): stages 1-9 expand to four tiers at
# 3 / 5 / 7 / 10 replays (first clear never counts). Stage 10 keeps its
# current cap (2 replays, alert capped at Lv.2) until its next story beat.
# shard_mult multiplies max(2, first-clear shard reward) for the alert
# shard bonus paid on a replay win at that tier.
const ALERT_RULES := {
	0: {"replays": 0, "atk_def_mult": 1.0, "hp_mult": 1.0, "boss_cas": 0, "dark_fusion_cap": 0, "enemy_fusion_cap": 2, "elite_upgrades": 0, "shard_mult": 0.0},
	1: {"replays": 3, "atk_def_mult": 1.15, "hp_mult": 1.0, "boss_cas": 1, "dark_fusion_cap": 0, "enemy_fusion_cap": 2, "elite_upgrades": 0, "shard_mult": 0.3},
	2: {"replays": 5, "atk_def_mult": 1.25, "hp_mult": 1.0, "boss_cas": 1, "dark_fusion_cap": 2, "enemy_fusion_cap": 2, "elite_upgrades": 0, "shard_mult": 0.6},
	3: {"replays": 7, "atk_def_mult": 1.35, "hp_mult": 1.15, "boss_cas": 1, "dark_fusion_cap": 2, "enemy_fusion_cap": 2, "elite_upgrades": 2, "shard_mult": 2.0},
	4: {"replays": 10, "atk_def_mult": 1.50, "hp_mult": 1.30, "boss_cas": 2, "dark_fusion_cap": 3, "enemy_fusion_cap": 3, "elite_upgrades": 2, "shard_mult": 2.5},
}
# Ordinary enemies promoted at alert Lv.3+ (one of each, in this order).
const ALERT_ELITE_UPGRADES: Array[String] = ["shadow_panther", "aegis_guard"]

static func alert_rule(level: int) -> Dictionary:
	return (ALERT_RULES[clampi(level, 0, 4)] as Dictionary).duplicate()

static func alert_level_for_replays(replays: int, stage_index: int) -> int:
	var level := 0
	for lv: int in [1, 2, 3, 4]:
		if replays >= int((ALERT_RULES[lv] as Dictionary).replays):
			level = lv
	# Stage 10 story/replay cap is unchanged for now.
	if stage_index >= 9:
		level = mini(level, 2)
	return level

static func formation_for(elements: Array) -> String:
	var counts: Dictionary = {}
	for e: Variant in elements:
		counts[str(e)] = int(counts.get(str(e), 0)) + 1
	var base_kinds := 0
	for e2: String in BASE_ELEMENTS:
		if counts.has(e2):
			base_kinds += 1
	if base_kinds >= 5:
		return "wuxing"
	if counts.has("light") and base_kinds >= 3:
		return "yinyang"
	if formation_unipolar_element(elements) != "":
		return "unipolar"
	return ""

## The single element Unipolar Assault empowers: the most-deployed element
## with at least two units (ties keep deployment order). "" when none.
static func formation_unipolar_element(elements: Array) -> String:
	var counts: Dictionary = {}
	for e: Variant in elements:
		counts[str(e)] = int(counts.get(str(e), 0)) + 1
	var best := ""
	var best_count := 1
	for e2: Variant in elements:
		var el := str(e2)
		if int(counts.get(el, 0)) > best_count:
			best = el
			best_count = int(counts[el])
	return best

static func formation_name(id: String) -> String:
	if id == "" or not FORMATIONS.has(id):
		return ""
	var key := "formation." + id + ".name"
	return I18n.t(key) if I18n.has_key(key) else str((FORMATIONS[id] as Dictionary).name)

static func formation_desc(id: String) -> String:
	if id == "" or not FORMATIONS.has(id):
		return ""
	var key := "formation." + id + ".desc"
	return I18n.t(key) if I18n.has_key(key) else str((FORMATIONS[id] as Dictionary).desc)

static func formation_effect(id: String, key: String, fallback: float = 0.0) -> float:
	return float((FORMATIONS.get(id, {}) as Dictionary).get(key, fallback))

static func is_cas_item(item_id: String) -> bool:
	var d: Dictionary = EQUIP.get(item_id, {})
	return str(d.get("slot", "")) == "armor_set" and equip_series_id(item_id) == "cas"

static func equip_locked(item_id: String) -> bool:
	return bool((EQUIP.get(item_id, {}) as Dictionary).get("locked", false))

static func armor_art_path(item_id: String) -> String:
	var d: Dictionary = EQUIP.get(item_id, {})
	return str(d.get("art_path", "res://assets/ai/armor/" + item_id + ".png"))

static func set_name(id: String) -> String:
	return series_name(id)

static func set_bonus(id: String, fallback: String = "") -> String:
	var text := series_desc(id)
	return text if text != "" else fallback

const SLOT_NAMES := {"weapon": "武裝", "armor": "裝甲", "module": "模組", "armor_set": "外掛武裝"}
const SLOTS: Array[String] = ["weapon", "armor", "module", "armor_set"]  # armor_set = CAS外掛武裝槽;單體限1套,二機合體繼承最多2套,三/四機自動卸除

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
# Crafting recipes (two ingredients -> one result). hidden recipes stay "???"
# until made, unless unlock_stage is set: clearing that stage opens the
# recipe in the book (Chen 2026-12-22: stage 8 opens the full Dragon
# Emperor series -- dragon_fang / dragon_scale / reactor).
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
	{"a": "flame_fang", "b": "thunder_cannon", "out": "dragon_fang", "hidden": true, "unlock_stage": 8},
	{"a": "lava_armor", "b": "arrester", "out": "dragon_scale", "hidden": true, "unlock_stage": 8},
	{"a": "blast_core", "b": "arc_core", "out": "reactor", "hidden": true, "unlock_stage": 8},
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

static func item_style(id: String) -> String:
	var key := "item." + id + ".style"
	if I18n.has_key(key):
		return I18n.t(key)
	return str((EQUIP.get(id, {}) as Dictionary).get("style", ""))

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
	"tiger+wolf+eagle": "劍齒天翔虎皇", "tiger+rhino+turtle": "熔岩甲龍皇", "wolf+eagle+fox": "始祖光翼鳥皇",
	"wolf+rhino+turtle": "太古恐狼皇", "eagle+turtle+fox": "海翼蛇頸龍皇", "tiger+eagle+fox": "紅蓮小盜龍皇",
	"tiger+wolf+turtle": "霧牙巨鬣獸皇", "tiger+eagle+turtle": "天雷棘龍皇", "wolf+eagle+turtle": "嵐潮巨鯊皇",
	"tiger+rhino+fox": "太古滅世暴龍皇", "rhino+turtle+fox": "極地冰河猛獁神",
	"tiger+wolf+rhino": "重裝三角戰車龍", "eagle+rhino+fox": "蒼穹風神翼龍王",
}
const QUAD_NAMES := {
	"tiger+wolf+eagle+rhino": "Zi・四象聖騎士", "tiger+wolf+eagle+turtle": "Zi・蒼穹天騎士",
	"tiger+eagle+rhino+fox": "Zi・創世聖騎士", "wolf+rhino+turtle+fox": "Zi・深淵龍騎戰神",
}
# Blueprint pacing (32 fusions): basic pairs at stage 2, advanced pairs at
# stage 6, triple prehistoric beasts trimmed by Chen (2026-12-20) to 8 by
# stage 10 -- 3 apex + 5 standard, chosen so each of the 6 base units
# appears in exactly 4 of the 8. The other 5 triples stay preview-locked
# until stage 11 adds new base units; humanoid quads likewise.
const BLUEPRINT_BASIC_PAIRS: Array[String] = ["tiger+wolf", "tiger+eagle", "wolf+eagle", "tiger+turtle", "wolf+turtle", "eagle+turtle", "tiger+rhino", "wolf+rhino"]
# Apex triples (destruction-class ultimates); the pterosaur king is held
# back for stage 11 so only 3 apex are open by stage 10.
const APEX_TRIPLES: Array[String] = ["tiger+rhino+fox", "rhino+turtle+fox", "tiger+wolf+rhino", "eagle+rhino+fox"]
# Stage-8 first batch: 2 apex (tyrant, triceratops) + 2 standard.
const BLUEPRINT_FIRST_TRIPLES: Array[String] = ["tiger+rhino+fox", "tiger+wolf+rhino", "tiger+wolf+eagle", "wolf+rhino+turtle"]
# Stage-10 second batch: 1 apex (mammoth) + 3 standard, completing the 8.
const BLUEPRINT_SECOND_TRIPLES: Array[String] = ["rhino+turtle+fox", "wolf+eagle+fox", "eagle+turtle+fox", "tiger+eagle+turtle"]
const RECRUIT_STAGE := {"turtle": 4, "rhino": 6, "fox": 8}  # 0-based stage index joined before battle

## Stage number (1-based) whose clear grants this blueprint; 0 = preview-locked
## future content; 1 = available from the stage-2 unlock (clear stage 1).
static func blueprint_unlock_stage(key: String) -> int:
	if BLUEPRINT_BASIC_PAIRS.has(key):
		return 1
	if PAIR_NAMES.has(key):
		return 5
	if BLUEPRINT_FIRST_TRIPLES.has(key):
		return 8
	if BLUEPRINT_SECOND_TRIPLES.has(key):
		return 10
	return 0

## Data-driven first-clear unlock preview: category-level hints only, so
## locked blueprint/recruit names stay hidden until they are obtained.
## Returns [{key, params}] translation entries for the sortie/result UI.
static func first_clear_unlock_preview(stage_index: int) -> Array:
	var out: Array = []
	var stage_no := stage_index + 1
	var pairs := 0
	for key: String in PAIR_NAMES:
		if blueprint_unlock_stage(key) == stage_no:
			pairs += 1
	if pairs > 0:
		out.append({"key": "ui.unlock_preview_pair_blueprints", "params": {"n": pairs}})
	var triples := 0
	for key: String in TRIPLE_NAMES:
		if blueprint_unlock_stage(key) == stage_no:
			triples += 1
	if triples > 0:
		out.append({"key": "ui.unlock_preview_triple_blueprints", "params": {"n": triples}})
	var dragon_recipes := 0
	for r: Dictionary in RECIPES:
		if int(r.get("unlock_stage", 0)) == stage_no:
			dragon_recipes += 1
	if dragon_recipes > 0:
		out.append({"key": "ui.unlock_preview_dragon_recipes", "params": {"n": dragon_recipes}})
	var st := stage(stage_index)
	if str(st.get("codex_reward", "")) != "":
		out.append({"key": "ui.unlock_preview_codex", "params": {}})
	if stage_index + 1 < stage_count():
		var nxt := stage(stage_index + 1)
		if str(nxt.get("recruit_before", "")) != "":
			out.append({"key": "ui.unlock_preview_recruit", "params": {}})
		out.append({"key": "ui.unlock_preview_next_stage", "params": {"n": stage_no + 1}})
	var shards := int((st.get("reward", {}) as Dictionary).get("shard", 0))
	if shards > 0:
		out.append({"key": "ui.unlock_preview_shards", "params": {"n": shards}})
	return out

# Dedicated enemy pair fusions (Chen 2026-12-21): every enemy fusion that
# can occur has its own name-matching skull-armor portrait in
# assets/units/enemy_fusion_*.png. Enemy pairing (normal + dark fusion) is
# restricted to this table so no generic/composite fusion can appear.
const ENEMY_FUSIONS := {
	"hyena+hyena": {"name": "雙頭暗影犬", "art": "enemy_fusion_twin_shadow_hound"},
	"hyena+scorpion": {"name": "毒牙鬣蠍", "art": "enemy_fusion_venomfang_hyena_scorpion"},
	"bear+hyena": {"name": "狂暴鬣熊", "art": "enemy_fusion_rampaging_hyena_bear"},
	"scorpion+scorpion": {"name": "雙尾毒蠍王", "art": "enemy_fusion_twin_tail_scorpion_king"},
	"bear+scorpion": {"name": "重砲熊蠍", "art": "enemy_fusion_heavy_cannon_bear_scorpion"},
	"croc+hyena": {"name": "沼澤獵犬", "art": "enemy_fusion_swamp_hunting_hound"},
	"croc+scorpion": {"name": "劇毒鱷蠍", "art": "enemy_fusion_venom_croc_scorpion"},
	"bear+bear": {"name": "雙熊巨獸", "art": "enemy_fusion_twin_bear_behemoth"},
	"bear+croc": {"name": "鋼鐵熊鱷", "art": "enemy_fusion_steel_bear_croc"},
	"croc+croc": {"name": "雙顎鱷王", "art": "enemy_fusion_twin_jaw_croc_king"},
	"storm_raptor+storm_raptor": {"name": "雙翼骷髏風暴鳥", "art": "enemy_fusion_twin_storm_raptor"},
	"orbital_lancer+storm_raptor": {"name": "天穹骷髏槍騎", "art": "enemy_fusion_sky_lancer_raptor"},
	"aegis_guard+defense_turret": {"name": "骷髏要塞砲衛", "art": "enemy_fusion_aegis_turret"},
	"shadow_panther+shadow_panther": {"name": "雙影骷髏豹王", "art": "enemy_fusion_twin_shadow_panther"},
	"orbital_lancer+shadow_panther": {"name": "暗影天槍獵手", "art": "enemy_fusion_shadow_sky_lancer"},
	"aegis_guard+storm_raptor": {"name": "風暴骷髏盾衛", "art": "enemy_fusion_storm_aegis"},
	"scorpion+shadow_panther": {"name": "毒影骷髏豹蠍", "art": "enemy_fusion_shadow_panther_scorpion"},
	"aegis_guard+scorpion": {"name": "毒盾骷髏蠍衛", "art": "enemy_fusion_aegis_scorpion"},
	"scorpion+storm_raptor": {"name": "毒翼骷髏蠍鳥", "art": "enemy_fusion_scorpion_storm_raptor"},
}

# Enemy codex (Chen 2026-12-22; three-way audit 2026-12-29): every
# enemy that can appear -- 9 general units + 3 boss units (boss flag
# in UNITS; their 2x2 bodies made them look like fusions inside the
# general list) + 19 dedicated enemy pair fusions = 31 entries.
# Data-driven from UNITS / ENEMY_FUSIONS so future enemies appear
# automatically in exactly one category. Stats are base values;
# battle applies stage/alert multipliers on top.
const ENEMY_ORDER: Array[String] = ["hyena", "scorpion", "bear", "croc", "boss_croc", "boss_bear", "orbital_lancer", "storm_raptor", "defense_turret", "aegis_guard", "shadow_panther", "boss_swordsman"]

## Skill rows for the enemy codex (Chen 2026-12-22): generated from the
## same skill data battle executes. Base enemies currently have no
## exclusive skills (basic attacks + traits; alert bosses may gain CAS
## skills in battle), enemy pair fusions carry fusion_core_burst +
## fusion_strike. Future enemy skills in UNITS appear automatically.
static func enemy_skill_entries(skill_ids: Array, element: String, rng: int, part_count: int) -> Array:
	var out: Array = []
	for sid_v: Variant in skill_ids:
		var sid := str(sid_v)
		var info: Dictionary
		if sid == "fusion_strike":
			info = {"element": element, "cost": 2, "rng": rng, "pow": 1.5 if part_count == 2 else 1.4,
				"splash_pow": 0.9 if part_count >= 3 else 0.0, "splash_radius": 1 if part_count == 3 else 2}
		else:
			info = skill_def(sid).duplicate()
			if sid in ["fusion_core_burst", "colossus_slam", "beast_god_judgment"]:
				info["element"] = element
		if not info.is_empty():
			out.append({"id": sid, "info": info})
	return out

## Stage numbers (1-based) where an enemy id is rostered; for a fusion
## key, stages rostering both component types (where it may fuse).
static func enemy_codex_stages(ids: Array) -> Array:
	var out: Array = []
	for i in range(stage_count()):
		var present: Dictionary = {}
		for e: Array in stage(i).get("enemies", []):
			present[str(e[0])] = true
		var all_present := true
		for id_v: Variant in ids:
			if not present.has(str(id_v)):
				all_present = false
		if all_present:
			out.append(i + 1)
	return out

static func enemy_codex_entries() -> Array:
	var out: Array = []
	# Grouped general -> boss -> fusion, whatever ENEMY_ORDER says.
	var ordered: Array = []
	for want_boss: bool in [false, true]:
		for id0: String in ENEMY_ORDER:
			if bool(unit_def(id0).get("boss", false)) == want_boss:
				ordered.append(id0)
	for id: String in ordered:
		var d := unit_def(id)
		out.append({"key": id, "kind": "boss" if bool(d.get("boss", false)) else "base", "ids": [id], "stages": enemy_codex_stages([id]), "element": str(d.get("element", "")),
			"hp": int(d.get("hp", 0)), "atk": int(d.get("atk", 0)), "def": int(d.get("def", 0)),
			"mov": int(d.get("mov", 0)), "rng": int(d.get("rng", 0)),
			"art_path": "res://assets/units/%s.png" % str(d.get("tex", "")),
			"boss": bool(d.get("boss", false)), "flying": bool(d.get("flying", false)),
			"water": (d.get("terrain_access", []) as Array).has("water"),
			"aoe": int(d.get("aoe", 0)), "evade": float(d.get("evade", 0.0)),
			"chase": int(d.get("chase_strikes", 1)), "footprint": d.get("footprint", [1, 1]),
			"skills": enemy_skill_entries(d.get("skills", []), str(d.get("element", "")), int(d.get("rng", 1)), 1)})
	for key: String in ENEMY_FUSIONS:
		var ids: Array = key.split("+")
		var spec := fusion_spec(ids, true)
		var sum_hp := 0
		var sum_atk := 0
		var sum_def := 0
		for id2: Variant in ids:
			var d2 := unit_def(str(id2))
			sum_hp += int(d2.get("hp", 0))
			sum_atk += int(d2.get("atk", 0))
			sum_def += int(d2.get("def", 0))
		out.append({"key": key, "kind": "fusion", "ids": ids, "stages": enemy_codex_stages(ids), "element": str(spec.get("element", "")),
			"hp": int(round(float(sum_hp) * float(spec.get("hp_mult", 1.25)))),
			"atk": int(round(float(sum_atk) * float(spec.get("atk_mult", 0.72)))),
			"def": int(round(float(sum_def) * float(spec.get("def_mult", 0.62)))),
			"mov": int(spec.get("mov", 0)), "rng": int(spec.get("rng", 0)),
			"art_path": str(spec.get("art_path", "")),
			"boss": false, "flying": bool(spec.get("flying", false)),
			"water": (spec.get("terrain_access", []) as Array).has("water"),
			"aoe": int(spec.get("aoe", 0)), "evade": 0.0, "chase": 1,
			"footprint": spec.get("footprint", [1, 1]),
			"skills": enemy_skill_entries(spec.get("skills", []), str(spec.get("element", "")), int(spec.get("rng", 1)), ids.size())})
	return out

static func enemy_fusion_defined(ids: Array) -> bool:
	return ids.size() == 2 and ENEMY_FUSIONS.has(fusion_key(ids))

static func enemy_fusion_art(ids: Array) -> String:
	var d: Dictionary = ENEMY_FUSIONS.get(fusion_key(ids), {})
	return str(d.get("art", ""))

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
	# Light + any element: holy purification (Chen balance pass 2026-12-20).
	"fire+light": {"name": "聖光淨化", "aoe": 1, "dmg": 0.6, "cleanse": true, "zone": "light", "zone_r": 1, "zone_turns": 2, "desc": "聖光淨化範圍內敵人,清除強化與護盾並留下光場。", "color": Color("ffe98a")},
	"water+light": {"name": "聖光淨化", "aoe": 1, "dmg": 0.6, "cleanse": true, "zone": "light", "zone_r": 1, "zone_turns": 2, "desc": "聖光淨化範圍內敵人,清除強化與護盾並留下光場。", "color": Color("ffe98a")},
	"wind+light": {"name": "聖光淨化", "aoe": 1, "dmg": 0.6, "cleanse": true, "zone": "light", "zone_r": 1, "zone_turns": 2, "desc": "聖光淨化範圍內敵人,清除強化與護盾並留下光場。", "color": Color("ffe98a")},
	"thunder+light": {"name": "聖光淨化", "aoe": 1, "dmg": 0.6, "cleanse": true, "zone": "light", "zone_r": 1, "zone_turns": 2, "desc": "聖光淨化範圍內敵人,清除強化與護盾並留下光場。", "color": Color("ffe98a")},
	"earth+light": {"name": "聖光淨化", "aoe": 1, "dmg": 0.6, "cleanse": true, "zone": "light", "zone_r": 1, "zone_turns": 2, "desc": "聖光淨化範圍內敵人,清除強化與護盾並留下光場。", "color": Color("ffe98a")},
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
	"light": {"name": "光場", "color": Color("ffe98a"), "base": true},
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
"power": "強", "resonance": "共", "awake": "醒", "haste": "速", "armor_break": "破", "freeze": "凍", "shield": "盾",
}
const STATUS_GOOD: Array[String] = ["power", "resonance", "awake", "haste"]

const STATUS_NAMES := {
	"stun": "暈眩", "slow": "減速", "weak": "弱化", "blind": "視障", "silence": "封技", "burn": "灼燒",
	"power": "強化", "haste": "加速", "overheat": "過熱", "resonance": "地形共鳴", "awake": "魂石解放", "armor_break": "破甲", "freeze": "凍結", "shield": "護盾",
}

# --------------------------------------------------------------------------
# Terrain
# --------------------------------------------------------------------------
# glyph -> terrain
const TERRAIN := {
	".": {"id": "plain", "name": "平原", "cost": 1, "block": false, "tags": ["land"], "element": "", "color": Color("6b6a45")},
	"f": {"id": "forest", "name": "森林", "cost": 2, "block": false, "tags": ["land"], "element": "wind", "color": Color("2f6b3a")},
	"w": {"id": "water", "name": "深水", "cost": 2, "block": false, "tags": ["water"], "element": "water", "color": Color("123f6e"), "art": "water"},
	"~": {"id": "shallow_water", "name": "淺灘沼澤", "cost": 2, "block": false, "tags": ["land", "water"], "element": "water", "color": Color("5f7a4a"), "art": "water"},
	"p": {"id": "bridge", "name": "能量浮橋", "cost": 1, "block": false, "tags": ["land", "water"], "element": "thunder", "color": Color("4f9fc4")},
	"l": {"id": "lava", "name": "岩漿", "cost": 2, "block": false, "tags": ["land"], "element": "fire", "color": Color("c4421c"), "hazard": 8},
	"m": {"id": "mountain", "name": "山地", "cost": 3, "block": false, "tags": ["land"], "element": "earth", "color": Color("6a5b4a")},
	"c": {"id": "crystal", "name": "能量晶", "cost": 1, "block": false, "tags": ["land"], "element": "thunder", "color": Color("3a4f8a")},
	"#": {"id": "ruin", "name": "廢墟", "cost": 99, "block": true, "tags": ["land"], "element": "", "color": Color("46566b")},
	"B": {"id": "base", "name": "據點", "cost": 1, "block": false, "tags": ["land"], "element": "light", "color": Color("55607a")},
}

# --------------------------------------------------------------------------
# Stages
# --------------------------------------------------------------------------
const STAGES: Array = [
	{
		"id": "s1", "enemy_scale": 0.85, "replay_enemy_scale": 1.0, "name": "荒原遭遇", "goal": "annihilate", "deploy": 3, "par": 6,
		"summary": "在荒原與叛軍偵察部隊交戰，學習基本操作；戰後原核吸收數據，解封基礎雙機合體。",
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
		"tips": ["相鄰的兩台友軍可以發動【連攜】,兩機同時出擊,並引發元素反應。", "屬性相剋:火>風>地>雷>水>火,傷害 +25%。"],
	},
	{
		"id": "s2", "enemy_scale": 0.8, "replay_enemy_scale": 1.0, "name": "蒸氣峽谷", "goal": "annihilate", "deploy": 3, "par": 8,
		"summary": "峽谷深水與岩漿交錯，守住能量浮橋；活用已解封的雙機合體與戰場元素反應。",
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
		"tips": ["技能會在目標格留下元素;兩種不同元素重疊就會產生【元素反應】。", "中央的【能量浮橋】是所有陸行機體都能通過的安全路線;深水則保留給蒼雷鷹與水屬性機體作為捷徑。", "選擇相鄰友軍再按【合體】,兩機合為一體,數值大幅提升。"],
	},
	{
		"id": "s3", "enemy_scale": 0.8, "replay_enemy_scale": 1.0, "name": "晶石高地", "goal": "occupy", "deploy": 3, "par": 9,
		"summary": "佔領高地據點。解鎖【地形融合】、能量晶注入與【魂石解放】。",
		"goal_text": "讓任一機體連續兩回合停留在據點(發光平台)上",
		"features": ["combo", "pair", "zones", "terrain", "awaken"],
		"turn_limit": 14,
		"map": [
			"c...f...m...c..",
			"..m...ff..c..f.",
			"....#...~....c.",
			"f..c..m.....f..",
			"...#.B..#...c..",
			"f..c..m.....f..",
			"....#...~....c.",
			"..m...ff..c..f.",
			"c...f...m...c..",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [0, 4], [1, 2], [1, 6]],
		"enemies": [["hyena", 5, 2], ["hyena", 5, 6], ["scorpion", 7, 3], ["scorpion", 7, 5], ["croc", 9, 4]],
		"reward": {"alloy": 2, "crystal": 2, "cell": 3, "shard": 1, "phoenix_soul": 1, "qilin_soul": 1},
		"tips": ["站在與自己屬性相同的地形上,會獲得【地形共鳴】:攻擊力 +25%。", "踩上能量晶可獲得能量晶;兩顆可為機體注入強化。", "營地可將魂石融合到機體,戰鬥中使用【解放】進入強化形態。"],
	},
	{
		"id": "s4", "enemy_scale": 0.75, "replay_enemy_scale": 0.9, "name": "鐵顎沼澤", "goal": "boss", "deploy": 3, "par": 9,
		"summary": "鋼牙鱷王盤踞沼澤。敵人也會發動【敵方合體】,小心紫紅警告!",
		"goal_text": "擊破首領「鋼牙鱷王」",
		"features": ["combo", "pair", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": [
			"....~~..f...",
			".f..~~....f.",
			"....~..m..~.",
			"~~.....#..~~",
			"~~..f.....~.",
			"~~.....#..~~",
			"....~..m..~.",
			".f..~~....f.",
			"....~~..f...",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [0, 4], [1, 2], [1, 6]],
		"enemies": [["boss_croc", 10, 4], ["hyena", 7, 2], ["hyena", 7, 6], ["scorpion", 8, 3], ["croc", 9, 5]],
		"reward": {"alloy": 3, "crystal": 2, "cell": 2, "shard": 2, "tortoise_soul": 1},
		"tips": ["敵人頭上出現【合體中】標記時,在下一回合前擊破或暈眩其中一台就能打斷。", "三機合體藍圖將於第8關首通後開放;先以雙機合體與連攜擊破首領。", "沼澤淺水全員可走但移動消耗 2;深水只有飛行與水屬性機體能進入。"],
	},
	{
		"id": "s5", "enemy_scale": 0.7, "replay_enemy_scale": 0.85, "name": "暴君王座", "goal": "boss", "deploy": 4, "par": 10, "recruit_before": "turtle",
		"summary": "暴君熊皇盤踞王座，玄龜加入隊伍，出擊上限提升至4台，迎戰第一季最終首領。",
		"goal_text": "擊破首領「暴君熊皇」",
		"features": ["combo", "pair", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": [
			"c..l..B..l..c.....",
			"..m.#..#.m..f.....",
			"f....~~....f..c...",
			"..#.......#.m.....",
			"l...........l.....",
			"..#.........m.....",
			"f....~~....f..c...",
			"..m.#..#.m..f.....",
			"c..l....l..c......",
		],
		"spawns": [[0, 3], [0, 5], [1, 4], [0, 4], [1, 2], [1, 6]],
		"enemies": [["boss_bear", 10, 4], ["bear", 8, 2], ["croc", 7, 3], ["croc", 7, 5], ["scorpion", 9, 1], ["hyena", 6, 4]],
		"reward": {"alloy": 4, "crystal": 3, "cell": 3, "shard": 3},
		"tips": ["玄龜的支援與水炮能穩住前線;雙機合體是本關主力。", "裝備整套同系列可啟動【全裝合體】,先在營地合成吧。"],
	},
	{
		"id": "s6", "enemy_scale": 0.8, "replay_enemy_scale": 0.95, "name": "星際訊號與浮空巨塔", "goal": "annihilate", "deploy": 4, "par": 11,
		"summary": "仰攻百層浮空要塞『艾恩核心塔』,擊退空降機械軍團。",
		"goal_text": "擊退空降機械軍團",
		"features": ["combo", "pair", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": ["c....m....#..c.","..f....m......f","....##....c....",".m......f...#..","....c..B....m..",".m......f...#..","....##....c....","..f....m......f","c....m....#..c."],
		"spawns": [[0,3],[0,5],[1,4],[0,4],[1,2],[1,6]],
		"enemies": [["orbital_lancer",10,1],["orbital_lancer",11,4],["orbital_lancer",10,7],["storm_raptor",12,2],["storm_raptor",12,6],["bear",13,4],["hyena",9,4]],
		"reward": {"alloy":4,"crystal":3,"cell":3,"shard":2},
		"tips": ["空降槍騎與風暴機械鳥皆為飛行單位,先以遠程與合體技削減數量。"],
	},
	{
		"id": "s7", "enemy_scale": 0.85, "replay_enemy_scale": 0.98, "name": "高空風暴與蒼穹突襲", "goal": "annihilate", "deploy": 5, "recruit_before": "rhino", "par": 11,
		"summary": "穿越斷橋與深淵,奪下制空權,突破飛行機械鳥群的遠程騷擾。",
		"goal_text": "殲滅飛行機械鳥群並突破深淵",
		"features": ["combo", "pair", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": ["....www....f...","..f.www..m.....","....www....c...",".m..www..#.....","....ppp........",".m..www..#.....","....www....c...","..f.www..m.....","....www....f..."],
		"spawns": [[0,3],[0,5],[1,4],[0,4],[1,2],[1,6]],
		"enemies": [["storm_raptor",8,1],["storm_raptor",10,3],["storm_raptor",10,5],["storm_raptor",8,7],["storm_raptor",11,2],["storm_raptor",11,6],["orbital_lancer",12,4],["scorpion",13,4]],
		"reward": {"alloy":4,"crystal":3,"cell":3,"shard":5},
		"tips": ["中央浮橋是陸行機體的命脈;兩側深水只有飛行與水屬性機體能進入,飛行敵軍會隔著深淵遠程騷擾。"],
	},
	{
		"id": "s8", "enemy_scale": 0.8, "replay_enemy_scale": 0.95, "name": "鋼鐵防線的炮火洗禮", "goal": "annihilate", "deploy": 5, "par": 11, "turn_limit": 14,
		"summary": "限時突破自動防禦砲塔與重裝盾衛組成的火力封鎖線。",
		"goal_text": "14回合內殲滅防線守軍",
		"features": ["combo", "pair", "triple", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": ["c....#.....#....c.","..f....m......f...","....##....c....#..",".m......f......m..","....c..B....c.....",".m......f......m..","....##....c....#..","..f....m......f...","c....#.....#....c."],
		"spawns": [[0,3],[0,5],[1,4],[0,4],[1,2],[1,6]],
		"enemies": [["defense_turret",11,1],["defense_turret",12,4],["defense_turret",11,7],["aegis_guard",10,3],["aegis_guard",10,5],["scorpion",14,2],["scorpion",14,6],["orbital_lancer",15,4]],
		"alert4_supply": [[7,2],[7,6]],
		"reward": {"alloy":5,"crystal":3,"cell":3,"shard":6},
		"tips": ["砲塔射程長但無法移動;用盾衛擋線的空隙切入,或以合體必殺快速拆塔。"],
	},
	{
		"id": "s9", "enemy_scale": 0.85, "replay_enemy_scale": 0.98, "name": "迷霧迴廊的暗殺者", "goal": "annihilate", "deploy": 6, "recruit_before": "fox", "par": 11,
		"summary": "深入塔內暗影迷宮,提防高閃避光學迷彩機械豹的伏擊。",
		"goal_text": "殲滅迷霧迴廊的暗殺者",
		"features": ["combo", "pair", "triple", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": ["f..#..f...#..f.","..f...##...f...","f...f....#..f..","...##..f....#..","f.....B.....f..","...##..f....#..","f...f....#..f..","..f...##...f...","f..#..f...#..f."],
		"spawns": [[0,3],[0,5],[1,4],[0,4],[1,2],[1,6]],
		"enemies": [["shadow_panther",7,2],["shadow_panther",8,4],["shadow_panther",7,6],["shadow_panther",10,1],["shadow_panther",10,7],["shadow_panther",12,4],["scorpion",13,2],["scorpion",13,6]],
		"reward": {"alloy":5,"crystal":4,"cell":3,"shard":6},
		"tips": ["機械豹在森林與山地閃避率大增;把它們逼到開闊地或用必中範圍技處理。"],
	},
	{
		"id": "s10", "enemy_scale": 0.85, "replay_enemy_scale": 0.92, "name": "雙劍流光與極限連擊", "goal": "boss", "deploy": 5, "par": 12, "captured": "fox",
		"summary": "幻狐在迷霧迴廊後被劍豪機神俘獲!對決中層守護者『雙刀劍豪機神』,救援幻狐並擊破領主。",
		"goal_text": "擊破雙刀劍豪機神,且被俘的幻狐必須存活", "replay_limit": 3,
		"features": ["combo", "pair", "triple", "zones", "terrain", "awaken", "enemy_fusion"],
		"map": ["c...#.....#...c","..m....c....m..","....f.....f....",".#.....B.....#.","......c.c......",".#.....B.....#.","....f.....f....","..m....c....m..","c...#.....#...c"],
		"spawns": [[0,3],[0,5],[1,4],[0,4],[1,2],[1,6]],
		"allies": [["fox",5,4,{"hp":200,"def":35,"shield":60,"regen":4}]],
		"enemies": [["boss_swordsman",11,3],["shadow_panther",9,1],["shadow_panther",9,7],["orbital_lancer",10,4],["storm_raptor",13,2],["storm_raptor",13,6],["aegis_guard",12,5]],
		"reward": {"alloy":6,"crystal":4,"cell":4,"shard":4}, "codex_reward": "triple_advanced",
		"tips": ["幻狐被俘無法出擊,其幻光護盾能撐住首波攻勢;劍豪機神攻擊後會連續追擊,先派機體護衛中央救援。"],
	},
]

## Stage 10 seal chapters (Chen 2027-01-02): each clear advances one
## chapter with a different victory mode. Chapter 1 is the base stage
## data above (rescue); 2-4 override goal/deploy/enemies here.
const SEAL_CHAPTERS := {
	2: {"goal": "occupy_only", "deploy": 6, "captured": "", "allies": [], "turn_limit": 12, "par": 10,
		"goal_key": "stage.s10.ch2.goal", "summary_key": "stage.s10.ch2.summary",
		"enemies": [["aegis_guard", 9, 2], ["aegis_guard", 9, 6], ["shadow_panther", 10, 3], ["shadow_panther", 10, 5], ["orbital_lancer", 11, 1], ["orbital_lancer", 11, 7], ["storm_raptor", 12, 2], ["storm_raptor", 12, 6]],
		"reward": {"shard": 2, "alloy": 4}},
	3: {"goal": "boss", "deploy": 6, "captured": "", "allies": [], "turn_limit": 10, "par": 9,
		"goal_key": "stage.s10.ch3.goal", "summary_key": "stage.s10.ch3.summary",
		"enemies": [["boss_swordsman", 11, 3], ["shadow_panther", 9, 1], ["shadow_panther", 9, 7], ["orbital_lancer", 10, 4]],
		"reward": {"shard": 2, "crystal": 2, "cell": 2}},
	4: {"goal": "seal_anchors", "deploy": 6, "captured": "", "allies": [], "turn_limit": 16, "par": 12,
		"goal_key": "stage.s10.ch4.goal", "summary_key": "stage.s10.ch4.summary",
		"seal_reinforce": true, "player_en_bonus": 2, "boss_hp_mult": 1.0, "boss_atk_mult": 1.05,
		"map": ["c...#.....#...c", "..m....c....m..", "....f.....f....", ".#.....B.....#.", "......cBc......", ".#.....B.....#.", "....f.....f....", "..m....c....m..", "c...#.....#...c"],
		"enemies": [["boss_swordsman", 11, 3], ["shadow_panther", 9, 1], ["shadow_panther", 9, 7]],
		"reward": {}},
}
const SEAL_CAS_UNLOCKS: Array[String] = ["cas_falcon_wing", "cas_twin_cannon", "cas_shadow_cloak"]

## AI Firewall Breach / Ein Core dual-layer matrix.  The strategic layer is
## intentionally data-driven: node clears weaken a guardian part, while the
## existing BattleScreen remains the single tactical battle implementation.
const TRIAL_TOWER: Array = [
	{"id": "matrix_1", "cas_reward": "cas_particle_cannon", "title_key": "trial.region_title.1", "protocol_key": "trial.protocol.fire", "boss_name_key": "trial.boss.1", "boss_parts": [
		{"id": "cannon", "name_key": "trial.part.cannon"}, {"id": "armor", "name_key": "trial.part.armor"}, {"id": "core", "name_key": "trial.part.core"}], "nodes": [
		{"type_key": "trial.node.fire_control", "part": "cannon"}, {"type_key": "trial.node.relay", "part": "armor"}, {"type_key": "trial.node.assault", "part": "core"},
		{"type_key": "trial.node.armor", "part": "armor"}, {"type_key": "trial.node.terminal", "part": "cannon"}, {"type_key": "trial.node.supply", "part": "core"},
		{"type_key": "trial.node.hunt", "part": "cannon"}, {"type_key": "trial.node.repair", "part": "armor"}, {"type_key": "trial.node.signal", "part": "core"}]},
	{"id": "matrix_2", "cas_reward": "cas_titan_launcher", "title_key": "trial.region_title.2", "protocol_key": "trial.protocol.gravity", "boss_name_key": "trial.boss.2", "boss_parts": [
		{"id": "blade", "name_key": "trial.part.blade"}, {"id": "field", "name_key": "trial.part.field"}, {"id": "core", "name_key": "trial.part.core"}], "nodes": [
		{"type_key": "trial.node.gravity", "part": "field"}, {"type_key": "trial.node.relay", "part": "blade"}, {"type_key": "trial.node.assault", "part": "core"},
		{"type_key": "trial.node.armor", "part": "field"}, {"type_key": "trial.node.terminal", "part": "blade"}, {"type_key": "trial.node.supply", "part": "core"},
		{"type_key": "trial.node.hunt", "part": "blade"}, {"type_key": "trial.node.repair", "part": "field"}, {"type_key": "trial.node.signal", "part": "core"}]},
	{"id": "matrix_3", "cas_reward": "cas_nano_matrix", "title_key": "trial.region_title.3", "protocol_key": "trial.protocol.element", "boss_name_key": "trial.boss.3", "boss_parts": [
		{"id": "reactor", "name_key": "trial.part.reactor"}, {"id": "shell", "name_key": "trial.part.shell"}, {"id": "core", "name_key": "trial.part.core"}], "nodes": [
		{"type_key": "trial.node.element", "part": "reactor"}, {"type_key": "trial.node.relay", "part": "shell"}, {"type_key": "trial.node.assault", "part": "core"},
		{"type_key": "trial.node.armor", "part": "shell"}, {"type_key": "trial.node.terminal", "part": "reactor"}, {"type_key": "trial.node.supply", "part": "core"},
		{"type_key": "trial.node.hunt", "part": "reactor"}, {"type_key": "trial.node.repair", "part": "shell"}, {"type_key": "trial.node.signal", "part": "core"}]},
]

# Rank rewards (Chen 2026-12-21): NOT first-clear only -- reaching a
# rank on a stage entitles its tier, improving the best rank later pays
# the difference. Tiers stack by rarity: B = common alloy, A adds
# crystal/cell, S (rarest) adds core shards. Amounts grow by stage band
# (s1-4 / s5-8 / s9-10). Values are the INCREMENT each tier adds.
const RANK_ORDER: Array[String] = ["B", "A", "S"]
# Down-tuned ~30-40% (other-AI balance review, Chen adopted 2026-12-21):
# all-10-stage S total = alloy 16, crystal 12, cell 12, shard 12.
const RANK_REWARDS := [
	{"B": {"alloy": 1}, "A": {"crystal": 1, "cell": 1}, "S": {"shard": 1}},
	{"B": {"alloy": 2}, "A": {"crystal": 1, "cell": 1}, "S": {"shard": 1}},
	{"B": {"alloy": 2}, "A": {"crystal": 2, "cell": 2}, "S": {"shard": 2}},
]

static func rank_band(stage_index: int) -> int:
	return 0 if stage_index < 4 else (1 if stage_index < 8 else 2)

## Increment granted by exactly this tier (not cumulative).
static func rank_reward_tier(stage_index: int, rank: String) -> Dictionary:
	return (RANK_REWARDS[rank_band(stage_index)] as Dictionary).get(rank, {})

## Cumulative entitlement for having reached `rank` (B+A+S for S).
static func rank_reward_total(stage_index: int, rank: String) -> Dictionary:
	var out: Dictionary = {}
	for r: String in RANK_ORDER:
		var tier: Dictionary = rank_reward_tier(stage_index, r)
		for id: String in tier:
			out[id] = int(out.get(id, 0)) + int(tier[id])
		if r == rank:
			break
	return out if RANK_ORDER.has(rank) else {}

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
	var key := str(stage_data.get("summary_key", "stage." + id + ".summary"))
	return I18n.t(key) if I18n.has_key(key) else fallback

static func stage_goal(stage_data: Dictionary) -> String:
	var id := str(stage_data.get("id", ""))
	var fallback := str(stage_data.get("goal_text", ""))
	var key := str(stage_data.get("goal_key", "stage." + id + ".goal"))
	return I18n.t(key) if I18n.has_key(key) else fallback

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
