class_name BattleView
extends Control
## Draws the current stage map, units, zones, highlights and combat effects. Input is reported through signals.

signal tile_clicked(tile: Vector2i, point: Vector2)
signal tile_hovered(tile: Vector2i, point: Vector2)
signal cancelled

const GRID_ORIGIN := Vector2.ZERO
const PLAYER_COLOR := Color("35d0ff")
const ENEMY_COLOR := Color("ff5d6c")
const PLAYER_HP_COLOR := Color("2ee6a6")
const ENEMY_HP_COLOR := Color("ff4d4d")
const MOVE_SECONDS_PER_TILE := 0.09
const CAMERA_PUNCH_ZOOM := 1.10
const FUSION_ZOOM := 1.15
const FUSION_SECONDS := 1.35
# --- battlefield visual polish (pure drawing layer; no logic/coordinate change)
const RAISED_TERRAIN: Array[String] = ["mountain", "ruin", "crystal"]
const SUNKEN_TERRAIN: Array[String] = ["water", "shallow_water", "lava"]
const FLIGHT_LIFT_PX := 10.0        # flying sprite lift over flat terrain
const FLIGHT_LIFT_RAISED_PX := 20.0 # flying sprite lift over raised terrain
const HOVER_BOB_PX := 3.0
const HOVER_PERIOD := 1.8
const RAISED_WALL_PX := 16.0 # armored raised front face (Chen: stronger凹凸)
const SUNKEN_BANK_PX := 11.0 # sunken channel inner wall
const PLAYER_RING := Color("35e0ff")
const ENEMY_RING := Color("ff2e3e")
# Mountain terrain (Chen 2026-12-20): three distinct peak rows per tile,
# back row paler/smaller, front row larger/darker, every summit snow-capped.
const MOUNTAIN_PEAK_ROWS := 3
const MOUNTAIN_SNOW_CAP_FRACTION := 0.27

static func mountain_peak_rows() -> Array:
	## Row layout in tile fractions: base_y, peak x positions, half width,
	## height and tone. Kept data-driven so the three-row rule is testable.
	return [
		# Feet stay inside the tile (Chen 2026-12-20: never spill past the
		# cell); only the back summits rise a little above the top edge
		# for the raised feel.
		{"base_y": 0.42, "xs": [0.30, 0.70], "half_w": 0.27,
			"height": 0.50, "tone": 0.70},
		{"base_y": 0.68, "xs": [0.21, 0.50, 0.79], "half_w": 0.20,
			"height": 0.46, "tone": 0.87},
		{"base_y": 0.97, "xs": [0.30, 0.70], "half_w": 0.27,
			"height": 0.52, "tone": 1.0},
	]

static func terrain_elevation(terrain_id: String) -> int:
	## 1 = raised (mountain/ruin/crystal), -1 = sunken (water/lava), 0 = flat.
	if RAISED_TERRAIN.has(terrain_id):
		return 1
	if SUNKEN_TERRAIN.has(terrain_id):
		return -1
	return 0

static func flight_lift_px(terrain_id: String) -> float:
	return FLIGHT_LIFT_RAISED_PX if terrain_elevation(terrain_id) > 0 else FLIGHT_LIFT_PX

static func flight_shadow_scale(terrain_id: String) -> float:
	return 0.8 if terrain_elevation(terrain_id) > 0 else 1.0

static func flight_shadow_alpha(terrain_id: String) -> float:
	return 0.62 if terrain_elevation(terrain_id) > 0 else 1.0

static func hover_bob_px(time: float, phase: float, reduced_motion: bool) -> float:
	if reduced_motion:
		return 0.0
	return sin(TAU * time / HOVER_PERIOD + phase) * HOVER_BOB_PX

# --- battlefield size tiers -------------------------------------------------
# Art size as a multiple of one tile, centered on the occupied footprint:
# tier 1 single unit 0.82, tier 2 pair fusion 1.18 (overflows its 1x1 cell
# on purpose), tier 3 triple colossus 1.85 and tier 4 quad 1.95 (both sit
# inside their 2x2 body). Enemy singles use tier 1 like player singles.
# 2x2 bosses are not fusions; they use BOSS_ART_SCALE (1.90, between tier
# 3 and 4) instead of the old 58px * scale * footprint, which overflowed
# the 2x2 body by up to a third.
const TIER_ART_SCALE := {1: 0.82, 2: 1.18, 3: 1.85, 4: 1.95}
const BOSS_ART_SCALE := 1.90

static func tier_art_scale(tier: int) -> float:
	return float(TIER_ART_SCALE.get(clampi(tier, 1, 4), 0.82))

static func unit_art_size(tier: int, tile: float, boss: bool = false, footprint: Vector2i = Vector2i.ONE) -> float:
	if boss and footprint.x >= 2 and footprint.y >= 2:
		return BOSS_ART_SCALE * tile
	return tier_art_scale(tier) * tile

## HP bar width: 1.6 tiles for a 2x2 body, the classic 52/64 tile otherwise.
static func hp_bar_width(tile: float, footprint: Vector2i = Vector2i.ONE) -> float:
	return 1.6 * tile if footprint.x >= 2 else 52.0 * tile / 64.0

## HP bar top offset above the art center: always clear of the portrait,
## so tier 2+ bars (and the badges anchored to them) ride above the art.
static func hp_bar_y_offset(tier: int, tile: float, boss: bool = false, footprint: Vector2i = Vector2i.ONE) -> float:
	return unit_art_size(tier, tile, boss, footprint) * 0.5 + tile * 0.09

# --- attack effects (pure drawing layer; classification is data-driven) ------
# Normal attacks pick a strike style by unit; skills by skill id. Unknown ids
# fall back to a generic element flash, so new content never breaks the view.
const UNIT_STRIKE_FX := {
	"tiger": "claw", "wolf": "bite", "eagle": "peck", "rhino": "ram",
	"turtle": "cannon", "fox": "peck",
	"hyena": "bite", "scorpion": "pierce", "bear": "claw", "croc": "bite",
	"boss_croc": "bite", "orbital_lancer": "pierce", "storm_raptor": "peck",
	"defense_turret": "cannon", "aegis_guard": "ram",
	"shadow_panther": "claw", "boss_swordsman": "slash", "boss_bear": "claw",
	"supply_station": "burst",  # never attacks; classified for completeness
}
const SKILL_STRIKE_FX := {
	"flame_claw": "claw", "gale_slash": "slash", "thunder_dive": "dive",
	"quake_ram": "ram", "tide_cannon": "cannon", "heal_wave": "heal",
	"dazzle": "mist", "blessing": "buff", "fan_sweep": "cannon",
	"charged_particle_cannon": "pierce", "full_salvo": "blast",
	"tactical_overclock": "buff",
	"twinfang_overdrive": "claw", "flamewing_dive": "dive",
	"magma_siege": "blast", "steam_blast": "blast", "nine_tail_inferno": "claw",
	"stormwing_rend": "slash", "sandstorm_charge": "ram",
	"frostwave_howl": "howl", "phantom_fang": "bite", "magnetic_siege": "blast",
	"thundertide_lance": "pierce", "holy_thunder_fall": "dive",
	"basalt_bastion": "ram", "radiant_ram": "ram", "moontide_mist": "mist",
	"skysoaring_rend": "slash", "obsidian_eruption": "blast",
	"stormlight_mirage": "slash", "azure_peak_crush": "ram",
	"sacred_tide_rain": "blast", "crimson_lotus_bloom": "blast",
	"mistfang_rend": "claw", "skyforge_barrage": "cannon",
	"stormtide_howl": "howl", "celestial_judgment": "blast",
	"primordial_tyrant_cannon": "beam", "glacial_mammoth_rampart": "ice",
	"triceratops_siege_charge": "ram", "sky_pterosaur_tempest": "storm",
	"genesis_paladin_blade": "holyblade", "abyss_dragoon_halberd": "barrage",
	"genesis_final": "holyblade", "abyss_final": "barrage", "quad_final": "blast",
	"beast_god_judgment": "blast", "fusion_core_burst": "blast",
	"colossus_slam": "ram", "fusion_strike": "blast",
}
# Ultimate moves get the slanted banner + grand effect: every fusion-exclusive
# skill, the fusion strike itself, and the two heavy CAS weapons.
const ULTIMATE_SKILLS: Array[String] = [
	"fusion_strike", "twinfang_overdrive", "flamewing_dive", "magma_siege",
	"steam_blast", "nine_tail_inferno", "stormwing_rend", "sandstorm_charge",
	"frostwave_howl", "phantom_fang", "magnetic_siege", "thundertide_lance",
	"holy_thunder_fall", "basalt_bastion", "radiant_ram", "moontide_mist",
	"skysoaring_rend", "obsidian_eruption", "stormlight_mirage",
	"azure_peak_crush", "sacred_tide_rain", "crimson_lotus_bloom",
	"mistfang_rend", "skyforge_barrage", "stormtide_howl",
	"celestial_judgment", "beast_god_judgment", "fusion_core_burst",
	"primordial_tyrant_cannon", "glacial_mammoth_rampart",
	"triceratops_siege_charge", "sky_pterosaur_tempest",
	"genesis_paladin_blade", "abyss_dragoon_halberd", "genesis_final", "abyss_final", "quad_final",
	"colossus_slam", "charged_particle_cannon", "full_salvo",
]
const ULT_BANNER_SECONDS := 2.05
const ULT_HIT_DELAY := 2.05 # = banner: map effects start only after cut-in ends (Chen 2026-12-21)
# Ultimate cut-in is a compact strip (Chen 2026-12-18): one fifth of the
# board height, floating 2-3 tiles above the attacker, so the battlefield
# strike/shape effects underneath stay visible. Fusion transform staging
# (tier 3 colossus / tier 4 full page) is a different演出 and stays big.
const ULT_CUTIN_HEIGHT_FRAC := 0.24 # subtitle strip taller (Chen 2026-12-21)
const ULT_CUTIN_TILES_ABOVE := 2.9 # subtitle strip higher

static func ult_cutin_rect(board: Vector2, tile: float, anchor: Vector2) -> Rect2:
	## Compact cut-in strip rect in board space: height = board/5, width
	## capped at ~9 tiles, bottom edge 2.5 tiles above the attacker anchor,
	## clamped inside the board (near the top row it hugs the top edge).
	var h := board.y * ULT_CUTIN_HEIGHT_FRAC
	var w := minf(board.x * 0.94, tile * 9.0)
	var x := clampf(anchor.x - w * 0.5, 2.0, maxf(2.0, board.x - w - 2.0))
	var y := clampf(anchor.y - ULT_CUTIN_TILES_ABOVE * tile - h, 2.0, maxf(2.0, board.y - h - 2.0))
	return Rect2(x, y, w, h)
const ULT_GRAND_FX_SECONDS := 0.9 # map strike/shape linger after cut-in (Chen 2026-12-22)
const ULT_REDUCED_SECONDS := 0.7
const ULT_REDUCED_HIT_DELAY := 0.7 # = reduced banner seconds
const STRIKE_SECONDS := 0.45
# Raised terrain sits *in* the map, not on it: warm rock/grass skirt tones
# blend the foothill into the plain. No black drop-shadow blocks anywhere.
const RAISED_WALL_COLOR := Color(0.48, 0.38, 0.27, 0.96)
const RAISED_WALL_SHADE := Color(0.38, 0.30, 0.22, 0.96)
const RAISED_SKIRT_COLOR := Color(0.62, 0.55, 0.36, 0.55)
const RAISED_SKIRT_FADE := Color(0.66, 0.60, 0.38, 0.22)
const FOREST_TREE_LAYERS := 3 # back / mid / front rows for the 2.5D canopy

static func ult_cutin_seconds(reduced_motion: bool) -> float:
	return ULT_REDUCED_SECONDS if reduced_motion else ULT_BANNER_SECONDS

static func ult_hit_delay(reduced_motion: bool) -> float:
	return ULT_REDUCED_HIT_DELAY if reduced_motion else ULT_HIT_DELAY

static func melee_dash_offset(from_pos: Vector2, to_pos: Vector2, tile: float) -> Vector2:
	## Melee attacker dashes most of the way to the target's front, then
	## returns (sin curve in _unit_pos). Capped so 2x2 colossi do not
	## overshoot into the target tile.
	var delta := to_pos - from_pos
	if delta.length() < 1.0:
		return Vector2.ZERO
	return delta.normalized() * minf(delta.length() * 0.62, tile * 0.95)

const MELEE_DASH_SECONDS := 0.5

static func explosion_seconds(tier: int, boss: bool, reduced_motion: bool) -> float:
	## HP-zero explosion staging, identical for both sides: single units
	## pop fast, pair fusions linger, 2x2 colossi/bosses get the longest
	## blast before anything else may act or appear.
	if reduced_motion:
		return 0.35
	if tier >= 3 or boss:
		return 1.0
	if tier == 2:
		return 0.8
	return 0.55

## Colossus weight (Chen 2026-12-26): only multi-tile (2x2) bodies --
## player triple/quad fusions and enemy 2x2 units alike -- kick up
## footstep dust crossing tiles and freeze the frame ~0.04s with armor
## sparks when hit. Single-tile units get neither, so the mass gap reads.
const COLOSSUS_HITSTOP_SECONDS := 0.04
const COLOSSUS_HITSTOP_COOLDOWN := 0.25

static func is_colossus(footprint: Vector2i) -> bool:
	return footprint.x * footprint.y > 1

static func colossus_hitstop_seconds(footprint: Vector2i, reduced_motion: bool) -> float:
	return 0.0 if reduced_motion or not is_colossus(footprint) else COLOSSUS_HITSTOP_SECONDS

static func colossus_dust_count(footprint: Vector2i, reduced_motion: bool) -> int:
	return 0 if reduced_motion or not is_colossus(footprint) else 12

static func cutin_phase(k: float) -> String:
	## Cut-in timeline: portraits slide in, attacker charges, the strike
	## crosses the screen and lands, then everything fades back to battle.
	if k < 0.20:
		return "enter"
	if k < 0.50:
		return "charge"
	if k < 0.60:
		return "strike"
	if k < 0.85:
		return "impact"
	return "exit"

# --- fusion transformation tiers (pure drawing layer) -----------------------
# Tier 2 pair keeps the classic staged transform. Tier 3 colossus adds a
# ground-shaking landing: radial cracks, dust shockwave, roar arcs, a wider
# element pillar, stronger shake and a press-down squash/bounce. Tier 4 apex
# takes over the whole board with a full-page cut-in (element gradient,
# speed lines, star dust, energy wings/halo, giant portrait, name banner)
# and then fades back to the battlefield. Enemy fusions render in red at
# every tier. Reduced motion shortens every tier and swaps the apex cut-in
# motion for a plain fade. Dispatch is by fusion_tier only, so player and
# enemy fusions share the same staging.
const FUSION_TIER3_SECONDS := 2.6
const FUSION_TIER4_SECONDS := 3.2
const FUSION_REDUCED_SECONDS := 0.35
const FUSION_TIER3_REDUCED_SECONDS := 0.45
const FUSION_TIER4_REDUCED_SECONDS := 0.7

static func fusion_fx_style(tier: int) -> String:
	if tier >= 4:
		return "apex"
	if tier == 3:
		return "colossus"
	return "pair"

static func fusion_seconds(tier: int, reduced_motion: bool) -> float:
	match fusion_fx_style(tier):
		"apex":
			return FUSION_TIER4_REDUCED_SECONDS if reduced_motion else FUSION_TIER4_SECONDS
		"colossus":
			return FUSION_TIER3_REDUCED_SECONDS if reduced_motion else FUSION_TIER3_SECONDS
		_:
			return FUSION_REDUCED_SECONDS if reduced_motion else FUSION_SECONDS

static func fusion_shake_amp(tier: int) -> float:
	match fusion_fx_style(tier):
		"apex":
			return 15.0
		"colossus":
			return 12.0
		_:
			return 5.0

static func fusion_shake_seconds(tier: int) -> float:
	match fusion_fx_style(tier):
		"apex":
			return 0.30
		"colossus":
			return 0.32
		_:
			return 0.18

static func fusion_pillar_scale(tier: int) -> float:
	match fusion_fx_style(tier):
		"apex":
			return 2.6
		"colossus":
			return 2.0
		_:
			return 1.0

## Animation size grading (Chen 2026-12-22): pair staging keeps its
## classic size, triple reveals bigger, quad bigger still -- portrait,
## pillar, shockwave and camera all scale by tier, enemy fusions share
## the same dispatch (red). Resting unit size is untouched. Particle
## counts stay under the live-particle cap; reduced motion keeps its
## short durations and skips particles/camera as before.
static func fusion_anim_scale(tier: int) -> float:
	match fusion_fx_style(tier):
		"apex":
			return 1.45
		"colossus":
			return 1.22
		_:
			return 1.0

## Post-fusion settle (Chen 2026-12-22): after a triple-or-higher fusion
## staging ends, the battlefield unit itself stays enlarged a beat, swells
## to a tier-graded peak (triple 1.18x, quad 1.30x, higher tiers keep
## growing by the same step) and eases back to exactly its resting size,
## instead of snapping from the reveal size straight to normal. Pair
## fusions and reduced motion skip it entirely.
static func fusion_settle_seconds(tier: int, reduced_motion: bool) -> float:
	if reduced_motion or tier < 3:
		return 0.0
	return 0.95 + 0.20 * float(tier - 3)

static func fusion_settle_peak_scale(tier: int) -> float:
	if tier < 3:
		return 1.0
	return 1.18 + 0.12 * float(tier - 3)

static func fusion_settle_scale(k: float, tier: int, reduced_motion: bool) -> float:
	if reduced_motion or tier < 3:
		return 1.0
	var t := clampf(k, 0.0, 1.0)
	var envelope: float
	if t < 0.32:
		# Start already enlarged (continuity from the reveal), swell to peak.
		envelope = lerpf(0.78, 1.0, smoothstep(0.0, 0.32, t))
	elif t < 0.52:
		envelope = 1.0
	else:
		envelope = 1.0 - smoothstep(0.52, 1.0, t)
	return 1.0 + (fusion_settle_peak_scale(tier) - 1.0) * envelope

## Gorgeous-tier particle lifetimes stretch with the longer staging so
## sparks/pillars do not die halfway through the reveal.
static func fusion_fx_lifetime_scale(tier: int) -> float:
	match fusion_fx_style(tier):
		"apex":
			return 1.45
		"colossus":
			return 1.30
		_:
			return 1.0

static func fusion_camera_zoom(tier: int) -> float:
	match fusion_fx_style(tier):
		"apex":
			return 1.26
		"colossus":
			return 1.30
		_:
			return FUSION_ZOOM

static func fusion_particle_count(tier: int, pair_count: int) -> int:
	# Pair counts are the classic values; triple/quad scale up but the
	# _particle_budget live cap (260) still bounds phone cost.
	match fusion_fx_style(tier):
		"apex":
			return int(round(float(pair_count) * 1.75))
		"colossus":
			return int(round(float(pair_count) * 1.4))
		_:
			return pair_count

## Grandeur grading (Chen 2026-12-22): fusion staging follows the ult
## cut-in ladder -- pair classic, colossus gains an ult-style name banner
## with speed lines / star dust / energy rays over the battlefield, apex
## full page is densest. Counts are deterministic draw calls (no extra
## particle nodes), bounded for phones; reduced motion draws none of the
## animated layers.
static func fusion_grandeur(tier: int) -> Dictionary:
	match fusion_fx_style(tier):
		"apex":
			return {"speed_lines": 46, "star_dust": 96, "rays": 16, "rings": 4, "banner": true}
		"colossus":
			return {"speed_lines": 24, "star_dust": 40, "rays": 10, "rings": 3, "banner": true}
		_:
			return {"speed_lines": 0, "star_dust": 0, "rays": 0, "rings": 0, "banner": false}

static func fusion_banner_alpha(tier: int, k: float, reduced_motion: bool) -> float:
	## Colossus banner rides the burst (k>0.58) and fades with the reveal;
	## apex banner is part of its full page. Pair has no banner.
	if not bool(fusion_grandeur(tier).banner):
		return 0.0
	if fusion_fx_style(tier) == "apex":
		return fusion_cutin_alpha(k, reduced_motion)
	return smoothstep(0.56, 0.68, k) * (1.0 - smoothstep(0.90, 1.0, k))

static func fusion_flash_k(tier: int) -> float:
	## Reveal progress of the flash/shake beat: the apex wipe into the
	## full-page cut-in lands earlier than the pair/colossus burst.
	return 0.30 if fusion_fx_style(tier) == "apex" else 0.58

static func fusion_blocks_input(tier: int) -> bool:
	## Only the apex full-page cut-in swallows board input in the view
	## itself (battle_screen's busy flag already gates every tier).
	return fusion_fx_style(tier) == "apex"

static func fusion_fx_color(enemy: bool, base: Color) -> Color:
	return Color("ff2e3e").lerp(base, 0.22) if enemy else base

static func fusion_landing_scale(wk: float, tier: int) -> float:
	## Portrait scale after the burst (wk = burst progress 0..1). Pair/apex
	## keep the classic pop; the colossus presses down from oversize into a
	## squash, bounces once and settles at exactly 1.0.
	var k := clampf(wk, 0.0, 1.0)
	if fusion_fx_style(tier) == "colossus":
		if k < 0.45:
			return lerpf(1.55, 0.94, smoothstep(0.0, 0.45, k))
		if k < 0.72:
			return lerpf(0.94, 1.06, smoothstep(0.45, 0.72, k))
		return lerpf(1.06, 1.0, smoothstep(0.72, 1.0, k))
	return 1.32 - 0.32 * smoothstep(0.0, 0.8, k)

static func fusion_cutin_phase(k: float) -> String:
	## Apex cut-in timeline: parts gather on the battlefield, the page
	## reveals, the portrait holds with wings unfolded, then it exits.
	if k < 0.30:
		return "gather"
	if k < 0.62:
		return "reveal"
	if k < 0.88:
		return "hold"
	return "exit"

static func fusion_cutin_alpha(k: float, reduced_motion: bool) -> float:
	if reduced_motion:
		return smoothstep(0.0, 0.20, k) * (1.0 - smoothstep(0.80, 1.0, k))
	return smoothstep(0.22, 0.34, k) * (1.0 - smoothstep(0.88, 1.0, k))

static func fusion_cutin_portrait_scale(k: float, reduced_motion: bool) -> float:
	## Giant portrait presses in from oversize, dips just under 1.0 and
	## settles at exactly 1.0 for the hold. Static under reduced motion.
	if reduced_motion:
		return 1.0
	if k < 0.58:
		return lerpf(1.22, 0.97, smoothstep(0.30, 0.58, k))
	return lerpf(0.97, 1.0, smoothstep(0.58, 0.78, k))

static func fusion_wing_unfold(k: float, reduced_motion: bool) -> float:
	return 1.0 if reduced_motion else smoothstep(0.36, 0.66, k)

## Corner inset assembly window (Chen 2026-12-22, reference rhythm only,
## no footage reused): parts break apart at the edges, fly in and lock
## together, the core lights, the eyes flare, then energy bursts -- all
## inside a small top-left window so the battlefield stays readable.
## Pair runs the short cut; triple/quad run longer and bigger. Quad
## shows the inset during its gather beat, then the full page takes over.
static func fusion_inset_rect(board: Vector2, tier: int) -> Rect2:
	var frac := Vector2(0.30, 0.40)
	if tier == 3:
		frac = Vector2(0.36, 0.48)
	elif tier >= 4:
		frac = Vector2(0.42, 0.56)
	return Rect2(Vector2(10, 10), board * frac)

static func fusion_inset_phase(k: float) -> String:
	if k < 0.25:
		return "decompose"
	if k < 0.55:
		return "assemble"
	if k < 0.72:
		return "core"
	if k < 0.86:
		return "eyes"
	return "burst"

static func fusion_inset_alpha(k: float, tier: int, reduced_motion: bool) -> float:
	if reduced_motion:
		return smoothstep(0.0, 0.2, k) * (1.0 - smoothstep(0.8, 1.0, k))
	if tier >= 4:
		# Gather beat only: hand over to the full-page cut-in.
		return smoothstep(0.0, 0.06, k) * (1.0 - smoothstep(0.26, 0.36, k))
	return smoothstep(0.0, 0.06, k) * (1.0 - smoothstep(0.92, 1.0, k))

static func fusion_inset_part_pos(i: int, n: int, k: float) -> Vector2:
	## Part center as a fraction of the inset size: scattered toward the
	## edges while decomposed, locked into a tight cluster once assembled.
	var ang := TAU * float(i) / float(maxi(1, n)) - PI * 0.5
	var scatter := Vector2(0.5, 0.46) + Vector2(cos(ang) * 0.34, sin(ang) * 0.30)
	var locked := Vector2(0.5, 0.46) + Vector2(cos(ang) * 0.10, sin(ang) * 0.08)
	return scatter.lerp(locked, smoothstep(0.25, 0.55, k))

static func strike_fx_for_unit(unit_id: String, fused: bool = false) -> String:
	if UNIT_STRIKE_FX.has(unit_id):
		return str(UNIT_STRIKE_FX[unit_id])
	return "slash" if fused else "flash"

static func strike_fx_for_skill(skill_id: String) -> String:
	return str(SKILL_STRIKE_FX.get(skill_id, "flash"))

static func is_ultimate_skill(skill_id: String) -> bool:
	return ULTIMATE_SKILLS.has(skill_id)

# Ultimate tier extras dispatch by fusion_tier/form only (never by name or
# skill list), so every triple (prehistoric) and quad (humanoid) form --
# including the 2026-12-18 redesigned 9+2 -- gets the same staging, and
# pair ultimates stay distinct from both.
static func ult_beam_width(tier: int) -> float:
	return 2.5 if tier >= 3 else 1.0

static func ult_has_energy_cracks(tier: int) -> bool:
	return tier == 3

static func ult_has_starfield(tier: int) -> bool:
	return tier >= 4

static func ult_has_impact_frame(tier: int) -> bool:
	return tier >= 4

## 2-row-wide line/charge/fan ultimates (Chen 2026-12-22) get the
## deluxe map演出: twin beams / shockwaves / particles / ground
## cracks spanning both rows. Data-driven from shape_width.
static func is_wide_line_skill(skill_id: String, body_width: int = 1) -> bool:
	var d := GameData.skill_def(skill_id)
	return str(d.get("shape", "")) in ["line", "fan"] and maxi(int(d.get("shape_width", 1)), body_width) >= 2

## Hard particle cap so the deluxe演出 never janks a phone:
## at most 3 sparks per hit tile, 60 total; reduced-motion = none.
static func wide_fx_particle_budget(tile_count: int, reduced_motion: bool) -> int:
	return 0 if reduced_motion else mini(tile_count * 3, 60)

static func aoe_fx_tiles(skill_id: String, from_tile: Vector2i, target: Vector2i, cols: int, rows: int, shape_tiles: Array = []) -> Array:
	## Tiles an AoE skill covers, for the immediate cast effect. Shaped
	## ultimates pass their exact gameplay tiles; splash skills cover the
	## target plus neighbours; the particle cannon covers its whole line.
	if not shape_tiles.is_empty():
		return shape_tiles
	var s := GameData.skill_def(skill_id)
	var out: Array = []
	if bool(s.get("pierce", false)):
		var dir := Vector2i(signi(target.x - from_tile.x), signi(target.y - from_tile.y))
		if dir == Vector2i.ZERO:
			dir = Vector2i.RIGHT
		var p := from_tile + dir
		while p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows:
			out.append(p)
			p += dir
		return out
	var radius := int(s.get("splash", 0))
	if radius > 0:
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if absi(dx) + absi(dy) <= radius:
					var q := target + Vector2i(dx, dy)
					if q.x >= 0 and q.y >= 0 and q.x < cols and q.y < rows:
						out.append(q)
	return out

static func ult_shape_fx_tiles(tier: int, target: Vector2i, aoe: int, cols: int, rows: int) -> Array:
	## Visual-only battlefield shape for tier 3/4 ultimates whose skill has
	## no gameplay "shape" (the redesigned triples/quads): the target tile,
	## plus its cross neighbours when the form splashes (aoe >= 1). Skills
	## with a real shape keep using their exact shape tiles instead.
	if tier < 3:
		return []
	var tiles: Array = [target]
	if aoe >= 1:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t := target + d
			if t.x >= 0 and t.y >= 0 and t.x < cols and t.y < rows:
				tiles.append(t)
	return tiles

# Terrain colour grading: tile art is pulled toward one warm, muted palette
# so river/mountain/forest sit in the same scene as the plain instead of
# reading as saturated stickers. Modulate multipliers only; art unchanged.
const TERRAIN_GRADE := {
	"plain": Color(1.0, 0.98, 0.90),
	"water": Color(0.22, 0.42, 0.68),
	"shallow_water": Color(0.24, 0.27, 0.19),
	"forest": Color(0.56, 0.79, 0.54),
	"mountain": Color(1.04, 0.94, 0.80),
	"ruin": Color(0.72, 0.80, 0.92),
	"lava": Color(0.90, 0.80, 0.76),
	"bridge": Color(0.60, 0.81, 0.94),
	"crystal": Color(0.88, 0.94, 1.0),
	"base": Color(1.0, 0.96, 0.86),
}

static func terrain_grade(terrain_id: String) -> Color:
	return TERRAIN_GRADE.get(terrain_id, Color.WHITE)

var state: BattleState
var tile_size := float(GameData.TILE)
var _draw_off := Vector2.ZERO
var _draw_zoom := 1.0
var fills: Dictionary = {}       # Vector2i -> Color
var outlines: Dictionary = {}    # Vector2i -> Color
var underlay_fills: Dictionary = {}    # enemy range preview, drawn first
var underlay_outlines: Dictionary = {} # so player marks stay on top
var block_outlines: Array = [] # [{anchor, size, color, width}] footprint-sized
var preview_labels: Array = [] # [{tile, size, lines, color}] aim reaction/resonance tags
                               # move blocks (2x2 bodies land as one block)
var _last_hover_point := Vector2(-999, -999)
var selected_uid := 0
var hover := Vector2i(-1, -1)
var vis: Dictionary = {}         # uid -> visual state
var fx: Array = []
var ghosts: Array = []
var fusion_reveals: Dictionary = {} # fused uid -> staged reveal data
var _time := 0.0
var _shake := 0.0
var _special_fx: Dictionary = {}
# Camera演出 on a pure-Control board: draw transform zoom about a focus point
# plus a shake offset. Always returns exactly to zoom 1.0 / offset zero, and
# tile_at() input math is never transformed, so clicks stay accurate.
var _cam_zoom := 1.0
var _cam_focus := Vector2.ZERO
var _cam_shake_amp := 0.0
var _cam_shake_t := 0.0
var _cam_shake_dur := 0.0
var _cam_tween: Tween = null
var _hit_delay := 0.0  # ultimate banner: hold hit feedback until the strike lands
# Action sequencing (Chen 2026-12-19): enemy AI resolves move+attack in one
# logic step, so both events arrive together and the strike used to play
# while the unit was still walking. Queue attack/hit feedback until the
# walk finishes, exactly like a player's separate move then attack actions.
var _move_until: Dictionary = {} # uid -> _time when its walk animation ends
var _pending_events: Array = []  # {at, kind, data} sequenced combat events
var _last_attack_at := -10.0
var _replaying := false
# HP-zero sequencing (Chen 2026-12-21): logic removes/splits the unit in
# the same step the strike is queued, so without a hold the unit vanished
# (or its parts appeared) before the hit landed, and a forced fusion split
# had no explosion at all. _sequence_until is when the current explosion
# finishes; chained strikes wait for it. _hidden_until keeps released
# parts off-screen until the fused form has blown apart.
var _sequence_until := 0.0
var _last_ult_hit_at := 0.0
var _hitstop_t := 0.0        # colossus hitstop freeze remaining (real seconds)
var _last_hitstop_msec := -100000
var _hidden_until: Dictionary = {} # uid -> _time when the part may appear
# --- perf: static terrain cache (Chen 2026-12-18 lag report) ---------------
# The armored terrain is ~5 procedural passes per tile; redrawing it every
# frame cost thousands of draw calls. Static passes render once into a
# SubViewport texture (rebuilt only when stage/tile size/picked crystals
# change); the animated environment pass + units/fx stay dynamic on top.
const TERRAIN_CACHE_MARGIN := 64.0
const MAX_LIVE_PARTICLES := 260
var _cache_mode := false # true only for the offscreen terrain-cache twin
var _terrain_vp: SubViewport = null
var _terrain_twin: BattleView = null
var _terrain_key := ""
var _terrain_ready_frame := -1
var _live_particles := 0
var _idle_redraw_acc := 0.0
var _tuning_cache := {}
var _tuning_cache_t := -1.0

func _ready() -> void:
	custom_minimum_size = Vector2(GameData.COLS * tile_size, GameData.ROWS * tile_size)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func set_tile_size(value: float) -> void:
	tile_size = maxf(32.0, value)
	if state != null:
		custom_minimum_size = Vector2(state.cols * tile_size, state.rows.size() * tile_size)
		size = custom_minimum_size
	queue_redraw()

func _px(value: float) -> float:
	return value * tile_size / float(GameData.TILE)

func _tuning(key: String, fallback: Variant) -> Variant:
	# TuningStore lookups ran several times per frame per unit; cache 0.5s.
	if _time - _tuning_cache_t > 0.5:
		_tuning_cache_t = _time
		_tuning_cache = {
			"speed": clampf(float(TuningStore.get_value("ui.battle.animation_speed", 1.0)), 0.5, 2.0),
			"reduced": bool(TuningStore.get_value("ui.reduced_motion", false)),
			"density": clampf(float(TuningStore.get_value("environment.particles.density", 0.4)), 0.0, 2.0),
		}
	return _tuning_cache.get(key, fallback)

## Player 1x/2x toggle (Chen 2026-12-29): every presentation duration,
## walk step, pending-event schedule and banner already divides by
## speed(), so multiplying here accelerates cut-ins, attacks and the
## enemy phase together with damage beats kept in sync. speed_cap > 0
## forces a ceiling (tutorial strong-guide runs at 1x).
var speed_cap := 0.0
var warmed_up := false

func speed() -> float:
	var v := float(_tuning("speed", 1.0)) * SaveStore.get_battle_speed()
	if speed_cap > 0.0:
		v = minf(v, speed_cap)
	return v

## Offscreen warm-up (Chen 2026-12-29): exercise the particle spawner,
## unit textures and terrain cache once at stage entry so the first
## colossus footstep / ultimate explosion does not hitch. Particles
## spawn far offscreen with tiny counts; nothing visible changes.
func warm_up() -> void:
	if warmed_up or state == null:
		return
	warmed_up = true
	_ensure_terrain_cache()
	for u: BattleUnit in state.units:
		UiKit.sprite_tex(u.tex)
		if u.fusion_art != "":
			UiKit.fusion_tex(u.fusion_art)
	_spawn_particles(Vector2(-600, -600), 8, Color("ffb36b"), 0.92, 240.0, 0.12, 3.2)
	_spawn_particles(Vector2(-600, -600), 8, Color("53d8ff"), 0.9, 300.0, 0.12, 2.6)
	_spawn_explosion(Vector2(-600, -600), 0.5)
	queue_redraw()

## Stage ambience theme (Chen 2026-12-29): data-driven from the map's
## dominant terrain, so new stages theme themselves.
static func ambience_color(rows: Array) -> Color:
	var counts := {}
	for row_v: Variant in rows:
		for ch: String in str(row_v):
			counts[ch] = int(counts.get(ch, 0)) + 1
	var best := ""
	var best_n := 0
	for ch: String in ["L", "f", "w", "~", "m", "r"]:
		if int(counts.get(ch, 0)) > best_n:
			best_n = int(counts[ch])
			best = ch
	match best:
		"L": return Color(1.0, 0.45, 0.18)
		"f": return Color(0.25, 0.85, 0.45)
		"w", "~": return Color(0.25, 0.6, 1.0)
		"m": return Color(0.85, 0.75, 0.6)
		"r": return Color(0.65, 0.4, 0.95)
		_: return Color(0.4, 0.7, 1.0)

## Idle breathing for grounded mechs: (y offset px, art scale).
static func idle_breath(time: float, uid: int, reduced_motion: bool) -> Vector2:
	if reduced_motion:
		return Vector2(0.0, 1.0)
	var ph := sin(time * 2.1 + float(uid) * 1.37)
	return Vector2(ph * 1.4, 1.0 + ph * 0.012)

func reduced() -> bool:
	return bool(_tuning("reduced", false))

func density() -> float:
	return float(_tuning("density", 0.4))

func center_of(tile: Vector2i) -> Vector2:
	return GRID_ORIGIN + Vector2(tile.x * tile_size + tile_size * 0.5, tile.y * tile_size + tile_size * 0.5)

func cell_polygon(tile: Vector2i, inset: float = 0.0) -> PackedVector2Array:
	var r := Rect2(GRID_ORIGIN + Vector2(tile.x * tile_size, tile.y * tile_size) + Vector2(inset, inset), Vector2(tile_size, tile_size) - Vector2(inset * 2.0, inset * 2.0))
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])

func set_state(s: BattleState) -> void:
	state = s
	custom_minimum_size = Vector2(state.cols * tile_size, state.rows.size() * tile_size)
	size = custom_minimum_size
	vis.clear()
	fx.clear()
	ghosts.clear()
	fusion_reveals.clear()
	_pending_events.clear()
	_hidden_until.clear()
	_sequence_until = 0.0
	_last_ult_hit_at = 0.0
	_last_attack_at = -10.0
	for u: BattleUnit in state.units:
		_vis(u)

func _set_special_fx(kind: String, points: Array, value: float) -> void:
	_special_fx = {"kind": kind, "points": points, "t": value}
	queue_redraw()

func play_core_capture(player_units: Array) -> void:
	var points: Array = []
	for u: BattleUnit in player_units:
		if u != null and u.alive:
			points.append(center_of(u.pos))
	if points.is_empty():
		return
	var tw := create_tween()
	tw.tween_method(_set_special_fx.bind("capture", points), 0.0, 1.0, 1.05 / speed())
	await tw.finished
	_special_fx.clear()
	queue_redraw()

func play_victory_beams(player_units: Array) -> void:
	var points: Array = []
	for u: BattleUnit in player_units:
		if u != null and u.alive:
			points.append(center_of(u.pos))
	if points.is_empty():
		return
	var tw := create_tween()
	tw.tween_method(_set_special_fx.bind("victory", points), 0.0, 1.0, 1.15 / speed())
	await tw.finished
	_special_fx.clear()
	queue_redraw()

func play_sky_tower() -> void:
	var tw := create_tween()
	tw.tween_method(_set_special_fx.bind("sky_tower", []), 0.0, 1.0, 2.2 / speed())
	await tw.finished
	_special_fx.clear()
	queue_redraw()

func _vis(u: BattleUnit) -> Dictionary:
	if not vis.has(u.uid):
		vis[u.uid] = {"p": center_of(u.pos), "lunge": Vector2.ZERO, "lunge_t": 0.0, "lunge_dur": 0.28, "flash": 0.0, "shake": 0.0, "pop": 0.0, "settle_t": 0.0, "settle_dur": 0.0, "settle_tier": 0, "moving": false, "path": [],
			"lift": flight_lift_px(str(state.terrain(u.pos).id)) if u.flying else 0.0,
			"shadow_k": flight_shadow_scale(str(state.terrain(u.pos).id)) if u.flying else 1.0}
	return vis[u.uid]

func clear_marks() -> void:
	fills.clear()
	outlines.clear()
	underlay_fills.clear()
	underlay_outlines.clear()
	block_outlines.clear()
	preview_labels.clear()
	queue_redraw()

func is_animating() -> bool:
	if not _pending_events.is_empty():
		return true
	if _time < _sequence_until or not ghosts.is_empty():
		return true
	for until: Variant in _hidden_until.values():
		if _time < float(until):
			return true
	for k: Variant in vis:
		var v: Dictionary = vis[k]
		if bool(v.moving) or float(v.lunge_t) > 0.0 or float(v.get("settle_t", 0.0)) > 0.0:
			return true
	for e: Dictionary in fx:
		if bool(e.get("block", false)):
			return true
	if _cam_zoom != 1.0 or _cam_shake_t > 0.0:
		return true
	for reveal: Dictionary in fusion_reveals.values():
		if float(reveal.get("t", 0.0)) < float(reveal.get("dur", 0.0)):
			return true
	return false

# ---- camera & particles -------------------------------------------------------
func camera_zoom() -> float:
	return _cam_zoom

func camera_offset() -> Vector2:
	if _cam_shake_t <= 0.0 or _cam_shake_dur <= 0.0:
		return Vector2.ZERO
	var k := _cam_shake_t / _cam_shake_dur
	return Vector2(sin(_time * 90.0), cos(_time * 77.0)) * _cam_shake_amp * k

func camera_shake(amp: float, dur: float) -> void:
	if reduced():
		return
	# Never downgrade an active punch shake with a smaller hit shake.
	if _cam_shake_t > 0.0 and _cam_shake_amp > amp:
		return
	_cam_shake_amp = amp
	_cam_shake_dur = dur
	_cam_shake_t = dur

func camera_punch(focus: Vector2) -> void:
	## Smooth zoom to 1.10x on the focus with a 5px / 0.18s shake, then return
	## to exactly zoom = 1.0 and zero offset within 0.15s.
	if reduced():
		return
	_cam_focus = focus
	camera_shake(5.0, 0.18)
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.tween_property(self, "_cam_zoom", CAMERA_PUNCH_ZOOM, 0.12 / speed()).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_cam_tween.tween_interval(0.10 / speed())
	_cam_tween.tween_property(self, "_cam_zoom", 1.0, 0.15 / speed()).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_cam_tween.tween_callback(_camera_reset)

func camera_fusion(focus: Vector2, tier: int = 2) -> void:
	## Fusion close-up: zoom on the lead unit, hold through the flash, then
	## smoothly return to exactly zoom = 1.0 / zero offset. The colossus
	## pushes in harder and holds through its landing; the apex camera is
	## already settled before the cut-in page fades back to the battlefield.
	if reduced():
		return
	var zoom := fusion_camera_zoom(tier)
	var hold := 0.55
	var settle := 0.30
	match fusion_fx_style(tier):
		"colossus":
			hold = 1.00
			settle = 0.40
		"apex":
			hold = 0.60
	_cam_focus = focus
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.tween_property(self, "_cam_zoom", zoom, 0.35 / speed()).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_cam_tween.tween_interval(hold / speed())
	_cam_tween.tween_property(self, "_cam_zoom", 1.0, settle / speed()).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_cam_tween.tween_callback(_camera_reset)

func _particle_budget(want: int) -> int:
	## Cap total live particles so chained ults/fusions cannot stack
	## unbounded CPUParticles2D nodes (web build is single-threaded).
	var scaled := maxi(1, int(round(float(want) * clampf(density() + 0.6, 0.4, 2.0))))
	var room := MAX_LIVE_PARTICLES - _live_particles
	if room <= 0:
		return 0
	return mini(scaled, room)

func _track_particles(particles: CPUParticles2D) -> void:
	_live_particles += particles.amount
	particles.finished.connect(func() -> void:
		_live_particles = maxi(0, _live_particles - particles.amount)
		particles.queue_free())

func _spawn_converging(pos: Vector2, tier: int = 2) -> void:
	## Gold/cyan energy particles pulled inward toward the fusion point.
	for cfg: Array in [[Color("ffd24a"), 34], [Color("9ff3ff"), 22]]:
		var particles := CPUParticles2D.new()
		particles.position = pos
		particles.amount = _particle_budget(fusion_particle_count(tier, int(cfg[1])))
		if particles.amount <= 0:
			particles.queue_free()
			continue
		particles.lifetime = 0.55 * fusion_fx_lifetime_scale(tier)
		particles.one_shot = true
		particles.explosiveness = 0.85
		particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
		particles.emission_sphere_radius = _px(95.0) * fusion_anim_scale(tier)
		particles.direction = Vector2.ZERO
		particles.spread = 180.0
		particles.gravity = Vector2.ZERO
		particles.initial_velocity_min = 0.0
		particles.initial_velocity_max = 10.0
		particles.radial_accel_min = -520.0
		particles.radial_accel_max = -380.0
		particles.scale_amount_min = 1.6
		particles.scale_amount_max = 3.0
		particles.color = cfg[0]
		add_child(particles)
		particles.emitting = true
		_track_particles(particles)

func _spawn_pillar(pos: Vector2, tier: int = 2) -> void:
	var particles := CPUParticles2D.new()
	particles.position = pos + Vector2(0, _px(26.0))
	particles.amount = _particle_budget(fusion_particle_count(tier, 40))
	if particles.amount <= 0:
		particles.queue_free()
		return
	particles.lifetime = 0.7 * fusion_fx_lifetime_scale(tier)
	particles.one_shot = true
	particles.explosiveness = 0.25
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	particles.emission_rect_extents = Vector2(_px(16.0) * fusion_pillar_scale(tier), _px(4.0))
	particles.direction = Vector2(0, -1)
	particles.spread = 7.0
	particles.gravity = Vector2(0, -160)
	particles.initial_velocity_min = 300.0
	particles.initial_velocity_max = 460.0
	particles.scale_amount_min = 2.0
	particles.scale_amount_max = 3.6
	particles.color = Color("c8f6ff")
	add_child(particles)
	particles.emitting = true
	_track_particles(particles)

func _camera_reset() -> void:
	_cam_zoom = 1.0
	_cam_shake_amp = 0.0
	_cam_shake_t = 0.0
	_cam_shake_dur = 0.0
	queue_redraw()

func _spawn_particles(pos: Vector2, amount: int, color: Color, explosiveness: float, velocity: float, lifetime: float, scale_amount: float) -> void:
	var particles := CPUParticles2D.new()
	particles.position = pos
	particles.amount = _particle_budget(amount)
	if particles.amount <= 0:
		particles.queue_free()
		return
	particles.lifetime = lifetime
	particles.one_shot = true
	particles.explosiveness = explosiveness
	particles.direction = Vector2(0, -1)
	particles.spread = 180.0
	particles.gravity = Vector2(0, 260)
	particles.initial_velocity_min = velocity * 0.45
	particles.initial_velocity_max = velocity
	particles.damping_min = 60.0
	particles.damping_max = 140.0
	particles.scale_amount_min = scale_amount * 0.6
	particles.scale_amount_max = scale_amount
	particles.color = color
	add_child(particles)
	particles.emitting = true
	_track_particles(particles)

func _spawn_hit_sparks(pos: Vector2) -> void:
	_spawn_particles(pos, 18, Color("ffb36b"), 0.92, 240.0, 0.38, 3.2)
	_spawn_particles(pos, 8, Color(1, 1, 1, 0.95), 0.95, 320.0, 0.26, 2.2)

## Footstep dust at a 2x2 body's footprint edge as it crosses a tile:
## low, slow, wide tan puffs hugging the ground so tile reading stays
## clear. Counted against the same live-particle cap (260).
func _spawn_colossus_dust(center: Vector2, footprint: Vector2i) -> void:
	var count := colossus_dust_count(footprint, reduced())
	if count <= 0:
		return
	var particles := CPUParticles2D.new()
	particles.position = center + Vector2(0, tile_size * 0.42)
	particles.amount = _particle_budget(count)
	if particles.amount <= 0:
		particles.queue_free()
		return
	particles.lifetime = 0.55
	particles.one_shot = true
	particles.explosiveness = 0.7
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	particles.emission_rect_extents = Vector2(tile_size * float(footprint.x) * 0.42, _px(4.0))
	particles.direction = Vector2(0, -1)
	particles.spread = 55.0
	particles.gravity = Vector2(0, -28)
	particles.initial_velocity_min = 18.0
	particles.initial_velocity_max = 52.0
	particles.damping_min = 30.0
	particles.damping_max = 70.0
	particles.scale_amount_min = 2.6
	particles.scale_amount_max = 4.6
	particles.color = Color(0.80, 0.70, 0.52, 0.55)
	add_child(particles)
	particles.emitting = true
	_track_particles(particles)

## Metal armor sparks + hitstop when a 2x2 body takes a hit. Throttled
## so a multi-hit / area skill freezes once, never stacks into a stall;
## the freeze only pauses this view's clock (pending events, walks, fx),
## so enemy scheduling and click coordinates are untouched and the
## camera transform is never moved by it.
func _colossus_hit_feedback(pos: Vector2, footprint: Vector2i) -> void:
	if not is_colossus(footprint):
		return
	_spawn_particles(pos, 16, Color("ffe9a8"), 0.97, 460.0, 0.32, 2.4)
	_spawn_particles(pos, 10, Color(1, 1, 1, 0.98), 0.98, 620.0, 0.22, 1.8)
	var freeze := colossus_hitstop_seconds(footprint, reduced())
	var now := Time.get_ticks_msec()
	if freeze > 0.0 and now - _last_hitstop_msec >= int(COLOSSUS_HITSTOP_COOLDOWN * 1000.0):
		_last_hitstop_msec = now
		_hitstop_t = maxf(_hitstop_t, freeze)

func _spawn_explosion(pos: Vector2, power: float = 1.0) -> void:
	_spawn_particles(pos, int(round(42.0 * power)), Color("ff8a3d"), 0.96, 380.0 * power, 0.65, 4.6)
	_spawn_particles(pos, int(round(20.0 * power)), Color(1, 0.96, 0.85, 0.95), 0.98, 520.0 * power, 0.45, 3.0)
	_spawn_particles(pos, int(round(16.0 * power)), Color("53d8ff"), 0.9, 300.0 * power, 0.7, 2.6)
	_spawn_particles(pos, int(round(12.0 * power)), Color("3a3f4a"), 0.85, 160.0 * power, 0.9, 5.2)

func _explosion_center(data: Dictionary) -> Vector2:
	var fp: Vector2i = data.get("footprint", Vector2i.ONE)
	return center_of(data.pos) + Vector2((fp.x - 1) * tile_size * 0.5, (fp.y - 1) * tile_size * 0.5)

func _hold_ghost(data: Dictionary, delay: float) -> void:
	## Keep the doomed unit standing (ghost, t<0) until the strike lands,
	## then it becomes the fading explosion ghost. Added once, at event
	## receipt, so logic-side removal never shows as an early vanish.
	if bool(data.get("_ghost_added", false)):
		return
	data["_ghost_added"] = true
	var dur := explosion_seconds(int(data.get("fusion_tier", 1)), bool(data.get("boss", false)), reduced()) / speed()
	ghosts.append({"tex": str(data.get("tex", "")), "pos": _explosion_center(data),
		"scale": float(data.get("scale", 1.0)), "fusion_tier": int(data.get("fusion_tier", 1)),
		"footprint": data.get("footprint", Vector2i.ONE), "boss": bool(data.get("boss", false)),
		"t": -delay, "dur": dur, "tint": data.get("tint", Color.WHITE),
		"art": str(data.get("fusion_art", ""))})

func _play_explosion(data: Dictionary) -> void:
	## The one HP-zero blast for every unit on both sides: defeat and
	## forced fusion split share it, scaled by footprint/tier.
	var sp := speed()
	var center := _explosion_center(data)
	var fp: Vector2i = data.get("footprint", Vector2i.ONE)
	var power := 1.45 if fp.x > 1 or fp.y > 1 else (1.2 if int(data.get("fusion_tier", 1)) >= 2 else 1.0)
	var dur := explosion_seconds(int(data.get("fusion_tier", 1)), bool(data.get("boss", false)), reduced()) / sp
	_sequence_until = maxf(_sequence_until, _time + dur)
	_add_fx({"kind": "ring", "pos": center, "color": Color("ffb36b"), "radius": 56.0 * power, "dur": dur, "block": true})
	_add_fx({"kind": "ring", "pos": center, "color": Color(1, 1, 1, 0.9), "radius": 92.0 * power, "dur": dur * 0.85})
	_add_fx({"kind": "burst", "pos": center, "color": Color("ffd24a"), "dur": dur * 0.9, "count": int(round((14.0 * density() + 4.0) * power))})
	if not reduced():
		_spawn_explosion(center, power)
	camera_punch(center)
	camera_shake(4.0 * power, 0.22)
	AudioDirector.play_cue("result.defeat", 0.92 if power > 1.3 else 1.0)

func _play_attack_audio(style: String, element: String, delay: float = 0.0) -> void:
	# Strike voice + element layer, timed with the visual strike:
	# ultimates wait for the cut-in to end, everything else fires now.
	if delay > 0.001:
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_callback(func() -> void: AudioDirector.play_attack(style, element))
	else:
		AudioDirector.play_attack(style, element)


# ---- events -----------------------------------------------------------------
func on_event(kind: String, data: Dictionary) -> void:
	var sp := speed()
	if _replaying:
		pass # sequenced event already waited its turn
	elif kind == "move":
		var tiles0: Array = data.get("path", [])
		var steps := maxi(0, tiles0.size() - 1)
		if steps == 0 and data.has("from") and data.has("to"):
			steps = absi(int(data.to.x) - int(data.from.x)) + absi(int(data.to.y) - int(data.from.y))
		_move_until[int(data.uid)] = _time + float(steps) * MOVE_SECONDS_PER_TILE / sp
	elif kind in ["attack", "skill", "combo"]:
		# Wait for the walk (plus a readable beat), and space chained
		# strikes (boss chase) so each hit lands separately.
		var at := maxf(_time, float(_move_until.get(int(data.uid), 0.0)) + 0.14 / sp)
		at = maxf(at, _last_attack_at + 0.5 / sp)
		# A chained strike (boss chase, combo follow-up) never interrupts
		# an HP-zero explosion: the blast finishes, parts appear, then
		# the next hit may land on them.
		at = maxf(at, _sequence_until + 0.12 / sp) if _sequence_until > _time else at
		_last_attack_at = at
		if kind == "skill" and is_ultimate_skill(str(data.get("skill_id", ""))):
			_last_ult_hit_at = at + ult_hit_delay(reduced()) / sp
		if at > _time + 0.001:
			_pending_events.append({"at": at, "kind": kind, "data": data})
			return
	elif kind in ["damage", "defeat", "split", "reaction", "status", "heal", "resist", "overdrive", "evade", "crit", "shield_absorb", "zone", "reflect", "kill_en", "fuse_interrupted"]:
		# Hit feedback lands with the strike, not with the logic step.
		# Manual/auto splits have no fresh strike, so they play at once;
		# a forced split (fusion HP hit zero) waits for the killing hit
		# exactly like a defeat, then explodes before its parts appear.
		var hit_at := _last_attack_at + 0.2 / sp
		# Ultimate: every map feedback (damage/status/reaction/zone...)
		# waits until the cut-in display animation has fully ended.
		hit_at = maxf(hit_at, _last_ult_hit_at)
		if kind in ["defeat", "split"] and bool(data.get("forced", kind == "defeat")):
			hit_at = maxf(hit_at, _last_ult_hit_at)
			var boom := explosion_seconds(int(data.get("fusion_tier", 1)), bool(data.get("boss", false)), reduced()) / sp
			_sequence_until = maxf(_sequence_until, maxf(hit_at, _time) + boom)
			_hold_ghost(data, maxf(0.0, hit_at - _time))
			if kind == "split":
				for puid: Variant in data.get("part_uids", []):
					_hidden_until[int(puid)] = maxf(hit_at, _time) + boom * 0.72
		if hit_at > _time + 0.001:
			_pending_events.append({"at": hit_at, "kind": kind, "data": data})
			return
	match kind:
		"move":
			var u := state.get_unit(int(data.uid))
			if u != null:
				var v := _vis(u)
				var tiles: Array = data.get("path", [])
				if tiles.size() < 2:
					tiles = _orthogonal_tiles(data.from, data.to)
				v.p = center_of(tiles[0])
				var points: Array = []
				for tile: Vector2i in tiles.slice(1):
					points.append(center_of(tile))
				v.path = points
				v.moving = not points.is_empty()
				if is_colossus(u.footprint) and not reduced():
					# One dust puff per tile crossed, timed to the walk so
					# each footfall lands with the body, not all at cast.
					var fp := u.footprint
					for i in range(points.size()):
						var dust_center: Vector2 = points[i] + Vector2((fp.x - 1) * tile_size * 0.5, (fp.y - 1) * tile_size * 0.5)
						var dust_tw := create_tween()
						dust_tw.tween_interval(float(i + 1) * MOVE_SECONDS_PER_TILE / sp)
						dust_tw.tween_callback(func() -> void: _spawn_colossus_dust(dust_center, fp))
		"attack", "skill", "combo":
			var u2 := state.get_unit(int(data.uid))
			var ult_now := kind == "skill" and is_ultimate_skill(str(data.get("skill_id", "")))
			# Melee (adjacent basic/combo, rng<=1 skill): dash over to the
			# target front and back. Ranged keeps the small lunge.
			var melee_now := false
			if kind in ["attack", "combo"]:
				melee_now = absi(int(data.to.x) - int(data.from.x)) + absi(int(data.to.y) - int(data.from.y)) <= 1
			elif kind == "skill":
				melee_now = int(GameData.skill_def(str(data.get("skill_id", ""))).get("rng", 99)) <= 1
			if u2 != null:
				var v2 := _vis(u2)
				var dir := (center_of(data.to) - center_of(data.from)).normalized()
				var dash := melee_dash_offset(center_of(data.from), center_of(data.to), tile_size) if melee_now else dir * 16.0
				var dash_dur := (MELEE_DASH_SECONDS if melee_now else 0.28) / sp
				if ult_now:
					# Map dash waits for the cut-in to finish.
					var lunge_tw := create_tween()
					lunge_tw.tween_interval(ult_hit_delay(reduced()) / sp)
					lunge_tw.tween_callback(func() -> void:
						v2.lunge = dash
						v2.lunge_dur = dash_dur * sp
						v2.lunge_t = dash_dur)
				else:
					v2.lunge = dash
					v2.lunge_dur = dash_dur * sp
					v2.lunge_t = dash_dur
			if kind == "combo":
				var p := state.get_unit(int(data.partner))
				if p != null:
					var v3 := _vis(p)
					var p_melee := absi(int(data.to.x) - p.pos.x) + absi(int(data.to.y) - p.pos.y) <= 1
					v3.lunge = melee_dash_offset(center_of(p.pos), center_of(data.to), tile_size) if p_melee else (center_of(data.to) - center_of(p.pos)).normalized() * 16.0
					v3.lunge_dur = MELEE_DASH_SECONDS if p_melee else 0.28
					v3.lunge_t = v3.lunge_dur / sp
			if (kind == "skill" or kind == "combo") and not ult_now:
				camera_punch(center_of(data.to))
			if kind == "skill" and not ult_now:
				AudioDirector.speak_skill(str(data.name))
			if kind == "combo":
				AudioDirector.speak_skill(str(data.name))
			if kind == "skill":
				var col := GameData.element_color(str(data.element))
				var skill_id := str(data.get("skill_id", ""))
				var style := strike_fx_for_skill(skill_id)
				_play_attack_audio(style, str(data.get("element", "")),
					ult_hit_delay(reduced()) / sp if ult_now else 0.0)
				# AoE shape effect: non-ultimates fire at cast (delay 0);
				# ultimates wait until the cut-in display animation ends,
				# then the map effect executes (Chen 2026-12-21).
				if u2 != null:
					var cast_tiles: Array = []
					if str(GameData.skill_def(skill_id).get("shape", "")) != "":
						cast_tiles = state.skill_shape_tiles(u2, skill_id, data.get("aim", data.to))
					elif skill_id == "fusion_strike" and u2.part_count() >= 3:
						cast_tiles = state.tiles_within(data.to, 1 if u2.part_count() == 3 else 2)
					else:
						cast_tiles = aoe_fx_tiles(skill_id, data.from, data.to, state.cols, state.rows.size())
					if cast_tiles.is_empty() and is_ultimate_skill(skill_id):
						cast_tiles = ult_shape_fx_tiles(u2.fusion_tier, data.to, u2.aoe, state.cols, state.rows.size())
					if not cast_tiles.is_empty():
						var ult_cast := is_ultimate_skill(skill_id)
						var cast_dur := ULT_GRAND_FX_SECONDS / sp if ult_cast else 0.65 / sp
						_add_fx({"kind": "shape_fx", "style": style, "color": col,
							"tiles": cast_tiles, "wide": is_wide_line_skill(skill_id, maxi(u2.footprint.x, u2.footprint.y)),
							"from": center_of(data.from), "to": center_of(data.to),
							"body_center": center_of(u2.pos) + Vector2((u2.footprint.x - 1) * tile_size * 0.5, (u2.footprint.y - 1) * tile_size * 0.5),
							"delay": ult_hit_delay(reduced()) / sp if ult_cast else 0.0, "dur": cast_dur})
				if is_ultimate_skill(skill_id):
					# Cut-in first: attacker vs defender portraits + skill
					# banner, then the strike lands on the defender portrait
					# and the battlefield; damage feedback is held to the
					# same beat via _hit_delay so nothing resolves twice.
					var banner_dur := ult_cutin_seconds(reduced()) / sp
					_hit_delay = ult_hit_delay(reduced()) / sp
					AudioDirector.play_cue("ultimate.cast")
					AudioDirector.speak_skill(str(data.name))
					_add_fx({"kind": "ult_banner", "text": str(data.name),
						"unit": str(data.get("unit_name", "")), "color": col,
						"anchor": center_of(data.from),
						"enemy": str(data.get("side", "player")) == "enemy",
						"attacker": _portrait_of(u2),
						"defender": _portrait_of(_unit_at_tile(data.to)),
						"style": style,
						"tier": u2.fusion_tier if u2 != null else 1,
						"dur": banner_dur, "block": true})
					_add_fx({"kind": "strike", "style": style, "a": center_of(data.from),
						"b": center_of(data.to), "color": col, "grand": true,
						"delay": _hit_delay, "dur": ULT_GRAND_FX_SECONDS / sp, "block": true})
					var clear_tw := create_tween()
					clear_tw.tween_interval(_hit_delay + 0.05)
					clear_tw.tween_callback(func() -> void: _hit_delay = 0.0)
					if not reduced():
						var hit_pos := center_of(data.to)
						var tw := create_tween()
						tw.tween_interval(_hit_delay)
						tw.tween_callback(func() -> void:
							_spawn_particles(hit_pos, 34, col, 0.96, 420.0, 0.8, 4.0)
							_spawn_particles(hit_pos, 16, Color.WHITE, 0.98, 520.0, 0.58, 2.8)
							camera_shake(5.0, 0.24))
				else:
					_add_fx({"kind": "strike", "style": style, "a": center_of(data.from),
						"b": center_of(data.to), "color": col,
						"dur": STRIKE_SECONDS / sp, "block": true})
					_add_fx({"kind": "text", "subtitle": true, "pos": center_of(data.from) + Vector2(0, -76), "text": str(data.name), "color": col, "dur": 0.9 / sp, "size": 22})
			elif kind == "combo":
				_play_attack_audio("slash", u2.element if u2 != null else "")
				_add_fx({"kind": "text", "subtitle": true, "pos": center_of(data.from) + Vector2(0, -76), "text": UiKit.T("fx.combo", {"name": str(data.name)}), "color": UiKit.GOLD, "dur": 1.0 / sp, "size": 22})
				_add_fx({"kind": "strike", "style": "slash", "a": center_of(data.from), "b": center_of(data.to), "color": UiKit.GOLD, "dur": STRIKE_SECONDS / sp, "block": true})
			else:
				var acol := GameData.element_color(str(data.get("element", "")))
				_play_attack_audio(strike_fx_for_unit(str(data.get("unit_id", "")), bool(data.get("fused", false))), str(data.get("element", "")))
				if u2 != null and u2.aoe > 0:
					_add_fx({"kind": "shape_fx", "style": "blast", "color": acol,
						"tiles": state.tiles_within(data.to, u2.aoe),
						"from": center_of(data.from), "to": center_of(data.to),
						"delay": 0.0, "dur": 0.55 / sp})
				_add_fx({"kind": "strike", "style": strike_fx_for_unit(str(data.get("unit_id", "")), bool(data.get("fused", false))),
					"a": center_of(data.from), "b": center_of(data.to), "color": acol,
					"dur": STRIKE_SECONDS / sp, "block": true})
		"damage":
			var tgt := state.get_unit(int(data.uid))
			var pos: Vector2 = center_of(data.pos)
			var dmg_delay := maxf(0.0, _last_ult_hit_at - _time) if _last_ult_hit_at > _last_attack_at else _hit_delay
			_add_fx({"kind": "text", "pos": pos + Vector2(randf_range(-8, 8), -26), "text": str(int(data.amount)), "color": Color("ffd0d0") if str(data.side) == "player" else Color.WHITE, "dur": 0.8 / sp, "size": 22, "delay": dmg_delay})
			_add_fx({"kind": "burst", "pos": pos, "color": Color("ffb36b"), "dur": 0.3 / sp, "count": int(round(8.0 * density() + 3.0)), "delay": dmg_delay})
			if int(data.amount) > 0:
				if dmg_delay > 0.001:
					var hit_tw := create_tween()
					hit_tw.tween_interval(dmg_delay)
					hit_tw.tween_callback(func() -> void: AudioDirector.play_cue("result.hit", randf_range(0.96, 1.05)))
				else:
					AudioDirector.play_cue("result.hit", randf_range(0.96, 1.05))
			var hit_fp: Vector2i = data.get("footprint", Vector2i.ONE)
			var hit_center := pos + Vector2((hit_fp.x - 1) * tile_size * 0.5, (hit_fp.y - 1) * tile_size * 0.5)
			if dmg_delay > 0.0:
				var tw2 := create_tween()
				tw2.tween_interval(dmg_delay)
				tw2.tween_callback(func() -> void:
					_spawn_hit_sparks(pos)
					if int(data.amount) > 0:
						_colossus_hit_feedback(hit_center, hit_fp)
					camera_shake(3.0, 0.1))
			else:
				_spawn_hit_sparks(pos)
				if int(data.amount) > 0:
					_colossus_hit_feedback(hit_center, hit_fp)
				camera_shake(3.0, 0.1)
			if tgt != null:
				var vt := _vis(tgt)
				vt.flash = 0.25
		"heal":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -26), "text": "+%d" % int(data.amount), "color": UiKit.GOOD, "dur": 0.9 / sp, "size": 20})
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.GOOD, "radius": 34.0, "dur": 0.5 / sp})
		"defeat":
			_hold_ghost(data, 0.0)
			_play_explosion(data)
			vis.erase(int(data.uid))
		"reaction":
			AudioDirector.play_cue("result.reaction")
			var c: Color = data.color
			_add_fx({"kind": "ring", "pos": center_of(data.center), "color": c, "radius": 64.0 + 56.0 * float(data.radius), "dur": 0.6 / sp, "block": true})
			_add_fx({"kind": "burst", "pos": center_of(data.center), "color": c, "dur": 0.5 / sp, "count": int(round(18.0 * density() + 6.0))})
			_add_fx({"kind": "text", "pos": center_of(data.center) + Vector2(0, -52), "text": str(data.name), "color": c, "dur": 1.3 / sp, "size": 24})
		"evade":
			AudioDirector.play_cue("result.evade")
		"crit":
			AudioDirector.play_cue("result.crit")
		"shield_absorb":
			AudioDirector.play_cue("result.shield")
		"overdrive":
			var ou := state.get_unit(int(data.uid))
			var opos := center_of(data.pos)
			_add_fx({"kind": "text", "pos": opos + Vector2(0, -58), "text": UiKit.T("fx.overdrive"), "color": Color("ffcf4a"), "dur": 1.4 / sp, "size": 24})
			_add_fx({"kind": "ring", "pos": opos, "color": Color("ff5a2a"), "radius": 84.0, "dur": 0.7 / sp})
			if not reduced():
				_spawn_particles(opos, 40, Color("ffb03a"), 0.96, 360.0, 0.8, 4.0)
				_spawn_particles(opos, 24, Color("ff3a2a"), 0.96, 280.0, 0.9, 3.4)
		"status":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -34), "text": GameData.status_name(str(data.name)), "color": Color("c9a0ff"), "dur": 0.9 / sp, "size": 16})
		"resist":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -34), "text": UiKit.T("fx.resist"), "color": UiKit.MUTED, "dur": 0.8 / sp, "size": 16})
		"fuse":
			# Tier dispatch is data-driven from the fused unit itself (the
			# event count is only a fallback), so enemy fusions stage the
			# same way in red. The reveal duration is what battle_screen
			# waits on via is_animating(), so longer tiers extend the busy
			# window with no logic-side timing to keep in sync.
			var fu := state.get_unit(int(data.uid))
			var tier := fu.fusion_tier if fu != null else clampi(int(data.get("count", 2)), 1, 4)
			var enemy := bool(data.get("enemy", false)) or (fu != null and fu.side == "enemy")
			var base_col := GameData.element_color(fu.element) if fu != null else UiKit.GOLD
			var dur := fusion_seconds(tier, reduced()) / sp
			var portrait := _portrait_of(fu)
			if str(portrait.get("art", "")) == "":
				portrait["art"] = str(data.get("fusion_art", _fusion_art(data.get("ids", []))))
			var fp: Vector2i = data.get("footprint", Vector2i.ONE)
			var reveal_pos := center_of(data.pos) + Vector2((fp.x - 1) * tile_size * 0.5, (fp.y - 1) * tile_size * 0.5)
			fusion_reveals[int(data.uid)] = {"pos": reveal_pos, "name": str(data.name), "ids": data.get("ids", []),
				"parts": data.get("parts", []), "t": 0.0, "dur": dur, "flashed": false, "landed": false,
				"tier": tier, "enemy": enemy,
				"color": fusion_fx_color(enemy, base_col),
				"accent": fusion_fx_color(enemy, fu.fusion_color if fu != null else UiKit.GOLD),
				"emblem": fu.fusion_emblem if fu != null else "",
				"portrait": portrait,
				"tex": str(data.get("fusion_art", _fusion_art(data.get("ids", []))))}
			if fusion_fx_style(tier) != "apex":
				# The apex name lives on the cut-in banner instead.
				_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -64), "text": UiKit.T("fx.fusion_transform", {"name": str(data.name)}), "color": UiKit.GOLD, "dur": dur, "size": 28 if tier >= 3 else 24})
			camera_fusion(reveal_pos, tier)
			if not reduced():
				_spawn_converging(reveal_pos, tier)
				_spawn_pillar(reveal_pos, tier)
			AudioDirector.play_cue("fusion.transform.tier4" if tier >= 4 else "fusion.transform.tier3" if tier == 3 else "fusion.transform")
			AudioDirector.play_cue("fusion.sting", 1.0, -7.0)
			if fu != null:
				var vf := _vis(fu)
				vf.pop = 0.4
		"split":
			if bool(data.get("forced", false)):
				# Fusion HP hit zero: same explosion as any defeat; the
				# released parts stay hidden until the blast fades.
				_hold_ghost(data, 0.0)
				_play_explosion(data)
				vis.erase(int(data.get("uid", 0)))
			else:
				_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.CYAN, "radius": 70.0, "dur": 0.5 / sp, "block": true})
			for u: BattleUnit in state.units:
				_vis(u)
			# Strain damage numbers for parts released outside the 3x3.
			for st: Dictionary in data.get("strains", []):
				var spos: Vector2 = center_of(st.pos)
				_add_fx({"kind": "text", "pos": spos + Vector2(0, -26), "text": "-%d" % int(st.amount), "color": Color("ff8a5a"), "dur": 1.0 / sp, "size": 22})
				_add_fx({"kind": "burst", "pos": spos, "color": Color("ffb36b"), "dur": 0.35 / sp, "count": int(round(8.0 * density() + 3.0))})
				var su := state.get_unit(int(st.uid))
				if su != null:
					_vis(su).flash = 0.25
		"awaken":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.GOLD, "radius": 80.0, "dur": 0.7 / sp, "block": true})
			_add_fx({"kind": "burst", "pos": center_of(data.pos), "color": UiKit.GOLD, "dur": 0.6 / sp, "count": int(round(18.0 * density() + 6.0))})
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -44), "text": UiKit.T("fx.soul_awaken"), "color": UiKit.GOLD, "dur": 1.2 / sp, "size": 22})
		"resonance":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": GameData.element_color(str(data.element)), "radius": 44.0, "dur": 0.5 / sp})
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -36), "text": UiKit.T("fx.terrain_resonance"), "color": GameData.element_color(str(data.element)), "dur": 1.0 / sp, "size": 16})
		"crystal":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -30), "text": UiKit.T("fx.crystal_plus"), "color": UiKit.CYAN, "dur": 1.0 / sp, "size": 16})
			_add_fx({"kind": "burst", "pos": center_of(data.pos), "color": UiKit.CYAN, "dur": 0.4 / sp, "count": 8})
		"infuse":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.CYAN, "radius": 60.0, "dur": 0.6 / sp, "block": true})
		"zone":
			_add_fx({"kind": "ring", "pos": center_of(data.center), "color": GameData.element_color(str(data.element)), "radius": 40.0, "dur": 0.4 / sp})
		"fusing":
			_add_fx({"kind": "text", "pos": center_of(data.a) + Vector2(0, -44), "text": UiKit.T("fx.fusing"), "color": UiKit.BAD, "dur": 1.4 / sp, "size": 20})
		"fuse_interrupted":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -44), "text": UiKit.T("fx.fusion_interrupted"), "color": UiKit.GOOD, "dur": 1.4 / sp, "size": 20})
	queue_redraw()

func _orthogonal_tiles(from: Vector2i, to: Vector2i) -> Array:
	## L-shaped orthogonal fallback; never a diagonal shortcut.
	var tiles: Array = [from]
	var cur := from
	while cur.x != to.x:
		cur.x += signi(to.x - cur.x)
		tiles.append(cur)
	while cur.y != to.y:
		cur.y += signi(to.y - cur.y)
		tiles.append(cur)
	return tiles

func _add_fx(e: Dictionary) -> void:
	# Optional "delay" starts the clock negative; drawing skips t < 0 while
	# is_animating() still blocks on it, so sequenced effects hold the turn.
	e["t"] = -float(e.get("delay", 0.0))
	fx.append(e)

func _fusion_art(ids: Array) -> String:
	# Dedicated portrait stem from the form's standard art_path
	# (res://assets/ai/fusion_<name>.png). UiKit.tex() returns null when the
	# file has not been uploaded yet, and drawing falls back to the
	# composite presentation without errors.
	var spec: Dictionary = GameData.FUSIONS.get(GameData.fusion_key(ids), {})
	return str(spec.get("art", ""))

func _unit_at_tile(tile: Vector2i) -> BattleUnit:
	## Main target of a skill event (AoE cut-ins feature the primary target).
	for u: BattleUnit in state.units:
		if u.alive and state.occupied_cells(u).has(tile):
			return u
	return null

func _portrait_of(u: BattleUnit) -> Dictionary:
	## Snapshot everything the cut-in needs to draw a unit big, captured at
	## cast time so the portrait survives the unit dying to the strike.
	if u == null:
		return {}
	var part_tex: Array = []
	for part: BattleUnit in u.parts:
		part_tex.append(part.tex)
	return {"tex": u.tex, "art": u.fusion_art, "name": u.display_name,
		"side": u.side, "tint": u.tint if u.boss else Color.WHITE,
		"parts": part_tex}

# ---- update -----------------------------------------------------------------
func _process(delta: float) -> void:
	if _hitstop_t > 0.0:
		# Colossus hitstop: hold the whole board clock ~0.04s. Real-time
		# countdown only -- _time, pending events and walks resume exactly
		# where they froze, so nothing is skipped or double-fired.
		_hitstop_t = maxf(0.0, _hitstop_t - delta)
		queue_redraw()
		return
	_time += delta
	if not _pending_events.is_empty():
		var due: Array = []
		var keep: Array = []
		for e: Dictionary in _pending_events:
			(due if float(e.at) <= _time else keep).append(e)
		_pending_events = keep
		for e: Dictionary in due:
			_replaying = true
			on_event(str(e.kind), e.data)
			_replaying = false
	if state == null:
		return
	var sp := speed()
	var live: Dictionary = {}
	for u0: BattleUnit in state.units:
		live[u0.uid] = true
	for k: Variant in vis.keys():
		if not live.has(k):
			vis.erase(k)
	for u: BattleUnit in state.units:
		var v := _vis(u)
		var target := center_of(u.pos)
		var p: Vector2 = v.p
		var path: Array = v.get("path", [])
		if not path.is_empty():
			# Tile-by-tile orthogonal walk: ~0.09s per tile, right-angle turns.
			var step := tile_size / MOVE_SECONDS_PER_TILE * sp * delta
			while step > 0.0 and not path.is_empty():
				var waypoint: Vector2 = path[0]
				var dist := p.distance_to(waypoint)
				if dist <= step:
					p = waypoint
					step -= dist
					path.pop_front()
				else:
					p = p.move_toward(waypoint, step)
					step = 0.0
			v.path = path
			v.p = p
			v.moving = not path.is_empty()
			if path.is_empty():
				v.p = target
		elif p.distance_to(target) > 0.5:
			# Position changed without a move event (split/fuse): walk an
			# orthogonal L-route instead of sliding diagonally.
			var from_tile := Vector2i(roundi((p.x - tile_size * 0.5) / tile_size), roundi((p.y - tile_size * 0.5) / tile_size))
			var points: Array = []
			for tile: Vector2i in _orthogonal_tiles(from_tile, u.pos).slice(1):
				points.append(center_of(tile))
			if points.is_empty():
				v.p = target
				v.moving = false
			else:
				v.path = points
				v.moving = true
		else:
			v.p = target
			v.moving = false
		# Flight height follows the terrain under the *visual* position and
		# eases between 10px / 20px so crossing a peak never snaps.
		if u.flying:
			var under := tile_at(v.p)
			var tid := str(state.terrain(under).id) if state.in_bounds(under) else "plain"
			var ease_k := clampf(delta * 7.0, 0.0, 1.0)
			v.lift = lerpf(float(v.get("lift", FLIGHT_LIFT_PX)), flight_lift_px(tid), ease_k)
			v.shadow_k = lerpf(float(v.get("shadow_k", 1.0)), flight_shadow_scale(tid), ease_k)
		if float(v.lunge_t) > 0.0:
			v.lunge_t = maxf(0.0, float(v.lunge_t) - delta)
		v.flash = maxf(0.0, float(v.flash) - delta)
		v.pop = maxf(0.0, float(v.pop) - delta)
		v.settle_t = maxf(0.0, float(v.get("settle_t", 0.0)) - delta)
	for e: Dictionary in fx:
		e.t = float(e.t) + delta
	fx = fx.filter(func(e: Dictionary) -> bool: return float(e.t) < float(e.dur))
	for uid: Variant in fusion_reveals.keys():
		var reveal: Dictionary = fusion_reveals[uid]
		reveal.t = float(reveal.t) + delta
		var rk := clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0)
		var tier := int(reveal.get("tier", 2))
		if rk >= fusion_flash_k(tier) and not bool(reveal.get("flashed", false)):
			reveal.flashed = true
			camera_shake(fusion_shake_amp(tier), fusion_shake_seconds(tier))
			if not reduced() and fusion_fx_style(tier) != "apex":
				var burst_n := fusion_particle_count(tier, 30)
				_spawn_particles(reveal.pos, burst_n, reveal.get("accent", Color("ffd24a")), 0.96, 420.0, 0.55 * fusion_fx_lifetime_scale(tier), 3.6)
				_spawn_particles(reveal.pos, fusion_particle_count(tier, 16), Color(1, 1, 1, 0.95), 0.98, 520.0 * fusion_anim_scale(tier), 0.4 * fusion_fx_lifetime_scale(tier), 2.6)
		if fusion_fx_style(tier) == "colossus" and rk >= 0.78 and not bool(reveal.get("landed", false)):
			# Squash bottom of the press-down landing: second, heavier thud.
			reveal.landed = true
			camera_shake(9.0, 0.25)
			if not reduced():
				_spawn_particles(reveal.pos + Vector2(0, _px(30.0)), fusion_particle_count(tier, 26), Color("c9a877"), 0.9, 300.0, 0.6 * fusion_fx_lifetime_scale(tier), 3.4)
		fusion_reveals[uid] = reveal
		if float(reveal.t) >= float(reveal.dur):
			fusion_reveals.erase(uid)
			# Triple-or-higher: the unit itself stays enlarged and eases
			# back to resting size (tier-graded); busy window covers it
			# via is_animating() so the beat is actually seen.
			var settle_dur := fusion_settle_seconds(tier, reduced()) / sp
			if settle_dur > 0.0:
				var su := state.get_unit(int(uid))
				if su != null and su.alive:
					var sv := _vis(su)
					sv.settle_t = settle_dur
					sv.settle_dur = settle_dur
					sv.settle_tier = tier
			if fusion_fx_style(tier) == "apex" and not reduced():
				# Cut-in page has faded: the colossus is simply standing
				# there, ringed by the tail of its own shockwave.
				_add_fx({"kind": "ring", "pos": reveal.pos, "color": reveal.get("color", UiKit.GOLD), "radius": 92.0 * fusion_anim_scale(tier), "dur": 0.75 / sp})
				_spawn_particles(reveal.pos, fusion_particle_count(tier, 22), reveal.get("accent", UiKit.GOLD), 0.94, 360.0 * fusion_anim_scale(tier), 0.5 * fusion_fx_lifetime_scale(tier), 3.2)
	for g: Dictionary in ghosts:
		g.t = float(g.t) + delta
	ghosts = ghosts.filter(func(g: Dictionary) -> bool: return float(g.t) < float(g.dur))
	for huid: Variant in _hidden_until.keys():
		if _time >= float(_hidden_until[huid]):
			_hidden_until.erase(huid)
			var hu := state.get_unit(int(huid)) if state != null else null
			if hu != null:
				var hv := _vis(hu)
				hv.p = center_of(hu.pos)
				hv.path = []
				hv.moving = false
				hv.pop = 0.4
				hv.flash = 0.25
	_shake = maxf(0.0, _shake - delta)
	_cam_shake_t = maxf(0.0, _cam_shake_t - delta)
	# Perf: when nothing but ambient environment animation is alive,
	# redraw at ~30fps instead of every frame (ambient sway/pulse is
	# slow; input, movement and fx still redraw immediately).
	if _is_dynamic():
		_idle_redraw_acc = 0.0
		queue_redraw()
	else:
		_idle_redraw_acc += delta
		if _idle_redraw_acc >= 1.0 / 30.0:
			_idle_redraw_acc = 0.0
			queue_redraw()

func _is_dynamic() -> bool:
	if not fx.is_empty() or not ghosts.is_empty() or not fusion_reveals.is_empty():
		return true
	if _shake > 0.0 or _cam_shake_t > 0.0 or _cam_zoom != 1.0 or not _special_fx.is_empty():
		return true
	for v: Dictionary in vis.values():
		if bool(v.get("moving", false)) or float(v.get("flash", 0.0)) > 0.0 \
				or float(v.get("pop", 0.0)) > 0.0 or float(v.get("settle_t", 0.0)) > 0.0 or float(v.get("lunge_t", 0.0)) > 0.0:
			return true
	return false

# ---- input ------------------------------------------------------------------
func tile_at(pos: Vector2) -> Vector2i:
	var q := pos - GRID_ORIGIN
	return Vector2i(floori(q.x / tile_size), floori(q.y / tile_size))

## Precise board position in tile coordinates (6.1, 3.2), so a 2x2
## move block can be tapped by its center, not its top-left cell.
func point_at(pos: Vector2) -> Vector2:
	return (pos - GRID_ORIGIN) / tile_size

func _fusion_cutin_active() -> bool:
	for reveal: Dictionary in fusion_reveals.values():
		if fusion_blocks_input(int(reveal.get("tier", 2))):
			return true
	return false

func _gui_input(event: InputEvent) -> void:
	# The apex full-page cut-in covers the board: swallow clicks and hover
	# for its whole duration so nothing can be queued underneath it. Input
	# resumes on the first event after the reveal ends, coordinates exact.
	if _fusion_cutin_active():
		return
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var t := tile_at(mp)
		var pt := point_at(mp)
		# Emit on tile change, and also when the point moves enough
		# within a tile to change which 2x2 block is nearest.
		if t != hover or pt.distance_to(_last_hover_point) >= 0.25:
			hover = t
			_last_hover_point = pt
			tile_hovered.emit(t, pt)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var tile := tile_at(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			tile_clicked.emit(tile, point_at(mb.position))
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			cancelled.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover = Vector2i(-1, -1)
		_last_hover_point = Vector2(-999, -999)
		tile_hovered.emit(hover, _last_hover_point)

# ---- drawing ----------------------------------------------------------------
func _draw() -> void:
	if state == null:
		return
	if _cache_mode:
		_draw_off = Vector2.ZERO
		_draw_zoom = 1.0
		_draw_terrain_static()
		return
	var font := get_theme_default_font()
	# Zoom about the focus point (focus stays fixed), plus shake offset.
	# At rest this is exactly identity: zoom Vector2.ONE, offset zero.
	var off := camera_offset() + _cam_focus * (1.0 - _cam_zoom)
	_draw_off = off
	_draw_zoom = _cam_zoom
	draw_set_transform(off, 0.0, Vector2.ONE * _cam_zoom)
	_draw_terrain_cached()
	_draw_zones(font)
	_draw_marks()
	_draw_units(font)
	_draw_ambience()
	_draw_ghosts()
	_draw_fx(font)
	_draw_preview_labels(font)
	_draw_overdrive_burning()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_ult_banners(font)
	_draw_fusion_insets(font)
	_draw_fusion_cutins(font)

func _terrain_id(tile: Vector2i) -> String:
	return str(state.terrain(tile).id) if state.in_bounds(tile) else ""

func _tile_rect(tile: Vector2i) -> Rect2:
	return Rect2(center_of(tile) - Vector2(tile_size, tile_size) * 0.5, Vector2(tile_size, tile_size))

func _ellipse_points(c: Vector2, rx: float, ry: float, segments: int = 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _terrain_cache_key() -> String:
	var picked_keys: Array = state.picked.keys()
	picked_keys.sort()
	return "%d|%d|%d|%.1f|%s" % [state.get_instance_id(), state.cols,
		state.rows.size(), tile_size, str(picked_keys)]

func _draw_terrain_cached() -> void:
	## Static armored terrain from the offscreen cache (1 draw call);
	## animated environment pass stays live on top. Falls back to direct
	## drawing for the first frames while the cache renders.
	_ensure_terrain_cache()
	if _terrain_vp != null and Engine.get_process_frames() >= _terrain_ready_frame:
		draw_texture(_terrain_vp.get_texture(),
			Vector2(-TERRAIN_CACHE_MARGIN, -TERRAIN_CACHE_MARGIN))
	else:
		_draw_terrain_static()
	for y in range(state.rows.size()):
		for x in range(state.cols):
			_draw_terrain_fx(Vector2i(x, y))

func _ensure_terrain_cache() -> void:
	var key := _terrain_cache_key()
	if key == _terrain_key and _terrain_vp != null:
		return
	_terrain_key = key
	var board := Vector2(state.cols * tile_size, state.rows.size() * tile_size)
	if _terrain_vp == null:
		_terrain_vp = SubViewport.new()
		_terrain_vp.transparent_bg = true
		_terrain_vp.disable_3d = true
		_terrain_vp.gui_disable_input = true
		add_child(_terrain_vp)
		_terrain_twin = BattleView.new()
		_terrain_twin._cache_mode = true
		_terrain_twin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_terrain_vp.add_child(_terrain_twin)
		_terrain_twin.set_process(false)
	_terrain_vp.size = Vector2i(board + Vector2.ONE * TERRAIN_CACHE_MARGIN * 2.0)
	_terrain_twin.tile_size = tile_size
	_terrain_twin.state = state
	_terrain_twin.position = Vector2.ONE * TERRAIN_CACHE_MARGIN
	_terrain_twin.size = board
	_terrain_twin.clip_contents = false
	_terrain_twin.queue_redraw()
	_terrain_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_terrain_ready_frame = Engine.get_process_frames() + 2

func _draw_terrain() -> void:
	_draw_terrain_static()
	for y in range(state.rows.size()):
		for x in range(state.cols):
			_draw_terrain_fx(Vector2i(x, y))

func _draw_terrain_static() -> void:
	# Pass 1: base tiles. Same-terrain neighbours share no internal grid
	# line, so a forest/water/plain region reads as one continuous surface;
	# a faint parity tint keeps individual cells readable for movement.
	for y in range(state.rows.size()):
		for x in range(state.cols):
			var tile := Vector2i(x, y)
			var terr := state.terrain(tile)
			var tid := str(terr.id)
			var r := _tile_rect(tile)
			var t := UiKit.tex("res://assets/tiles/t_%s.png" % str(terr.get("art", tid)))
			if tid == "mountain":
				# Clean warm base: the tile art's baked triangles fought the
				# layered peaks and read abrupt (Chen 2026-12-20).
				draw_rect(r, Color(0.58, 0.52, 0.38))
			elif tid == "ruin":
				# Base only here: the whole crash scene (crater/cracks/
				# vents/satellite) is drawn ONCE per connected cluster in
				# _draw_ruin_scenes, stretched over its tiles (Chen
				# 2026-12-20: 1 tile = the full example feel, 2 tiles =
				# the same scene elongated, never a repeated mini tile).
				draw_rect(r, Color(0.13, 0.11, 0.12))
			elif t != null:
				# Crop the tile art's baked-in border so same-terrain regions
				# merge into one surface instead of a grid of framed squares.
				var ts := t.get_size()
				var inset := ts * 0.07
				draw_texture_rect_region(t, r, Rect2(inset, ts - inset * 2.0), terrain_grade(tid))
			else:
				draw_colored_polygon(cell_polygon(tile), terr.color)
			if (x + y) % 2 == 0:
				draw_rect(r, Color(1, 1, 1, 0.025))
			else:
				draw_rect(r, Color(0, 0, 0, 0.025))
			if tid == "crystal" and state.picked.has(tile):
				draw_colored_polygon(cell_polygon(tile, 2.0), Color(0.02, 0.04, 0.08, 0.6))
	# Pass 1.5: harmony overlays (shore sand, canopy layers, warm rock faces)
	# so neighbouring terrains blend instead of meeting as hard stickers.
	for y in range(state.rows.size()):
		for x in range(state.cols):
			_draw_terrain_harmony(Vector2i(x, y))
	# Pass 1.7: armored-plate overlay (Chen 2026-12-18): every terrain
	# reads as machined armor -- plate seams, rivets, glowing conduits,
	# faceted raised faces and sunken channel walls -- drawn procedurally
	# over the tile art so the凹凸 height difference is unmistakable.
	# Pass 1.8: connected terrain (Chen 2026-12-20): same-terrain
	# neighbours link into one landform -- 2/3/4-tile clusters read as a
	# single river/marsh/forest/range/wreck, never isolated squares.
	# Static pass, so it rides the terrain cache (zero per-frame cost).
	for y in range(state.rows.size()):
		for x in range(state.cols):
			_draw_terrain_links(Vector2i(x, y))
	for y in range(state.rows.size()):
		for x in range(state.cols):
			_draw_terrain_armor(Vector2i(x, y))
	# Pass 1.9: cluster scenes (ruin/forest/mountain), one stretched
	# scene per connected cluster instead of a repeated per-tile motif.
	_draw_ruin_scenes()
	_draw_landform_scenes("forest")
	# Mountain keeps the earlier per-tile layered peaks (Chen
	# 2026-12-20: the stretched ridge scene looked abrupt).
	# Pass 2: elevation faces + natural transitions only where terrain changes.
	for y in range(state.rows.size()):
		for x in range(state.cols):
			_draw_terrain_edges(Vector2i(x, y))
func _tile_hash(tile: Vector2i, salt: float) -> float:
	## Deterministic 0..1 scatter per tile (stable across frames/redraws).
	var v := sin(float(tile.x) * 127.1 + float(tile.y) * 311.7 + salt * 74.7) * 43758.5453
	return v - floorf(v)

func _draw_terrain_harmony(tile: Vector2i) -> void:
	var tid := _terrain_id(tile)
	if tid in ["ruin", "forest"]:
		return # cluster scene pass draws the whole landform
	var r := _tile_rect(tile)
	var c := center_of(tile)
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	if tid in ["mountain", "forest"]:
		# Plain-tinted corner wedges break the square tile silhouette where
		# the feature meets open ground (only toward non-matching neighbours).
		var corner_dirs: Array = [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]
		var corners: Array = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for ci in range(4):
			var cd: Vector2i = corner_dirs[ci]
			if _terrain_id(tile + Vector2i(cd.x, 0)) == tid and _terrain_id(tile + Vector2i(0, cd.y)) == tid:
				continue
			var corner: Vector2 = corners[ci]
			var leg := tile_size * 0.34
			draw_colored_polygon(PackedVector2Array([corner,
				corner + Vector2(-cd.x * leg, 0), corner + Vector2(0, -cd.y * leg)]),
				Color(0.64, 0.58, 0.38, 0.42))
			draw_colored_polygon(PackedVector2Array([corner,
				corner + Vector2(-cd.x * leg * 0.55, 0), corner + Vector2(0, -cd.y * leg * 0.55)]),
				Color(0.64, 0.58, 0.38, 0.38))
	match tid:
		"shallow_water":
			# Chen 2026-12-20: marsh = static, heavy mud, never flowing
			# water. Opaque mud-green-brown base hides the water tile art;
			# irregular clumps, cracks and sunken footprints sell the mire.
			draw_rect(r, Color(0.145, 0.17, 0.10, 0.98))
			for i in range(5):
				var mp := r.position + Vector2(tile_size * (0.14 + 0.72 * _tile_hash(tile, 410.0 + float(i))),
					tile_size * (0.16 + 0.68 * _tile_hash(tile, 420.0 + float(i))))
				var mr := tile_size * (0.16 + 0.13 * _tile_hash(tile, 430.0 + float(i)))
				var mud := Color(0.20, 0.22, 0.12, 0.78) if i % 2 == 0 else Color(0.25, 0.20, 0.12, 0.74)
				draw_colored_polygon(_ellipse_points(mp, mr, mr * 0.58, 24), mud)
				draw_colored_polygon(_ellipse_points(mp + Vector2(-mr * 0.18, -mr * 0.16), mr * 0.62, mr * 0.34, 20),
					Color(0.32, 0.33, 0.19, 0.36))
			# Dried mud cracks: short branching dark seams, fixed per tile.
			for i in range(3):
				var cp := r.position + Vector2(tile_size * (0.20 + 0.58 * _tile_hash(tile, 440.0 + float(i))),
					tile_size * (0.24 + 0.54 * _tile_hash(tile, 450.0 + float(i))))
				for seg in range(3):
					var nxt := cp + Vector2((_tile_hash(tile, 460.0 + float(i * 3 + seg)) - 0.5) * tile_size * 0.30,
						(_tile_hash(tile, 470.0 + float(i * 3 + seg)) - 0.35) * tile_size * 0.20)
					draw_line(cp, nxt, Color(0.12, 0.13, 0.08, 0.62), _px(1.7))
					cp = nxt
			# Sunken footprint / tread depressions with a raised mud lip.
			for i in range(2):
				var fp := r.position + Vector2(tile_size * (0.30 + 0.38 * float(i) + (_tile_hash(tile, 480.0 + float(i)) - 0.5) * 0.12),
					tile_size * (0.36 + 0.34 * float(i)))
				draw_colored_polygon(_ellipse_points(fp + Vector2(_px(2.0), _px(2.5)), tile_size * 0.13, tile_size * 0.075, 22),
					Color(0.38, 0.34, 0.20, 0.42))
				draw_colored_polygon(_ellipse_points(fp, tile_size * 0.125, tile_size * 0.07, 22),
					Color(0.10, 0.12, 0.07, 0.48))
				draw_arc(fp, tile_size * 0.10, PI * 0.12, PI * 0.88, 14, Color(0.42, 0.39, 0.24, 0.45), _px(1.6))
		"water":
			# Depth shading: interior water deeper, shore water shallower,
			# with a sandy band + foam line where the river meets land.
			var land_dirs: Array = []
			for dir: Vector2i in dirs:
				var nid := _terrain_id(tile + dir)
				if nid != "" and nid != "water" and nid != "shallow_water" and nid != "bridge":
					land_dirs.append(dir)
			var depth_a := 0.52 if land_dirs.is_empty() else 0.34
			draw_rect(r, Color(0.01, 0.10, 0.26, depth_a))
			for dir: Vector2i in land_dirs:
				var inward := -Vector2(dir)
				var a: Vector2
				var b: Vector2
				if dir == Vector2i(1, 0):
					a = Vector2(r.end.x, r.position.y); b = r.end
				elif dir == Vector2i(-1, 0):
					a = r.position; b = Vector2(r.position.x, r.end.y)
				elif dir == Vector2i(0, 1):
					a = Vector2(r.position.x, r.end.y); b = r.end
				else:
					a = r.position; b = Vector2(r.end.x, r.position.y)
				var sand := _px(8.0)
				draw_colored_polygon(PackedVector2Array([a, b, b + inward * sand, a + inward * sand]),
					Color(0.82, 0.72, 0.50, 0.42))
				draw_colored_polygon(PackedVector2Array([a + inward * sand * 0.55, b + inward * sand * 0.55,
					b + inward * sand, a + inward * sand]), Color(0.88, 0.80, 0.58, 0.30))
				# broken foam line just inside the shore
				for i in range(4):
					var t0 := float(i) / 4.0 + _tile_hash(tile, float(i)) * 0.08
					var t1 := t0 + 0.13
					draw_line(a.lerp(b, t0) + inward * (sand + _px(1.5)),
						a.lerp(b, t1) + inward * (sand + _px(1.5)),
						Color(0.85, 0.96, 0.98, 0.55), _px(1.8))
		"mountain":
			# 2.5D model feel: three rows of layered peaks with warm
			# sunlit NW / shaded SE faces, white snow caps and
			# moss, standing on a rock-and-grass skirt that melts into the
			# plain. No black shadow block under the mountain.
			draw_rect(r, Color(0.85, 0.68, 0.45, 0.08))
			# foothill skirt: concentric warm ellipses fading into the plain
			for layer in range(3):
				var grow := 1.0 + float(layer) * 0.07
				draw_colored_polygon(_ellipse_points(c + Vector2(0, tile_size * 0.40),
					tile_size * 0.42 * grow, tile_size * 0.15 * grow, 36),
					Color(RAISED_SKIRT_COLOR, 0.34 - float(layer) * 0.10))
			var jitter := (_tile_hash(tile, 1.0) - 0.5) * tile_size * 0.06
			# Three rows of peaks (Chen 2026-12-20): pale back row, offset
			# middle row, larger front row -- depth reads at a glance and
			# every summit carries a white snow cap (see _draw_peak).
			for row_i in range(MOUNTAIN_PEAK_ROWS):
				var row: Dictionary = mountain_peak_rows()[row_i]
				for peak_i in range((row.xs as Array).size()):
					var vary := 0.92 + 0.16 * _tile_hash(tile,
						980.0 + float(row_i * 10 + peak_i))
					var base := Vector2(
						r.position.x + tile_size * float(row.xs[peak_i])
							+ jitter * (1.0 if peak_i % 2 == 0 else -1.0),
						r.position.y + tile_size * float(row.base_y))
					var half_w := tile_size * float(row.half_w) * vary
					# Hard clamp: peak feet never leave the tile.
					base.x = clampf(base.x, r.position.x + half_w + _px(1.0),
						r.end.x - half_w - _px(1.0))
					_draw_peak(base, half_w,
						tile_size * float(row.height) * vary, float(row.tone))
			for i in range(7):
				var mp := r.position + Vector2(_tile_hash(tile, 10.0 + float(i)) * tile_size,
					tile_size * (0.68 + 0.28 * _tile_hash(tile, 20.0 + float(i))))
				var scree := Color(0.55, 0.48, 0.34, 0.5) if i % 2 == 0 else Color(0.42, 0.52, 0.28, 0.42)
				draw_circle(mp, _px(2.2 + 2.0 * _tile_hash(tile, 30.0 + float(i))), scree)
		"forest":
			# 2.5D model forest: three depth rows of drawn trees (pale small
			# back row, mid row, big front row) with trunks, layered crowns,
			# NW highlights and soft same-hue ground shade. Front crowns
			# spill past the tile so the edge reads organic, not a square.
			draw_rect(r, Color(0.44, 0.52, 0.30, 0.38))
			var sway := 0.0 if reduced() else sin(_time * 1.3 + float(tile.x * 7 + tile.y * 13)) * _px(1.6)
			# row: [count, base_y, crown_r, lightness]
			var rows: Array = [[3, 0.36, 0.19, 0.72], [3, 0.62, 0.25, 0.88], [2, 0.94, 0.32, 1.0]]
			for row_i in range(FOREST_TREE_LAYERS):
				var row: Array = rows[row_i]
				for i in range(int(row[0])):
					var seed := float(row_i * 10 + i)
					var tx := r.position.x + (0.18 + 0.64 * _tile_hash(tile, 40.0 + seed)) * tile_size
					var base := Vector2(tx, r.position.y + float(row[1]) * tile_size)
					var cr := tile_size * float(row[2]) * (0.85 + 0.3 * _tile_hash(tile, 60.0 + seed))
					_draw_tree(base, cr, float(row[3]), sway * (0.4 + 0.3 * float(row_i)))
		"bridge":
			draw_rect(r, Color(0.05, 0.18, 0.30, 0.16))
		"ruin":
			# Chen 2026-12-20: a crashed satellite, not generic rubble.
			# Scorched impact crater: dark burnt bowl, raised cracked rim,
			# radial scorch streaks and glowing particle vents in the cracks.
			draw_rect(r, Color(0.10, 0.09, 0.10, 0.94))
			draw_colored_polygon(_ellipse_points(c + Vector2(0, tile_size * 0.10),
				tile_size * 0.52, tile_size * 0.34, 36), Color(0.16, 0.13, 0.11, 0.95))
			draw_colored_polygon(_ellipse_points(c + Vector2(0, tile_size * 0.12),
				tile_size * 0.42, tile_size * 0.26, 36), Color(0.05, 0.04, 0.05, 0.96))
			# raised crater rim: lit NW arc, shaded SE arc (3D bowl)
			draw_arc(c + Vector2(0, tile_size * 0.10), tile_size * 0.48, PI * 1.02, PI * 1.92, 28,
				Color(0.52, 0.44, 0.34, 0.85), _px(3.2))
			draw_arc(c + Vector2(0, tile_size * 0.12), tile_size * 0.48, PI * 0.08, PI * 0.92, 28,
				Color(0.24, 0.20, 0.16, 0.9), _px(3.6))
			# radial scorch streaks + ejecta rocks around the rim
			for i in range(7):
				var ang := TAU * float(i) / 7.0 + _tile_hash(tile, 610.0) * 0.6
				var dirv := Vector2(cos(ang), sin(ang) * 0.62)
				var a0 := c + Vector2(0, tile_size * 0.10) + dirv * tile_size * 0.30
				var a1 := c + Vector2(0, tile_size * 0.10) + dirv * tile_size * (0.46 + 0.10 * _tile_hash(tile, 620.0 + float(i)))
				draw_line(a0, a1, Color(0.03, 0.03, 0.04, 0.65), _px(3.0))
				draw_circle(a1, _px(2.0 + 2.4 * _tile_hash(tile, 630.0 + float(i))),
					Color(0.40, 0.34, 0.26, 0.8))
			# glowing vents where unknown particles jet from underground
			for vi in range(2):
				var vp := c + Vector2(tile_size * (-0.28 if vi == 0 else 0.30), tile_size * (0.30 if vi == 0 else 0.34))
				var vcol := Color(0.62, 0.22, 1.0) if vi == 0 else Color(0.38, 0.10, 0.72)
				draw_colored_polygon(_ellipse_points(vp, tile_size * 0.13, tile_size * 0.055, 24),
					Color(vcol, 0.30))
				for seg in range(3):
					var off := Vector2((float(seg) - 1.0) * tile_size * 0.07, (float(seg % 2) - 0.5) * _px(3.0))
					draw_line(vp + off + Vector2(-tile_size * 0.05, _px(2.0)),
						vp + off + Vector2(tile_size * 0.05, -_px(2.0)), Color(vcol, 0.9), _px(2.2))
		"plain":
			# Faint warm/olive patches break the uniform dotted texture.
			for i in range(2):
				var pp := r.position + Vector2(_tile_hash(tile, 70.0 + float(i)) * tile_size,
					_tile_hash(tile, 80.0 + float(i)) * tile_size)
				var warm := _tile_hash(tile, 90.0 + float(i)) > 0.5
				draw_colored_polygon(_ellipse_points(pp, tile_size * 0.30, tile_size * 0.17, 28),
					Color(0.85, 0.72, 0.42, 0.07) if warm else Color(0.45, 0.52, 0.28, 0.07))
		"lava":
			# Dark cooled crust at the edges so lava meets land less abruptly.
			for dir: Vector2i in dirs:
				var nid2 := _terrain_id(tile + dir)
				if nid2 == "" or nid2 == "lava":
					continue
				var inward2 := -Vector2(dir)
				var a2: Vector2
				var b2: Vector2
				if dir == Vector2i(1, 0):
					a2 = Vector2(r.end.x, r.position.y); b2 = r.end
				elif dir == Vector2i(-1, 0):
					a2 = r.position; b2 = Vector2(r.position.x, r.end.y)
				elif dir == Vector2i(0, 1):
					a2 = Vector2(r.position.x, r.end.y); b2 = r.end
				else:
					a2 = r.position; b2 = Vector2(r.end.x, r.position.y)
				draw_colored_polygon(PackedVector2Array([a2, b2, b2 + inward2 * _px(6.0), a2 + inward2 * _px(6.0)]),
					Color(0.08, 0.05, 0.04, 0.45))

func _draw_peak(base_c: Vector2, half_w: float, height: float, tone: float) -> void:
	## One warm rock peak: sunlit NW face, shaded SE face (warm brown, never
	## black), snow cap and a soft grass-rock foot blending into the ground.
	var apex := base_c + Vector2(0, -height)
	var foot_l := base_c + Vector2(-half_w, 0)
	var foot_r := base_c + Vector2(half_w, 0)
	var ridge := base_c + Vector2(half_w * 0.10, -height * 0.06)
	var lit := Color(0.52, 0.42, 0.32).lerp(Color(0.80, 0.74, 0.62), 1.0 - tone)
	var shade := Color(0.32, 0.25, 0.19).lerp(Color(0.62, 0.55, 0.45), 1.0 - tone)
	draw_colored_polygon(_ellipse_points(base_c + Vector2(0, _px(2.0)), half_w * 0.98, half_w * 0.28, 32),
		Color(RAISED_SKIRT_COLOR, 0.30 * tone))
	draw_colored_polygon(PackedVector2Array([foot_l, apex, ridge]), Color(lit, 0.96))
	draw_colored_polygon(PackedVector2Array([apex, foot_r, ridge]), Color(shade, 0.96))
	# strata lines following the faces
	for i in range(1, 4):
		var f := float(i) / 4.0
		draw_line(apex.lerp(foot_l, f), apex.lerp(ridge, f), Color(0.45, 0.36, 0.25, 0.28), _px(1.3))
		draw_line(apex.lerp(ridge, f), apex.lerp(foot_r, f), Color(0.40, 0.32, 0.23, 0.30), _px(1.3))
	# Snow cap (Chen 2026-12-20: white like snow on the summit). The cap
	# polygon includes the apex itself, with a jagged lower snowline and a
	# faint blue shadow on the SE side so it reads as snow, not a sticker.
	var cap := height * MOUNTAIN_SNOW_CAP_FRACTION
	var snow_l := apex.lerp(foot_l, MOUNTAIN_SNOW_CAP_FRACTION)
	var snow_r := apex.lerp(foot_r, MOUNTAIN_SNOW_CAP_FRACTION)
	draw_colored_polygon(PackedVector2Array([
		apex, snow_r,
		apex + Vector2(half_w * 0.16, cap * 1.18),
		apex + Vector2(half_w * 0.05, cap * 0.92),
		apex + Vector2(-half_w * 0.06, cap * 1.24),
		apex + Vector2(-half_w * 0.17, cap * 0.96),
		snow_l]), Color(0.98, 0.99, 1.0, 0.97))
	draw_colored_polygon(PackedVector2Array([
		apex, snow_r,
		apex + Vector2(half_w * 0.16, cap * 1.18),
		apex + Vector2(half_w * 0.05, cap * 0.92)]),
		Color(0.78, 0.86, 0.96, 0.55))
	draw_line(foot_l, apex, Color(1, 1, 1, 0.28 * tone), _px(1.4))

func _draw_tree(base: Vector2, crown_r: float, tone: float, sway: float) -> void:
	## One model tree: soft olive ground shade, tapered trunk with branch
	## shadow, three overlapping crown blobs (deep -> light, NW highlight).
	draw_colored_polygon(_ellipse_points(base + Vector2(crown_r * 0.16, _px(2.0)), crown_r * 0.95, crown_r * 0.30, 28),
		Color(0.24, 0.34, 0.16, 0.30 * tone))
	var trunk_h := crown_r * 1.18
	var trunk_w := crown_r * 0.16
	var trunk_col := Color(0.36, 0.26, 0.17).lerp(Color(0.48, 0.38, 0.27), 1.0 - tone)
	draw_colored_polygon(PackedVector2Array([
		base + Vector2(-trunk_w, 0), base + Vector2(trunk_w, 0),
		base + Vector2(trunk_w * 0.45 + sway, -trunk_h), base + Vector2(-trunk_w * 0.45 + sway, -trunk_h)]),
		Color(trunk_col, 0.95))
	draw_line(base + Vector2(trunk_w * 0.3, -trunk_h * 0.45),
		base + Vector2(crown_r * 0.42 + sway, -trunk_h * 0.95), Color(trunk_col, 0.8), _px(2.0))
	var crown_c := base + Vector2(sway, -trunk_h - crown_r * 0.55)
	var deep := Color(0.13, 0.34, 0.17).lerp(Color(0.30, 0.46, 0.30), 1.0 - tone)
	var mid := Color(0.22, 0.50, 0.25).lerp(Color(0.40, 0.58, 0.38), 1.0 - tone)
	var light := Color(0.40, 0.68, 0.34).lerp(Color(0.55, 0.72, 0.48), 1.0 - tone)
	draw_circle(crown_c + Vector2(crown_r * 0.30, crown_r * 0.28), crown_r * 0.78, Color(deep, 0.95))
	draw_circle(crown_c + Vector2(-crown_r * 0.34, crown_r * 0.20), crown_r * 0.72, Color(mid, 0.95))
	draw_circle(crown_c + Vector2(0, -crown_r * 0.22), crown_r * 0.80, Color(mid, 0.97))
	draw_circle(crown_c + Vector2(-crown_r * 0.30, -crown_r * 0.48), crown_r * 0.46, Color(light, 0.95))
	draw_circle(crown_c + Vector2(-crown_r * 0.42, -crown_r * 0.60), crown_r * 0.20, Color(0.78, 0.92, 0.55, 0.85))

func _armor_plate(r: Rect2, tint: Color, glow: Color, tile: Vector2i, inset_frac: float = 0.045) -> void:
	## One machined armor plate: beveled inset panel (NW lit / SE shaded),
	## corner rivets and a faint glowing conduit seam. Shared by all
	## terrains so the whole board reads as one armored deck.
	var inset := tile_size * inset_frac
	var pr := r.grow(-inset)
	draw_rect(pr, tint)
	# bevel: lit top/left, shaded bottom/right (single NW light source)
	draw_line(pr.position, Vector2(pr.end.x, pr.position.y), Color(1, 1, 1, 0.20), _px(2.0))
	draw_line(pr.position, Vector2(pr.position.x, pr.end.y), Color(1, 1, 1, 0.13), _px(2.0))
	draw_line(Vector2(pr.position.x, pr.end.y), pr.end, Color(0, 0, 0, 0.30), _px(2.4))
	draw_line(Vector2(pr.end.x, pr.position.y), pr.end, Color(0, 0, 0, 0.22), _px(2.4))
	# corner rivets
	for corner: Vector2 in [pr.position, Vector2(pr.end.x, pr.position.y), pr.end, Vector2(pr.position.x, pr.end.y)]:
		var rp := corner + Vector2(signf(pr.get_center().x - corner.x), signf(pr.get_center().y - corner.y)) * _px(4.5)
		draw_circle(rp, _px(2.1), Color(0.16, 0.18, 0.22, 0.75))
		draw_circle(rp + Vector2(-_px(0.7), -_px(0.7)), _px(0.9), Color(1, 1, 1, 0.55))
	# glowing conduit seam, direction varies per tile for a deck feel
	var pulse := 0.5 + 0.5 * sin((0.0 if reduced() else _time) * 2.0 + float(tile.x * 7 + tile.y * 13))
	if _tile_hash(tile, 201.0) > 0.5:
		var sy := pr.position.y + pr.size.y * (0.30 + 0.40 * _tile_hash(tile, 202.0))
		draw_line(Vector2(pr.position.x + _px(3.0), sy), Vector2(pr.end.x - _px(3.0), sy), Color(glow, 0.16 + 0.14 * pulse), _px(1.6))
	else:
		var sx := pr.position.x + pr.size.x * (0.30 + 0.40 * _tile_hash(tile, 202.0))
		draw_line(Vector2(sx, pr.position.y + _px(3.0)), Vector2(sx, pr.end.y - _px(3.0)), Color(glow, 0.16 + 0.14 * pulse), _px(1.6))

func _draw_satellite_wreck(tile: Vector2i, r: Rect2, c: Vector2, scale_ts: float = -1.0) -> void:
	## Chen 2026-12-20: keep ONLY the satellite dish head (📡) -- no bus,
	## solar wing or mast. One big tilted dish half-buried in the black
	## cracked floor, feed arm + receiver, cast shadow = impassable.
	var flip := 1.0 if _tile_hash(tile, 640.0) > 0.5 else -1.0
	var ts := tile_size if scale_ts < 0.0 else scale_ts
	# cast shadow to the SE
	draw_colored_polygon(_ellipse_points(c + Vector2(ts * 0.16, ts * 0.34), ts * 0.44, ts * 0.13, 32),
		Color(0.01, 0.01, 0.03, 0.65))
	# broken mount stub the dish tore away from
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-flip * ts * 0.10, ts * 0.34), c + Vector2(flip * ts * 0.14, ts * 0.34),
		c + Vector2(flip * ts * 0.05, ts * 0.10), c + Vector2(-flip * ts * 0.03, ts * 0.16)]),
		Color(0.14, 0.16, 0.20, 0.98))
	draw_line(c + Vector2(-flip * ts * 0.03, ts * 0.16), c + Vector2(flip * ts * 0.05, ts * 0.10),
		Color(0.55, 0.60, 0.68, 0.9), _px(2.4))
	# the dish head: dark rim shadow, lit rim, concave bowl, inner rings
	var dish := c + Vector2(-flip * ts * 0.04, -ts * 0.10)
	var drx := ts * 0.40
	var dry := ts * 0.21
	draw_colored_polygon(_ellipse_points(dish + Vector2(_px(4.0), _px(6.0)), drx, dry, 44),
		Color(0.05, 0.06, 0.09, 0.95))
	draw_colored_polygon(_ellipse_points(dish, drx, dry, 44), Color(0.62, 0.68, 0.76, 0.99))
	draw_colored_polygon(_ellipse_points(dish + Vector2(flip * ts * 0.035, ts * 0.025), drx * 0.84, dry * 0.82, 44),
		Color(0.34, 0.40, 0.50, 0.99))
	draw_colored_polygon(_ellipse_points(dish + Vector2(flip * ts * 0.06, ts * 0.045), drx * 0.58, dry * 0.55, 40),
		Color(0.18, 0.22, 0.30, 0.99))
	# radial ribs + scorch patch inside the bowl
	for i in range(6):
		var ang := TAU * float(i) / 6.0 + 0.35
		draw_line(dish + Vector2(cos(ang) * drx * 0.16, sin(ang) * dry * 0.16),
			dish + Vector2(cos(ang) * drx * 0.80, sin(ang) * dry * 0.80),
			Color(0.70, 0.76, 0.84, 0.45), _px(1.7))
	draw_colored_polygon(_ellipse_points(dish + Vector2(flip * drx * 0.42, dry * 0.34), drx * 0.34, dry * 0.30, 24),
		Color(0.03, 0.02, 0.03, 0.55))
	# bright NW rim arc, dark SE rim (single light source)
	draw_arc(dish, drx, PI * 1.02, PI * 1.88, 36, Color(0.96, 0.98, 1.0, 0.92), _px(3.0))
	draw_arc(dish + Vector2(0, _px(2.0)), drx, PI * 0.06, PI * 0.94, 36, Color(0.08, 0.09, 0.12, 0.9), _px(3.4))
	# Chen 2026-12-20: the dish head itself is cracked, purple-black
	# particles leaking from the fissures across the bowl.
	for i in range(3):
		var cp := dish + Vector2(-drx * 0.55 + drx * 0.4 * float(i), -dry * 0.35 + dry * 0.3 * float(i))
		for seg in range(3):
			var nxt := cp + Vector2(drx * (0.30 + 0.12 * _tile_hash(tile, 690.0 + float(i * 3 + seg))),
				dry * (0.28 if seg % 2 == 0 else -0.18))
			draw_line(cp, nxt, Color(0.01, 0.0, 0.03, 0.92), _px(3.4))
			draw_line(cp, nxt, Color(0.62, 0.22, 1.0, 0.95), _px(1.8))
			cp = nxt
		# leaked particle motes hanging over the crack
		for k in range(4):
			var mp := dish + Vector2((_tile_hash(tile, 695.0 + float(i * 4 + k)) - 0.5) * drx * 1.3,
				-dry * (0.5 + 0.9 * _tile_hash(tile, 698.0 + float(i * 4 + k))))
			draw_circle(mp, _px(3.0), Color(0.04, 0.02, 0.10, 0.75))
			draw_circle(mp, _px(1.9), Color(0.62, 0.22, 1.0, 0.85))
			draw_circle(mp, _px(0.9), Color(0.92, 0.75, 1.0, 0.95))
	# feed arm tripod + receiver head pointing out of the bowl
	var feed := dish + Vector2(-flip * ts * 0.14, -ts * 0.38)
	for i in range(3):
		var ang2 := PI * (0.25 + 0.5 * float(i))
		draw_line(dish + Vector2(cos(ang2) * drx * 0.72, sin(ang2) * dry * 0.72), feed,
			Color(0.24, 0.29, 0.37, 0.98), _px(2.6))
	draw_line(dish, feed, Color(0.30, 0.36, 0.45, 0.98), _px(3.2))
	draw_circle(feed, _px(5.2), Color(0.72, 0.78, 0.86, 0.99))
	draw_circle(feed + Vector2(-_px(1.6), -_px(1.6)), _px(2.2), Color(0.98, 1.0, 1.0, 0.95))
	draw_circle(feed, _px(2.0), Color(0.85, 0.62, 0.22, 0.98))
	# a few dark debris shards (floor dressing, not satellite parts)
	for i in range(4):
		var dp := r.position + Vector2(ts * (0.10 + 0.80 * _tile_hash(tile, 650.0 + float(i))),
			ts * (0.68 + 0.24 * _tile_hash(tile, 660.0 + float(i))))
		var ds := ts * (0.05 + 0.05 * _tile_hash(tile, 670.0 + float(i)))
		draw_colored_polygon(PackedVector2Array([dp, dp + Vector2(ds, ds * 0.4),
			dp + Vector2(ds * 0.3, -ds * 0.8)]), Color(0.22, 0.24, 0.28, 0.95))

func _draw_ruin_art_overlay(tile: Vector2i) -> void:
	## Chen 2026-12-20 follow-up over the example-style art: floor cracked
	## wider, purple-black particle vents, and a raised broken rim around
	## the cluster perimeter so impassable reads at a glance.
	var r := _tile_rect(tile)
	var c := center_of(tile)
	var ts := tile_size
	# wide branching cracks: black fissure with purple glow core
	for i in range(4):
		var cp := r.position + Vector2(ts * (0.16 + 0.68 * _tile_hash(tile, 710.0 + float(i))),
			ts * (0.18 + 0.64 * _tile_hash(tile, 720.0 + float(i))))
		for seg in range(4):
			var nxt := cp + Vector2((_tile_hash(tile, 730.0 + float(i * 4 + seg)) - 0.5) * ts * 0.42,
				(_tile_hash(tile, 740.0 + float(i * 4 + seg)) - 0.38) * ts * 0.30)
			draw_line(cp, nxt, Color(0.02, 0.01, 0.05, 0.72), _px(3.6))
			draw_line(cp, nxt, Color(0.55, 0.18, 0.95, 0.75), _px(1.6))
			cp = nxt
	# purple-black vent mouths where the particles jet out
	for vi in range(2):
		var vp := c + Vector2(ts * (-0.28 if vi == 0 else 0.30), ts * (0.30 if vi == 0 else 0.34))
		draw_colored_polygon(_ellipse_points(vp, ts * 0.17, ts * 0.075, 26), Color(0.03, 0.01, 0.08, 0.92))
		draw_arc(vp, ts * 0.15, PI * 1.05, PI * 1.95, 20, Color(0.72, 0.35, 1.0, 0.95), _px(2.6))
		draw_arc(vp + Vector2(0, _px(2.0)), ts * 0.15, PI * 0.08, PI * 0.92, 20, Color(0.10, 0.04, 0.20, 0.95), _px(3.2))
	# raised perimeter: only where the cluster meets passable ground --
	# lit broken lip on NW edges, deep cast shadow on SE edges.
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for dir: Vector2i in dirs:
		if _terrain_id(tile + dir) == "ruin":
			continue
		var a: Vector2
		var b: Vector2
		if dir == Vector2i(1, 0):
			a = Vector2(r.end.x, r.position.y); b = r.end
		elif dir == Vector2i(-1, 0):
			a = r.position; b = Vector2(r.position.x, r.end.y)
		elif dir == Vector2i(0, 1):
			a = Vector2(r.position.x, r.end.y); b = r.end
		else:
			a = r.position; b = Vector2(r.end.x, r.position.y)
		var inward := -Vector2(dir)
		# broken segments, never a neat frame: raised rubble lip
		for seg_i in range(3):
			var f0 := float(seg_i) / 3.0 + 0.04 + _tile_hash(tile, 750.0 + float(seg_i)) * 0.05
			var f1 := f0 + 0.20 + _tile_hash(tile, 760.0 + float(seg_i)) * 0.08
			var sa := a.lerp(b, f0)
			var sb := a.lerp(b, f1)
			if dir.x + dir.y < 0: # north/west: sunlit raised lip
				draw_line(sa + inward * _px(2.5), sb + inward * _px(2.5), Color(0.46, 0.40, 0.32, 0.90), _px(4.0))
				draw_line(sa + inward * _px(6.0), sb + inward * _px(6.0), Color(0.30, 0.22, 0.16, 0.80), _px(2.8))
			else: # south/east: tall shadowed face dropping to the plain
				draw_line(sa + inward * _px(3.5), sb + inward * _px(3.5), Color(0.05, 0.03, 0.08, 0.92), _px(6.5))
				draw_line(sa + inward * _px(8.0), sb + inward * _px(8.0), Color(0.45, 0.20, 0.80, 0.50), _px(2.0))

func _sunken_basin(r: Rect2, tile: Vector2i, tid: String) -> Rect2:
	## Inset only on edges facing other terrain; same-terrain edges stay
	## flush so 2/L3/4-tile water or lava reads as one flat surface with
	## no middle cross or raised bump (Chen 2026-12-20).
	var inset := tile_size * 0.07
	var pos := r.position
	var end := r.end
	if _terrain_id(tile + Vector2i(-1, 0)) != tid:
		pos.x += inset
	if _terrain_id(tile + Vector2i(1, 0)) != tid:
		end.x -= inset
	if _terrain_id(tile + Vector2i(0, -1)) != tid:
		pos.y += inset
	if _terrain_id(tile + Vector2i(0, 1)) != tid:
		end.y -= inset
	return Rect2(pos, end - pos)

func _draw_terrain_armor(tile: Vector2i) -> void:
	var tid := _terrain_id(tile)
	if tid in ["ruin", "forest", "mountain"]:
		return # ruin/forest scene pass; mountain = clean layered peaks
	var r := _tile_rect(tile)
	var c := center_of(tile)
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	match tid:
		"plain":
			# Olive-steel deck plate muting the dotted art, brushed diagonal.
			_armor_plate(r, Color(0.52, 0.50, 0.34, 0.34), Color(0.45, 0.95, 1.0), tile)
			for i in range(3):
				var off := tile_size * (0.22 + 0.28 * float(i))
				draw_line(r.position + Vector2(off, tile_size * 0.92), r.position + Vector2(off + tile_size * 0.34, tile_size * 0.08),
					Color(1, 1, 1, 0.045), _px(3.0))
		"mountain":
			# Armored rock: faceted plates over the peaks, glowing cracks,
			# riveted skirt ring so the mass sits raised above the deck.
			_armor_plate(r, Color(0.45, 0.38, 0.28, 0.20), Color(1.0, 0.72, 0.30), tile, 0.03)
			var apex := c + Vector2((_tile_hash(tile, 1.0) - 0.5) * tile_size * 0.14, -tile_size * 0.40)
			for i in range(4):
				var f := 0.22 + 0.20 * float(i)
				var lp := apex.lerp(c + Vector2(-tile_size * 0.52, tile_size * 0.10), f)
				var rp2 := apex.lerp(c + Vector2(tile_size * 0.52, tile_size * 0.10), f)
				draw_line(lp, rp2, Color(0.20, 0.15, 0.10, 0.38), _px(2.0))
				draw_line(lp + Vector2(0, _px(2.0)), rp2 + Vector2(0, _px(2.0)), Color(1, 0.95, 0.85, 0.16), _px(1.4))
			for i in range(3):
				var pnt := apex + Vector2((_tile_hash(tile, 210.0 + float(i)) - 0.5) * tile_size * 0.3, tile_size * 0.10 * float(i))
				for seg in range(3):
					var nxt := pnt + Vector2((_tile_hash(tile, 220.0 + float(i * 3 + seg)) - 0.5) * tile_size * 0.22, tile_size * 0.13)
					draw_line(pnt, nxt, Color(1.0, 0.62, 0.20, 0.55), _px(1.8))
					pnt = nxt
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				var rp3 := c + Vector2(cos(ang) * tile_size * 0.46, tile_size * 0.40 + sin(ang) * tile_size * 0.10)
				draw_circle(rp3, _px(2.0), Color(0.16, 0.18, 0.22, 0.8))
		"shallow_water":
			# Static mire detail only: raised mud clumps with wet sheen
			# spots. No basin, rails, chevrons or any flow cue.
			for i in range(6):
				var cp2 := r.position + Vector2(tile_size * (0.12 + 0.76 * _tile_hash(tile, 510.0 + float(i))),
					tile_size * (0.14 + 0.72 * _tile_hash(tile, 520.0 + float(i))))
				var cr2 := _px(3.0 + 4.5 * _tile_hash(tile, 530.0 + float(i)))
				draw_circle(cp2 + Vector2(_px(1.5), _px(2.0)), cr2, Color(0.13, 0.14, 0.09, 0.34))
				draw_circle(cp2, cr2, Color(0.30, 0.28, 0.16, 0.66) if i % 2 == 0 else Color(0.24, 0.27, 0.14, 0.66))
				draw_circle(cp2 + Vector2(-cr2 * 0.3, -cr2 * 0.35), cr2 * 0.38, Color(0.48, 0.49, 0.31, 0.38))
		"water":
			# Sunken energy channel: dark inset basin, steel rails with glow
			# strips along land edges, flow chevrons pointing downstream.
			# Basin insets only toward land so connected water has no
			# internal cross seams (Chen 2026-12-20).
			var basin := _sunken_basin(r, tile, "water")
			draw_rect(basin, Color(0.01, 0.12, 0.32, 0.55))
			if basin.position.y > r.position.y:
				draw_line(basin.position, Vector2(basin.end.x, basin.position.y), Color(0, 0, 0, 0.35), _px(2.6))
			if basin.position.x > r.position.x:
				draw_line(basin.position, Vector2(basin.position.x, basin.end.y), Color(0, 0, 0, 0.28), _px(2.6))
			if basin.end.y < r.end.y:
				draw_line(Vector2(basin.position.x, basin.end.y), basin.end, Color(0.75, 0.95, 1.0, 0.30), _px(2.0))
			for dir: Vector2i in dirs:
				var nid := _terrain_id(tile + dir)
				if nid == "" or nid == "water" or nid == "shallow_water" or nid == "bridge":
					continue
				var a: Vector2
				var b: Vector2
				if dir == Vector2i(1, 0):
					a = Vector2(r.end.x, r.position.y); b = r.end
				elif dir == Vector2i(-1, 0):
					a = r.position; b = Vector2(r.position.x, r.end.y)
				elif dir == Vector2i(0, 1):
					a = Vector2(r.position.x, r.end.y); b = r.end
				else:
					a = r.position; b = Vector2(r.end.x, r.position.y)
				var inward := -Vector2(dir)
				draw_colored_polygon(PackedVector2Array([a, b, b + inward * _px(7.0), a + inward * _px(7.0)]),
					Color(0.30, 0.36, 0.42, 0.85))
				draw_line(a + inward * _px(3.5), b + inward * _px(3.5), Color(0.40, 0.95, 1.0, 0.65), _px(2.0))
				for i in range(4):
					var rp4 := a.lerp(b, 0.14 + 0.24 * float(i)) + inward * _px(3.5)
					draw_circle(rp4, _px(1.7), Color(0.12, 0.14, 0.18, 0.9))
			var flow := 0.0 if reduced() else fmod(_time * 0.35 + _tile_hash(tile, 230.0), 1.0)
			for i in range(2):
				var fy := r.position.y + tile_size * fmod(0.25 + 0.5 * float(i) + flow, 1.0)
				draw_polyline(PackedVector2Array([Vector2(c.x - tile_size * 0.16, fy - _px(5.0)),
					Vector2(c.x, fy + _px(4.0)), Vector2(c.x + tile_size * 0.16, fy - _px(5.0))]),
					Color(0.70, 0.97, 1.0, 0.40), _px(2.2), true)
		"forest":
			# Armored trees: steel-banded trunks and faceted canopy plates
			# with glowing cores over the drawn canopy.
			_armor_plate(r, Color(0.24, 0.38, 0.20, 0.22), Color(0.55, 1.0, 0.55), tile, 0.03)
			for i in range(3):
				var tx := r.position.x + (0.24 + 0.26 * float(i)) * tile_size
				var base := Vector2(tx, r.position.y + tile_size * (0.78 + 0.10 * _tile_hash(tile, 240.0 + float(i))))
				draw_rect(Rect2(base + Vector2(-_px(2.5), -tile_size * 0.30), Vector2(_px(5.0), tile_size * 0.30)),
					Color(0.32, 0.36, 0.40, 0.38))
				draw_line(base + Vector2(-_px(3.0), -tile_size * 0.18), base + Vector2(_px(3.0), -tile_size * 0.18),
					Color(0.65, 1.0, 0.60, 0.55), _px(2.0))
				var crown := base + Vector2(0, -tile_size * 0.44)
				draw_arc(crown, tile_size * 0.17, PI * 0.95, PI * 1.85, 20, Color(0.80, 1.0, 0.70, 0.5), _px(2.2))
				draw_arc(crown, tile_size * 0.12, PI * 0.1, PI * 0.8, 16, Color(0.08, 0.20, 0.10, 0.45), _px(2.0))
				draw_circle(crown, _px(2.6), Color(0.70, 1.0, 0.60, 0.75))
		"ruin":
			pass # scene pass
		"lava":
			# Sunken molten basin: cooled crust plates with glowing seams
			# below a dark inner rim, so it sits凹 under the deck.
			var basin2 := _sunken_basin(r, tile, "lava")
			draw_rect(basin2, Color(0.10, 0.04, 0.03, 0.38))
			if basin2.position.y > r.position.y:
				draw_line(basin2.position, Vector2(basin2.end.x, basin2.position.y), Color(0, 0, 0, 0.45), _px(3.0))
			if basin2.position.x > r.position.x:
				draw_line(basin2.position, Vector2(basin2.position.x, basin2.end.y), Color(0, 0, 0, 0.38), _px(3.0))
			if basin2.end.y < r.end.y:
				draw_line(Vector2(basin2.position.x, basin2.end.y), basin2.end, Color(1.0, 0.55, 0.20, 0.45), _px(2.2))
			for i in range(3):
				var px := r.position.x + tile_size * (0.18 + 0.30 * float(i))
				var py := r.position.y + tile_size * (0.30 + 0.36 * _tile_hash(tile, 250.0 + float(i)))
				var pw := tile_size * 0.24
				draw_colored_polygon(PackedVector2Array([Vector2(px, py), Vector2(px + pw, py - _px(4.0)),
					Vector2(px + pw * 0.8, py + tile_size * 0.16), Vector2(px + pw * 0.15, py + tile_size * 0.19)]),
					Color(0.16, 0.10, 0.09, 0.72))
				draw_polyline(PackedVector2Array([Vector2(px, py), Vector2(px + pw, py - _px(4.0)),
					Vector2(px + pw * 0.8, py + tile_size * 0.16)]), Color(1.0, 0.60, 0.18, 0.75), _px(2.0), true)
		"bridge", "crystal", "base":
			_armor_plate(r, Color(0.20, 0.34, 0.44, 0.30), Color(0.40, 0.95, 1.0), tile)
			draw_line(c + Vector2(-tile_size * 0.36, 0), c + Vector2(tile_size * 0.36, 0), Color(0.45, 0.95, 1.0, 0.35), _px(2.4))
			draw_line(c + Vector2(0, -tile_size * 0.36), c + Vector2(0, tile_size * 0.36), Color(0.45, 0.95, 1.0, 0.22), _px(2.4))
		_:
			_armor_plate(r, Color(0.40, 0.42, 0.40, 0.22), Color(0.70, 0.90, 1.0), tile)

static func terrain_links_connected(terrain_id: String) -> bool:
	## Terrains whose neighbours merge into one landform (Chen 2026-12-20).
	return terrain_id in ["ruin", "water", "shallow_water", "forest",
		"mountain", "lava", "bridge", "crystal", "base", "plain"]

## Chen 2026-12-20 example art: crashed-satellite ruin tiles generated in
## the style of his reference (half-buried satellite, purple/cyan particle
## cracks, 3D rock). Art-first with procedural fallback: when the uploaded
## PNGs are absent the drawn crater/satellite below still renders.
const RUIN_ART := {
	"single": "res://assets/tiles/t_ruin_satellite.png",
	"h": "res://assets/tiles/t_ruin_satellite_h.png",
	"v": "res://assets/tiles/t_ruin_satellite_v.png",
	"core": "res://assets/tiles/t_ruin_satellite_core.png",
}

static func ruin_art_variant(has_h: bool, has_v: bool, in_2x2: bool) -> String:
	## Connected clusters pick the matching link art so 2/3/4-tile wrecks
	## read as one crash site (Chen: connected feel for every terrain).
	if in_2x2:
		return "core"
	if has_h and not has_v:
		return "h"
	if has_v and not has_h:
		return "v"
	return "single"

func _ruin_art_tex(tile: Vector2i) -> Texture2D:
	var has_h := _terrain_id(tile + Vector2i(1, 0)) == "ruin" or _terrain_id(tile + Vector2i(-1, 0)) == "ruin"
	var has_v := _terrain_id(tile + Vector2i(0, 1)) == "ruin" or _terrain_id(tile + Vector2i(0, -1)) == "ruin"
	var in_2x2 := false
	for o: Vector2i in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		var a := tile + o
		if _terrain_id(a) == "ruin" and _terrain_id(a + Vector2i(1, 0)) == "ruin" \
				and _terrain_id(a + Vector2i(0, 1)) == "ruin" and _terrain_id(a + Vector2i(1, 1)) == "ruin":
			in_2x2 = true
	var t := UiKit.tex(str(RUIN_ART[ruin_art_variant(has_h, has_v, in_2x2)]))
	if t == null:
		t = UiKit.tex(str(RUIN_ART["single"]))
	return t

func _ruin_has_art() -> bool:
	# Chen 2026-12-20: example image is a feel reference, not required
	# art -- procedural drawing fitted to the 2D board takes priority,
	# so no upload is needed. RUIN_ART stays as a future option.
	return false

func _ruin_cluster(tile: Vector2i, tid: String = "ruin") -> Dictionary:
	## Connected ruin component (BFS): anchor tile + bounding box + whether
	## the box is fully ruin, so one big wreck can span 2/3/4 tiles.
	var seen := {tile: true}
	var queue: Array[Vector2i] = [tile]
	var cells: Array[Vector2i] = []
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_back()
		cells.append(cur)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n := cur + d
			if not seen.has(n) and _terrain_id(n) == tid:
				seen[n] = true
				queue.append(n)
	var min_x := tile.x
	var min_y := tile.y
	var max_x := tile.x
	var max_y := tile.y
	for cell in cells:
		min_x = mini(min_x, cell.x)
		min_y = mini(min_y, cell.y)
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	var box := Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)
	return {"anchor": Vector2i(min_x, min_y), "box": box, "cells": cells,
		"full": cells.size() == box.size.x * box.size.y, "count": cells.size()}

static func ruin_scene_stretch(box: Vector2i) -> Vector2:
	## Chen 2026-12-20 correction: connected ruin is ONE scene stretched
	## over the cluster -- 1 tile carries the full example feel (crater,
	## cracked floor, purple-black vents, half-buried satellite), 2 tiles
	## elongate that same scene, 3-4 tiles grow it further. Never the
	## 1-tile motif repeated per cell. Long axis stretches most, short
	## axis a little, so the wreck stays readable instead of squashing.
	return Vector2(minf(1.0 + 0.55 * float(maxi(box.x, 1) - 1)
			+ 0.12 * float(maxi(box.y, 1) - 1), 1.65),
		minf(1.0 + 0.55 * float(maxi(box.y, 1) - 1)
			+ 0.12 * float(maxi(box.x, 1) - 1), 1.65))

static func cluster_shape(cells: Array, box: Vector2i) -> String:
	## Chen 2026-12-20: only four link shapes -- single, pair (2 linked),
	## L3 (L-shaped three) and quad (2x2 four). Anything larger falls
	## back to the same stretched scene over its cells.
	if cells.size() <= 1:
		return "single"
	if cells.size() == 2:
		return "pair"
	if cells.size() == 3 and box == Vector2i(2, 2):
		return "l3"
	if cells.size() == 4 and box == Vector2i(2, 2):
		return "quad"
	return "cluster"

func _cluster_corner_cell(cluster: Dictionary) -> Vector2i:
	## The elbow cell of an L3 (two same-terrain neighbours); for other
	## shapes the cell nearest the centroid. Scene focus (dish head)
	## sits here so an L never centres on its empty notch.
	var cells: Array = cluster.cells
	var best: Vector2i = cells[0]
	var best_score := -1
	for cell: Vector2i in cells:
		var score := 0
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if cells.has(cell + d):
				score += 1
		if score > best_score:
			best_score = score
			best = cell
	return best

func _ruin_scene_span(cluster: Dictionary) -> Rect2:
	var box: Rect2i = cluster.box
	return Rect2(_tile_rect(box.position).position, Vector2(box.size) * tile_size)

func _ruin_vent_points(cluster: Dictionary) -> Array:
	## Vent mouths spread along the scene's long axis (2 for a single
	## tile, more as the scene elongates), shared by the static scene
	## and the animated particle jets so they always line up.
	var span := _ruin_scene_span(cluster)
	var count := int(cluster.count)
	if not bool(cluster.full):
		# L-shaped three: vents sit on the real cells (corner + arms),
		# never floating over the empty notch.
		var corner := _cluster_corner_cell(cluster)
		var ordered: Array[Vector2i] = [corner]
		for cell: Vector2i in cluster.cells:
			if cell != corner:
				ordered.append(cell)
		var lpts: Array = []
		for cell: Vector2i in ordered:
			lpts.append(center_of(cell) + Vector2(tile_size * 0.16, tile_size * 0.30))
		return lpts
	var n := 2 if count <= 1 else (3 if count == 2 else 4)
	var pts: Array = []
	for i in range(n):
		var f := 0.5 if n == 1 else lerpf(0.24, 0.76, float(i) / float(n - 1))
		if span.size.x >= span.size.y:
			pts.append(Vector2(span.position.x + span.size.x * f,
				span.get_center().y + tile_size * (0.30 if i % 2 == 0 else 0.36)))
		else:
			pts.append(Vector2(span.get_center().x + tile_size * (0.26 if i % 2 == 0 else -0.26),
				span.position.y + span.size.y * f))
	return pts

func _draw_ruin_scenes() -> void:
	var seen := {}
	for y in range(state.rows.size()):
		for x in range(state.cols):
			var tile := Vector2i(x, y)
			if _terrain_id(tile) != "ruin" or seen.has(tile):
				continue
			var cluster := _ruin_cluster(tile)
			for cell: Vector2i in cluster.cells:
				seen[cell] = true
			_draw_ruin_scene(cluster)

func _draw_ruin_scene(cluster: Dictionary) -> void:
	## One complete crash scene stretched over the whole cluster:
	## scorched crater, wide purple-cored cracks, raised broken rim,
	## purple-black vents and one elongated satellite wreck.
	var span := _ruin_scene_span(cluster)
	var box: Rect2i = cluster.box
	var ts := tile_size
	var center := Vector2.ZERO
	for cell: Vector2i in cluster.cells:
		center += center_of(cell)
	center /= float(maxi(int(cluster.count), 1))
	var anchor: Vector2i = cluster.anchor
	# Rock-slab floor per cell (base fill only, no repeated motif),
	# then the raised broken rim on the cluster's outer perimeter.
	for cell: Vector2i in cluster.cells:
		draw_rect(_tile_rect(cell), Color(0.07, 0.06, 0.07))
		_draw_ruin_perimeter(cell)
	# Crater: one bowl stretched over the span. Irregular clusters get
	# a crater band through their cell centres instead of spilling
	# into the notch.
	var crater_c := center + Vector2(0, ts * 0.10)
	if bool(cluster.full):
		draw_colored_polygon(_ellipse_points(crater_c, span.size.x * 0.50,
			span.size.y * 0.36, 48), Color(0.10, 0.08, 0.08, 0.97))
		draw_colored_polygon(_ellipse_points(crater_c + Vector2(0, ts * 0.03),
			span.size.x * 0.42, span.size.y * 0.27, 48), Color(0.02, 0.02, 0.03, 0.98))
		# Raised rim: lit NW arc, shaded SE arc, stretched with scene.
		var rim := _ellipse_points(crater_c, span.size.x * 0.49, span.size.y * 0.35, 48)
		draw_polyline(rim.slice(24, 48), Color(0.38, 0.32, 0.26, 0.9), _px(3.4), true)
		draw_polyline(rim.slice(0, 25), Color(0.22, 0.18, 0.14, 0.92), _px(3.8), true)
	else:
		for cell: Vector2i in cluster.cells:
			for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				if _terrain_id(cell + dir) == "ruin":
					draw_line(center_of(cell) + Vector2(0, ts * 0.10),
						center_of(cell + dir) + Vector2(0, ts * 0.10),
						Color(0.07, 0.06, 0.07, 0.96), ts * 0.72)
		draw_colored_polygon(_ellipse_points(crater_c, ts * 0.52, ts * 0.34, 40),
			Color(0.05, 0.04, 0.06, 0.95))
	# Large tilted rock slabs scattered across the whole span (count
	# and size grow with the scene, positions are scene fractions).
	var slabs := 4 + int(cluster.count) * 2
	for i in range(slabs):
		var sp: Vector2
		if bool(cluster.full):
			sp = span.position + Vector2(span.size.x * (0.08 + 0.84 * _tile_hash(anchor, 810.0 + float(i))),
				span.size.y * (0.10 + 0.80 * _tile_hash(anchor, 820.0 + float(i))))
		else:
			var scell: Vector2i = cluster.cells[i % int(cluster.count)]
			sp = center_of(scell) + Vector2((_tile_hash(anchor, 810.0 + float(i)) - 0.5) * ts * 0.62,
				(_tile_hash(anchor, 820.0 + float(i)) - 0.5) * ts * 0.62)
		var sw := ts * (0.20 + 0.16 * _tile_hash(anchor, 830.0 + float(i)))
		var sh := sw * 0.55
		var lift := _px(3.0 + 3.0 * _tile_hash(anchor, 840.0 + float(i)))
		draw_colored_polygon(PackedVector2Array([sp + Vector2(-sw, sh * 0.4),
			sp + Vector2(sw, sh * 0.2), sp + Vector2(sw * 0.8, sh),
			sp + Vector2(-sw * 0.7, sh)]), Color(0.14, 0.11, 0.10, 0.9))
		draw_colored_polygon(PackedVector2Array([sp + Vector2(-sw, sh * 0.4 - lift),
			sp + Vector2(-sw * 0.2, -sh - lift), sp + Vector2(sw * 0.7, -sh * 0.7 - lift),
			sp + Vector2(sw, sh * 0.2 - lift)]),
			Color(0.24, 0.21, 0.19, 0.95) if i % 2 == 0 else Color(0.19, 0.17, 0.16, 0.95))
		draw_line(sp + Vector2(-sw, sh * 0.4 - lift), sp + Vector2(-sw * 0.2, -sh - lift),
			Color(0.52, 0.46, 0.38, 0.8), _px(2.0))
	# Main fissure along the long axis + branching cracks radiating
	# from each vent to the scene edge: black fissure, purple core.
	var vents := _ruin_vent_points(cluster)
	var fissure := PackedVector2Array()
	if not bool(cluster.full):
		# L3: main crack runs arm -> corner -> arm through the cells.
		var corner2 := _cluster_corner_cell(cluster)
		var arms: Array = []
		for cell: Vector2i in cluster.cells:
			if cell != corner2:
				arms.append(cell)
		if arms.size() >= 2:
			fissure.append(center_of(arms[0]) + Vector2(0, ts * 0.30))
			fissure.append(center_of(corner2) + Vector2(ts * 0.10, ts * 0.30))
			fissure.append(center_of(arms[1]) + Vector2(0, ts * 0.30))
	var steps := 4 + int(cluster.count) * 2
	for k in (range(steps + 1) if bool(cluster.full) else []):
		var f := float(k) / float(steps)
		var jitter := (_tile_hash(anchor, 850.0 + float(k)) - 0.5) * ts * 0.22
		if span.size.x >= span.size.y:
			fissure.append(Vector2(span.position.x + span.size.x * f,
				center.y + ts * 0.30 + jitter))
		else:
			fissure.append(Vector2(center.x + jitter,
				span.position.y + span.size.y * f))
	draw_polyline(fissure, Color(0.01, 0.0, 0.03, 0.92), _px(9.0), true)
	draw_polyline(fissure, Color(0.62, 0.22, 1.0, 0.92), _px(3.6), true)
	for vi in range(vents.size()):
		var vp: Vector2 = vents[vi]
		for i in range(3):
			var ang := TAU * (float(i) / 3.0 + _tile_hash(anchor, 860.0 + float(vi * 3 + i)) * 0.5)
			var cp := vp
			for seg in range(3):
				var reach := ts * (0.34 + 0.16 * float(seg))
				var nxt := vp + Vector2(cos(ang), sin(ang) * 0.7) * reach \
					+ Vector2((_tile_hash(anchor, 870.0 + float(vi * 9 + i * 3 + seg)) - 0.5) * ts * 0.18,
						(_tile_hash(anchor, 880.0 + float(vi * 9 + i * 3 + seg)) - 0.5) * ts * 0.14)
				nxt.x = clampf(nxt.x, span.position.x + _px(3.0), span.end.x - _px(3.0))
				nxt.y = clampf(nxt.y, span.position.y + _px(3.0), span.end.y - _px(3.0))
				draw_line(cp, nxt, Color(0.01, 0.0, 0.03, 0.88), _px(6.5))
				draw_line(cp, nxt, Color(0.60, 0.20, 1.0, 0.88), _px(2.8))
				cp = nxt
		# Purple-black vent mouth.
		draw_colored_polygon(_ellipse_points(vp, ts * 0.18, ts * 0.08, 26),
			Color(0.03, 0.01, 0.08, 0.94))
		draw_arc(vp, ts * 0.16, PI * 1.05, PI * 1.95, 20, Color(0.74, 0.38, 1.0, 0.95), _px(2.6))
		draw_arc(vp + Vector2(0, _px(2.0)), ts * 0.16, PI * 0.08, PI * 0.92, 20,
			Color(0.10, 0.04, 0.20, 0.95), _px(3.2))
	# One satellite wreck, elongated with the scene. Compose with the
	# camera transform so zoom/shake still apply; vertical clusters
	# rotate the wreck so its length follows the cluster.
	var stretch := ruin_scene_stretch(box.size)
	var rot := 0.0
	var scl := stretch
	var focus := center
	if not bool(cluster.full):
		focus = center_of(_cluster_corner_cell(cluster))
		scl = Vector2.ONE * 1.12 # dish head anchors the L corner
	elif box.size.y > box.size.x:
		rot = PI * 0.5
		scl = Vector2(stretch.y, stretch.x)
	draw_set_transform(_draw_off + focus * _draw_zoom, rot, scl * _draw_zoom)
	_draw_satellite_wreck(anchor, Rect2(-ts * 0.5, -ts * 0.5, ts, ts), Vector2.ZERO, ts)
	draw_set_transform(_draw_off, 0.0, Vector2.ONE * _draw_zoom)

func _draw_ruin_perimeter(tile: Vector2i) -> void:
	## Raised broken rim only where the cluster meets passable ground:
	## lit lip on NW edges, deep shadow face on SE edges (impassable
	## reads at a glance, Chen 2026-12-20).
	var r := _tile_rect(tile)
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for dir: Vector2i in dirs:
		if _terrain_id(tile + dir) == "ruin":
			continue
		var a: Vector2
		var b: Vector2
		if dir == Vector2i(1, 0):
			a = Vector2(r.end.x, r.position.y); b = r.end
		elif dir == Vector2i(-1, 0):
			a = r.position; b = Vector2(r.position.x, r.end.y)
		elif dir == Vector2i(0, 1):
			a = Vector2(r.position.x, r.end.y); b = r.end
		else:
			a = r.position; b = Vector2(r.end.x, r.position.y)
		var inward := -Vector2(dir)
		for seg_i in range(3):
			var f0 := float(seg_i) / 3.0 + 0.04 + _tile_hash(tile, 750.0 + float(seg_i)) * 0.05
			var f1 := f0 + 0.20 + _tile_hash(tile, 760.0 + float(seg_i)) * 0.08
			var sa := a.lerp(b, f0)
			var sb := a.lerp(b, f1)
			if dir.x + dir.y < 0:
				draw_line(sa + inward * _px(2.5), sb + inward * _px(2.5), Color(0.46, 0.40, 0.32, 0.90), _px(4.0))
				draw_line(sa + inward * _px(6.0), sb + inward * _px(6.0), Color(0.30, 0.22, 0.16, 0.80), _px(2.8))
			else:
				draw_line(sa + inward * _px(3.5), sb + inward * _px(3.5), Color(0.05, 0.03, 0.08, 0.92), _px(6.5))
				draw_line(sa + inward * _px(8.0), sb + inward * _px(8.0), Color(0.45, 0.20, 0.80, 0.50), _px(2.0))

func _draw_landform_scenes(tid: String) -> void:
	## Forest/mountain follow the same rule as ruin (Chen 2026-12-20):
	## one landform scene stretched over the connected cluster -- a
	## 2x2 forest is one canopy mass, a 2-tile mountain one ridge --
	## not the 1-tile motif repeated per cell. Water/marsh/lava are
	## already continuous surfaces bridged by _draw_terrain_links.
	var seen := {}
	for y in range(state.rows.size()):
		for x in range(state.cols):
			var tile := Vector2i(x, y)
			if _terrain_id(tile) != tid or seen.has(tile):
				continue
			var cluster := _ruin_cluster(tile, tid)
			for cell: Vector2i in cluster.cells:
				seen[cell] = true
			if tid == "forest":
				_draw_forest_scene(cluster)
			else:
				_draw_mountain_scene(cluster)

func _draw_forest_scene(cluster: Dictionary) -> void:
	var span := _ruin_scene_span(cluster)
	var ts := tile_size
	var anchor: Vector2i = cluster.anchor
	for cell: Vector2i in cluster.cells:
		draw_rect(_tile_rect(cell), Color(0.30, 0.42, 0.24))
	# Ground shade stretched over the whole canopy mass.
	draw_colored_polygon(_ellipse_points(span.get_center() + Vector2(0, span.size.y * 0.34),
		span.size.x * 0.52, span.size.y * 0.20, 40), Color(0.14, 0.26, 0.13, 0.55))
	# Canopy blobs scattered by scene fraction, back rows smaller and
	# paler; count grows with area so density stays even when stretched.
	var blobs := 9 * int(cluster.count)
	var order: Array = []
	for i in range(blobs):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		return _tile_hash(anchor, 910.0 + float(a)) < _tile_hash(anchor, 910.0 + float(b)))
	for i: int in order:
		var fx := 0.06 + 0.88 * _tile_hash(anchor, 920.0 + float(i))
		var fy := 0.10 + 0.82 * _tile_hash(anchor, 910.0 + float(i))
		var bp: Vector2
		if bool(cluster.full):
			bp = span.position + Vector2(span.size.x * fx, span.size.y * fy)
		else:
			var fcell: Vector2i = cluster.cells[i % int(cluster.count)]
			bp = _tile_rect(fcell).position + Vector2(tile_size * (0.14 + 0.72 * fx),
				tile_size * (0.14 + 0.72 * fy))
		var br := ts * (0.20 + 0.13 * fy) * (0.85 + 0.3 * _tile_hash(anchor, 930.0 + float(i)))
		var tone := 0.72 + 0.28 * fy
		# trunk peeking under front-row crowns
		if fy > 0.62:
			draw_rect(Rect2(bp + Vector2(-_px(2.2), br * 0.4), Vector2(_px(4.4), br * 0.9)),
				Color(0.34, 0.25, 0.16, 0.95))
		draw_circle(bp + Vector2(br * 0.30, br * 0.30), br * 0.78,
			Color(Color(0.13, 0.34, 0.17).lerp(Color(0.30, 0.46, 0.30), 1.0 - tone), 0.96))
		draw_circle(bp + Vector2(-br * 0.32, br * 0.18), br * 0.72,
			Color(Color(0.22, 0.50, 0.25).lerp(Color(0.40, 0.58, 0.38), 1.0 - tone), 0.97))
		draw_circle(bp + Vector2(0, -br * 0.24), br * 0.80,
			Color(Color(0.22, 0.50, 0.25).lerp(Color(0.40, 0.58, 0.38), 1.0 - tone), 0.97))
		draw_circle(bp + Vector2(-br * 0.30, -br * 0.50), br * 0.46,
			Color(Color(0.40, 0.68, 0.34).lerp(Color(0.55, 0.72, 0.48), 1.0 - tone), 0.95))
		draw_circle(bp + Vector2(-br * 0.42, -br * 0.62), br * 0.20,
			Color(0.78, 0.92, 0.55, 0.8))

func _draw_mountain_scene(cluster: Dictionary) -> void:
	var span := _ruin_scene_span(cluster)
	var box: Rect2i = cluster.box
	var ts := tile_size
	var anchor: Vector2i = cluster.anchor
	for cell: Vector2i in cluster.cells:
		draw_rect(_tile_rect(cell), Color(0.55, 0.50, 0.36))
	# Foothill skirt stretched under the whole range.
	for layer in range(3):
		var grow := 1.0 + float(layer) * 0.10
		draw_colored_polygon(_ellipse_points(
			Vector2(span.get_center().x, span.end.y - ts * 0.06),
			span.size.x * 0.54 * grow, ts * 0.20 * grow, 40),
			Color(RAISED_SKIRT_COLOR, 0.34 - float(layer) * 0.10))
	# One ridge: peaks along the long axis, main summit tallest, the
	# whole silhouette stretched over the cluster.
	var horizontal := box.size.x >= box.size.y
	var peaks := maxi(box.size.x, box.size.y) + 1
	var base_y := span.end.y - ts * 0.08
	var main_i := peaks / 2
	for pass_i in range(2): # back ridge paler, then front ridge
		var back := pass_i == 0
		for i in range(peaks):
			var f := 0.5 if peaks == 1 else float(i) / float(peaks - 1)
			var dist := absf(float(i - main_i)) / float(maxi(peaks - 1, 1))
			var hgt := ts * (0.92 - 0.38 * dist) * (0.78 if back else 1.0)
			hgt *= 0.95 + 0.85 * float(maxi(box.size.y, 1) - 1)
			hgt *= (0.92 + 0.16 * _tile_hash(anchor, 940.0 + float(i * 2 + pass_i)))
			var half_w := ts * (0.58 if peaks > 2 else 0.66)
			var pc: Vector2
			if horizontal:
				pc = Vector2(span.position.x + span.size.x * lerpf(0.14, 0.86, f),
					base_y - (ts * 0.16 if back else 0.0))
			else:
				pc = Vector2(span.get_center().x + (ts * 0.14 if back else -ts * 0.05),
					span.position.y + span.size.y * lerpf(0.30, 0.94, f))
				hgt *= 0.82
			_draw_peak(pc, half_w, hgt, 0.78 if back else 1.0)
	# Scree across the foothills.
	for i in range(5 * int(cluster.count)):
		var mp := span.position + Vector2(span.size.x * _tile_hash(anchor, 950.0 + float(i)),
			span.size.y * (0.72 + 0.24 * _tile_hash(anchor, 960.0 + float(i))))
		draw_circle(mp, _px(2.0 + 2.0 * _tile_hash(anchor, 970.0 + float(i))),
			Color(0.55, 0.48, 0.34, 0.5) if i % 2 == 0 else Color(0.42, 0.52, 0.28, 0.42))

func _draw_terrain_links(tile: Vector2i) -> void:
	## Bridge the seam to right/down same-terrain neighbours (each seam
	## drawn once) plus 2x2 corner fill, so clusters merge into one shape.
	var tid := _terrain_id(tile)
	if tid in ["ruin", "forest", "mountain", "water", "lava"]:
		# ruin/forest: one stretched scene; mountain: per-tile peaks;
		# water/lava: continuous surface, no seam cross or centre bulge
		# (Chen 2026-12-20: remove the middle cross, flatten the bump).
		return
	if not terrain_links_connected(tid):
		return
	var c := center_of(tile)
	var ts := tile_size
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
		if _terrain_id(tile + dir) != tid:
			continue
		var n := center_of(tile + dir)
		var mid := (c + n) * 0.5
		var perp := Vector2(dir.y, dir.x)
		match tid:
			"ruin":
				# One wreck across the seam: scorched crater band hides the
				# internal rim, a snapped solar panel + cables span the join.
				draw_line(c + Vector2(0, ts * 0.10), n + Vector2(0, ts * 0.10),
					Color(0.07, 0.06, 0.07, 0.96), ts * 0.62)
				draw_line(c + Vector2(0, ts * 0.12), n + Vector2(0, ts * 0.12),
					Color(0.04, 0.03, 0.04, 0.9), ts * 0.40)
				var pa := mid - Vector2(dir) * ts * 0.30 + perp * ts * 0.16
				var pb := mid + Vector2(dir) * ts * 0.30 - perp * ts * 0.10
				var pw := perp * ts * 0.13 + Vector2(dir) * ts * 0.05
				draw_colored_polygon(PackedVector2Array([pa - pw, pa + pw, pb + pw, pb - pw]),
					Color(0.07, 0.13, 0.34, 0.97))
				for i in range(1, 4):
					var f := float(i) / 4.0
					draw_line(pa.lerp(pb, f) - pw, pa.lerp(pb, f) + pw,
						Color(0.35, 0.80, 1.0, 0.55), _px(1.4))
				draw_polyline(PackedVector2Array([pa, pb]), Color(0.72, 0.80, 0.90, 0.85), _px(2.0), true)
				var cable := PackedVector2Array()
				for k in range(9):
					var f2 := float(k) / 8.0
					cable.append(c.lerp(n, f2) + perp * sin(f2 * PI) * ts * 0.14 + Vector2(0, ts * 0.22))
				draw_polyline(cable, Color(0.08, 0.09, 0.12, 0.9), _px(2.4), true)
				draw_circle(mid + Vector2(0, ts * 0.18), _px(3.2), Color(0.72, 0.40, 1.0, 0.55))
			"water":
				# Deep channel continues across the seam (no internal shore).
				draw_line(c, n, Color(0.01, 0.14, 0.36, 0.88), ts * 0.86)
				draw_line(c, n, Color(0.02, 0.22, 0.48, 0.55), ts * 0.52)
			"shallow_water":
				# Mud band + clumps: one mire, still static/heavy.
				draw_line(c, n, Color(0.16, 0.18, 0.11, 0.96), ts * 0.88)
				for i in range(3):
					var mp := c.lerp(n, 0.25 + 0.25 * float(i)) + perp * (float(i % 2) - 0.5) * ts * 0.36
					draw_colored_polygon(_ellipse_points(mp, ts * 0.17, ts * 0.10, 22),
						Color(0.24, 0.24, 0.14, 0.8))
			"forest":
				# Canopy saddle: overlapping crowns bridge the seam.
				draw_line(c, n, Color(0.16, 0.36, 0.18, 0.55), ts * 0.80)
				for i in range(3):
					var tp := c.lerp(n, 0.22 + 0.28 * float(i)) + perp * (float(i % 2) - 0.5) * ts * 0.30
					draw_circle(tp + Vector2(ts * 0.04, ts * 0.05), ts * 0.20, Color(0.13, 0.34, 0.17, 0.95))
					draw_circle(tp, ts * 0.19, Color(0.22, 0.50, 0.25, 0.97))
					draw_circle(tp + Vector2(-ts * 0.06, -ts * 0.07), ts * 0.10, Color(0.40, 0.68, 0.34, 0.95))
			"mountain":
				# Ridge saddle peak between summits: one range, not cones.
				draw_line(c + Vector2(0, ts * 0.34), n + Vector2(0, ts * 0.34),
					Color(0.50, 0.42, 0.30, 0.55), ts * 0.36)
				_draw_peak(mid + Vector2(0, ts * 0.10), ts * 0.34, ts * 0.52, 0.9)
			"lava":
				draw_line(c, n, Color(0.55, 0.16, 0.05, 0.85), ts * 0.84)
				draw_line(c, n, Color(1.0, 0.45, 0.10, 0.55), ts * 0.34)
			"bridge", "crystal", "base":
				draw_line(c, n, Color(0.30, 0.55, 0.70, 0.45), ts * 0.70)
				draw_line(c, n, Color(0.55, 0.95, 1.0, 0.50), _px(2.6))
			"plain":
				draw_line(c, n, Color(0.52, 0.50, 0.34, 0.30), ts * 0.92)
			_:
				draw_line(c, n, Color(0.4, 0.4, 0.4, 0.35), ts * 0.8)
	# 2x2 block: fill the shared corner so L/block clusters have no notch.
	if _terrain_id(tile + Vector2i(1, 0)) == tid and _terrain_id(tile + Vector2i(0, 1)) == tid \
			and _terrain_id(tile + Vector2i(1, 1)) == tid:
		var corner := c + Vector2(ts * 0.5, ts * 0.5)
		var fill := {"ruin": Color(0.07, 0.06, 0.07, 0.96), "water": Color(0.01, 0.14, 0.36, 0.88),
			"shallow_water": Color(0.16, 0.18, 0.11, 0.96), "forest": Color(0.16, 0.36, 0.18, 0.8),
			"mountain": Color(0.50, 0.42, 0.30, 0.7), "lava": Color(0.55, 0.16, 0.05, 0.85)}
		draw_circle(corner, ts * 0.34, fill.get(tid, Color(0.5, 0.5, 0.35, 0.4)))
		if tid == "forest":
			draw_circle(corner, ts * 0.22, Color(0.22, 0.50, 0.25, 0.97))
		elif tid == "mountain":
			_draw_peak(corner + Vector2(0, ts * 0.12), ts * 0.28, ts * 0.42, 0.85)

func _draw_terrain_edges(tile: Vector2i) -> void:
	var tid := _terrain_id(tile)
	if tid == "ruin":
		return # scene perimeter carries the raised broken rim
	var elev := terrain_elevation(tid)
	var r := _tile_rect(tile)
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for dir: Vector2i in dirs:
		var n_id := _terrain_id(tile + dir)
		if n_id == tid:
			continue # merged with same terrain: no internal seam
		# Edge segment of this tile facing the neighbour.
		var a: Vector2
		var b: Vector2
		if dir == Vector2i(1, 0):
			a = Vector2(r.end.x, r.position.y); b = r.end
		elif dir == Vector2i(-1, 0):
			a = r.position; b = Vector2(r.position.x, r.end.y)
		elif dir == Vector2i(0, 1):
			a = Vector2(r.position.x, r.end.y); b = r.end
		else:
			a = r.position; b = Vector2(r.end.x, r.position.y)
		var inward := -Vector2(dir) # into this tile
		if elev < 0 and terrain_elevation(n_id) >= 0:
			# Sunken shore: ~8px dark inner bank with a soft inner shadow,
			# so water/lava sit below the surrounding land.
			var bank := _px(SUNKEN_BANK_PX)
			var bank_col := Color(0.23, 0.20, 0.12, 0.84) if tid == "shallow_water" else (Color(0.58, 0.50, 0.33, 0.62) if tid == "water" else Color(0.01, 0.03, 0.06, 0.42))
			draw_colored_polygon(PackedVector2Array([a, b, b + inward * bank, a + inward * bank]), bank_col)
			draw_colored_polygon(PackedVector2Array([a + inward * bank * 0.45, b + inward * bank * 0.45,
				b + inward * bank, a + inward * bank]), Color(0.16, 0.18, 0.10, 0.42) if tid == "shallow_water" else (Color(0.05, 0.22, 0.30, 0.30) if tid == "water" else Color(0.20, 0.08, 0.05, 0.35)))
			draw_line(a, b, Color(0.42, 0.36, 0.24, 0.40), _px(1.6))
		elif elev > 0 and terrain_elevation(n_id) <= 0:
			if dir == Vector2i(0, 1):
				# Raised front face connected to the map: warm rock wall
				# with strata bands, then a scree/grass skirt that fades
				# into the plain below. No black drop shadow.
				var wall := _px(RAISED_WALL_PX)
				var skirt := _px(10.0)
				draw_colored_polygon(PackedVector2Array([
					a + Vector2(-_px(4.0), wall), b + Vector2(_px(4.0), wall),
					b + Vector2(_px(9.0), wall + skirt), a + Vector2(-_px(9.0), wall + skirt)]),
					RAISED_SKIRT_FADE)
				draw_colored_polygon(PackedVector2Array([
					a + Vector2(-_px(2.0), wall * 0.7), b + Vector2(_px(2.0), wall * 0.7),
					b + Vector2(_px(6.0), wall + skirt * 0.6), a + Vector2(-_px(6.0), wall + skirt * 0.6)]),
					RAISED_SKIRT_COLOR)
				draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(0, wall), a + Vector2(0, wall)]),
					Color(0.26, 0.32, 0.41, 0.98) if tid == "ruin" else RAISED_WALL_COLOR)
				draw_colored_polygon(PackedVector2Array([
					a + Vector2(0, wall * 0.55), b + Vector2(0, wall * 0.55),
					b + Vector2(0, wall), a + Vector2(0, wall)]),
					Color(0.15, 0.19, 0.26, 0.98) if tid == "ruin" else RAISED_WALL_SHADE)
				draw_line(a + Vector2(0, wall * 0.32), b + Vector2(0, wall * 0.32), Color(0.78, 0.66, 0.48, 0.55), _px(1.3))
				draw_line(a + Vector2(0, wall * 0.78), b + Vector2(0, wall * 0.78), Color(0.30, 0.23, 0.16, 0.45), _px(1.3))
				if tid == "ruin":
					for i in range(4):
						var vx := lerpf(a.x, b.x, 0.125 + 0.25 * float(i))
						draw_line(Vector2(vx, a.y + _px(2.0)), Vector2(vx, a.y + wall - _px(2.0)),
							Color(0.10, 0.13, 0.18, 0.75), _px(1.6))
						draw_circle(Vector2(vx + _px(5.0), a.y + wall * 0.5), _px(2.0),
							Color(0.76, 0.82, 0.90, 0.9))
				for i in range(4):
					var sx := lerpf(a.x, b.x, 0.14 + 0.24 * float(i) + _tile_hash(tile, 120.0 + float(i)) * 0.08)
					draw_circle(Vector2(sx, a.y + wall + skirt * 0.35), _px(2.0), Color(0.55, 0.48, 0.34, 0.55))
				draw_line(a, b, Color(1, 0.97, 0.90, 0.35), _px(1.6))
			elif dir == Vector2i(1, 0):
				# East side face: warm shaded rock tapering into a skirt.
				var side := _px(6.0)
				draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(side + _px(5.0), _px(9.0)), a + Vector2(side + _px(5.0), _px(9.0))]),
					RAISED_SKIRT_FADE)
				draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(side, _px(5.0)), a + Vector2(side, _px(5.0))]),
					Color(RAISED_WALL_SHADE, 0.85))
			else:
				# Rim highlight where the raised top meets lower ground.
				draw_line(a, b, Color(1, 0.97, 0.90, 0.28), _px(1.6))
				draw_line(a + inward * _px(2.0), b + inward * _px(2.0), Color(0.45, 0.36, 0.25, 0.28), _px(1.2))
		else:
			# Flat-to-flat (or same-elevation) change: one soft natural
			# transition line instead of a hard grid border.
			draw_line(a, b, Color(0.42, 0.36, 0.24, 0.22), _px(1.6))
			draw_line(a + inward * _px(1.8), b + inward * _px(1.8), Color(1, 1, 1, 0.07), _px(1.2))

func _draw_terrain_fx(tile: Vector2i) -> void:
	var tid := _terrain_id(tile)
	var r := _tile_rect(tile)
	var c := center_of(tile)
	var phase := float(tile.x * 7 + tile.y * 13)
	var t := 0.0 if reduced() else _time
	match tid:
		"shallow_water":
			# Marsh mire (Chen 2026-12-20): no ripples, glints or rising
			# bubbles -- nothing flows, no reeds (Chen). One mud dome
			# slowly swells and settles in place.
			# Slow mud bubble: swells in place over ~6s, never travels.
			var swell := 0.5 + 0.5 * sin(t * 1.05 + phase * 1.7)
			var bp := c + Vector2((_tile_hash(tile, 340.0) - 0.5) * tile_size * 0.55,
				(_tile_hash(tile, 350.0) - 0.5) * tile_size * 0.45)
			var br := _px(2.5 + 3.5 * swell)
			draw_colored_polygon(_ellipse_points(bp + Vector2(0, _px(1.5)), br * 1.25, br * 0.55, 20),
				Color(0.12, 0.13, 0.08, 0.55))
			draw_arc(bp, br, PI * 1.02, PI * 1.98, 16, Color(0.62, 0.64, 0.40, 0.35 + 0.40 * swell), _px(1.8))
			draw_circle(bp + Vector2(-br * 0.35, -br * 0.45), _px(1.1), Color(0.85, 0.86, 0.62, 0.25 + 0.35 * swell))
		"water":
			# Drifting ripple highlights: two sine wave lines sliding slowly.
			for row in range(2):
				var base_y := r.position.y + tile_size * (0.32 + 0.34 * float(row))
				var pts := PackedVector2Array()
				for i in range(9):
					var fx := float(i) / 8.0
					var wave := sin(fx * TAU * 1.4 + t * 1.5 + phase + float(row) * 1.7) * _px(2.2)
					pts.append(Vector2(r.position.x + fx * tile_size, base_y + wave))
				draw_polyline(pts, Color(0.55, 0.85, 1.0, 0.30), _px(1.7), true)
			var glint := 0.5 + 0.5 * sin(t * 2.0 + phase * 2.0)
			draw_circle(c + Vector2(sin(phase) * tile_size * 0.22, -tile_size * 0.12), _px(2.4),
				Color(1, 1, 1, 0.20 + 0.30 * glint))
		"lava":
			# Breathing molten glow plus a few capped rising sparks.
			var pulse := 0.5 + 0.5 * sin(t * 1.9 + phase)
			draw_rect(r, Color(1.0, 0.38, 0.08, 0.07 + 0.09 * pulse))
			if not reduced():
				for i in range(3):
					var seed := phase * 0.37 + float(i) * 0.31
					var rise := fmod(t * 0.22 + seed, 1.0)
					var sx := c.x + sin(seed * 21.0) * tile_size * 0.30 + sin(t * 3.0 + seed * 9.0) * _px(2.0)
					var sy := r.end.y - rise * tile_size * 0.85
					draw_circle(Vector2(sx, sy), _px(1.8) * (1.0 - rise * 0.5),
						Color(1.0, 0.72, 0.25, 0.75 * (1.0 - rise)))
		"bridge", "crystal":
			var pulse2 := 0.5 + 0.5 * sin(t * 2.4 + phase)
			draw_circle(c, tile_size * (0.22 + 0.05 * pulse2), Color(0.30, 0.85, 1.0, 0.07 + 0.07 * pulse2))
			draw_polyline(_ellipse_points(c, tile_size * 0.30, tile_size * 0.30, 36),
				Color(0.55, 0.95, 1.0, 0.16 + 0.22 * pulse2), _px(1.8), true)
		"base":
			var pulse3 := 0.5 + 0.5 * sin(t * 2.0 + phase)
			draw_circle(c, tile_size * (0.24 + 0.05 * pulse3), Color(1.0, 0.82, 0.30, 0.07 + 0.07 * pulse3))
			draw_polyline(_ellipse_points(c, tile_size * 0.32, tile_size * 0.32, 36),
				Color(1.0, 0.85, 0.40, 0.15 + 0.22 * pulse3), _px(1.8), true)
		"ruin":
			# Unknown particles jetting from the scene vents (Chen
			# 2026-12-20): drawn once per cluster from the same vent
			# points as the static scene, so a stretched 2/3/4-tile
			# wreck jets along its length instead of repeating per tile.
			# Ambient ~30fps throttle; 5 small circles per vent.
			var cluster := _ruin_cluster(tile)
			if tile != Vector2i(cluster.anchor):
				return
			var vents := _ruin_vent_points(cluster)
			for vi in range(vents.size()):
				var vp2: Vector2 = vents[vi]
				var pcol := Color(0.62, 0.22, 1.0) if vi % 2 == 0 else Color(0.38, 0.10, 0.72)
				var glow := 0.5 + 0.5 * sin(t * 2.2 + phase + float(vi) * 2.1)
				draw_line(vp2, vp2 + Vector2(0, -tile_size * 0.72),
					Color(pcol, 0.10 + 0.08 * glow), _px(7.0))
				draw_circle(vp2, _px(4.0 + 1.6 * glow), Color(pcol, 0.35 + 0.30 * glow))
				for i in range(5):
					var seed := _tile_hash(tile, 680.0 + float(vi * 5 + i))
					var rise := fmod(t * 0.16 + seed + float(i) * 0.2, 1.0)
					var pp := vp2 + Vector2(sin((rise * 5.0 + seed * 9.0)) * _px(4.0),
						-rise * tile_size * 0.78)
					var pa := (1.0 - rise) * 0.9
					draw_circle(pp, _px(4.4) * (1.0 - rise * 0.35), Color(0.04, 0.02, 0.10, pa * 0.72))
					draw_circle(pp, _px(3.2) * (1.0 - rise * 0.45), Color(pcol, pa * 0.55))
					draw_circle(pp, _px(1.5) * (1.0 - rise * 0.4), Color(0.92, 0.75, 1.0, pa))
			# Cracked dish head leaks purple-black particles upward.
			var focus := center_of(_cluster_corner_cell(cluster)) if not bool(cluster.full) else center_of(tile) + Vector2(tile_size * float(cluster.box.size.x - 1) * 0.5, tile_size * float(cluster.box.size.y - 1) * 0.5)
			var dish_p := focus + Vector2(0, -tile_size * 0.10)
			for i in range(6):
				var seed2 := _tile_hash(tile, 705.0 + float(i))
				var rise2 := fmod(t * 0.13 + seed2 + float(i) * 0.17, 1.0)
				var pp2 := dish_p + Vector2((seed2 - 0.5) * tile_size * 0.55 + sin(rise2 * 6.0 + seed2 * 9.0) * _px(3.0),
					-rise2 * tile_size * 0.85)
				var pa2 := (1.0 - rise2) * 0.9
				draw_circle(pp2, _px(4.0) * (1.0 - rise2 * 0.35), Color(0.04, 0.02, 0.10, pa2 * 0.72))
				draw_circle(pp2, _px(2.8) * (1.0 - rise2 * 0.45), Color(0.58, 0.20, 0.98, pa2 * 0.6))
				draw_circle(pp2, _px(1.3), Color(0.92, 0.75, 1.0, pa2))
		"forest":
			# Canopy sway: soft foliage blobs drifting a couple of pixels.
			var sway := sin(t * 1.3 + phase) * _px(2.4)
			for i in range(3):
				var off := Vector2((float(i) - 1.0) * tile_size * 0.26 + sway * (1.0 - float(i) * 0.22),
					(float(i % 2) - 0.5) * tile_size * 0.30)
				draw_circle(c + off, tile_size * 0.20, Color(0.25, 0.65, 0.32, 0.13))
				draw_circle(c + off + Vector2(-_px(3.0), -_px(3.0)), tile_size * 0.11, Color(0.55, 0.90, 0.50, 0.10))

static func zone_visual_style(zone_type: String) -> Dictionary:
	# Chen 2026-12-20: persistent terrain effects read as ground effects,
	# never as written labels. Each zone gets a motif + ring colour.
	match zone_type:
		"fire", "lava": return {"motif": "flame", "ring": Color("ff2b1c")}
		"water": return {"motif": "ice_wave", "ring": Color("2f9dff")}
		"wind", "sand": return {"motif": "swirl", "ring": Color("57e0a0") if zone_type == "wind" else Color("e8c46a")}
		"thunder", "shock", "magnet": return {"motif": "arc", "ring": Color("ffd93b") if zone_type != "magnet" else Color("b48cff")}
		"earth": return {"motif": "rock", "ring": Color("c9954f")}
		"steam": return {"motif": "mist", "ring": Color("d9e6f2")}
		"mud": return {"motif": "mud", "ring": Color("9a7440")}
		"light": return {"motif": "rays", "ring": Color("ffe98a")}
		_: return {"motif": "rays", "ring": Color.WHITE}

func _draw_zones(_font: Font) -> void:
	# Ground motif + element ring + turn pips (no text). Animation rides
	# the existing ambient redraw throttle (~30fps idle); reduced motion
	# freezes the phase. Few primitives per tile, no particles spawned.
	var t := 0.0 if reduced() else _time
	for p: Vector2i in state.zones:
		var stack: Array = state.zones_at(p)
		for zi in range(stack.size()):
			var z: Dictionary = stack[zi]
			var ztype := str(z.type)
			var info: Dictionary = GameData.ZONES.get(ztype, {})
			var style := zone_visual_style(ztype)
			var c: Color = info.get("color", style.ring)
			var ring: Color = style.ring
			var ctr := center_of(p)
			var phase := float(p.x * 7 + p.y * 13)
			var pulse := 0.5 + 0.5 * sin(t * 3.0 + phase)
			var turns := maxi(1, int(z.turns))
			var strength := clampf(0.55 + 0.22 * float(turns), 0.55, 1.0)
			draw_colored_polygon(cell_polygon(p, 2.0), Color(c, (0.14 + 0.08 * pulse) * strength))
			# Owner marker: cyan corner = player zone (safe for player),
			# red corner = enemy zone (safe for enemy, hurts player).
			var owner_color := Color("2ee6ff") if str(z.get("side", "player")) == "player" else Color("ff4d4d")
			var corner := ctr + Vector2(tile_size * 0.36 - float(zi) * _px(15.0), -tile_size * 0.36)
			draw_circle(corner, _px(6.0), Color(0.02, 0.05, 0.10, 0.85))
			draw_circle(corner, _px(4.2), owner_color)
			# Element ring hugging the tile (red for burning ground) + inner ring.
			draw_polyline(cell_polygon(p, 2.5 + float(zi) * 4.0), Color(ring, 0.95 * strength), _px(3.0), true)
			draw_polyline(_ellipse_points(ctr + Vector2(0, tile_size * 0.10), tile_size * 0.40, tile_size * 0.30, 36),
				Color(ring, (0.35 + 0.30 * pulse) * strength), _px(2.0), true)
			match str(style.motif):
				"flame": _zone_flames(ctr, phase, t, strength)
				"ice_wave": _zone_ice_wave(ctr, phase, t, strength)
				"swirl": _zone_swirl(ctr, phase, t, ring, strength)
				"arc": _zone_arcs(ctr, phase, t, ring, strength)
				"rock": _zone_rocks(ctr, phase, strength)
				"mist": _zone_mist(ctr, phase, t, strength)
				"mud": _zone_mud(ctr, phase, t, strength)
				_: _zone_rays(ctr, phase, t, strength)
			# Remaining turns as pips along the bottom edge, brighter = longer.
			var pips := mini(turns, 4)
			for i in range(pips):
				var px := ctr.x + (float(i) - float(pips - 1) * 0.5) * _px(11.0)
				draw_circle(Vector2(px, ctr.y + tile_size * 0.40 - float(zi) * _px(9.0)), _px(3.2), Color(ring, 0.95))
				draw_circle(Vector2(px, ctr.y + tile_size * 0.40 - float(zi) * _px(9.0)), _px(1.4), Color(1, 1, 1, 0.9))

func _zone_flames(ctr: Vector2, phase: float, t: float, strength: float) -> void:
	for i in range(3):
		var fx := ctr.x + (float(i) - 1.0) * tile_size * 0.26
		var flick := 0.82 + 0.28 * sin(t * 7.0 + phase + float(i) * 2.1)
		var h := tile_size * 0.42 * flick * (1.0 if i == 1 else 0.72)
		var w := tile_size * 0.13
		var base := ctr.y + tile_size * 0.30
		draw_colored_polygon(PackedVector2Array([
			Vector2(fx - w, base), Vector2(fx - w * 0.35, base - h * 0.55),
			Vector2(fx + sin(t * 5.0 + phase + float(i)) * _px(3.0), base - h),
			Vector2(fx + w * 0.4, base - h * 0.5), Vector2(fx + w, base)]),
			Color(1.0, 0.32, 0.08, 0.82 * strength))
		draw_colored_polygon(PackedVector2Array([
			Vector2(fx - w * 0.5, base), Vector2(fx, base - h * 0.62), Vector2(fx + w * 0.5, base)]),
			Color(1.0, 0.78, 0.25, 0.9 * strength))

func _zone_ice_wave(ctr: Vector2, phase: float, t: float, strength: float) -> void:
	for row in range(2):
		var pts := PackedVector2Array()
		for i in range(9):
			var k := float(i) / 8.0
			pts.append(ctr + Vector2((k - 0.5) * tile_size * 0.72,
				(float(row) - 0.5) * tile_size * 0.30 + sin(k * TAU * 1.5 + t * 2.6 + phase) * _px(3.0)))
		draw_polyline(pts, Color(0.45, 0.85, 1.0, 0.85 * strength), _px(2.6), true)
	for i in range(3):
		var sx := ctr.x + (float(i) - 1.0) * tile_size * 0.28
		var sh := tile_size * (0.30 if i == 1 else 0.20)
		var base := ctr.y + tile_size * 0.30
		draw_colored_polygon(PackedVector2Array([
			Vector2(sx - _px(6.0), base), Vector2(sx, base - sh), Vector2(sx + _px(6.0), base)]),
			Color(0.75, 0.95, 1.0, 0.75 * strength))

func _zone_swirl(ctr: Vector2, phase: float, t: float, ring: Color, strength: float) -> void:
	for arm in range(2):
		var pts := PackedVector2Array()
		for i in range(13):
			var k := float(i) / 12.0
			var ang := phase + t * 2.2 + float(arm) * PI + k * PI * 1.35
			pts.append(ctr + Vector2(cos(ang), sin(ang) * 0.72) * tile_size * (0.08 + 0.30 * k))
		draw_polyline(pts, Color(ring, 0.8 * strength), _px(2.6), true)

func _zone_arcs(ctr: Vector2, phase: float, t: float, ring: Color, strength: float) -> void:
	for i in range(3):
		var x0 := ctr.x + (float(i) - 1.0) * tile_size * 0.28
		var jitter := sin(t * 11.0 + phase + float(i) * 3.7) * _px(4.0)
		draw_polyline(PackedVector2Array([
			Vector2(x0 + _px(5.0), ctr.y - tile_size * 0.30),
			Vector2(x0 - _px(4.0) + jitter, ctr.y - tile_size * 0.08),
			Vector2(x0 + _px(4.0), ctr.y + tile_size * 0.04),
			Vector2(x0 - _px(5.0) - jitter, ctr.y + tile_size * 0.30)]),
			Color(ring, 0.9 * strength), _px(2.6), true)

func _zone_rocks(ctr: Vector2, phase: float, strength: float) -> void:
	for i in range(3):
		var rx := ctr.x + (float(i) - 1.0) * tile_size * 0.28
		var rh := tile_size * (0.30 if i == 1 else 0.20)
		var base := ctr.y + tile_size * 0.30
		var lean := sin(phase + float(i) * 2.0) * _px(3.0)
		draw_colored_polygon(PackedVector2Array([
			Vector2(rx - _px(9.0), base), Vector2(rx - _px(4.0), base - rh * 0.7),
			Vector2(rx + lean, base - rh), Vector2(rx + _px(8.0), base - rh * 0.45),
			Vector2(rx + _px(10.0), base)]), Color(0.62, 0.46, 0.30, 0.85 * strength))

func _zone_mist(ctr: Vector2, phase: float, t: float, strength: float) -> void:
	for i in range(4):
		var drift := sin(t * 1.4 + phase + float(i) * 1.7) * _px(5.0)
		var mp := ctr + Vector2((float(i % 2) - 0.5) * tile_size * 0.42 + drift,
			(float(i / 2) - 0.5) * tile_size * 0.34)
		draw_circle(mp, tile_size * 0.17, Color(0.92, 0.96, 1.0, 0.30 * strength))
		draw_circle(mp + Vector2(_px(6.0), -_px(4.0)), tile_size * 0.11, Color(1, 1, 1, 0.26 * strength))

func _zone_mud(ctr: Vector2, phase: float, t: float, strength: float) -> void:
	draw_colored_polygon(_ellipse_points(ctr + Vector2(0, tile_size * 0.08), tile_size * 0.38, tile_size * 0.26, 32),
		Color(0.36, 0.26, 0.15, 0.55 * strength))
	for i in range(3):
		var bp := ctr + Vector2((float(i) - 1.0) * tile_size * 0.24,
			sin(t * 2.0 + phase + float(i) * 2.2) * _px(3.0))
		draw_arc(bp, _px(5.0 + float(i)), 0, TAU, 18, Color(0.85, 0.70, 0.45, 0.8 * strength), _px(1.8))

func _zone_rays(ctr: Vector2, phase: float, t: float, strength: float) -> void:
	for i in range(4):
		var ang := phase * 0.1 + t * 0.8 + float(i) * PI * 0.5
		var dir := Vector2(cos(ang), sin(ang) * 0.75)
		draw_line(ctr + dir * tile_size * 0.10, ctr + dir * tile_size * 0.36,
			Color(1.0, 0.92, 0.55, 0.85 * strength), _px(2.6), true)
	draw_circle(ctr, _px(5.0), Color(1.0, 0.96, 0.70, 0.9 * strength))

## Aim tags (Chen 2026-12-26): small centered pill above the aimed
## tile naming the reaction / terrain-resonance bonus that casting (or
## moving) there will trigger. Clamped inside the board, drawn above
## marks and units but below banners; cleared with the marks, so moving
## the cursor away removes it the same frame.
func _draw_preview_labels(font: Font) -> void:
	for entry: Dictionary in preview_labels:
		var lines: Array = entry.get("lines", [])
		if lines.is_empty():
			continue
		var tile: Vector2i = entry.tile
		var fp: Vector2i = entry.get("size", Vector2i.ONE)
		var fs := maxi(12, int(round(_px(15.0))))
		var text_w := 0.0
		for line: Variant in lines:
			text_w = maxf(text_w, font.get_string_size(str(line), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		var pad := Vector2(_px(9.0), _px(5.0))
		var line_h := float(fs) + _px(3.0)
		var box := Vector2(text_w + pad.x * 2.0, line_h * float(lines.size()) + pad.y * 2.0 - _px(3.0))
		var center_x := GRID_ORIGIN.x + (float(tile.x) + float(fp.x) * 0.5) * tile_size
		var top_y := GRID_ORIGIN.y + float(tile.y) * tile_size
		var pos := Vector2(clampf(center_x - box.x * 0.5, 2.0, maxf(2.0, size.x - box.x - 2.0)),
			clampf(top_y - box.y - _px(4.0), 2.0, maxf(2.0, size.y - box.y - 2.0)))
		var col: Color = entry.get("color", UiKit.GOLD)
		var rect := Rect2(pos, box)
		draw_rect(rect, Color(0.02, 0.03, 0.07, 0.88))
		draw_rect(rect, Color(col, 0.95), false, 1.6)
		for i in range(lines.size()):
			var txt := str(lines[i])
			var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var origin := Vector2(pos.x + (box.x - tw) * 0.5, pos.y + pad.y + float(fs) + line_h * float(i) - _px(2.0))
			draw_string(font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, 1.0))

## Full-screen ambience: a whisper of stage-theme wash over terrain
## and sprites (kills the sticker look) plus vignette edge bands.
## Alphas stay tiny so range colours (orange/red/blue/magenta) and
## tile reading are untouched; preview labels draw after this.
func _draw_ambience() -> void:
	var board := Rect2(GRID_ORIGIN, Vector2(state.cols * tile_size, state.rows.size() * tile_size))
	var theme := ambience_color(state.rows)
	draw_rect(board, Color(theme, 0.045))
	var band := tile_size * 1.6
	var strips := 6
	for i in range(strips):
		var t := float(i) / float(strips)
		var a := 0.15 * (1.0 - t) * (1.0 - t)
		var w := band / float(strips)
		var col := Color(0.01, 0.02, 0.05, a)
		draw_rect(Rect2(board.position + Vector2(i * w, 0), Vector2(w, board.size.y)), col)
		draw_rect(Rect2(Vector2(board.end.x - (i + 1) * w, board.position.y), Vector2(w, board.size.y)), col)
		draw_rect(Rect2(board.position + Vector2(0, i * w), Vector2(board.size.x, w)), col)
		draw_rect(Rect2(Vector2(board.position.x, board.end.y - (i + 1) * w), Vector2(board.size.x, w)), col)
	# Theme-tinted top glow, like light spilling over the far edge.
	draw_rect(Rect2(board.position, Vector2(board.size.x, band * 0.7)), Color(theme, 0.05))

## Flowing dashed boundary for range regions: only exposed edges of
## the region are stroked (interior grid stays clean), dashes flow
## along the edge and breathe. Reduced motion: static dashes.
func _draw_dashed_boundary(cells: Dictionary, region: Dictionary) -> void:
	var flow := 0.0 if reduced() else fmod(_time * 26.0, 17.0)
	var breathe := 1.0 if reduced() else 0.78 + 0.22 * sin(_time * 4.0)
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	for p: Vector2i in cells:
		var col: Color = cells[p]
		col.a *= breathe
		var r := Rect2(GRID_ORIGIN + Vector2(p) * tile_size + Vector2(2, 2), Vector2(tile_size, tile_size) - Vector2(4, 4))
		var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for d in range(4):
			if region.has(p + dirs[d]):
				continue
			var a: Vector2 = corners[d]
			var b: Vector2 = corners[(d + 1) % 4]
			var length := a.distance_to(b)
			var pos := -flow
			while pos < length:
				var s0 := clampf(pos, 0.0, length)
				var s1 := clampf(pos + 10.0, 0.0, length)
				if s1 > s0:
					draw_line(a.lerp(b, s0 / length), a.lerp(b, s1 / length), col, 3.0, true)
				pos += 17.0

func _draw_marks() -> void:
	for p0: Vector2i in underlay_fills:
		draw_colored_polygon(cell_polygon(p0, 1.0), underlay_fills[p0])
	_draw_dashed_boundary(underlay_outlines, underlay_fills)
	for p: Vector2i in fills:
		var c: Color = fills[p]
		draw_colored_polygon(cell_polygon(p, 1.0), c)
	for b: Dictionary in block_outlines:
		var ba: Vector2i = b.anchor
		var bs: Vector2i = b.size
		var br := Rect2(GRID_ORIGIN + Vector2(ba) * tile_size + Vector2(2, 2),
			Vector2(bs) * tile_size - Vector2(4, 4))
		draw_rect(br, b.color, false, float(b.width), true)
	_draw_dashed_boundary(outlines, outlines)
	if state.in_bounds(hover):
		draw_polyline(cell_polygon(hover, 1.0), Color(1, 1, 1, 0.8), 2.0, true)

func _unit_order(a: BattleUnit, b: BattleUnit) -> bool:
	return a.pos.y < b.pos.y

func _draw_units(font: Font) -> void:
	var list: Array = state.units.duplicate()
	list.sort_custom(_unit_order)
	for u: BattleUnit in list:
		if u.alive and _time >= float(_hidden_until.get(u.uid, 0.0)):
			_draw_unit(u, font)

func _unit_pos(u: BattleUnit) -> Vector2:
	var v := _vis(u)
	var p: Vector2 = v.p
	if float(v.lunge_t) > 0.0:
		var k := sin(PI * (1.0 - float(v.lunge_t) / maxf(0.01, float(v.get("lunge_dur", 0.28)) / speed())))
		p += (v.lunge as Vector2) * k
	return p

func _draw_argus_badge(c: Vector2, art_size: float, mod: Color) -> void:
	var t := ArgusEmblem.tex()
	if t == null:
		return
	var bs := clampf(art_size * 0.30, 13.0, 36.0)
	var ctr := c + Vector2(art_size * 0.36, art_size * 0.36)
	draw_circle(ctr, bs * 0.5, Color(0.02, 0.03, 0.07, 0.82 * mod.a))
	draw_arc(ctr, bs * 0.48, 0, TAU, 28, Color(UiKit.ORANGE_HI, 0.9 * mod.a), 1.4)
	draw_texture_rect(t, Rect2(ctr - Vector2.ONE * bs * 0.36, Vector2.ONE * bs * 0.72), false, Color(1, 1, 1, mod.a))

func _draw_sprite(id_tex: String, c: Vector2, size: float, mod: Color) -> void:
	var t := UiKit.sprite_tex(id_tex)
	if t != null:
		draw_texture_rect(t, Rect2(c - Vector2(size, size) * 0.5, Vector2(size, size)), false, mod)

func _draw_unit(u: BattleUnit, font: Font) -> void:
	var v := _vis(u)
	var anchor_c := _unit_pos(u)
	var footprint_offset := Vector2((u.footprint.x - 1) * tile_size * 0.5, (u.footprint.y - 1) * tile_size * 0.5)
	var c := anchor_c + footprint_offset  # center of the occupied footprint
	var dim := u.side == "player" and u.acted and state.phase == "player"
	var mod := Color(0.55, 0.55, 0.6, 1.0) if dim else Color.WHITE
	mod = mod * u.tint if u.boss else mod
	if float(v.flash) > 0.0:
		mod = mod.lerp(Color(2, 2, 2, 1), 0.7)
	var pop := 1.0 + 0.25 * float(v.pop) / 0.4
	var settle_scale := 1.0
	if float(v.get("settle_t", 0.0)) > 0.0 and float(v.get("settle_dur", 0.0)) > 0.0:
		settle_scale = fusion_settle_scale(1.0 - float(v.settle_t) / float(v.settle_dur), int(v.get("settle_tier", 0)), reduced())
	var fused := u.is_fused()
	# Size tiers: art is a fixed multiple of one tile (see TIER_ART_SCALE),
	# centered on the footprint center. Tier 2 deliberately overflows its
	# single cell; tier 3/4 colossi and 2x2 bosses fill their 2x2 body.
	var art_sz := unit_art_size(u.fusion_tier, tile_size, u.boss, u.footprint) * settle_scale
	var half_w := u.footprint.x * tile_size * 0.5
	var half_h := u.footprint.y * tile_size * 0.5
	# No solid platform/base under units: a soft elliptical ground shadow
	# hugging the tile surface plus a thin faction ring (bright cyan for
	# the player, vivid red for enemies). Shadow and ring scale with the
	# art/footprint. Flying units separate from their shadow: the sprite
	# lifts (10px, 20px over raised terrain, eased in _process) with a
	# gentle hover bob, while the shadow stays on the ground, shrinking
	# to ~0.8x and fading over raised terrain.
	var ground_c := c + Vector2(0, half_h * 0.68)
	var shadow_k := float(v.get("shadow_k", 1.0)) if u.flying else 1.0
	var shadow_alpha := 1.0
	if u.flying:
		shadow_alpha = lerpf(flight_shadow_alpha("mountain"), 1.0, clampf((shadow_k - 0.8) / 0.2, 0.0, 1.0))
	var shadow_rx := art_sz * 0.44 * shadow_k
	var shadow_ry := art_sz * 0.155 * shadow_k
	for layer in range(3):
		var grow := 1.0 + float(layer) * 0.16
		draw_colored_polygon(_ellipse_points(ground_c, shadow_rx * grow, shadow_ry * grow),
			Color(0.18, 0.15, 0.09, (0.26 - float(layer) * 0.08) * shadow_alpha))
	var ring_col := PLAYER_RING if u.side == "player" else ENEMY_RING
	var ring_pts := _ellipse_points(ground_c, shadow_rx * 1.04, shadow_ry * 1.30)
	ring_pts.append(ring_pts[0])
	draw_polyline(ring_pts, Color(ring_col, 0.85), _px(2.0), true)
	var mech_c := c
	if not u.flying and not u.structure and anchor_c.distance_to(center_of(u.pos)) < 1.5:
		var breath := idle_breath(_time, u.uid, reduced())
		mech_c.y += _px(breath.x)
		art_sz *= breath.y
	if u.flying:
		var lift := float(v.get("lift", FLIGHT_LIFT_PX))
		var bob := hover_bob_px(_time, float(u.uid) * 1.37, reduced())
		mech_c.y -= _px(lift + bob)
	if fused:
		var pulse := 0.5 + 0.5 * sin(_time * 4.0)
		draw_circle(mech_c, art_sz * (0.50 + 0.03 * pulse), Color(UiKit.ORANGE, 0.07))
		draw_arc(mech_c, art_sz * (0.50 + 0.03 * pulse), 0, TAU, 48, Color(UiKit.ORANGE_HI, 0.45), _px(2.0))
	if u.has_status("awake"):
		draw_circle(mech_c, art_sz * 0.62, Color(UiKit.GOLD, 0.2 + 0.1 * sin(_time * 5.0)))
	if u.uid == selected_uid:
		var s := 0.5 + 0.5 * sin(_time * 6.0)
		for cell: Vector2i in state.occupied_cells(u):
			draw_polyline(cell_polygon(cell, 1.0), Color(UiKit.ORANGE_HI, 0.55 + 0.4 * s), 3.0, true)
	# sprites
	var reveal: Dictionary = fusion_reveals.get(u.uid, {})
	if fused and not reveal.is_empty():
		_draw_fusion_transform(u, mech_c, art_sz, mod, reveal)
	elif u.structure:
		# Supply station: programmatic facility (platform, crates,
		# pulsing core) so it reads as a raid target, not a mech.
		var sz2 := art_sz * pop
		var base := Rect2(mech_c + Vector2(-sz2 * 0.42, sz2 * 0.18), Vector2(sz2 * 0.84, sz2 * 0.2))
		draw_rect(base, Color(0.16, 0.18, 0.24, 0.95))
		draw_rect(base, Color(UiKit.ORANGE, 0.8), false, _px(1.6))
		draw_rect(Rect2(mech_c + Vector2(-sz2 * 0.34, -sz2 * 0.05), Vector2(sz2 * 0.3, sz2 * 0.26)), Color(0.24, 0.27, 0.34, 0.98))
		draw_rect(Rect2(mech_c + Vector2(sz2 * 0.06, -sz2 * 0.05), Vector2(sz2 * 0.3, sz2 * 0.26)), Color(0.2, 0.23, 0.3, 0.98))
		var pulse2 := 0.5 + 0.5 * sin(_time * 4.5) if not reduced() else 0.7
		draw_circle(mech_c + Vector2(0, -sz2 * 0.22), sz2 * (0.13 + 0.02 * pulse2), Color(1.0, 0.62, 0.2, 0.55 + 0.4 * pulse2))
		draw_arc(mech_c + Vector2(0, -sz2 * 0.22), sz2 * 0.19, 0, TAU, 28, Color(UiKit.ORANGE_HI, 0.9), _px(2.0))
		draw_line(mech_c + Vector2(0, -sz2 * 0.41), mech_c + Vector2(0, -sz2 * 0.55), Color(0.8, 0.85, 0.95, 0.9), _px(1.6))
		_draw_argus_badge(mech_c, sz2, mod)
	else:
		var sz := art_sz * pop
		_draw_fusion_unit(u, mech_c, sz, mod, {}) if fused else _draw_sprite(u.tex, mech_c, sz, mod)
		_draw_argus_badge(mech_c, sz, mod)
	# hp bar: rides above the portrait at every tier (tier 2+ included);
	# a 2x2 body gets a 1.6-tile-wide bar above its art.
	var bw := hp_bar_width(tile_size, u.footprint)
	var bh := _px(7.0)
	var bp := Vector2(mech_c.x - bw / 2.0, mech_c.y - hp_bar_y_offset(u.fusion_tier, tile_size, u.boss, u.footprint) * settle_scale)
	draw_rect(Rect2(bp, Vector2(bw, bh)), Color(0.02, 0.04, 0.08, 0.9))
	var frac := u.hp_ratio()
	var hc := PLAYER_HP_COLOR if u.side == "player" else ENEMY_HP_COLOR
	draw_rect(Rect2(bp + Vector2(_px(1.0), _px(1.0)), Vector2((bw - _px(2.0)) * frac, _px(5.0))), hc)
	draw_rect(Rect2(bp, Vector2(bw, bh)), Color(0, 0, 0, 0.9), false, _px(1.0))
	# element badge at the footprint's bottom-left corner
	var et := UiKit.element_tex(u.element)
	if et != null:
		draw_texture_rect(et, Rect2(Vector2(c.x - half_w + 3, c.y + half_h - 19), Vector2(16, 16)), false)
	# fusion timer badge: above the hp bar so tier 2+ art never covers it.
	# On the final turn it flashes with a warning mark above the unit --
	# red when the surrounding terrain makes splitting dangerous.
	if fused and u.side == "player":
		var last_turn := u.fuse_turns == 1
		var danger := last_turn and state.fusion_split_danger(u)
		var blink := 0.55 + 0.45 * sin(_time * 7.0) if last_turn and not reduced() else 1.0
		var br := Rect2(Vector2(bp.x + bw - 20, bp.y - 18), Vector2(20, 16))
		draw_rect(br, Color(UiKit.BAD if danger else UiKit.ORANGE, 0.95 * blink))
		draw_string(font, br.position + Vector2(0, 13), UiKit.T("fx.fuse_count", {"count": u.fuse_turns}), HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 11, Color.WHITE)
		if last_turn:
			var wc := Vector2(mech_c.x, bp.y - 30)
			var wcol := Color(UiKit.BAD if danger else UiKit.ORANGE_HI, blink)
			draw_colored_polygon(PackedVector2Array([wc + Vector2(0, -11), wc + Vector2(11, 8), wc + Vector2(-11, 8)]), wcol)
			draw_string(font, wc + Vector2(-11, 7), "!", HORIZONTAL_ALIGNMENT_CENTER, 22, 15, Color.WHITE)
	# status chips along the footprint's bottom-right corner
	var sx := c.x + half_w - 12.0
	var sy := c.y + half_h - 14.0
	for k: String in u.status:
		var good := GameData.STATUS_GOOD.has(k)
		var rc := Rect2(Vector2(sx, sy), Vector2(11, 12))
		draw_rect(rc, Color(0.1, 0.4, 0.2, 0.95) if good else Color(0.45, 0.1, 0.25, 0.95))
		draw_string(font, rc.position + Vector2(0, 10), GameData.status_short(str(k)), HORIZONTAL_ALIGNMENT_CENTER, 11, 10, Color.WHITE)
		sx -= 12.0
	if u.fusing_with != 0:
		var a := 0.6 + 0.4 * sin(_time * 8.0)
		draw_string(font, Vector2(c.x - half_w - 8, bp.y - 4), I18n.t("合體中!"), HORIZONTAL_ALIGNMENT_CENTER, half_w * 2.0 + 16, 13, Color(1.0, 0.4, 0.45, a))
		var partner := state.get_unit(u.fusing_with)
		if partner != null:
			var pc := center_of(partner.pos) + Vector2((partner.footprint.x - 1) * tile_size * 0.5, (partner.footprint.y - 1) * tile_size * 0.5)
			draw_line(c, pc, Color(1.0, 0.4, 0.45, a), 3.0)
	if u.boss:
		draw_string(font, Vector2(c.x - half_w - 8, bp.y - 4), I18n.t("首領"), HORIZONTAL_ALIGNMENT_CENTER, half_w * 2.0 + 16, 12, Color(1, 0.85, 0.3))

func _draw_ghosts() -> void:
	for g: Dictionary in ghosts:
		# t<0: strike still travelling, unit stands at full opacity.
		var k := clampf(float(g.t) / float(g.dur), 0.0, 1.0)
		var a := 1.0 - k
		var sz := unit_art_size(int(g.get("fusion_tier", 1)), tile_size, bool(g.get("boss", false)), g.get("footprint", Vector2i.ONE)) * (1.0 + 0.3 * k)
		var mod := Color(1, 1, 1, a)
		var tint: Color = g.tint
		mod = Color(mod.r * tint.r, mod.g * tint.g, mod.b * tint.b, a)
		if str(g.get("art", "")) != "":
			var art_tex := UiKit.fusion_tex(str(g.art))
			if art_tex != null:
				draw_texture_rect(art_tex, Rect2(g.pos - Vector2.ONE * sz * 0.5, Vector2.ONE * sz), false, mod)
		else:
			_draw_sprite(str(g.tex), g.pos, sz, mod)

func _draw_fusion_unit(u: BattleUnit, c: Vector2, sz: float, mod: Color, reveal: Dictionary) -> void:
	var art := u.fusion_art if u.fusion_art != "" else str(reveal.get("tex", ""))
	var alpha := 1.0
	if not reveal.is_empty():
		alpha = smoothstep(0.58, 0.82, clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0))
	var m := Color(mod.r, mod.g, mod.b, mod.a * alpha)
	if art != "" and art != "fusion_emblem":
		var tex := UiKit.fusion_tex(art)
		if tex != null:
			draw_texture_rect(tex, Rect2(c - Vector2.ONE * sz * 0.5, Vector2.ONE * sz), false, m)
			return
	# No dedicated portrait for this combination: draw the transformed unit as
	# a composite — lead body enlarged at center, partner bodies fused onto
	# its flanks, gold energy ring and the fusion emblem above.
	var n := u.parts.size()
	for i in range(n):
		var part: BattleUnit = u.parts[i]
		if i == 0:
			continue
		var side := -1.0 if i % 2 == 1 else 1.0
		var off := Vector2(side * sz * 0.34, sz * (0.10 + 0.16 * float(i - 1)))
		_draw_sprite(part.tex, c + off, sz * 0.62, Color(m.r, m.g, m.b, m.a * 0.92))
	_draw_sprite(u.tex, c, sz, m)
	# Each dedicated form has its own energy-ring color and style.
	var ring_col := Color(u.fusion_color, 0.85 * alpha)
	match u.fusion_ring:
		"spiked":
			draw_arc(c, sz * 0.54, 0, TAU, 48, ring_col, _px(2.5))
			for i in range(8):
				var a := TAU * float(i) / 8.0 + _time * 0.8
				draw_line(c + Vector2(cos(a), sin(a)) * sz * 0.54, c + Vector2(cos(a), sin(a)) * sz * 0.66, ring_col, _px(2.5))
		"orbit":
			draw_arc(c, sz * 0.52, 0, TAU, 48, Color(ring_col, 0.45 * alpha), _px(1.8))
			for i in range(3):
				var a := TAU * float(i) / 3.0 + _time * 1.6
				draw_circle(c + Vector2(cos(a), sin(a) * 0.82) * sz * 0.58, _px(4.0), ring_col)
		"wave":
			for i in range(3):
				var a0 := TAU * float(i) / 3.0 + _time * 0.6
				draw_arc(c, sz * 0.56, a0, a0 + TAU * 0.22, 20, ring_col, _px(3.0))
		_:
			draw_arc(c, sz * 0.56, 0, TAU, 48, ring_col, _px(2.5))
			draw_arc(c, sz * 0.47, 0, TAU, 48, Color(ring_col, 0.5 * alpha), _px(1.8))
	if u.fusion_emblem != "":
		var ec := c + Vector2(0, -sz * 0.62)
		draw_circle(ec, sz * 0.17, Color(0.04, 0.07, 0.14, 0.9 * alpha))
		draw_arc(ec, sz * 0.17, 0, TAU, 28, ring_col, _px(2.0))
		draw_string(get_theme_default_font(), ec + Vector2(-sz * 0.17, sz * 0.085), u.fusion_emblem, HORIZONTAL_ALIGNMENT_CENTER, sz * 0.34, int(sz * 0.24), Color(u.fusion_color, alpha))
	else:
		var emblem := UiKit.tex("res://assets/ai/fusion_emblem.png")
		if emblem != null:
			var es := sz * 0.34
			draw_texture_rect(emblem, Rect2(c + Vector2(-es * 0.5, -sz * 0.72), Vector2.ONE * es), false, m)

func _draw_fusion_transform(u: BattleUnit, c: Vector2, sz: float, mod: Color, reveal: Dictionary) -> void:
	## Staged transformation: partners leap in, energy pillar and converging
	## charge, white flash, then the new unit bursts out with a shockwave
	## while the camera settles back to normal. Tier 3 lands like a falling
	## colossus (cracks, dust, roar); tier 4 runs this only as the gather
	## beat underneath its full-page cut-in.
	var k := clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0)
	var parts: Array = reveal.get("parts", [])
	var tier := int(reveal.get("tier", 2))
	var style := fusion_fx_style(tier)
	var col: Color = reveal.get("color", UiKit.GOLD)
	var accent: Color = reveal.get("accent", UiKit.GOLD)
	# energy pillar (pair keeps the classic gold/cyan; colossus and apex
	# burn in element color, red for the enemy, and far wider)
	var pillar_a := smoothstep(0.28, 0.48, k) * (1.0 - smoothstep(0.74, 0.96, k))
	if pillar_a > 0.01:
		var pw := _px(34.0) * fusion_pillar_scale(tier) * (1.0 - 0.45 * k)
		var top := c.y - _px(190.0) * fusion_anim_scale(tier)
		var bottom := c.y + _px(34.0)
		if style == "pair":
			draw_rect(Rect2(c.x - pw, top, pw * 2.0, bottom - top), Color(1.0, 0.82, 0.35, 0.20 * pillar_a))
			draw_rect(Rect2(c.x - pw * 0.55, top, pw * 1.1, bottom - top), Color(0.72, 0.96, 1.0, 0.34 * pillar_a))
		else:
			draw_rect(Rect2(c.x - pw, top, pw * 2.0, bottom - top), Color(col, 0.22 * pillar_a))
			draw_rect(Rect2(c.x - pw * 0.55, top, pw * 1.1, bottom - top), Color(accent.lerp(Color.WHITE, 0.35), 0.36 * pillar_a))
		draw_rect(Rect2(c.x - pw * 0.22, top, pw * 0.44, bottom - top), Color(1, 1, 1, 0.55 * pillar_a))
	# converging charge dots
	if k < 0.62:
		var conv := smoothstep(0.0, 0.58, k)
		var dot_n := int(round(24.0 * fusion_anim_scale(tier)))
		for i in range(dot_n):
			var ang := TAU * float(i) / float(dot_n) + _time * 3.0
			var r := _px(96.0) * fusion_anim_scale(tier) * (1.0 - conv) + _px(8.0)
			var dot_col := Color("ffd24a") if i % 2 == 0 else Color("9ff3ff")
			draw_circle(c + Vector2(cos(ang), sin(ang) * 0.72) * r, _px(2.6), Color(dot_col, 0.9 * (1.0 - k)))
	# source units fly/slide into the lead position, then dissolve
	var fly := smoothstep(0.0, 0.46, k)
	var part_alpha := 1.0 - smoothstep(0.44, 0.62, k)
	if part_alpha > 0.01:
		for part_data: Dictionary in parts:
			var from := center_of(part_data.pos) + Vector2(0, -_px(9.0))
			var p := from.lerp(c, fly)
			p.y -= sin(PI * fly) * _px(26.0)
			var psz := unit_art_size(1, tile_size) * (1.0 - 0.18 * fly)
			_draw_sprite(str(part_data.tex), p, psz, Color(mod.r, mod.g, mod.b, mod.a * part_alpha))
	# white flash at the moment of overlap
	var flash := smoothstep(0.56, 0.64, k) * (1.0 - smoothstep(0.64, 0.86, k))
	if flash > 0.01:
		draw_rect(Rect2(Vector2(-size.x, -size.y), size * 3.0), Color(1, 1, 1, 0.62 * flash))
	# shockwave + the new unit bursts out
	if k > 0.60:
		var wk := clampf((k - 0.60) / 0.40, 0.0, 1.0)
		var wave_a := accent if style != "pair" else UiKit.GOLD
		var wave_b := col.lerp(Color.WHITE, 0.4) if style != "pair" else Color(0.72, 0.96, 1.0)
		draw_arc(c, _px(30.0 + 110.0 * wk) * fusion_anim_scale(tier), 0, TAU, 56, Color(wave_a, 0.9 * (1.0 - wk)), _px(4.0 * (1.0 - wk) + 1.0))
		draw_arc(c, _px(18.0 + 76.0 * wk) * fusion_anim_scale(tier), 0, TAU, 48, Color(wave_b, 0.8 * (1.0 - wk)), _px(3.0))
		if style == "colossus" and not reduced():
			_draw_colossus_ground(c, sz, wk, col)
		var pop_scale := fusion_landing_scale(wk, tier)
		# Colossus presses down from above: oversize rides high, the squash
		# sits low, the bounce lifts it back to the resting center.
		var y_off := -(pop_scale - 1.0) * sz * 0.16 if style == "colossus" else 0.0
		_draw_fusion_unit(u, c + Vector2(0, y_off), sz * pop_scale * fusion_anim_scale(tier), mod, reveal)
		if style == "colossus" and not reduced():
			_draw_colossus_roar(c, sz, wk, col, accent)

func _draw_colossus_ground(c: Vector2, sz: float, wk: float, col: Color) -> void:
	## The earth answers the landing: radial cracks split outward from the
	## footprint while dust shockwave ellipses roll across the ground.
	var ground := c + Vector2(0, sz * 0.40)
	# dust shockwave rings, staggered so the wave reads as rolling outward
	for i in range(3):
		var rk := clampf(wk * 1.25 - float(i) * 0.16, 0.0, 1.0)
		if rk <= 0.0:
			continue
		var rx := sz * (0.30 + 0.88 * rk)
		var pts := _ellipse_points(ground, rx, rx * 0.30, 48)
		pts.append(pts[0])
		draw_polyline(pts, Color(0.72, 0.58, 0.40, 0.68 * (1.0 - rk)), _px(5.0 - float(i) * 1.2), true)
		for j in range(10):
			var ang := TAU * float(j) / 10.0 + float(i) * 0.31
			var puff := ground + Vector2(cos(ang) * rx, sin(ang) * rx * 0.30)
			draw_circle(puff, sz * (0.05 + 0.07 * rk), Color(0.78, 0.64, 0.45, 0.24 * (1.0 - rk)))
	# radial ground cracks: deterministic jagged spokes, element glow under
	# a dark split, growing with the impact and fading as the dust settles
	var crack_k := smoothstep(0.05, 0.55, wk)
	var crack_a := 0.92 * (1.0 - smoothstep(0.78, 1.0, wk))
	if crack_k > 0.01 and crack_a > 0.01:
		for i in range(11):
			var ang2 := TAU * float(i) / 11.0 + 0.37 * sin(float(i) * 12.9898)
			var dir := Vector2(cos(ang2), sin(ang2) * 0.42)
			var perp := Vector2(-dir.y, dir.x)
			var pts2 := PackedVector2Array([ground])
			for s in range(1, 5):
				var r := sz * (0.16 + 0.17 * float(s)) * crack_k
				var jitter := sin(float(i) * 7.3 + float(s) * 3.1) * sz * 0.035
				pts2.append(ground + dir * r + perp * jitter)
			draw_polyline(pts2, Color(col, 0.45 * crack_a), _px(4.5), true)
			draw_polyline(pts2, Color(0.16, 0.10, 0.06, crack_a), _px(2.2), true)

func _draw_colossus_roar(c: Vector2, sz: float, wk: float, col: Color, accent: Color) -> void:
	## Concentric roar arcs rolling off the colossus as it lands.
	var head := c + Vector2(0, -sz * 0.10)
	for i in range(3):
		var rk := clampf(wk * 1.35 - float(i) * 0.20, 0.0, 1.0)
		if rk <= 0.0:
			continue
		var r := sz * (0.44 + 0.42 * rk)
		var arc_col := accent if i % 2 == 0 else col
		draw_arc(head, r, -PI * 0.96, -PI * 0.04, 44, Color(arc_col, 0.75 * (1.0 - rk)), _px(3.6))
		draw_arc(head, r, PI * 0.10, PI * 0.42, 20, Color(arc_col, 0.45 * (1.0 - rk)), _px(2.6))
		draw_arc(head, r, PI * 0.58, PI * 0.90, 20, Color(arc_col, 0.45 * (1.0 - rk)), _px(2.6))

func _draw_fusion_parts(u: BattleUnit, c: Vector2, part_size: float, mod: Color, reveal: Dictionary) -> void:
	var k := clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0)
	var converge := smoothstep(0.0, 0.58, k)
	var part_alpha := 1.0 - smoothstep(0.35, 0.72, k)
	var flash := smoothstep(0.66, 0.82, k) * (1.0 - smoothstep(0.82, 1.0, k))
	var n := u.parts.size()
	var offsets: Array = []
	match n:
		2:
			offsets = [Vector2(-18, 6), Vector2(18, -6)]
		3:
			offsets = [Vector2(-18, 8), Vector2(18, 8), Vector2(0, -16)]
		_:
			offsets = [Vector2(-18, -10), Vector2(18, -10), Vector2(-18, 16), Vector2(18, 16)]
	for i in range(n):
		var part: BattleUnit = u.parts[i]
		var part_offset: Vector2 = offsets[i]
		var alpha_mod := Color(mod.r, mod.g, mod.b, mod.a * part_alpha)
		_draw_sprite(part.tex, c + Vector2(_px(part_offset.x * (1.0 - converge)), _px(part_offset.y * (1.0 - converge))), part_size * (1.0 - 0.12 * converge), alpha_mod)
	var art := str(reveal.get("tex", ""))
	var tex := UiKit.fusion_tex(art) if art != "" else null
	if tex != null and k > 0.56:
		var art_k := smoothstep(0.56, 0.88, k)
		var art_size := _px(92.0) * (0.72 + 0.28 * art_k)
		var art_mod := Color(1.0, 1.0, 1.0, art_k)
		draw_texture_rect(tex, Rect2(c - Vector2.ONE * art_size * 0.5, Vector2.ONE * art_size), false, art_mod)
	if flash > 0.0:
		draw_circle(c, _px(56.0 + 26.0 * flash), Color(1.0, 0.95, 0.78, 0.32 * flash))
	draw_arc(c, _px(48.0 + 22.0 * k), -PI * 0.85, PI * 0.55, 40, Color(UiKit.ORANGE_HI, 0.95 * (1.0 - k)), _px(3.0))

func _draw_fx(font: Font) -> void:
	if not _special_fx.is_empty():
		_draw_special_fx(font)
	for e: Dictionary in fx:
		if float(e.t) < 0.0 or str(e.kind) == "ult_banner":
			continue
		var k: float = clampf(float(e.t) / float(e.dur), 0.0, 1.0)
		match str(e.kind):
			"ring":
				var col: Color = e.color
				var r: float = float(e.radius) * (0.2 + 0.8 * k)
				draw_arc(e.pos, r, 0, TAU, 48, Color(col, 1.0 - k), 4.0 * (1.0 - k) + 1.0)
				draw_circle(e.pos, r * 0.6, Color(col, 0.18 * (1.0 - k)))
			"burst":
				var col2: Color = e.color
				var n := int(e.count)
				for i in range(n):
					var ang := TAU * float(i) / float(maxi(1, n)) + float(i) * 0.7
					var d := 10.0 + 42.0 * k * (0.6 + 0.4 * sin(float(i) * 2.3))
					var p1: Vector2 = e.pos + Vector2(cos(ang), sin(ang)) * d
					var p2: Vector2 = e.pos + Vector2(cos(ang), sin(ang)) * (d + 8.0 * (1.0 - k))
					draw_line(p1, p2, Color(col2, 1.0 - k), 2.5)
			"beam":
				var col3: Color = e.color
				var w: float = float(e.get("width", 6.0))
				var head: Vector2 = (e.a as Vector2).lerp(e.b, minf(1.0, k * 2.0))
				var tail: Vector2 = (e.a as Vector2).lerp(e.b, maxf(0.0, k * 2.0 - 0.5))
				draw_line(tail, head, Color(col3, 0.35 * (1.0 - k)), w * 2.5)
				draw_line(tail, head, Color(col3, 1.0 - k * 0.5), w)
				draw_circle(head, w * 1.3, Color(1, 1, 1, 1.0 - k))
			"strike":
				_draw_strike(e, k)
			"shape_fx":
				_draw_shape_fx(e, k)
			"text":
				var pos: Vector2 = e.pos + Vector2(0, -26.0 * k)
				var col4: Color = e.color
				var fs := int(e.size)
				var txt := str(e.text)
				var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var origin := Vector2(clampf(pos.x - tw / 2.0, 4.0, size.x - tw - 4.0), clampf(pos.y, 20.0, size.y - 6.0))
				var alpha := 1.0 if k < 0.7 else 1.0 - (k - 0.7) / 0.3
				if bool(e.get("subtitle", false)):
					# Wider/taller subtitle band behind the skill name.
					var band := Rect2(origin + Vector2(-20, -fs - 12), Vector2(tw + 40, fs + 26))
					draw_rect(band, Color(0.02, 0.03, 0.07, 0.72 * alpha))
					draw_rect(band, Color(col4, 0.55 * alpha), false, 1.5)
				draw_string_outline(font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, alpha * 0.9))
				draw_string(font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col4, alpha))

func _strike_alpha(k: float) -> float:
	return smoothstep(0.0, 0.12, k) * (1.0 - smoothstep(0.62, 1.0, k))

func _draw_strike(e: Dictionary, k: float) -> void:
	## One procedural strike effect at the target tile, styled by move type.
	## Reveal in the first ~45%, then fade; grand (ultimate) versions scale up.
	var a: Vector2 = e.a
	var b: Vector2 = e.b
	var col: Color = e.color
	var grand := bool(e.get("grand", false))
	var sc := 1.45 if grand else 1.0
	var alpha := _strike_alpha(k)
	if alpha <= 0.01:
		return
	var reveal := clampf(k / 0.45, 0.0, 1.0)
	var glow := Color(col, 0.38 * alpha)
	var core := Color(col.lerp(Color.WHITE, 0.55), alpha)
	match str(e.style):
		"claw":
			# Three parallel claw marks slashing upper-right -> lower-left.
			var dir := Vector2(-1, 1).normalized()
			var perp := Vector2(1, 1).normalized()
			for i in range(-1, 2):
				var off := perp * float(i) * _px(13.0) * sc
				var start := b - dir * _px(30.0) * sc + off
				var end := start + dir * _px(60.0) * sc * reveal
				draw_line(start, end, glow, _px(8.0) * sc)
				draw_line(start, end, core, _px(3.0) * sc)
				draw_circle(end, _px(3.2) * sc, Color(1, 1, 1, alpha))
		"slash":
			# Two curved blade arcs crossing the target.
			for i in range(2):
				var flip := 1.0 if i == 0 else -1.0
				var pts := PackedVector2Array()
				var steps := 14
				for j in range(steps + 1):
					var t := float(j) / float(steps) * reveal
					var x := lerpf(_px(34.0), -_px(34.0), t) * sc
					var y := (lerpf(-_px(30.0), _px(30.0), t) + sin(PI * t) * _px(14.0) * flip) * sc
					pts.append(b + Vector2(x, y + float(i) * _px(9.0) * sc))
				if pts.size() > 1:
					draw_polyline(pts, glow, _px(9.0) * sc)
					draw_polyline(pts, core, _px(3.4) * sc)
		"peck":
			# A big bright point bursts on the target with radial sparks.
			var r := _px(lerpf(4.0, 17.0, reveal)) * sc * (1.0 - 0.35 * smoothstep(0.6, 1.0, k))
			draw_circle(b, r * 1.9, Color(col, 0.30 * alpha))
			draw_circle(b, r, Color(1, 1, 1, alpha))
			draw_arc(b, r * 1.55, 0, TAU, 36, Color(col, alpha), _px(2.6) * sc)
			for i in range(8):
				var ang := TAU * float(i) / 8.0 + 0.4
				var d0 := r * 1.7
				var d1 := d0 + _px(13.0) * sc * reveal
				draw_line(b + Vector2(cos(ang), sin(ang)) * d0, b + Vector2(cos(ang), sin(ang)) * d1, core, _px(2.4) * sc)
		"dive":
			# Diagonal streak from upper right spearing into a bright point.
			var from := b + Vector2(_px(52.0), -_px(64.0)) * sc
			var head := from.lerp(b, reveal)
			draw_line(from, head, glow, _px(10.0) * sc)
			draw_line(from, head, core, _px(3.6) * sc)
			if reveal > 0.75:
				var r2 := _px(15.0) * sc * (reveal - 0.75) * 4.0
				draw_circle(b, r2, Color(1, 1, 1, alpha))
				draw_arc(b, r2 * 1.8, 0, TAU, 36, Color(col, alpha), _px(2.6) * sc)
		"pierce":
			# Thin beam from attacker through the target, point burst on hit.
			var dir2 := (b - a).normalized()
			if dir2 == Vector2.ZERO:
				dir2 = Vector2.RIGHT
			var head2 := a.lerp(b + dir2 * _px(26.0) * sc, reveal)
			draw_line(a, head2, glow, _px(9.0) * sc)
			draw_line(a, head2, core, _px(3.2) * sc)
			draw_circle(head2, _px(5.0) * sc, Color(1, 1, 1, alpha))
			if reveal > 0.7:
				draw_circle(b, _px(11.0) * sc, Color(col, 0.55 * alpha))
		"cannon":
			# Glowing shell with a trail, bursting at the target.
			var travel := clampf(k / 0.55, 0.0, 1.0)
			var shell := a.lerp(b, travel)
			var tail := a.lerp(b, maxf(0.0, travel - 0.22))
			draw_line(tail, shell, glow, _px(10.0) * sc)
			draw_line(tail, shell, core, _px(4.0) * sc)
			draw_circle(shell, _px(6.5) * sc, Color(1, 1, 1, alpha))
			if travel >= 1.0:
				var bk := clampf((k - 0.55) / 0.45, 0.0, 1.0)
				draw_arc(b, _px(10.0 + 30.0 * bk) * sc, 0, TAU, 40, Color(col, alpha), _px(3.4) * sc)
				draw_circle(b, _px(13.0) * sc * (1.0 - bk * 0.5), Color(col, 0.5 * alpha))
		"bite":
			# Upper and lower jaws snap shut around the target.
			var gap := lerpf(_px(30.0), _px(9.0), reveal) * sc
			for sgn: float in [-1.0, 1.0]:
				var jaw_c := b + Vector2(0, sgn * gap)
				var a0 := PI * 0.08 if sgn < 0.0 else PI * 1.08
				draw_arc(jaw_c, _px(27.0) * sc, a0, a0 + PI * 0.84, 32, glow, _px(9.0) * sc)
				draw_arc(jaw_c, _px(27.0) * sc, a0, a0 + PI * 0.84, 32, core, _px(3.4) * sc)
				for i in range(-2, 3):
					var tx := b.x + float(i) * _px(11.0) * sc
					var ty := jaw_c.y + sgn * _px(24.0) * sc * cos(float(i) * 0.42)
					var tooth := PackedVector2Array([
						Vector2(tx - _px(3.6) * sc, ty),
						Vector2(tx + _px(3.6) * sc, ty),
						Vector2(tx, ty - sgn * _px(10.0) * sc * reveal)])
					draw_colored_polygon(tooth, Color(1, 1, 1, alpha))
		"ram":
			# Shockwave ring plus speed lines along the charge direction.
			var dir3 := (b - a).normalized()
			if dir3 == Vector2.ZERO:
				dir3 = Vector2.RIGHT
			var perp3 := Vector2(-dir3.y, dir3.x)
			for i in range(-2, 3):
				var off3 := perp3 * float(i) * _px(11.0) * sc
				var s0 := b - dir3 * _px(52.0) * sc + off3
				var s1 := s0 + dir3 * _px(38.0) * sc * reveal
				draw_line(s0, s1, Color(col, 0.55 * alpha), _px(2.6) * sc)
			draw_arc(b, _px(12.0 + 34.0 * reveal) * sc, 0, TAU, 44, Color(col, alpha), _px(4.0) * sc)
			draw_circle(b, _px(12.0) * sc, Color(1, 1, 1, 0.75 * alpha))
		"blast":
			# Element pillar erupts on the target with a ground shockwave.
			var pw := _px(17.0) * sc * (0.5 + 0.5 * reveal)
			var top := b.y - _px(105.0) * sc * reveal
			draw_rect(Rect2(b.x - pw, top, pw * 2.0, b.y + _px(24.0) * sc - top), Color(col, 0.26 * alpha))
			draw_rect(Rect2(b.x - pw * 0.55, top, pw * 1.1, b.y + _px(24.0) * sc - top), Color(col.lerp(Color.WHITE, 0.4), 0.42 * alpha))
			draw_rect(Rect2(b.x - pw * 0.22, top, pw * 0.44, b.y + _px(24.0) * sc - top), Color(1, 1, 1, 0.6 * alpha))
			draw_arc(b + Vector2(0, _px(16.0) * sc), _px(14.0 + 40.0 * reveal) * sc, 0, TAU, 44, Color(col, alpha), _px(3.6) * sc)
			draw_circle(b, _px(14.0) * sc, Color(1, 1, 1, 0.8 * alpha))
		"howl":
			for i in range(3):
				var rk := clampf(reveal * 1.3 - float(i) * 0.22, 0.0, 1.0)
				if rk > 0.0:
					draw_arc(b, _px(12.0 + 40.0 * rk) * sc, 0, TAU, 44, Color(col, alpha * (1.0 - float(i) * 0.25)), _px(3.2) * sc)
		"mist":
			for i in range(7):
				var ang2 := TAU * float(i) / 7.0 + _time * 0.9
				var mp := b + Vector2(cos(ang2), sin(ang2) * 0.62) * _px(24.0) * sc * reveal
				draw_circle(mp, _px(13.0) * sc, Color(col, 0.20 * alpha))
			draw_circle(b, _px(9.0) * sc, Color(1, 1, 1, 0.65 * alpha))
		"heal", "buff":
			# Rising light motes over the ally.
			for i in range(10):
				var mx := b.x + sin(float(i) * 2.4) * _px(22.0) * sc
				var my := b.y + _px(22.0) * sc - fmod(k * 1.4 + float(i) * 0.17, 1.0) * _px(58.0) * sc
				draw_circle(Vector2(mx, my), _px(3.4) * sc, Color(col.lerp(Color.WHITE, 0.35), alpha))
			draw_arc(b + Vector2(0, _px(18.0) * sc), _px(26.0) * sc, 0, TAU, 40, Color(col, 0.8 * alpha), _px(2.8) * sc)
		_:
			# Generic element flash for unclassified moves.
			draw_circle(b, _px(16.0) * sc * reveal, Color(col, 0.45 * alpha))
			draw_circle(b, _px(8.0) * sc, Color(1, 1, 1, alpha))
			for i in range(6):
				var ang3 := TAU * float(i) / 6.0
				draw_line(b + Vector2(cos(ang3), sin(ang3)) * _px(14.0) * sc,
					b + Vector2(cos(ang3), sin(ang3)) * _px(14.0 + 14.0 * reveal) * sc, core, _px(2.6) * sc)

func _draw_portrait(p: Dictionary, c: Vector2, sz: float, mod: Color, flip: bool) -> void:
	## Big cut-in portrait: dedicated fusion art when present, otherwise the
	## unit sprite (composite flanks for fusions without art yet).
	if p.is_empty():
		return
	var tint: Color = p.get("tint", Color.WHITE)
	var m := Color(mod.r * tint.r, mod.g * tint.g, mod.b * tint.b, mod.a)
	if flip:
		draw_set_transform(c, 0.0, Vector2(-1, 1))
		c = Vector2.ZERO
	var art := str(p.get("art", ""))
	var tex: Texture2D = UiKit.fusion_tex(art) if art != "" and art != "fusion_emblem" else null
	if tex != null:
		draw_texture_rect(tex, Rect2(c - Vector2.ONE * sz * 0.5, Vector2.ONE * sz), false, m)
	else:
		var parts: Array = p.get("parts", [])
		for i in range(parts.size()):
			if i == 0:
				continue
			var side := -1.0 if i % 2 == 1 else 1.0
			_draw_sprite(str(parts[i]), c + Vector2(side * sz * 0.32, sz * 0.14), sz * 0.58,
				Color(m.r, m.g, m.b, m.a * 0.92))
		_draw_sprite(str(p.get("tex", "")), c, sz, m)
	_draw_argus_badge(c, sz, m)
	if flip:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_overdrive_burning() -> void:
	## Persistent gold/red ember burn on red-HP overdrive units.
	if reduced():
		return
	for u: BattleUnit in state.units:
		if not u.alive or not u.overdrive_unlocked:
			continue
		var c:= center_of(u.pos) + Vector2((u.footprint.x - 1) * tile_size * 0.5, (u.footprint.y - 1) * tile_size * 0.5)
		for i in range(14):
			var ph:= fmod(_time * 1.7 + float(i) * 0.37, 1.0)
			var ang:= TAU * float(i) / 14.0 + _time * 2.0
			var p:= c + Vector2(cos(ang) * tile_size * 0.55, tile_size * 0.45 - ph * tile_size * 1.15)
			draw_circle(p, 3.4 * (1.0 - ph) + 1.0, Color("ffb03a" if i % 2 == 0 else "ff3a2a", 0.9 * (1.0 - ph)))

func _draw_shape_fx(e: Dictionary, k: float) -> void:
	## Battlefield shape演出: thick beam / ice pillars / cross swords /
	## barrage / storm over the exact shape tiles.
	var col: Color = e.color
	var style:= str(e.style)
	var fade:= sin(PI * clampf(k, 0.0, 1.0))
	var tiles: Array = e.get("tiles", [])
	for tile: Vector2i in tiles:
		var r:= _tile_rect(tile)
		draw_rect(r, Color(col, 0.30 * fade))
		draw_rect(r, Color(col.lerp(Color.WHITE, 0.5), 0.75 * fade), false, 2.5)
		var c:= center_of(tile)
		match style:
			"ice":
				var h:= tile_size * (0.35 + 0.65 * fade)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-9, 12), c + Vector2(0, 12 - h), c + Vector2(9, 12)]), Color(0.75, 0.95, 1.0, 0.85 * fade))
				draw_rect(r.grow(-3.0), Color(0.85, 0.98, 1.0, 0.9 * fade), false, 3.0)
			"holyblade":
				var d:= tile_size * 0.42 * fade
				draw_line(c + Vector2(-d, -d), c + Vector2(d, d), Color(1, 0.95, 0.75, fade), 6.0)
				draw_line(c + Vector2(d, -d), c + Vector2(-d, d), Color(col, fade), 6.0)
			"storm":
				var top:= c + Vector2(6, -tile_size * 0.9)
				draw_line(top, c + Vector2(-4, -8), Color(1, 1, 0.8, fade), 4.0)
				draw_line(c + Vector2(-4, -8), c + Vector2(5, 2), Color(col.lerp(Color.WHITE, 0.5), fade), 4.0)
				draw_line(c + Vector2(5, 2), c + Vector2(-2, 14), Color(1, 1, 1, fade), 3.0)
			"barrage", "blast":
				draw_arc(c, tile_size * 0.34 * fade, 0, TAU, 28, Color(col.lerp(Color.WHITE, 0.4), fade), 4.0)
				draw_circle(c, 6.0 * fade, Color(1, 1, 1, fade))
			_:
				# redesigned triple/quad styles (slash/claw/ram/cannon/howl):
				# energy ring + core over each shape tile
				draw_arc(c, tile_size * 0.38 * fade, 0, TAU, 28, Color(col.lerp(Color.WHITE, 0.4), fade), 4.5)
				draw_circle(c, 7.0 * fade, Color(1, 1, 1, fade))
	if style == "beam":
		var a: Vector2 = e.from
		var b: Vector2 = e.to
		if not tiles.is_empty():
			b = center_of(tiles[tiles.size() - 1])
		draw_line(a, b, Color(col, 0.45 * fade), tile_size * 0.72)
		draw_line(a, b, Color(col.lerp(Color.WHITE, 0.55), 0.95 * fade), tile_size * 0.30)
		draw_line(a, b, Color(1, 1, 1, fade), tile_size * 0.10)
	if bool(e.get("wide", false)) and not tiles.is_empty():
		_draw_wide_line_fx(e, k, fade, tiles, col, style)

func _draw_wide_line_fx(e: Dictionary, k: float, fade: float, tiles: Array, col: Color, style: String) -> void:
	## Deluxe 2-row演出 over the exact hit tiles: twin beams (beam),
	## twin shockwave trails + chevrons (ram), tracer barrage (fan),
	## plus glowing ground cracks, expanding shock rings and capped
	## sparks. Reduced-motion keeps the static twin-row glow + cracks
	## only -- no moving particles or expanding rings.
	var red := reduced()
	var origin: Vector2 = e.get("body_center", e.from)
	var target: Vector2 = e.to
	var axis := target - origin
	var dir := Vector2.RIGHT
	if absf(axis.x) >= absf(axis.y):
		dir = Vector2(signf(axis.x) if axis.x != 0.0 else 1.0, 0)
	else:
		dir = Vector2(0, signf(axis.y) if axis.y != 0.0 else 1.0)
	var perp := Vector2(dir.y, dir.x)
	# Farthest hit-tile centre along the axis = beam/trail end.
	var far := origin
	var far_score := -1.0e9
	for tile: Vector2i in tiles:
		var c0 := center_of(tile)
		var score := (c0 - origin).dot(dir)
		if score > far_score:
			far_score = score
			far = c0
	var mid := origin + dir * far_score
	var half_gap := tile_size * 0.5
	match style:
		"beam":
			# Twin parallel beams, one per row, white-hot cores.
			for side: float in [-1.0, 1.0]:
				var a2 := origin + perp * half_gap * side
				var b2 := mid + perp * half_gap * side
				draw_line(a2, b2, Color(col, 0.40 * fade), tile_size * 0.62)
				draw_line(a2, b2, Color(col.lerp(Color.WHITE, 0.55), 0.95 * fade), tile_size * 0.26)
				draw_line(a2, b2, Color(1, 1, 1, fade), tile_size * 0.09)
			# Energy arcs jumping between the twin beams.
			if not red:
				for i in range(5):
					var t0 := fmod(float(i) * 0.23 + k * 1.4, 1.0)
					var p0 := origin.lerp(mid, t0)
					draw_line(p0 - perp * half_gap, p0 + perp * half_gap + dir * tile_size * 0.18, Color(1, 1, 1, 0.65 * fade), 2.0)
		"ram":
			# Twin shockwave trails ploughing both rows + chevrons.
			for side2: float in [-1.0, 1.0]:
				var a3 := origin + perp * half_gap * side2
				var b3 := mid + perp * half_gap * side2
				draw_line(a3, b3, Color(col, 0.35 * fade), tile_size * 0.55)
				draw_line(a3, b3, Color(col.lerp(Color.WHITE, 0.45), 0.85 * fade), tile_size * 0.16)
			for tile2: Vector2i in tiles:
				var c2 := center_of(tile2)
				var tip := c2 + dir * tile_size * 0.30
				draw_line(tip, c2 - dir * tile_size * 0.12 + perp * tile_size * 0.30, Color(1, 1, 1, 0.8 * fade), 3.5)
				draw_line(tip, c2 - dir * tile_size * 0.12 - perp * tile_size * 0.30, Color(1, 1, 1, 0.8 * fade), 3.5)
		_:
			# Fan barrage: tracer from the body to every hit tile.
			for tile3: Vector2i in tiles:
				draw_line(origin, center_of(tile3), Color(col.lerp(Color.WHITE, 0.4), 0.38 * fade), 2.5)
	# Glowing ground cracks on every hit tile (deterministic, static
	# under reduced-motion).
	for tile4: Vector2i in tiles:
		var c4 := center_of(tile4)
		for seg in range(2):
			var ang := _tile_hash(tile4, 710.0 + float(seg)) * TAU
			var p1 := c4 + Vector2(cos(ang), sin(ang)) * tile_size * 0.08
			var p2 := c4 + Vector2(cos(ang + 0.7), sin(ang + 0.7)) * tile_size * 0.30
			var p3 := c4 + Vector2(cos(ang - 0.5), sin(ang - 0.5)) * tile_size * 0.46
			draw_line(p1, p2, Color(0.05, 0.02, 0.02, 0.85 * fade), 3.5)
			draw_line(p2, p3, Color(0.05, 0.02, 0.02, 0.85 * fade), 2.5)
			draw_line(p1, p2, Color(col.lerp(Color.WHITE, 0.35), 0.9 * fade), 1.6)
			draw_line(p2, p3, Color(col.lerp(Color.WHITE, 0.35), 0.9 * fade), 1.2)
	if red:
		return
	# Expanding shock rings, staggered outward from the caster.
	for tile5: Vector2i in tiles:
		var c5 := center_of(tile5)
		var dist_tiles := (c5 - origin).dot(dir) / tile_size
		var local := clampf(k * 1.5 - dist_tiles * 0.09, 0.0, 1.0)
		if local > 0.0 and local < 1.0:
			draw_arc(c5, tile_size * (0.16 + 0.42 * local), 0, TAU, 24, Color(col.lerp(Color.WHITE, 0.5), (1.0 - local) * fade), 3.0)
	# Sparks: hard-capped budget, deterministic per tile.
	var budget := wide_fx_particle_budget(tiles.size(), false)
	var spawned := 0
	for tile6: Vector2i in tiles:
		if spawned >= budget:
			break
		var c6 := center_of(tile6)
		for i in range(3):
			if spawned >= budget:
				break
			spawned += 1
			var ph := fmod(k * 1.6 + _tile_hash(tile6, 720.0 + float(i)), 1.0)
			var ang2 := _tile_hash(tile6, 730.0 + float(i)) * TAU
			var p4 := c6 + Vector2(cos(ang2), sin(ang2)) * tile_size * 0.38 * ph + Vector2(0, -tile_size * 0.55 * ph)
			draw_circle(p4, 3.2 * (1.0 - ph) + 0.8, Color(col.lerp(Color.WHITE, 0.6), (1.0 - ph) * fade))

func _draw_ult_banners(font: Font) -> void:
	## Ultimate cut-in as a compact strip (Chen 2026-12-18): one fifth of
	## the board height, floating 2-3 tiles above the attacker, so the
	## battlefield strike/shape effects stay visible underneath. Attacker
	## and defender small portraits duel inside the strip, skill name on a
	## slanted band along its bottom. Enemy ultimates mirror in red and use
	## the exact same path (side == "enemy" from the skill event), so AI
	## ultimates get the cut-in + classified strike fx too. Tier extras
	## (T3 cracks/thick beam, T4 starfield/impact frame) stay inside the
	## strip. Fusion transform staging is separate and keeps its big page.
	for e: Dictionary in fx:
		if str(e.kind) != "ult_banner" or float(e.t) < 0.0:
			continue
		var k := clampf(float(e.t) / float(e.dur), 0.0, 1.0)
		var enemy := bool(e.get("enemy", false))
		var col: Color = Color("ff2e3e") if enemy else e.color
		var red := reduced()
		var alpha := 1.0
		if red:
			alpha = smoothstep(0.0, 0.16, k) * (1.0 - smoothstep(0.84, 1.0, k))
		else:
			alpha = 1.0 - smoothstep(0.90, 1.0, k)
		if alpha <= 0.01:
			continue
		var dir := -1.0 if enemy else 1.0
		var anchor: Vector2 = e.get("anchor", size * 0.5)
		var rect := ult_cutin_rect(size, tile_size, anchor)
		var band_h := rect.size.y * 0.30
		var duel := Rect2(rect.position, Vector2(rect.size.x, rect.size.y - band_h))
		var psz := duel.size.y * 0.80
		var atk_home := Vector2(rect.position.x + rect.size.x * (0.78 if enemy else 0.22), duel.get_center().y)
		var def_home := Vector2(rect.position.x + rect.size.x * (0.22 if enemy else 0.78), duel.get_center().y)
		var phase := cutin_phase(k)
		var slide_in := 1.0 if red else smoothstep(0.0, 0.18, k)
		# strip backdrop: dark plate + diagonal split, no full-board dim
		var plate := Rect2(rect.position + Vector2((1.0 - slide_in) * dir * rect.size.x * 0.12, 0), rect.size)
		draw_rect(plate.grow(3.0), Color(col, 0.55 * alpha))
		draw_rect(plate, Color(0.02, 0.04, 0.10, 0.92 * alpha))
		var split_top := rect.get_center().x + dir * rect.size.x * 0.045
		var split_bot := rect.get_center().x - dir * rect.size.x * 0.045
		var atk_panel: PackedVector2Array
		var def_panel: PackedVector2Array
		if enemy:
			atk_panel = PackedVector2Array([Vector2(split_top, duel.position.y), Vector2(duel.end.x, duel.position.y), duel.end, Vector2(split_bot, duel.end.y)])
			def_panel = PackedVector2Array([duel.position, Vector2(split_top, duel.position.y), Vector2(split_bot, duel.end.y), Vector2(duel.position.x, duel.end.y)])
		else:
			atk_panel = PackedVector2Array([duel.position, Vector2(split_top, duel.position.y), Vector2(split_bot, duel.end.y), Vector2(duel.position.x, duel.end.y)])
			def_panel = PackedVector2Array([Vector2(split_top, duel.position.y), Vector2(duel.end.x, duel.position.y), duel.end, Vector2(split_bot, duel.end.y)])
		draw_colored_polygon(def_panel, Color(0.10, 0.08, 0.16, 0.80 * alpha * slide_in))
		draw_colored_polygon(atk_panel, Color(col.darkened(0.72), 0.85 * alpha * slide_in))
		draw_line(Vector2(split_top, duel.position.y), Vector2(split_bot, duel.end.y), Color(col, 0.9 * alpha), 2.5)
		if not red:
			for i in range(8):
				var ly := duel.position.y + fmod(float(i) * 23.0 + _time * 320.0, duel.size.y)
				var lx := duel.position.x + fmod(float(i) * 131.0, duel.size.x)
				draw_line(Vector2(lx, ly), Vector2(lx + dir * 54.0, ly), Color(col, 0.16 * alpha), 1.6)
		# portrait motion by phase (scaled to the strip)
		var enter_k := 1.0 if red else smoothstep(0.0, 0.20, k)
		var atk_pos := atk_home - Vector2(dir * rect.size.x * 0.20 * (1.0 - enter_k), 0)
		var def_pos := def_home + Vector2(dir * rect.size.x * 0.20 * (1.0 - enter_k), 0)
		var atk_scale := 1.0
		var def_mod := Color(1, 1, 1, alpha)
		if not red:
			if phase == "charge":
				var ck := clampf((k - 0.20) / 0.30, 0.0, 1.0)
				atk_pos.x -= dir * rect.size.x * 0.02 * sin(PI * ck)
				atk_scale = 1.0 + 0.07 * ck
				draw_arc(atk_home, psz * (0.62 - 0.16 * ck), 0, TAU, 48, Color(col, 0.75 * alpha), 2.5)
				draw_circle(atk_home, psz * 0.52, Color(col, 0.13 * alpha * ck))
				for i in range(12):
					var ang := TAU * float(i) / 12.0 + _time * 2.6
					var rr := psz * lerpf(0.85, 0.30, ck)
					draw_circle(atk_home + Vector2(cos(ang), sin(ang) * 0.8) * rr, 2.2, Color(col.lerp(Color.WHITE, 0.5), alpha))
			elif phase == "strike" or phase == "impact":
				var lk := clampf((k - 0.50) / 0.10, 0.0, 1.0)
				atk_pos.x += dir * rect.size.x * 0.05 * lk
				atk_scale = 1.07
			if phase == "impact":
				var ik := clampf((k - 0.60) / 0.25, 0.0, 1.0)
				def_pos.x += dir * rect.size.x * 0.025 * sin(PI * minf(1.0, ik * 1.6))
				def_pos += Vector2(sin(_time * 95.0), cos(_time * 83.0)) * 3.0 * (1.0 - ik)
				def_mod = Color(2.2, 2.2, 2.2, alpha).lerp(Color(1, 1, 1, alpha), clampf(ik * 2.2, 0.0, 1.0))
			elif phase == "exit":
				var xk := clampf((k - 0.85) / 0.15, 0.0, 1.0)
				atk_pos.x -= dir * rect.size.x * 0.03 * xk
				def_pos.x += dir * rect.size.x * 0.03 * xk
		for home: Vector2 in [atk_home, def_home]:
			draw_colored_polygon(_ellipse_points(home + Vector2(0, psz * 0.44), psz * 0.42, psz * 0.10, 32),
				Color(col if home == atk_home else Color("8a93b8"), 0.28 * alpha))
		_draw_portrait(e.get("defender", {}), def_pos, psz, def_mod, enemy)
		_draw_portrait(e.get("attacker", {}), atk_pos, psz * atk_scale, Color(1, 1, 1, alpha), enemy)
		# strike trajectory + impact burst inside the strip
		if not red and (phase == "strike" or phase == "impact"):
			var from := atk_pos + Vector2(dir * psz * 0.30, -psz * 0.05)
			var to := def_home + Vector2(-dir * psz * 0.10, -psz * 0.05)
			var travel := clampf((k - 0.50) / 0.10, 0.0, 1.0)
			var head := from.lerp(to, travel)
			var fade := 1.0 - clampf((k - 0.60) / 0.22, 0.0, 1.0)
			if fade > 0.01:
				var beam_w := ult_beam_width(int(e.get("tier", 1)))
				draw_line(from, head, Color(col, 0.35 * alpha * fade), 9.0 * beam_w)
				draw_line(from, head, Color(col.lerp(Color.WHITE, 0.45), 0.95 * alpha * fade), 3.5 * beam_w)
				draw_circle(head, 7.0, Color(1, 1, 1, alpha * fade))
			if phase == "impact":
				var ik2 := clampf((k - 0.60) / 0.25, 0.0, 1.0)
				var hit := def_home + Vector2(-dir * psz * 0.10, -psz * 0.05)
				draw_circle(hit, psz * 0.30 * (0.4 + ik2), Color(col, 0.30 * alpha * (1.0 - ik2)))
				draw_arc(hit, psz * (0.16 + 0.42 * ik2), 0, TAU, 44, Color(col.lerp(Color.WHITE, 0.4), alpha * (1.0 - ik2)), 3.5)
				for i in range(12):
					var ang2 := TAU * float(i) / 12.0 + 0.35
					draw_line(hit + Vector2(cos(ang2), sin(ang2)) * psz * 0.18,
						hit + Vector2(cos(ang2), sin(ang2)) * (psz * 0.18 + psz * 0.34 * ik2),
						Color(col.lerp(Color.WHITE, 0.55), alpha * (1.0 - ik2)), 2.4)
		# tier extras stay inside the strip
		var tier := int(e.get("tier", 1))
		if not red and ult_has_energy_cracks(tier) and phase in ["charge", "strike", "impact"]:
			var ck2 := clampf((k - 0.2) / 0.5, 0.0, 1.0)
			for i in range(7):
				var base := atk_home + Vector2(dir * psz * 0.2, psz * 0.42)
				var ang3 := -0.4 + float(i) * 0.22
				var pnt := base
				for seg in range(3):
					var nxt := pnt + Vector2(cos(ang3 + sin(float(i * 3 + seg) * 2.1) * 0.5) * dir, absf(sin(ang3)) * 0.6 + 0.25) * psz * 0.13 * ck2
					nxt.y = minf(nxt.y, duel.end.y - 2.0)
					draw_line(pnt, nxt, Color(col.lerp(Color.WHITE, 0.4), 0.85 * alpha), 2.2)
					pnt = nxt
		if not red and ult_has_starfield(tier):
			for i in range(20):
				var sx := duel.position.x + fmod(float(i) * 97.0 + _time * (520.0 + float(i % 5) * 90.0), duel.size.x + 80.0) - 40.0
				var sy := duel.position.y + fmod(float(i) * 41.0, duel.size.y)
				draw_line(Vector2(sx, sy), Vector2(sx - dir * (34.0 + float(i % 4) * 16.0), sy), Color(1, 1, 1, 0.35 * alpha), 1.6)
			if ult_has_impact_frame(tier) and k >= 0.60 and k < 0.667:
				# 0.12s black/white impact frame, strip only (board stays live)
				draw_rect(rect, Color(1, 1, 1, 0.92))
				_draw_portrait(e.get("attacker", {}), atk_pos, psz * atk_scale, Color(0, 0, 0, 1), enemy)
				_draw_portrait(e.get("defender", {}), def_pos, psz, Color(0, 0, 0, 1), enemy)
		# names beside portraits, shrunk to fit the strip
		for pair: Array in [[e.get("attacker", {}), atk_home], [e.get("defender", {}), def_home]]:
			var nm := str((pair[0] as Dictionary).get("name", ""))
			if nm == "":
				continue
			var nfs := 14
			while nfs > 9 and font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs).x > rect.size.x * 0.30:
				nfs -= 1
			var nw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs).x
			var norigin := Vector2((pair[1] as Vector2).x - nw * 0.5, duel.end.y - 3.0)
			draw_string_outline(font, norigin, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, 5, Color(0, 0, 0, 0.9 * alpha))
			draw_string(font, norigin, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Color(1, 1, 1, alpha))
		# skill-name slanted band along the strip bottom
		var cy := rect.end.y - band_h * 0.5
		var slant := band_h * 0.55
		var slide := 0.0
		if not red:
			slide = (1.0 - smoothstep(0.10, 0.26, k)) - smoothstep(0.86, 1.0, k)
		var xoff := slide * (rect.size.x + slant * 2.0) * dir
		var inset := rect.size.x * 0.06
		var band := PackedVector2Array([
			Vector2(rect.position.x + inset + slant + xoff, cy - band_h * 0.5),
			Vector2(rect.end.x - inset + slant + xoff, cy - band_h * 0.5),
			Vector2(rect.end.x - inset - slant + xoff, cy + band_h * 0.5),
			Vector2(rect.position.x + inset - slant + xoff, cy + band_h * 0.5)])
		draw_colored_polygon(band, Color(0.03, 0.05, 0.12, 0.94 * alpha))
		var stripe := PackedVector2Array([
			Vector2(rect.position.x + inset + slant + xoff, cy - band_h * 0.5),
			Vector2(rect.end.x - inset + slant + xoff, cy - band_h * 0.5),
			Vector2(rect.end.x - inset + slant * 0.68 + xoff, cy - band_h * 0.5 + band_h * 0.16),
			Vector2(rect.position.x + inset + slant * 0.68 + xoff, cy - band_h * 0.5 + band_h * 0.16)])
		draw_colored_polygon(stripe, Color(col, 0.92 * alpha))
		draw_line(band[0], band[1], Color(1, 1, 1, 0.95 * alpha), 2.5)
		draw_line(band[3], band[2], Color(col, 0.95 * alpha), 2.5)
		var skill_text := str(e.text)
		var fs := int(band_h * 0.58)
		while fs > 12 and font.get_string_size(skill_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > rect.size.x * 0.80:
			fs -= 2
		var tw := font.get_string_size(skill_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var origin := Vector2(rect.get_center().x - tw * 0.5 + xoff * 0.35, cy + fs * 0.34)
		draw_string_outline(font, origin, skill_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, Color(0, 0, 0, 0.9 * alpha))
		draw_string(font, origin, skill_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha))

func _draw_fusion_insets(font: Font) -> void:
	## Small top-left assembly window (see fusion_inset_* statics).
	for reveal: Dictionary in fusion_reveals.values():
		var tier := int(reveal.get("tier", 2))
		var k := clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0)
		var red := reduced()
		var alpha := fusion_inset_alpha(k, tier, red)
		if alpha <= 0.01:
			continue
		var rect := fusion_inset_rect(size, tier)
		var col: Color = reveal.get("color", UiKit.GOLD)
		var accent: Color = reveal.get("accent", UiKit.GOLD)
		var center := rect.position + rect.size * Vector2(0.5, 0.46)
		# panel + element-tinted backdrop + corner brackets
		draw_rect(rect, Color(0.02, 0.03, 0.08, 0.88 * alpha))
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.5)), Color(col.darkened(0.6), 0.35 * alpha))
		draw_rect(rect, Color(accent, 0.9 * alpha), false, 2.5)
		var bl := rect.size.x * 0.10
		for corner: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), rect.end]:
			var sx := 1.0 if corner.x == rect.position.x else -1.0
			var sy := 1.0 if corner.y == rect.position.y else -1.0
			draw_line(corner, corner + Vector2(sx * bl, 0), Color(1, 1, 1, alpha), 3.5)
			draw_line(corner, corner + Vector2(0, sy * bl), Color(1, 1, 1, alpha), 3.5)
		if not red:
			# speed lines racing inward while parts assemble
			var rush := 1.0 - smoothstep(0.55, 0.72, k)
			for i in range(14):
				var ang := TAU * float(i) / 14.0 + 0.2
				var dir := Vector2(cos(ang), sin(ang))
				var r0 := rect.size.x * (0.30 + 0.16 * fmod(float(i) * 0.37 + _time * 1.6, 1.0))
				draw_line(center + dir * r0, center + dir * (r0 + rect.size.x * 0.09 * rush),
					Color(col.lerp(Color.WHITE, 0.4), 0.35 * alpha * rush), 2.0)
		# parts: decomposed at the edges, fly in, lock, dissolve into portrait
		var parts: Array = reveal.get("parts", [])
		var part_alpha := 1.0 if red else 1.0 - smoothstep(0.55, 0.72, k)
		if part_alpha > 0.01 and not parts.is_empty():
			for i in range(parts.size()):
				var frac := fusion_inset_part_pos(i, parts.size(), 0.7 if red else k)
				var pp := rect.position + rect.size * frac
				var psz := rect.size.y * (0.42 if parts.size() <= 2 else 0.36)
				var spin := 0.0 if red else (1.0 - smoothstep(0.25, 0.55, k)) * (0.35 if i % 2 == 0 else -0.35)
				draw_set_transform(pp, spin, Vector2.ONE)
				_draw_sprite(str(parts[i].get("tex", "")), Vector2.ZERO, psz, Color(1, 1, 1, alpha * part_alpha))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# core lights up at the lock-in beat
		var core_k := 1.0 if red else smoothstep(0.5, 0.68, k) * (1.0 - smoothstep(0.86, 1.0, k))
		if core_k > 0.01:
			var pulse := 1.0 if red else 0.85 + 0.3 * sin(_time * 14.0)
			draw_circle(center, rect.size.y * 0.16 * core_k * pulse, Color(accent, 0.30 * alpha * core_k))
			draw_circle(center, rect.size.y * 0.07 * core_k * pulse, Color(1, 1, 1, 0.9 * alpha * core_k))
		# fused portrait rises out of the core
		var portrait_k := 1.0 if red else smoothstep(0.55, 0.78, k)
		if portrait_k > 0.01:
			var psz2 := rect.size.y * 0.78 * (0.8 + 0.2 * portrait_k)
			_draw_portrait(reveal.get("portrait", {}), center, psz2, Color(1, 1, 1, alpha * portrait_k), false)
		# eye flare: horizontal lens streak across the portrait head line
		var eye_k := 0.0 if red else smoothstep(0.72, 0.80, k) * (1.0 - smoothstep(0.84, 0.94, k))
		if eye_k > 0.01:
			var ey := center.y - rect.size.y * 0.16
			var ew := rect.size.x * 0.30 * eye_k
			draw_line(Vector2(center.x - ew, ey), Vector2(center.x + ew, ey), Color(accent, 0.5 * alpha * eye_k), 7.0)
			draw_line(Vector2(center.x - ew, ey), Vector2(center.x + ew, ey), Color(1, 1, 1, 0.95 * alpha * eye_k), 2.5)
			draw_circle(Vector2(center.x, ey), 5.0 * eye_k + 2.0, Color(1, 1, 1, alpha * eye_k))
		# energy burst rings to close
		var burst_k := 0.0 if red else smoothstep(0.84, 1.0, k)
		if burst_k > 0.01:
			for i in range(2):
				var rk := clampf(burst_k * 1.3 - float(i) * 0.25, 0.0, 1.0)
				if rk > 0.0:
					draw_arc(center, rect.size.x * 0.42 * rk, 0, TAU, 48, Color(accent, 0.8 * alpha * (1.0 - rk)), 3.5)
		# name strip along the window bottom, shrunk to fit, centered
		var strip_h := clampf(rect.size.y * 0.16, 26.0, 52.0)
		var strip := Rect2(rect.position.x, rect.end.y - strip_h, rect.size.x, strip_h)
		draw_rect(strip, Color(0.03, 0.05, 0.12, 0.92 * alpha))
		draw_line(strip.position, Vector2(strip.end.x, strip.position.y), Color(col, 0.9 * alpha), 2.5)
		var name_text := str(reveal.get("name", ""))
		var fs := int(strip_h * 0.58)
		while fs > 12 and font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > rect.size.x * 0.92:
			fs -= 2
		var tw := font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var origin := Vector2(rect.position.x + (rect.size.x - tw) * 0.5, strip.position.y + strip_h * 0.5 + fs * 0.34)
		draw_string_outline(font, origin, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.9 * alpha))
		draw_string(font, origin, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha))

func _draw_fusion_cutins(font: Font) -> void:
	## Apex (tier 4) full-page cut-in in screen space: element gradient
	## backdrop with speed lines and star dust, energy wings and halo
	## unfolding behind a giant portrait, and the fusion name on a slanted
	## banner. Enemy apex fusions burn red. Reduced motion is a short plain
	## fade with a static portrait and no speed lines. The page is opaque
	## at hold, so the battlefield transform underneath is fully covered;
	## the fade-out reveals the unit already standing at rest.
	for reveal: Dictionary in fusion_reveals.values():
		if fusion_fx_style(int(reveal.get("tier", 2))) == "colossus":
			_draw_colossus_banner(font, reveal)
			continue
		if fusion_fx_style(int(reveal.get("tier", 2))) != "apex":
			continue
		var k := clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0)
		var red := reduced()
		var alpha := fusion_cutin_alpha(k, red)
		if alpha <= 0.01:
			continue
		var col: Color = reveal.get("color", UiKit.GOLD)
		var accent: Color = reveal.get("accent", UiKit.GOLD)
		var center := Vector2(size.x * 0.5, size.y * 0.44)
		var psz := minf(size.y * 0.92, size.x * 0.68)
		# --- backdrop: element gradient bands over near-black
		var bands := 24
		for i in range(bands):
			var f := float(i) / float(bands - 1)
			var band_col := col.darkened(0.68).lerp(Color(0.01, 0.02, 0.06), f)
			draw_rect(Rect2(0, size.y * float(i) / float(bands), size.x, size.y / float(bands) + 1.0),
				Color(band_col, alpha))
		# diagonal element glow sweeping behind the portrait
		var glow := PackedVector2Array([
			Vector2(size.x * 0.08, size.y), Vector2(size.x * 0.52, 0),
			Vector2(size.x * 0.92, 0), Vector2(size.x * 0.48, size.y)])
		draw_colored_polygon(glow, Color(col, 0.08 * alpha))
		if not red:
			# speed lines racing outward from the center band
			for i in range(int(fusion_grandeur(4).speed_lines)):
				var ly := fmod(float(i) * 53.0 + _time * 260.0, size.y + 30.0) - 15.0
				var lx := fmod(float(i) * 197.0, size.x)
				var dir := 1.0 if lx < size.x * 0.5 else -1.0
				draw_line(Vector2(lx, ly), Vector2(lx - dir * (70.0 + float(i % 5) * 26.0), ly),
					Color(col.lerp(Color.WHITE, 0.35), 0.20 * alpha), 2.0)
			# star dust drifting up, deterministic scatter with twinkle
			for i in range(int(fusion_grandeur(4).star_dust)):
				var sx := fmod(float(i) * 137.5, size.x)
				var sy := fmod(float(i) * 89.3 - _time * (24.0 + float(i % 4) * 9.0), size.y)
				if sy < 0.0:
					sy += size.y
				var tw := 0.45 + 0.55 * (0.5 + 0.5 * sin(_time * 3.0 + float(i) * 1.7))
				draw_circle(Vector2(sx, sy), 1.6 + float(i % 3) * 0.7,
					Color(accent.lerp(Color.WHITE, 0.55), 0.75 * tw * alpha))
		var unfold := fusion_wing_unfold(k, red)
		# --- radial energy rays fanning behind the portrait (apex densest)
		if not red:
			var ray_n := int(fusion_grandeur(4).rays)
			for i in range(ray_n):
				var ra := TAU * float(i) / float(ray_n) + _time * 0.25
				var rdir := Vector2(cos(ra), sin(ra))
				var rperp := Vector2(-rdir.y, rdir.x)
				var rlen := psz * (0.78 + 0.10 * sin(_time * 2.0 + float(i) * 1.3)) * unfold
				draw_colored_polygon(PackedVector2Array([
					center + rperp * psz * 0.030,
					center + rdir * rlen,
					center - rperp * psz * 0.030]),
					Color(col, 0.10 * alpha * unfold))
		# --- halo: concentric rings + rotating arc segments behind portrait
		for i in range(3):
			var rr := psz * (0.40 + 0.13 * float(i)) * (0.55 + 0.45 * unfold)
			draw_arc(center, rr, 0, TAU, 64, Color(accent, (0.55 - float(i) * 0.14) * alpha * unfold), 3.0)
		if not red:
			for i in range(6):
				var a0 := TAU * float(i) / 6.0 + _time * 0.7
				draw_arc(center, psz * 0.66 * (0.55 + 0.45 * unfold), a0, a0 + TAU * 0.09, 16,
					Color(col.lerp(Color.WHITE, 0.4), 0.85 * alpha * unfold), 4.5)
		# giant translucent emblem behind the portrait
		var emblem := str(reveal.get("emblem", ""))
		if emblem != "":
			var efs := int(psz * 0.72)
			draw_string(font, center + Vector2(-psz * 0.36, psz * 0.26), emblem,
				HORIZONTAL_ALIGNMENT_CENTER, psz * 0.72, efs, Color(col, 0.16 * alpha))
		# --- energy wings: layered feathers fanning out with stagger
		_draw_energy_wings(center, psz, unfold, col, accent, alpha, red)
		# --- giant portrait pressing in
		var pscale := fusion_cutin_portrait_scale(k, red)
		draw_colored_polygon(_ellipse_points(center + Vector2(0, psz * 0.46), psz * 0.44, psz * 0.10, 40),
			Color(col, 0.30 * alpha))
		_draw_portrait(reveal.get("portrait", {}), center, psz * pscale, Color(1, 1, 1, alpha), false)
		# entry wipe flash at the gather -> reveal seam
		if not red:
			var wipe := smoothstep(0.24, 0.31, k) * (1.0 - smoothstep(0.31, 0.44, k))
			if wipe > 0.01:
				draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.38 * wipe))
		# --- name banner (existing localized fusion name, shrunk to fit)
		var band_h := clampf(size.y * 0.17, 58.0, 104.0)
		var cy := size.y * 0.875
		var slant := band_h * 0.55
		var slide := 0.0
		if not red:
			slide = (1.0 - smoothstep(0.34, 0.50, k)) - smoothstep(0.90, 1.0, k)
		var xoff := slide * (size.x + slant * 2.0)
		var inset := size.x * 0.07
		var band := PackedVector2Array([
			Vector2(inset + slant + xoff, cy - band_h * 0.5),
			Vector2(size.x - inset + slant + xoff, cy - band_h * 0.5),
			Vector2(size.x - inset - slant + xoff, cy + band_h * 0.5),
			Vector2(inset - slant + xoff, cy + band_h * 0.5)])
		draw_colored_polygon(band, Color(0.03, 0.05, 0.12, 0.94 * alpha))
		var stripe := PackedVector2Array([
			Vector2(inset + slant + xoff, cy - band_h * 0.5),
			Vector2(size.x - inset + slant + xoff, cy - band_h * 0.5),
			Vector2(size.x - inset + slant * 0.68 + xoff, cy - band_h * 0.5 + band_h * 0.14),
			Vector2(inset + slant * 0.68 + xoff, cy - band_h * 0.5 + band_h * 0.14)])
		draw_colored_polygon(stripe, Color(col, 0.92 * alpha))
		draw_line(band[0], band[1], Color(1, 1, 1, 0.95 * alpha), 3.0)
		draw_line(band[3], band[2], Color(col, 0.95 * alpha), 3.0)
		var name_text := str(reveal.get("name", ""))
		var fs := int(band_h * 0.54)
		while fs > 16 and font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x * 0.78:
			fs -= 2
		var tw2 := font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var origin := Vector2((size.x - tw2) * 0.5 + xoff * 0.35, cy + fs * 0.34)
		draw_string_outline(font, origin, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color(0, 0, 0, 0.9 * alpha))
		draw_string(font, origin, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha))

func _draw_colossus_banner(font: Font, reveal: Dictionary) -> void:
	## Triple fusion ult-style staging (Chen 2026-12-22): translucent
	## element bands + speed lines + star dust + slanted name banner over
	## the battlefield (board stays visible, unlike the apex full page).
	## Deterministic draw calls only; reduced motion is a plain banner fade.
	var k := clampf(float(reveal.t) / float(reveal.dur), 0.0, 1.0)
	var red := reduced()
	var alpha := fusion_banner_alpha(3, k, red)
	if alpha <= 0.01:
		return
	var col: Color = reveal.get("color", UiKit.GOLD)
	var accent: Color = reveal.get("accent", UiKit.GOLD)
	var g := fusion_grandeur(3)
	# element bands top/bottom, battlefield still readable between them
	draw_rect(Rect2(0, 0, size.x, size.y * 0.16), Color(col.darkened(0.55), 0.42 * alpha))
	draw_rect(Rect2(0, size.y * 0.84, size.x, size.y * 0.16), Color(col.darkened(0.55), 0.42 * alpha))
	draw_line(Vector2(0, size.y * 0.16), Vector2(size.x, size.y * 0.16), Color(col, 0.8 * alpha), 2.5)
	draw_line(Vector2(0, size.y * 0.84), Vector2(size.x, size.y * 0.84), Color(col, 0.8 * alpha), 2.5)
	if not red:
		for i in range(int(g.speed_lines)):
			var ly := fmod(float(i) * 61.0 + _time * 300.0, size.y + 30.0) - 15.0
			var lx := fmod(float(i) * 211.0, size.x)
			var dir := 1.0 if lx < size.x * 0.5 else -1.0
			draw_line(Vector2(lx, ly), Vector2(lx - dir * (56.0 + float(i % 5) * 22.0), ly),
				Color(col.lerp(Color.WHITE, 0.35), 0.22 * alpha), 2.0)
		for i in range(int(g.star_dust)):
			var sx := fmod(float(i) * 149.5, size.x)
			var sy := fmod(float(i) * 97.3 - _time * (30.0 + float(i % 4) * 10.0), size.y)
			if sy < 0.0:
				sy += size.y
			var tw := 0.45 + 0.55 * (0.5 + 0.5 * sin(_time * 3.4 + float(i) * 1.9))
			draw_circle(Vector2(sx, sy), 1.5 + float(i % 3) * 0.7,
				Color(accent.lerp(Color.WHITE, 0.55), 0.7 * tw * alpha))
	# slanted name banner, ult cut-in style, slides in with the burst
	var band_h := clampf(size.y * 0.13, 46.0, 80.0)
	var cy := size.y * 0.875
	var slant := band_h * 0.55
	var slide := 0.0
	if not red:
		slide = (1.0 - smoothstep(0.58, 0.72, k)) - smoothstep(0.92, 1.0, k)
	var xoff := slide * (size.x + slant * 2.0)
	var inset := size.x * 0.10
	var band := PackedVector2Array([
		Vector2(inset + slant + xoff, cy - band_h * 0.5),
		Vector2(size.x - inset + slant + xoff, cy - band_h * 0.5),
		Vector2(size.x - inset - slant + xoff, cy + band_h * 0.5),
		Vector2(inset - slant + xoff, cy + band_h * 0.5)])
	draw_colored_polygon(band, Color(0.03, 0.05, 0.12, 0.92 * alpha))
	draw_line(band[0], band[1], Color(col, 0.95 * alpha), 3.0)
	draw_line(band[3], band[2], Color(1, 1, 1, 0.9 * alpha), 2.5)
	var name_text := str(reveal.get("name", ""))
	var fs := int(band_h * 0.52)
	while fs > 16 and font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x * 0.72:
		fs -= 2
	var tw2 := font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var origin := Vector2((size.x - tw2) * 0.5 + xoff * 0.35, cy + fs * 0.34)
	draw_string_outline(font, origin, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color(0, 0, 0, 0.9 * alpha))
	draw_string(font, origin, name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha))

func _draw_energy_wings(center: Vector2, psz: float, unfold: float, col: Color, accent: Color, alpha: float, red: bool) -> void:
	## Five layered energy feathers per side, longest on top, each unfolding
	## with its own stagger and a slow flap. Static and faint when reduced.
	if unfold <= 0.01:
		return
	var flap := 0.0 if red else sin(_time * 2.2) * 0.035
	for side: float in [-1.0, 1.0]:
		for i in range(5):
			var stagger := clampf(unfold * 1.35 - float(i) * 0.09, 0.0, 1.0)
			if stagger <= 0.01:
				continue
			var ang := -0.62 + float(i) * 0.30 + flap * (1.0 + float(i) * 0.3)
			var dir := Vector2(side * cos(ang), sin(ang))
			var perp := Vector2(-dir.y, dir.x)
			var root := center + Vector2(side * psz * 0.16, -psz * 0.10 + float(i) * psz * 0.045)
			var length := psz * (0.60 - float(i) * 0.07) * stagger
			var width := psz * 0.052
			var tip := root + dir * length
			var feather := PackedVector2Array([
				root + perp * width,
				root + dir * length * 0.55 + perp * width * 0.72,
				tip,
				root + dir * length * 0.55 - perp * width * 0.72,
				root - perp * width])
			var fcol := accent if i % 2 == 0 else col
			draw_colored_polygon(feather, Color(fcol, (0.22 - float(i) * 0.03) * alpha))
			draw_polyline(PackedVector2Array([root, tip]), Color(fcol.lerp(Color.WHITE, 0.45), 0.55 * alpha), 2.5)

func _draw_special_fx(font: Font) -> void:
	var kind := str(_special_fx.get("kind", ""))
	var points: Array = _special_fx.get("points", [])
	var k := clampf(float(_special_fx.get("t", 0.0)), 0.0, 1.0)
	if kind == "capture":
		var origin := center_of(Vector2i(state.cols / 2, state.rows.size() / 2))
		for i in range(points.size()):
			var target: Vector2 = points[i]
			var phase := fmod(k + float(i) * 0.13, 1.0)
			var head := origin.lerp(target, phase)
			draw_line(origin, target, Color(UiKit.CYAN, 0.12 * (1.0 - k)), 9.0)
			draw_line(origin, target, Color(UiKit.ORANGE_HI, 0.20 * (1.0 - k)), 3.0)
			draw_circle(head, 5.0 + 4.0 * (1.0 - k), Color(UiKit.CYAN, 0.9 * (1.0 - k)))
			draw_circle(target, 18.0 + 22.0 * k, Color(UiKit.ORANGE, 0.15 * (1.0 - k)))
		var txt := UiKit.T("fx.core_capture")
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		var pos := Vector2((size.x - tw) * 0.5, size.y * 0.5 - 54.0 * k)
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, 5, Color(0, 0, 0, 0.9))
		draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(UiKit.ORANGE_HI, 1.0 - k * 0.55))
	elif kind == "sky_tower":
		var center := Vector2(size.x * 0.5, size.y * 0.42)
		var open_k := smoothstep(0.0, 0.35, k)
		for ring in range(4):
			var rr := (46.0 + float(ring) * 34.0) * open_k
			draw_arc(center, rr, 0.0, TAU, 72, Color(1.0, 0.18, 0.55, 0.75 - float(ring) * 0.14), 7.0 - float(ring))
			draw_arc(center, rr * 0.72, _time * (1.2 + float(ring) * 0.3), _time * (1.2 + float(ring) * 0.3) + PI * 1.35, 48, Color(0.72, 0.25, 1.0, 0.8), 4.0)
		var descend := smoothstep(0.25, 0.9, k)
		var tower_w := 150.0
		var tower_h := 360.0
		var top := lerpf(-tower_h, center.y - tower_h * 0.55, descend)
		var body := PackedVector2Array([center + Vector2(-tower_w * 0.32, top - center.y), center + Vector2(tower_w * 0.32, top - center.y), center + Vector2(tower_w * 0.5, top - center.y + tower_h), center + Vector2(-tower_w * 0.5, top - center.y + tower_h)])
		draw_colored_polygon(body, Color(0.08, 0.06, 0.18, 0.94))
		draw_polyline(PackedVector2Array([body[0], body[1], body[2], body[3], body[0]]), Color(1.0, 0.25, 0.65, 0.95), 3.0)
		for floor_i in range(12):
			var fy := top + 24.0 + float(floor_i) * 28.0
			var fw := lerpf(tower_w * 0.34, tower_w * 0.48, float(floor_i) / 11.0)
			draw_line(Vector2(center.x - fw, fy), Vector2(center.x + fw, fy), Color(0.72, 0.3, 1.0, 0.55), 2.0)
			for win in range(-2, 3):
				if (floor_i + win) % 2 == 0:
					draw_circle(Vector2(center.x + float(win) * 24.0, fy + 12.0), 3.0, Color(1.0, 0.45, 0.8, 0.95))
		draw_circle(center + Vector2(0, top - center.y + 8.0), 13.0, Color(1.0, 0.2, 0.6, 0.95))
		var txt := UiKit.T("fx.sky_tower")
		var tw2 := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
		draw_string_outline(font, Vector2((size.x - tw2) * 0.5, size.y - 34.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 6, Color(0, 0, 0, 0.9))
		draw_string(font, Vector2((size.x - tw2) * 0.5, size.y - 34.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1.0, 0.55, 0.85))
	elif kind == "victory":
		for i in range(points.size()):
			var p: Vector2 = points[i]
			var pulse := 0.75 + 0.25 * sin(_time * 8.0 + float(i))
			var height := 94.0 * smoothstep(0.0, 0.35, k) * (1.0 - 0.2 * k)
			draw_line(p + Vector2(0, 18), p - Vector2(0, height), Color(UiKit.CYAN, 0.20 * pulse), 22.0)
			draw_line(p + Vector2(0, 18), p - Vector2(0, height), Color(UiKit.CYAN, 0.75 * pulse), 5.0)
			draw_circle(p - Vector2(0, height), 9.0 + 4.0 * pulse, Color(0.75, 0.95, 1.0, 0.8 * pulse))
