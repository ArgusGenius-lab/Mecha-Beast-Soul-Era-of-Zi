extends Node

const BrowserBgmPlayer = preload("res://scripts/manus/browser_bgm_player.gd")

const MAX_SFX_VOICES := 8
const MAX_UI_VOICES := 2
# Optional resource paths. Empty means intentionally silent; add project audio
# here or call register_cue() after importing an AudioStream resource.
const CUES := {
	# Chen 2026-12-22: title/command BGM sits at 50-60% volume. The
	# synthesized loops are normalized first, then this linear gain applies.
	"music.title": {"path": "", "kind": "music", "volume_linear": 0.50},
	"music.gameplay": {"path": "", "kind": "music", "volume_linear": 0.52},
	"music.stage_select": {"path": "", "kind": "music", "volume_linear": 0.52},
	# Scene picks (Chen 2027-01-02 audition): boss flamenco duel, trial
	# tower mystery ambience, story-climax prog rock, result stingers.
	"music.boss": {"path": "", "kind": "music", "volume_linear": 0.52},
	"music.trial": {"path": "", "kind": "music", "volume_linear": 0.50},
	"music.story_climax": {"path": "", "kind": "music", "volume_linear": 0.50},
	"music.victory": {"path": "", "kind": "music", "volume_linear": 0.55, "loop": false},
	"music.defeat": {"path": "", "kind": "music", "volume_linear": 0.50, "loop": false},
	"ui.confirm": {"path": "", "bus": "UI"},
	"ui.cancel": {"path": "", "bus": "UI"},
	"player.action": {"path": "", "bus": "SFX"},
	"fusion.transform": {"path": "", "bus": "SFX"},
	"fusion.transform.tier3": {"path": "", "bus": "SFX"},
	"fusion.transform.tier4": {"path": "", "bus": "SFX"},
	"fusion.sting": {"path": "", "bus": "SFX"},
	"ultimate.cast": {"path": "", "bus": "SFX"},
	"enemy.impact": {"path": "", "bus": "SFX"},
	# Attack voice: strike style + element layer + result feedback
	# (Chen 2026-12-22). All synthesized below; no audio assets.
	"attack.claw": {"path": "", "bus": "SFX"}, "attack.bite": {"path": "", "bus": "SFX"},
	"attack.peck": {"path": "", "bus": "SFX"}, "attack.ram": {"path": "", "bus": "SFX"},
	"attack.cannon": {"path": "", "bus": "SFX"}, "attack.pierce": {"path": "", "bus": "SFX"},
	"attack.slash": {"path": "", "bus": "SFX"}, "attack.dive": {"path": "", "bus": "SFX"},
	"attack.blast": {"path": "", "bus": "SFX"}, "attack.beam": {"path": "", "bus": "SFX"},
	"attack.barrage": {"path": "", "bus": "SFX"}, "attack.holyblade": {"path": "", "bus": "SFX"},
	"attack.ice": {"path": "", "bus": "SFX"}, "attack.storm": {"path": "", "bus": "SFX"},
	"attack.howl": {"path": "", "bus": "SFX"}, "attack.flash": {"path": "", "bus": "SFX"},
	"attack.mist": {"path": "", "bus": "SFX"}, "attack.heal": {"path": "", "bus": "SFX"},
	"attack.buff": {"path": "", "bus": "SFX"},
	"element.fire": {"path": "", "bus": "SFX"}, "element.water": {"path": "", "bus": "SFX"},
	"element.wind": {"path": "", "bus": "SFX"}, "element.thunder": {"path": "", "bus": "SFX"},
	"element.earth": {"path": "", "bus": "SFX"}, "element.light": {"path": "", "bus": "SFX"},
	"result.hit": {"path": "", "bus": "SFX"}, "result.evade": {"path": "", "bus": "SFX"},
	"result.crit": {"path": "", "bus": "SFX"}, "result.shield": {"path": "", "bus": "SFX"},
	"result.defeat": {"path": "", "bus": "SFX"}, "result.reaction": {"path": "", "bus": "SFX"},
	# Story comic voices (Chen 2027-01-02): typewriter tick + per-speaker
	# mechanical blips, synthesized below; no audio assets.
	"story.tick": {"path": "", "bus": "SFX"},
	"story.voice.tiger": {"path": "", "bus": "SFX"}, "story.voice.wolf": {"path": "", "bus": "SFX"},
	"story.voice.eagle": {"path": "", "bus": "SFX"}, "story.voice.turtle": {"path": "", "bus": "SFX"},
	"story.voice.rhino": {"path": "", "bus": "SFX"}, "story.voice.fox": {"path": "", "bus": "SFX"},
	"story.voice.commander": {"path": "", "bus": "SFX"}, "story.voice.adjutant": {"path": "", "bus": "SFX"},
	"story.voice.boss": {"path": "", "bus": "SFX"}, "story.voice.system": {"path": "", "bus": "SFX"},
	"story.voice.resonance": {"path": "", "bus": "SFX"}, "story.voice.alert": {"path": "", "bus": "SFX"},
	"score.reward": {"path": "", "bus": "SFX"},
	"game.pause": {"path": "", "bus": "UI"},
	"game.victory": {"path": "", "bus": "SFX"},
	"game.defeat": {"path": "", "bus": "SFX"},
}

var _streams: Dictionary = {}
var _music_players: Array[BrowserBgmPlayer] = []
var _sfx_players: Array[AudioStreamPlayer] = []
var _ui_players: Array[AudioStreamPlayer] = []
var _music_index := 0
var _music_cue := ""
var _pending_music_cue := ""
var _requested_music_cue := ""
var _last_spoken := {}
var _last_attack_audio := {}
var _cue_last_msec := {}
var _sine_table := PackedFloat32Array()
var _unlocked := false
var _headless := false
var _paused := false
var _music_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_headless = DisplayServer.get_name() == "headless"
	_ensure_buses()
	for index: int in 2:
		var player := BrowserBgmPlayer.new()
		player.name = "Music%d" % index
		player.bus = "Music"
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.force_loop = true
		add_child(player)
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		player.finished.connect(_on_music_finished.bind(player))
		_music_players.append(player)
	for index: int in MAX_SFX_VOICES:
		_sfx_players.append(_make_player("Sfx%d" % index, "SFX"))
	for index: int in MAX_UI_VOICES:
		_ui_players.append(_make_player("Ui%d" % index, "UI"))
	_load_streams()
	# Restore the player's BGM / attack-SFX toggles (Chen 2026-12-22)
	# before listening for changes, so loading does not rewrite the save.
	var saved_audio := SaveStore.get_audio_settings()
	TuningStore.set_value("audio.music.enabled", bool(saved_audio.get("music_enabled", true)), false)
	TuningStore.set_value("audio.attack_sfx.enabled", bool(saved_audio.get("attack_sfx_enabled", true)), false)
	TuningStore.value_changed.connect(_on_tuning_changed)
	_apply_bus_settings()


func _exit_tree() -> void:
	release_streams()


func release_streams() -> void:
	stop_music(0.0)
	for player: AudioStreamPlayer in _sfx_players + _ui_players:
		player.stop()
		player.stream = null
	for stream: AudioStream in _streams.values():
		BrowserBgmPlayer.release_cached_stream(stream)
	_streams.clear()


func register_cue(cue_id: String, resource_path: String) -> bool:
	if not CUES.has(cue_id):
		return false
	# Avoid load() on empty/missing paths. Missing audio is expected.
	if resource_path.is_empty() or not ResourceLoader.exists(resource_path):
		unregister_cue(cue_id)
		return false
	var stream := ResourceLoader.load(resource_path) as AudioStream
	return register_stream(cue_id, stream)


func register_stream(cue_id: String, stream: AudioStream) -> bool:
	if not CUES.has(cue_id):
		return false
	unregister_cue(cue_id)
	if stream == null:
		return false
	_streams[cue_id] = stream
	return true


func unregister_cue(cue_id: String) -> void:
	if cue_id == _music_cue:
		stop_music(0.0)
	var old_stream: AudioStream = _streams.get(cue_id)
	if old_stream != null:
		for players in [_music_players, _sfx_players, _ui_players]:
			for player in players:
				if player.stream == old_stream:
					player.stop()
					player.stream = null
		BrowserBgmPlayer.release_cached_stream(old_stream)
	_streams.erase(cue_id)


func unlock_audio() -> void:
	# Called from a real button/input gesture; no dummy cue is required.
	# Browsers block audio before that gesture, so the title track requested
	# at boot is remembered and starts on the player's first tap/click.
	var was_locked := not _unlocked
	_unlocked = true
	if was_locked and OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		# Prime speechSynthesis inside the gesture (Chen 2027-01-02):
		# iPhone Safari loads voices asynchronously and only speaks after
		# user interaction, so warm the voice list up on first tap.
		Engine.get_singleton("JavaScriptBridge").eval(
			"if ('speechSynthesis' in window) { speechSynthesis.getVoices(); speechSynthesis.onvoiceschanged = () => speechSynthesis.getVoices(); }")
	if was_locked and not _pending_music_cue.is_empty():
		var cue_id := _pending_music_cue
		_pending_music_cue = ""
		play_music(cue_id, 0.6)


func play_music(cue_id: String, crossfade_seconds: float = 0.35) -> bool:
	var stream: AudioStream = _streams.get(cue_id)
	if stream == null or CUES.get(cue_id, {}).get("kind", "") != "music":
		stop_music(0.0)
		return false
	# Remember the scene's track even while BGM is switched off, so
	# turning it back on resumes the right music immediately.
	_requested_music_cue = cue_id
	if not is_music_enabled():
		_pending_music_cue = cue_id
		_music_cue = ""
		_kill_music_tween()
		for player: BrowserBgmPlayer in _music_players:
			player.stop()
			player.stream = null
		return false
	if not _unlocked and not _headless:
		_pending_music_cue = cue_id
		return false
	_pending_music_cue = ""
	var target_db := linear_to_db(maxf(0.01, cue_volume_linear(cue_id)))
	var current: BrowserBgmPlayer = _music_players[_music_index]
	if current.stream == stream and (current.playing or _headless):
		_music_cue = cue_id
		return true
	_kill_music_tween()
	var old_player := current
	_music_index = 1 - _music_index
	var next_player: BrowserBgmPlayer = _music_players[_music_index]
	next_player.stop()
	next_player.force_loop = bool(CUES.get(cue_id, {}).get("loop", true))
	next_player.stream = stream
	next_player.volume_db = -40.0 if old_player.playing else target_db
	_music_cue = cue_id
	if _headless:
		old_player.stop()
		old_player.stream = null
		return true
	next_player.play()
	_music_tween = create_tween().set_parallel(true)
	_music_tween.tween_property(next_player, "volume_db", target_db, maxf(0.0, crossfade_seconds))
	if old_player.playing:
		_music_tween.tween_property(old_player, "volume_db", -40.0, maxf(0.0, crossfade_seconds))
		_music_tween.chain().tween_callback(func() -> void:
			old_player.stop()
			old_player.stream = null
		)
	return true


func stop_music(fade_seconds: float = 0.25) -> void:
	_music_cue = ""
	_pending_music_cue = ""
	_requested_music_cue = ""
	_kill_music_tween()
	if fade_seconds <= 0.0 or _headless:
		for player: BrowserBgmPlayer in _music_players:
			player.stop()
			player.stream = null
		return
	_music_tween = create_tween().set_parallel(true)
	for player: BrowserBgmPlayer in _music_players:
		_music_tween.tween_property(player, "volume_db", -40.0, fade_seconds)
	_music_tween.chain().tween_callback(func() -> void:
		for player: BrowserBgmPlayer in _music_players:
			player.stop()
			player.stream = null
	)


func _kill_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null


func is_music_enabled() -> bool:
	return bool(TuningStore.get_value("audio.music.enabled", true))


func is_attack_sfx_enabled() -> bool:
	return bool(TuningStore.get_value("audio.attack_sfx.enabled", true))


func set_music_enabled(enabled: bool) -> bool:
	return TuningStore.set_value("audio.music.enabled", enabled)


func set_attack_sfx_enabled(enabled: bool) -> bool:
	return TuningStore.set_value("audio.attack_sfx.enabled", enabled)


static func is_attack_sfx_cue(cue_id: String) -> bool:
	# The attack-SFX switch covers combat voices: strike, element layer,
	# result feedback, fusion/ultimate mechanical sounds and impacts.
	# Menu UI cues stay audible so navigation still gives feedback.
	return cue_id.begins_with("attack.") or cue_id.begins_with("element.") \
		or cue_id.begins_with("result.") or cue_id.begins_with("fusion.") \
		or cue_id.begins_with("story.") \
		or cue_id == "ultimate.cast" or cue_id == "enemy.impact"


func _stop_attack_sfx() -> void:
	for player: AudioStreamPlayer in _sfx_players:
		if is_attack_sfx_cue(str(player.get_meta("cue_id", ""))):
			player.stop()
			player.stream = null
	# Skill-name voice is part of the attack presentation.
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		Engine.get_singleton("JavaScriptBridge").eval("if ('speechSynthesis' in window) speechSynthesis.cancel();")
	elif DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		DisplayServer.tts_stop()


func play_cue(cue_id: String, pitch_scale: float = 1.0, volume_db: float = 0.0) -> bool:
	var stream: AudioStream = _streams.get(cue_id)
	if stream == null or CUES.get(cue_id, {}).get("kind", "") == "music":
		return false
	if is_attack_sfx_cue(cue_id) and not is_attack_sfx_enabled():
		return false
	if not _unlocked and not _headless:
		return false
	# Area skills report one damage event per victim in the same beat;
	# collapse identical result feedback so it reads as one impact, not
	# a stack of clipped copies. Distinct results still layer.
	if cue_id.begins_with("result."):
		var now := Time.get_ticks_msec()
		if now - int(_cue_last_msec.get(cue_id, -1000)) < 90:
			return true
		_cue_last_msec[cue_id] = now
	if _headless:
		return true
	var cue: Dictionary = CUES[cue_id]
	var players := _ui_players if str(cue.get("bus", "SFX")) == "UI" else _sfx_players
	var player := _claim_voice(players)
	player.set_meta("cue_id", cue_id)
	player.stream = stream
	player.volume_db = clampf(volume_db, -24.0, 0.0)
	player.pitch_scale = clampf(pitch_scale, 0.75, 1.35)
	player.play()
	return true


const ATTACK_STYLES: Array[String] = ["claw", "bite", "peck", "ram", "cannon",
	"pierce", "slash", "dive", "blast", "beam", "barrage", "holyblade",
	"ice", "storm", "howl", "flash", "mist", "heal", "buff"]
const ATTACK_ELEMENTS: Array[String] = ["fire", "water", "wind", "thunder", "earth", "light"]


func last_attack_audio() -> Dictionary:
	return _last_attack_audio.duplicate()


func play_attack(style: String, element: String = "") -> bool:
	## One attack = its strike voice (claw/cannon/beam...) with the
	## element layer underneath at lower gain, so a fire claw and a
	## thunder claw are recognizably different attacks.
	var safe_style := style if ATTACK_STYLES.has(style) else "flash"
	var safe_element := element if ATTACK_ELEMENTS.has(element) else ""
	_last_attack_audio = {"style": safe_style, "element": safe_element,
		"style_cue": "attack." + safe_style,
		"element_cue": "element." + safe_element if not safe_element.is_empty() else ""}
	var played := play_cue("attack." + safe_style, randf_range(0.97, 1.03))
	if not safe_element.is_empty():
		played = play_cue("element." + safe_element, randf_range(0.98, 1.02), -9.0) or played
	return played



# --- robotic skill-name voice (Chen 2026-12-22) -----------------------------
# The skill name is already localized by the battle event, so the voice reads
# it in the player's current language (all five). Web uses speechSynthesis
# with a low pitch / deliberate rate for a mechanical announcer feel; native
# builds use Godot TTS. No voice asset ships and nothing is recorded.
const VOICE_LOCALES := {
	"zh_TW": "zh-TW", "zh_CN": "zh-CN", "en": "en-US", "ja": "ja-JP", "ko": "ko-KR",
}


static func voice_locale_for(locale: String) -> String:
	return str(VOICE_LOCALES.get(locale, "en-US"))


func last_spoken() -> Dictionary:
	return _last_spoken.duplicate()


func speak_skill(skill_name: String) -> bool:
	var text := skill_name.strip_edges()
	if text.is_empty() or bool(TuningStore.get_value("audio.master.muted", false)) or not is_attack_sfx_enabled():
		return false
	if not _unlocked and not _headless:
		return false
	var lang := voice_locale_for(I18n.current_locale())
	# At 2x battle speed the callout speaks faster so it never lags
	# behind the next strike (cancel() below already prevents overlap).
	var rate := 0.92 * (1.4 if SaveStore.get_battle_speed() >= 1.5 else 1.0)
	_last_spoken = {"text": text, "lang": lang, "pitch": 0.45, "rate": rate}
	if _headless:
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		var script := """
(() => {
  if (!('speechSynthesis' in window)) return false;
  const u = new SpeechSynthesisUtterance(%s);
  u.lang = %s; u.pitch = 0.45; u.rate = %s; u.volume = 0.9;
  const voices = speechSynthesis.getVoices();
  const pick = voices.find(v => v.lang === u.lang) || voices.find(v => v.lang && v.lang.startsWith(u.lang.slice(0,2)));
  if (pick) u.voice = pick;
  speechSynthesis.cancel();
  speechSynthesis.speak(u);
  return true;
})()
""" % [JSON.stringify(text), JSON.stringify(lang), str(rate)]
		return bool(js.eval(script))
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language(lang)
		if voices.is_empty():
			voices = DisplayServer.tts_get_voices_for_language(lang.substr(0, 2))
		var voice_id := str(voices[0]) if not voices.is_empty() else ""
		DisplayServer.tts_stop()
		DisplayServer.tts_speak(text, voice_id, 80, 0.45, rate)
		return true
	return false

# --- story comic mechanical voices (Chen 2027-01-02) ------------------------
# Special story segments type out with a light mechanical tick and a
# per-speaker voice blip: each beast / role has its own pitch and wave,
# and each of the five languages shifts the timbre (pitch + blip pace),
# matching the localized feel of the robotic skill-name voice above.
# All synthesized; the attack-SFX switch silences them like skill voice.
const STORY_VOICES := {
	"tiger": {"midi": 45, "wave": 2, "gain": 0.50}, # 烈虎 low, saw growl
	"wolf": {"midi": 52, "wave": 1, "gain": 0.42}, # 疾風狼 keen pluck
	"eagle": {"midi": 64, "wave": 1, "gain": 0.36}, # 蒼雷鷹 bright
	"turtle": {"midi": 41, "wave": 3, "gain": 0.52}, # 玄龜 deep soft pad
	"rhino": {"midi": 38, "wave": 2, "gain": 0.55}, # 鐵犀 heaviest
	"fox": {"midi": 69, "wave": 3, "gain": 0.34}, # 幻狐 light, gentle
	"commander": {"midi": 55, "wave": 1, "gain": 0.42},
	"adjutant": {"midi": 62, "wave": 3, "gain": 0.36},
	"boss": {"midi": 36, "wave": 2, "gain": 0.58}, # 首領威壓
	"system": {"midi": 72, "wave": 0, "gain": 0.30}, # 系統播報電子音
	"resonance": {"midi": 76, "wave": 3, "gain": 0.30}, # 共鳴心聲空靈
	"alert": {"midi": 33, "wave": 2, "gain": 0.55}, # 不明AI
}
const STORY_LOCALE_TONE := {
	"zh_TW": {"pitch": 1.00, "pace_ms": 95},
	"zh_CN": {"pitch": 0.96, "pace_ms": 100},
	"en": {"pitch": 0.90, "pace_ms": 85}, # deeper announcer
	"ja": {"pitch": 1.08, "pace_ms": 80}, # brighter, hotter
	"ko": {"pitch": 1.03, "pace_ms": 90},
}

var _last_story_audio := {}
var _story_blip_msec := -1000
var _story_tick_msec := -1000
var _story_phrase_generation := 0
# Story BGM ducking (Chen 2027-01-02): while any story dialogue or comic
# segment is on screen the music bus eases down to 25% of its normal
# level so the mechanical voices sit on top, then eases back when the
# segment ends. Reference-counted so overlapping segments never restore
# early; the music switch still mutes outright when off.
const STORY_DUCK_LINEAR := 0.25
# Chen 2027-01-02 playtest: only the typewriter tick was audible. The
# voice blips sat at -10/-12 dB with low fundamentals a phone speaker
# barely reproduces, while the bright tick cut through. Voice now sits
# well above the tick and the ducked BGM; tick drops under the voice.
const STORY_VOICE_DB := -4.0
const STORY_LINE_DB := -5.0
const STORY_TICK_DB := -23.0
# Chen 2027-01-02 BGM picks: 5 epic-light choir/strings = general,
# 3 orchestral march = battle, 1 hot-blooded mecha OP = stage select.
const TITLE_BPM := 112.0
const BATTLE_BPM := 132.0
const STAGE_BPM := 152.0
const BOSS_BPM := 150.0
const TRIAL_BPM := 96.0
const CLIMAX_BPM := 132.0
var _story_duck_refs := 0
var _story_duck_factor := 1.0


func _process(delta: float) -> void:
	advance_story_duck(delta)


## Ease the duck factor toward its target; split out of _process so the
## headless suite can drive it deterministically.
func advance_story_duck(delta: float) -> void:
	var target := story_duck_target()
	if is_equal_approx(_story_duck_factor, target):
		return
	# Frame-rate independent smoothing, roughly a 0.45s settle.
	var weight := 1.0 - exp(-7.0 * maxf(delta, 0.0))
	_story_duck_factor = lerpf(_story_duck_factor, target, weight)
	if absf(_story_duck_factor - target) < 0.005:
		_story_duck_factor = target
	_apply_bus_settings()


func story_duck_target() -> float:
	return STORY_DUCK_LINEAR if _story_duck_refs > 0 else 1.0


func story_duck_factor() -> float:
	return _story_duck_factor


func story_duck_active() -> bool:
	return _story_duck_refs > 0


func begin_story_duck() -> void:
	_story_duck_refs += 1


func end_story_duck() -> void:
	_story_duck_refs = maxi(0, _story_duck_refs - 1)


# Comic climax segments get their own track (Chen pick: prog-rock 7/8);
# the scene track underneath is remembered and restored afterwards.
var _pre_story_music_cue := ""


func begin_story_climax_music() -> void:
	if _requested_music_cue != "music.story_climax" and not _requested_music_cue.is_empty():
		_pre_story_music_cue = _requested_music_cue
	play_music("music.story_climax", 0.8)


func end_story_climax_music() -> void:
	if _requested_music_cue == "music.story_climax" and not _pre_story_music_cue.is_empty():
		play_music(_pre_story_music_cue, 0.8)
	_pre_story_music_cue = ""


static func story_voice_profile(speaker: String, alert: bool = false) -> String:
	if speaker.contains("共鳴"):
		return "resonance"
	if alert or speaker == "不明AI" or speaker == "神秘存在":
		return "alert"
	var base := speaker.split("（")[0]
	var by_name := {"烈虎": "tiger", "疾風狼": "wolf", "蒼雷鷹": "eagle", "玄龜": "turtle",
		"鐵犀": "rhino", "幻狐": "fox", "指揮官": "commander", "副官": "adjutant",
		"鋼牙鱷王": "boss", "暴君熊皇": "boss", "雙刀劍豪機神": "boss", "守層領主": "boss"}
	if by_name.has(base):
		return str(by_name[base])
	if speaker.begins_with("系統") or speaker.begins_with("旁白"):
		return "system"
	return "commander"


static func story_locale_tone(locale: String) -> Dictionary:
	return (STORY_LOCALE_TONE.get(locale, STORY_LOCALE_TONE["en"]) as Dictionary).duplicate()


func last_story_audio() -> Dictionary:
	return _last_story_audio.duplicate()


## One short mechanical voice blip for the current speaker, throttled to
## the language's pace so fast typing never stacks into noise.
func play_story_blip(speaker: String, alert: bool = false, force: bool = false, volume_db: float = STORY_VOICE_DB) -> bool:
	var profile := story_voice_profile(speaker, alert)
	var locale := I18n.current_locale()
	var tone := story_locale_tone(locale)
	_last_story_audio = {"profile": profile, "locale": locale,
		"pitch": float(tone.pitch), "pace_ms": int(tone.pace_ms),
		"cue": "story.voice." + profile, "kind": "blip", "volume_db": volume_db}
	if bool(TuningStore.get_value("audio.master.muted", false)) or not is_attack_sfx_enabled():
		return false
	var now := Time.get_ticks_msec()
	if not force and now - _story_blip_msec < int(tone.pace_ms):
		return true # throttled, not an error
	_story_blip_msec = now
	return play_cue("story.voice." + profile, float(tone.pitch) * randf_range(0.98, 1.02), volume_db)


## Ordinary dialogue-box story line (Chen 2027-01-02): no typewriter, so
## the speaker speaks one short mechanical phrase as the line appears —
## 2-4 blips scaled by line length, quieter than the comic voices so it
## never stacks over attack sounds. Advancing quickly cancels the rest
## of the previous phrase; reduced motion keeps a single prompt blip.
func play_story_line(speaker: String, alert: bool = false, text_length: int = 0) -> bool:
	_story_phrase_generation += 1
	var generation := _story_phrase_generation
	var profile := story_voice_profile(speaker, alert)
	var locale := I18n.current_locale()
	var tone := story_locale_tone(locale)
	var blips := clampi(2 + text_length / 28, 2, 4)
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		blips = 1
	_last_story_audio = {"profile": profile, "locale": locale,
		"pitch": float(tone.pitch), "pace_ms": int(tone.pace_ms),
		"cue": "story.voice." + profile, "kind": "line", "blips": blips}
	if bool(TuningStore.get_value("audio.master.muted", false)) or not is_attack_sfx_enabled():
		return false
	if not play_story_blip(speaker, alert, true, STORY_LINE_DB):
		return false
	_last_story_audio["kind"] = "line"
	_last_story_audio["blips"] = blips
	if _headless or blips <= 1:
		return true
	_speak_story_phrase(speaker, alert, blips - 1, generation)
	return true


func _speak_story_phrase(speaker: String, alert: bool, remaining: int, generation: int) -> void:
	var pace := float(story_locale_tone(I18n.current_locale()).pace_ms) / 1000.0
	await get_tree().create_timer(pace * 1.6).timeout
	if generation != _story_phrase_generation or remaining <= 0:
		return
	play_story_blip(speaker, alert, true, STORY_LINE_DB)
	if remaining > 1:
		_speak_story_phrase(speaker, alert, remaining - 1, generation)


## Stop any in-flight dialogue phrase (skip / segment end).
func stop_story_voice() -> void:
	_story_phrase_generation += 1
	_cancel_speech()


func _cancel_speech() -> void:
	if _headless:
		return
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		Engine.get_singleton("JavaScriptBridge").eval(
			"if ('speechSynthesis' in window) speechSynthesis.cancel();")
	elif DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		DisplayServer.tts_stop()


# --- story TTS: the line is actually read aloud (Chen 2027-01-02) ---------
# Chen asked why the voice does not just read the words. Web speaks the
# full localized line via speechSynthesis in the current language (all
# five), character flavored by pitch/rate; when no voice for that
# language exists (or off-web without TTS) it returns false and the
# caller falls back to the mechanical blips, never silence.
const STORY_TTS_VOICES := {
	"tiger": {"pitch": 0.65, "rate": 0.92}, # 烈虎 low, deliberate
	"wolf": {"pitch": 0.85, "rate": 1.05}, # 疾風狼 keen, quick
	"eagle": {"pitch": 1.10, "rate": 1.05}, # 蒼雷鷹 bright
	"turtle": {"pitch": 0.55, "rate": 0.85}, # 玄龜 deep, slow
	"rhino": {"pitch": 0.45, "rate": 0.82}, # 鐵犀 heaviest
	"fox": {"pitch": 1.35, "rate": 0.95}, # 幻狐 high, gentle
	"commander": {"pitch": 0.80, "rate": 1.00},
	"adjutant": {"pitch": 1.15, "rate": 1.00},
	"boss": {"pitch": 0.40, "rate": 0.85}, # 首領威壓
	"system": {"pitch": 0.90, "rate": 1.00}, # 系統播報平穩
	"resonance": {"pitch": 1.20, "rate": 0.88}, # 共鳴心聲稍慢空靈
	"alert": {"pitch": 0.35, "rate": 0.90}, # 不明AI
}


static func story_tts_voice(profile: String) -> Dictionary:
	return (STORY_TTS_VOICES.get(profile, STORY_TTS_VOICES["commander"]) as Dictionary).duplicate()


## Strip placeholders / markup and stage directions so the voice reads
## words, not syntax or actions: {趴下} / （突然回頭，九尾全張）style
## action notes stay on the subtitle but are never read aloud
## (Chen 2027-01-02). Quote marks go too; TTS pauses oddly on them.
static func clean_spoken_text(text: String) -> String:
	var out := text
	for pattern: String in ["\\{[^}]*\\}", "｛[^｝]*｝", "\\[[^\\]]*\\]",
			"（[^）]*）", "\\([^)]*\\)", "%[sdif]", "\\*+", "[『』「」“”]"]:
		var re := RegEx.new()
		if re.compile(pattern) == OK:
			out = re.sub(out, "", true)
	out = out.replace("——", "，").replace("--", "，")
	return out.strip_edges().lstrip("，、；：").strip_edges()


## Baseline TTS reading speed at rate 1.0, spoken characters per
## second per language (browser voices, measured feel).
const STORY_TTS_CHARS_PER_SEC := {
	"zh_TW": 5.0, "zh_CN": 5.0, "en": 14.0, "ja": 6.0, "ko": 5.5,
}
const STORY_TTS_RATE_MIN := 1.10 # always a touch faster than default
const STORY_TTS_RATE_MAX := 2.10 # cap: faster stops being intelligible


## Seconds the subtitle spends on screen for a line: typewriter time
## (same pacing constants as MangaPage) plus the read rest. Used when
## the caller does not pass the real on-screen duration.
static func story_subtitle_seconds(text: String) -> float:
	var type_time := 0.0
	var weighted := 0.0
	var action_depth := 0
	for i in range(text.length()):
		var code := text.unicode_at(i)
		var cjk := (code >= 0x2E80 and code <= 0x9FFF) or (code >= 0xAC00 and code <= 0xD7AF) \
			or (code >= 0xF900 and code <= 0xFAFF) or (code >= 0xFF00 and code <= 0xFF65)
		var ch := text[i]
		if "{｛（(［[".contains(ch):
			action_depth += 1
		var in_action := action_depth > 0
		if "}｝）)］]".contains(ch):
			action_depth = maxi(action_depth - 1, 0)
		# Action notes flash in fast on the subtitle (Chen 2027-01-02),
		# so they barely count toward the voice sync target either.
		var factor := 0.12 if in_action else 1.0
		type_time += (0.038 if cjk else 0.013) * factor
		weighted += (1.0 if cjk else 0.45) * factor
		if "。！？.!?…".contains(ch):
			type_time += 0.18 * factor
		elif "，、,;；：:\n".contains(ch):
			type_time += 0.10 * factor
	return type_time + clampf(0.65 + weighted * 0.022, 0.9, 2.2)


## TTS rate so the voice finishes about when the subtitle does
## (Chen 2027-01-02 "加快，跟字幕一樣速度"): needed speed from the
## spoken length over the on-screen seconds, character flavour kept
## as a relative factor, clamped so it never races past intelligible.
static func story_tts_rate(locale: String, spoken: String,
		target_seconds: float, profile: String) -> float:
	var cps := float(STORY_TTS_CHARS_PER_SEC.get(locale, 6.0))
	var target := maxf(target_seconds, 0.4)
	var needed := float(maxi(spoken.length(), 1)) / (cps * target)
	var flavour := float(story_tts_voice(profile).rate)
	return clampf(needed * flavour, STORY_TTS_RATE_MIN, STORY_TTS_RATE_MAX)


## Read the full story line aloud in the current language. Returns
## false when TTS is unavailable for that language so the caller can
## fall back to mechanical blips. Advancing cancels the previous line
## (cancel before speak), so lines never stack.
func speak_story_text(speaker: String, alert: bool, text: String,
		target_seconds: float = 0.0) -> bool:
	var profile := story_voice_profile(speaker, alert)
	# System / narration goes back to the electronic beep-beep typing
	# sound, never read aloud (Chen 2027-01-02). Returning true keeps
	# callers from layering a second fallback phrase on top; the manga
	# typewriter tick already ticks under it.
	if profile == "system":
		_cancel_speech()
		var played := play_story_line(speaker, alert, text.length())
		_last_story_audio["kind"] = "system_beep"
		return played
	var spoken := clean_spoken_text(text)
	if spoken.is_empty():
		return false
	if bool(TuningStore.get_value("audio.master.muted", false)) or not is_attack_sfx_enabled():
		return false
	if not _unlocked and not _headless:
		return false
	_story_phrase_generation += 1 # cancel any blip phrase in flight
	var voice := story_tts_voice(profile)
	var locale := I18n.current_locale()
	var lang := voice_locale_for(locale)
	var target := target_seconds if target_seconds > 0.0 else story_subtitle_seconds(text)
	var rate := story_tts_rate(locale, spoken, target, profile)
	_last_story_audio = {"profile": profile, "locale": locale,
		"kind": "tts", "text": spoken, "lang": lang,
		"pitch": float(voice.pitch), "rate": rate, "target_seconds": target}
	if _headless:
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		var script := """
(() => {
  if (!('speechSynthesis' in window)) return false;
  const lang = %s;
  const norm = s => (s || '').replace('_', '-').toLowerCase();
  const voices = speechSynthesis.getVoices();
  const pick = voices.find(v => norm(v.lang) === norm(lang))
    || voices.find(v => norm(v.lang).startsWith(norm(lang).slice(0, 2)));
  if (!pick) return false;
  const u = new SpeechSynthesisUtterance(%s);
  u.lang = lang; u.voice = pick;
  u.pitch = %s; u.rate = %s; u.volume = 1.0;
  speechSynthesis.cancel();
  if (speechSynthesis.paused) speechSynthesis.resume();
  speechSynthesis.speak(u);
  return true;
})()
""" % [JSON.stringify(lang), JSON.stringify(spoken),
			str(float(voice.pitch)), str(rate)]
		return bool(js.eval(script))
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language(lang)
		if voices.is_empty():
			voices = DisplayServer.tts_get_voices_for_language(lang.substr(0, 2))
		if voices.is_empty():
			return false
		DisplayServer.tts_stop()
		DisplayServer.tts_speak(spoken, str(voices[0]), 100,
			float(voice.pitch), rate)
		return true
	return false


# Result shout (Chen 2027-01-02): victory/defeat called out in the
# player's language over the ~3s result sting, majestic low pitch.
# Attack-SFX switch silences it; no voice for the language = music only.
const RESULT_SHOUTS := {
	"zh_TW": {"victory": "勝利", "defeat": "敗北"},
	"zh_CN": {"victory": "胜利", "defeat": "败北"},
	"en": {"victory": "VICTORY", "defeat": "DEFEAT"},
	"ja": {"victory": "勝利", "defeat": "敗北"},
	"ko": {"victory": "승리", "defeat": "패배"},
}


static func result_shout_text(locale: String, victory: bool) -> String:
	var words: Dictionary = RESULT_SHOUTS.get(locale, RESULT_SHOUTS["en"])
	return str(words.get("victory" if victory else "defeat", ""))


func speak_result(victory: bool) -> bool:
	var locale := I18n.current_locale()
	var text := result_shout_text(locale, victory)
	var lang := voice_locale_for(locale)
	var pitch := 0.45 if victory else 0.40
	var rate := 0.9 if victory else 0.8
	_last_story_audio = {"kind": "result_shout", "text": text, "lang": lang,
		"locale": locale, "pitch": pitch, "rate": rate, "victory": victory}
	if bool(TuningStore.get_value("audio.master.muted", false)) or not is_attack_sfx_enabled():
		return false
	if not _unlocked and not _headless:
		return false
	if _headless:
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		var script := """
(() => {
  if (!('speechSynthesis' in window)) return false;
  const lang = %s;
  const norm = s => (s || '').replace('_', '-').toLowerCase();
  const voices = speechSynthesis.getVoices();
  const pick = voices.find(v => norm(v.lang) === norm(lang))
    || voices.find(v => norm(v.lang).startsWith(norm(lang).slice(0, 2)));
  if (!pick) return false;
  const u = new SpeechSynthesisUtterance(%s);
  u.lang = lang; u.voice = pick;
  u.pitch = %s; u.rate = %s; u.volume = 1.0;
  speechSynthesis.cancel();
  if (speechSynthesis.paused) speechSynthesis.resume();
  speechSynthesis.speak(u);
  return true;
})()
""" % [JSON.stringify(lang), JSON.stringify(text), str(pitch), str(rate)]
		return bool(js.eval(script))
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language(lang)
		if voices.is_empty():
			voices = DisplayServer.tts_get_voices_for_language(lang.substr(0, 2))
		if voices.is_empty():
			return false
		DisplayServer.tts_stop()
		DisplayServer.tts_speak(text, str(voices[0]), 100, pitch, rate)
		return true
	return false


## Light mechanical typewriter tick under the voice blips.
func play_story_tick() -> bool:
	if bool(TuningStore.get_value("audio.master.muted", false)) or not is_attack_sfx_enabled():
		return false
	var now := Time.get_ticks_msec()
	if now - _story_tick_msec < 70:
		return true
	_story_tick_msec = now
	return play_cue("story.tick", randf_range(0.97, 1.03), STORY_TICK_DB)


func _make_story_voice_stream(profile: String) -> AudioStreamWAV:
	var spec: Dictionary = STORY_VOICES.get(profile, STORY_VOICES["commander"])
	var freq := _midi_freq(float(spec.midi))
	var dur := 0.22 if profile in ["resonance", "system"] else 0.18
	var mix := PackedFloat32Array()
	mix.resize(int((dur + 0.06) * SYNTH_RATE))
	# Formant voice body (Chen 2027-01-02): a harmonic stack weighted
	# toward the 500-1200 Hz vowel band a phone speaker reproduces
	# well, with a gentle pitch fall per syllable, so low beasts still
	# read as speaking instead of a sub-bass thump under the tick.
	_add_voice_tone(mix, 0.0, dur, freq, float(spec.gain))
	if profile in ["tiger", "rhino", "boss", "alert", "turtle"]:
		_add_tone(mix, 0.0, dur, freq * 0.5, float(spec.gain) * 0.35, 2, 0.008, 1.0)
	if profile in ["resonance", "system", "fox"]:
		_add_tone(mix, 0.01, dur, freq * 1.5, float(spec.gain) * 0.4, 3, 0.02, 0.8)
	if profile == "system":
		_add_tone(mix, dur * 0.55, dur * 0.5, freq * 1.335, float(spec.gain) * 0.8, 0, 0.004, 1.0)
	if profile == "alert":
		_add_tone(mix, 0.0, dur, freq * 1.06, float(spec.gain) * 0.45, 2, 0.006, 1.0)
	_add_noise(mix, 0.0, 0.02, 0.03, 0.6, 700 + int(freq))
	return _finish_stream(mix, 0.85, false)


## One spoken syllable: harmonics 1-8, formant-weighted, slight pitch
## fall and a soft sustain so it carries like a voice, not a beep.
func _add_voice_tone(mix: PackedFloat32Array, start: float, dur: float,
		freq: float, gain: float) -> void:
	var first := int(start * SYNTH_RATE)
	var count := int(dur * SYNTH_RATE)
	var phase := 0.0
	for n in range(count):
		var idx := first + n
		if idx < 0 or idx >= mix.size():
			continue
		var t := float(n) / SYNTH_RATE
		var k := t / dur
		var f0 := freq * lerpf(1.06, 0.94, k)
		phase += f0 / SYNTH_RATE
		var env := clampf(t / 0.014, 0.0, 1.0) * pow(clampf(1.0 - k, 0.0, 1.0), 0.65)
		var v := 0.0
		for harmonic in range(1, 9):
			var hf := f0 * float(harmonic)
			if hf > 4200.0:
				break
			var formant := exp(-pow((hf - 750.0) / 520.0, 2.0)) \
				+ 0.55 * exp(-pow((hf - 1150.0) / 420.0, 2.0))
			v += _sine(phase * float(harmonic)) * (0.35 + formant) / float(harmonic)
		mix[idx] += v * gain * env


func _make_story_tick_stream() -> AudioStreamWAV:
	var mix := PackedFloat32Array()
	mix.resize(int(0.06 * SYNTH_RATE))
	_add_noise(mix, 0.0, 0.03, 0.22, 0.8, 4242)
	_add_tone(mix, 0.0, 0.035, 1500.0, 0.08, 0, 0.002, 2.0)
	return _finish_stream(mix, 0.3, false)


func register_button(button: Button, cancel_cue: bool = false) -> void:
	if button == null or button.has_meta("audio_registered"):
		return
	button.set_meta("audio_registered", true)
	button.pressed.connect(func() -> void:
		unlock_audio()
		play_cue("ui.cancel" if cancel_cue else "ui.confirm")
	)


func set_game_paused(paused: bool) -> void:
	if _paused == paused:
		return
	_paused = paused
	_apply_bus_settings()
	if paused:
		play_cue("game.pause")


func get_cue_ids() -> Array:
	return CUES.keys()


func get_voice_capacity() -> Dictionary:
	return {"music": _music_players.size(), "sfx": _sfx_players.size(), "ui": _ui_players.size()}


func cue_volume_linear(cue_id: String) -> float:
	return float(CUES.get(cue_id, {}).get("volume_linear", 1.0))


func current_music_cue() -> String:
	return _music_cue


func pending_music_cue() -> String:
	return _pending_music_cue


func cue_stream(cue_id: String) -> AudioStream:
	return _streams.get(cue_id)


func _make_player(player_name: String, bus_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	player.bus = bus_name
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	return player


func _claim_voice(players: Array) -> AudioStreamPlayer:
	for value: Variant in players:
		var player: AudioStreamPlayer = value
		if not player.playing:
			return player
	var recycled: AudioStreamPlayer = players[0]
	recycled.stop()
	return recycled


func _load_streams() -> void:
	for cue_id: String in CUES:
		register_cue(cue_id, str(CUES[cue_id].path))
	# All music and mechanical sounds are synthesized in code (Chen
	# 2026-12-22): no audio assets to upload, no trailer audio copied, and
	# the loops ship inside the web export at a few hundred KB of PCM.
	if not _streams.has("music.title"):
		register_stream("music.title", _make_title_music())
	if not _streams.has("music.gameplay"):
		register_stream("music.gameplay", _make_battle_music())
	if not _streams.has("music.stage_select"):
		register_stream("music.stage_select", _make_stage_music())
	if not _streams.has("music.boss"):
		register_stream("music.boss", _make_boss_music())
	if not _streams.has("music.trial"):
		register_stream("music.trial", _make_trial_music())
	if not _streams.has("music.story_climax"):
		register_stream("music.story_climax", _make_story_climax_music())
	if not _streams.has("music.victory"):
		register_stream("music.victory", _make_victory_music())
	if not _streams.has("music.defeat"):
		register_stream("music.defeat", _make_defeat_music())
	if not _streams.has("fusion.sting"):
		register_stream("fusion.sting", _make_fusion_sting())
	if not _streams.has("fusion.transform"):
		register_stream("fusion.transform", _make_mechanical_stream(1.35, 2))
	if not _streams.has("fusion.transform.tier3"):
		register_stream("fusion.transform.tier3", _make_mechanical_stream(2.6, 3))
	if not _streams.has("fusion.transform.tier4"):
		register_stream("fusion.transform.tier4", _make_mechanical_stream(3.2, 4))
	if not _streams.has("ultimate.cast"):
		register_stream("ultimate.cast", _make_mechanical_stream(2.05, 3, true))
	for style: String in ATTACK_STYLES:
		if not _streams.has("attack." + style):
			register_stream("attack." + style, _make_attack_stream(style))
	for element: String in ATTACK_ELEMENTS:
		if not _streams.has("element." + element):
			register_stream("element." + element, _make_element_stream(element))
	for result: String in ["hit", "evade", "crit", "shield", "defeat", "reaction"]:
		if not _streams.has("result." + result):
			register_stream("result." + result, _make_result_stream(result))
	if not _streams.has("story.tick"):
		register_stream("story.tick", _make_story_tick_stream())
	for profile: String in STORY_VOICES:
		if not _streams.has("story.voice." + profile):
			register_stream("story.voice." + profile, _make_story_voice_stream(profile))


# --- procedural music -------------------------------------------------------
# One shared heroic motif, two light arrangements (Chen 2027-01-02:
# brighter and lighter, less heavy electronic sound): title/command is
# piano-like plucks and soft strings over D-Bm-G-A; battle keeps the
# drive with a plucked bass, soft kick/snare and a bright lead, no saw
# bass or distorted power chords.

const SYNTH_RATE := 22050


func _sine(phase: float) -> float:
	if _sine_table.is_empty():
		_sine_table.resize(2048)
		for i in range(2048):
			_sine_table[i] = sin(TAU * float(i) / 2048.0)
	return _sine_table[int(fposmod(phase, 1.0) * 2048.0) & 2047]


func _midi_freq(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


func _add_tone(mix: PackedFloat32Array, start: float, dur: float, freq: float,
		gain: float, wave: int = 0, attack: float = 0.01, decay_pow: float = 1.0) -> void:
	var first := int(start * SYNTH_RATE)
	var count := int(dur * SYNTH_RATE)
	for n in range(count):
		var idx := first + n
		if idx < 0 or idx >= mix.size():
			continue
		var t := float(n) / SYNTH_RATE
		var env := clampf(t / maxf(attack, 0.001), 0.0, 1.0)
		env *= pow(clampf(1.0 - t / dur, 0.0, 1.0), decay_pow)
		var ph := freq * t
		var v := _sine(ph)
		match wave:
			1: # plucked string (shamisen-like): bright harmonics, fast decay
				v = v * 0.7 + _sine(ph * 2.0) * 0.35 + _sine(ph * 3.0) * 0.18 + _sine(ph * 4.0) * 0.08
			2: # saw-ish synth / distorted guitar body
				v = v * 0.75 + _sine(ph * 2.0) * 0.4 + _sine(ph * 3.0) * 0.28 + _sine(ph * 4.0) * 0.16 + _sine(ph * 5.0) * 0.09
				v = clampf(v * 1.35, -1.0, 1.0)
			3: # soft pad / strings
				v = v * 0.8 + _sine(ph * 2.0) * 0.22 + _sine(ph * 0.5) * 0.3
		mix[idx] += v * gain * env


func _add_sweep(mix: PackedFloat32Array, start: float, dur: float, f0: float,
		f1: float, gain: float, wave: int = 0) -> void:
	var first := int(start * SYNTH_RATE)
	var count := int(dur * SYNTH_RATE)
	var phase := 0.0
	for n in range(count):
		var idx := first + n
		if idx < 0 or idx >= mix.size():
			continue
		var k := float(n) / maxf(1.0, float(count))
		var freq := f0 * pow(f1 / f0, k)
		phase += freq / SYNTH_RATE
		var env := sin(PI * clampf(k, 0.0, 1.0))
		var v := _sine(phase)
		if wave == 2:
			v = clampf((v * 0.8 + _sine(phase * 2.0) * 0.4 + _sine(phase * 3.0) * 0.2) * 1.3, -1.0, 1.0)
		elif wave == 1:
			v = v * 0.7 + _sine(phase * 2.0) * 0.35 + _sine(phase * 3.0) * 0.15
		mix[idx] += v * gain * env


func _noise_value(state: Array) -> float:
	# Deterministic LCG so every build renders the identical track.
	state[0] = (int(state[0]) * 1103515245 + 12345) & 0x7fffffff
	return float(state[0]) / 1073741824.0 - 1.0


func _add_noise(mix: PackedFloat32Array, start: float, dur: float, gain: float,
		brightness: float, seed_value: int) -> void:
	var first := int(start * SYNTH_RATE)
	var count := int(dur * SYNTH_RATE)
	var state := [seed_value]
	var low := 0.0
	var prev := 0.0
	for n in range(count):
		var idx := first + n
		if idx < 0 or idx >= mix.size():
			continue
		var t := float(n) / SYNTH_RATE
		var raw := _noise_value(state)
		low += (raw - low) * clampf(brightness, 0.01, 1.0)
		var high := raw - prev
		prev = raw
		var v := low * (1.0 - brightness) + high * brightness * 0.7
		var env := clampf(t / 0.004, 0.0, 1.0) * pow(clampf(1.0 - t / dur, 0.0, 1.0), 1.6)
		mix[idx] += v * gain * env


func _add_kick(mix: PackedFloat32Array, start: float, gain: float, deep: bool = false) -> void:
	_add_sweep(mix, start, 0.28 if deep else 0.18, 130.0 if deep else 150.0, 42.0, gain)
	_add_noise(mix, start, 0.05, gain * 0.25, 0.25, 1234 + int(start * 100.0))


func _finish_stream(mix: PackedFloat32Array, peak: float, loop: bool) -> AudioStreamWAV:
	var loudest := 0.001
	for v: float in mix:
		loudest = maxf(loudest, absf(v))
	var scale := peak / loudest
	var data := PackedByteArray()
	data.resize(mix.size() * 2)
	for i in range(mix.size()):
		data.encode_s16(i * 2, int(clampf(mix[i] * scale, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SYNTH_RATE
	stream.data = data
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = mix.size()
	return stream


func _make_title_music() -> AudioStreamWAV:
	# BGM5 epic-light choir + strings (Chen pick for general background):
	# slow choir pads with detuned layers, string arpeggio, soft pulse.
	var bpm := TITLE_BPM
	var beat := 60.0 / bpm
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	var roots := [50, 47, 43, 45, 50, 47, 43, 45]
	var thirds := [54, 50, 47, 49, 54, 50, 47, 49]
	var fifths := [57, 54, 50, 52, 57, 54, 50, 52]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for midi: int in [roots[bar], thirds[bar], fifths[bar]]:
			var f := _midi_freq(midi + 12)
			_add_tone(mix, t0, beat * 4.0, f, 0.05, 3, beat * 1.2, 0.25)
			_add_tone(mix, t0, beat * 4.0, f * 1.004, 0.032, 3, beat * 1.4, 0.25)
			_add_tone(mix, t0, beat * 4.0, f * 0.996, 0.032, 0, beat * 1.4, 0.25)
		_add_tone(mix, t0, beat * 3.6, _midi_freq(roots[bar] - 12), 0.1, 3, beat * 0.5, 0.4)
		_add_kick(mix, t0, 0.08)
		_add_kick(mix, t0 + beat * 2.0, 0.05)
		for eighth in range(8):
			var chord := [roots[bar] + 24, thirds[bar] + 24, fifths[bar] + 24, thirds[bar] + 36]
			_add_tone(mix, t0 + eighth * beat * 0.5, beat * 0.55, _midi_freq(chord[eighth % 4]), 0.035, 1, 0.01, 1.4)
	var motif := [74, -1, -1, 78, -1, -1, 81, -1, 78, -1, -1, 74, -1, -1, 71, -1,
		74, -1, -1, 78, -1, -1, 83, -1, 81, -1, 78, -1, 74, -1, -1, -1]
	for step in range(motif.size()):
		if motif[step] < 0:
			continue
		var t := step * beat * 0.5
		_add_tone(mix, t, beat * 1.6, _midi_freq(motif[step]), 0.09, 3, beat * 0.3, 0.8)
		_add_tone(mix, t, beat * 1.6, _midi_freq(motif[step]) * 1.003, 0.05, 0, beat * 0.35, 0.8)
	return _finish_stream(mix, 0.85, true)


func _make_battle_music() -> AudioStreamWAV:
	# BGM3 Japanese tactics orchestral march (Chen pick for battle):
	# brass stabs, string ostinato, march snare, timpani-like beats.
	var bpm := BATTLE_BPM
	var beat := 60.0 / bpm
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	var roots := [50, 50, 46, 48, 50, 50, 43, 45]
	var thirds := [53, 53, 50, 52, 53, 53, 47, 49]
	var fifths := [57, 57, 53, 55, 57, 57, 50, 52]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for eighth in range(8):
			var t := t0 + eighth * beat * 0.5
			var ost := [roots[bar] + 12, fifths[bar] + 12, roots[bar] + 24, fifths[bar] + 12]
			_add_tone(mix, t, beat * 0.4, _midi_freq(ost[eighth % 4]), 0.045, 1, 0.005, 1.3)
			_add_noise(mix, t, 0.03, 0.02 if eighth % 2 == 0 else 0.035, 0.95, 900 + bar * 47 + eighth)
		for quarter in range(4):
			_add_kick(mix, t0 + quarter * beat, 0.2, quarter == 0)
			_add_tone(mix, t0 + quarter * beat, beat * 0.5, _midi_freq(roots[bar] - 12), 0.12, 3, 0.01, 1.0)
		for snare_beat: float in [1.0, 3.0, 3.5]:
			_add_noise(mix, t0 + snare_beat * beat, 0.11, 0.11, 0.6, 700 + bar * 13 + int(snare_beat * 2.0))
		for stab: float in [0.0, 1.5, 2.0, 3.5]:
			var t := t0 + stab * beat
			for midi: int in [roots[bar] + 12, thirds[bar] + 12, fifths[bar] + 12]:
				_add_tone(mix, t, beat * 0.45, _midi_freq(midi), 0.055, 2, 0.02, 0.9)
	var lead := [74, -1, 77, 81, -1, 77, 74, 69, 74, -1, 77, 81, 82, -1, 81, 77,
		74, -1, 77, 81, -1, 86, 82, 81, 77, 81, 82, 86, 81, -1, 77, -1]
	for step in range(lead.size()):
		if lead[step] < 0:
			continue
		_add_tone(mix, step * beat * 0.5, beat * 0.85, _midi_freq(lead[step]), 0.1, 2, 0.03, 0.9)
		_add_tone(mix, step * beat * 0.5, beat * 0.85, _midi_freq(lead[step] - 12), 0.05, 3, 0.03, 0.9)
	return _finish_stream(mix, 0.88, true)


func _make_stage_music() -> AudioStreamWAV:
	# BGM1 hot-blooded mecha OP (Chen pick for stage select): guitar-like
	# power chords, driving drums, bright lead hook.
	var bpm := STAGE_BPM
	var beat := 60.0 / bpm
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	var roots := [50, 46, 43, 45, 50, 46, 48, 45]
	var fifths := [57, 53, 50, 52, 57, 53, 55, 52]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for eighth in range(8):
			var t := t0 + eighth * beat * 0.5
			_add_tone(mix, t, beat * 0.42, _midi_freq(roots[bar]), 0.11, 2, 0.003, 1.1)
			_add_tone(mix, t, beat * 0.42, _midi_freq(fifths[bar]), 0.08, 2, 0.003, 1.1)
			_add_tone(mix, t, beat * 0.42, _midi_freq(roots[bar] - 12), 0.13, 1, 0.003, 0.9)
			_add_noise(mix, t, 0.035, 0.03 if eighth % 2 == 0 else 0.055, 0.95, 300 + bar * 41 + eighth)
		for quarter in range(4):
			_add_kick(mix, t0 + quarter * beat, 0.24)
		for snare_beat: float in [1.0, 3.0]:
			_add_noise(mix, t0 + snare_beat * beat, 0.13, 0.14, 0.65, 400 + bar * 17 + int(snare_beat))
	var lead := [74, -1, 78, 81, -1, 78, 74, 71, 74, -1, 78, 81, 83, -1, 81, 78,
		74, -1, 78, 81, -1, 86, 83, 81, 78, 81, 83, 86, 81, -1, 78, -1]
	for step in range(lead.size()):
		if lead[step] < 0:
			continue
		_add_tone(mix, step * beat * 0.5, beat * 0.9, _midi_freq(lead[step]), 0.13, 2, 0.005, 1.2)
		_add_tone(mix, step * beat * 0.5, beat * 0.9, _midi_freq(lead[step] + 12), 0.04, 1, 0.005, 1.4)
	return _finish_stream(mix, 0.88, true)



func _make_boss_music() -> AudioStreamWAV:
	# Boss pick: flamenco duel (150 BPM) — Phrygian nylon-guitar strums,
	# hand claps, cajon pulse, tense lead over E-F-G-F.
	var beat := 60.0 / BOSS_BPM
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	var roots := [40, 41, 43, 41, 40, 41, 45, 43]
	var thirds := [44, 45, 47, 45, 44, 45, 48, 47]
	var fifths := [47, 48, 50, 48, 47, 48, 52, 50]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for eighth in range(8):
			var t := t0 + eighth * beat * 0.5
			# Rasgueado strum: chord tones staggered a few ms apart.
			for j in range(3):
				var midi: int = [roots[bar] + 12, thirds[bar] + 12, fifths[bar] + 12][j]
				_add_tone(mix, t + j * 0.012, beat * 0.42, _midi_freq(midi), 0.075, 1, 0.002, 1.5)
			_add_tone(mix, t, beat * 0.4, _midi_freq(roots[bar] - 12), 0.12, 1, 0.003, 1.0)
			if eighth % 2 == 1:
				_add_noise(mix, t, 0.05, 0.09, 0.9, 5100 + bar * 31 + eighth) # clap
		for quarter in range(4):
			_add_kick(mix, t0 + quarter * beat, 0.16 if quarter == 0 else 0.09)
		_add_noise(mix, t0 + beat * 3.5, 0.09, 0.1, 0.55, 5200 + bar) # cajon slap
	var lead := [76, -1, 77, 79, -1, 77, 76, 74, 76, -1, 77, 79, 81, -1, 79, 77,
		76, -1, 77, 79, -1, 83, 81, 79, 77, 79, 81, 79, 77, -1, 76, -1]
	for step in range(lead.size()):
		if lead[step] < 0:
			continue
		_add_tone(mix, step * beat * 0.5, beat * 0.8, _midi_freq(lead[step]), 0.11, 1, 0.004, 1.3)
		_add_tone(mix, step * beat * 0.5, beat * 0.8, _midi_freq(lead[step] - 12), 0.05, 1, 0.004, 1.3)
	return _finish_stream(mix, 0.88, true)


func _make_trial_music() -> AudioStreamWAV:
	# Trial tower pick: mystery ambience (96 BPM) — sparse bells over a
	# slow minor pad, soft pulse, lots of air.
	var beat := 60.0 / TRIAL_BPM
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	var roots := [45, 43, 41, 43, 45, 43, 40, 41]
	var thirds := [48, 47, 45, 47, 48, 47, 44, 45]
	var fifths := [52, 50, 48, 50, 52, 50, 47, 48]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for midi: int in [roots[bar], thirds[bar], fifths[bar]]:
			var f := _midi_freq(midi + 12)
			_add_tone(mix, t0, beat * 4.0, f, 0.045, 3, beat * 1.4, 0.2)
			_add_tone(mix, t0, beat * 4.0, f * 1.003, 0.028, 0, beat * 1.6, 0.2)
		_add_tone(mix, t0, beat * 3.8, _midi_freq(roots[bar] - 12), 0.09, 3, beat * 0.6, 0.35)
		_add_kick(mix, t0, 0.05)
	var bells := [69, -1, -1, -1, 72, -1, -1, 76, -1, -1, 74, -1, -1, -1, 72, -1,
		69, -1, -1, -1, 67, -1, -1, 72, -1, -1, 76, -1, 74, -1, -1, -1]
	for step in range(bells.size()):
		if bells[step] < 0:
			continue
		var t := step * beat * 0.5
		var f := _midi_freq(bells[step] + 12)
		_add_tone(mix, t, beat * 2.4, f, 0.07, 0, 0.003, 1.1)
		_add_tone(mix, t, beat * 1.6, f * 2.76, 0.025, 0, 0.002, 1.6)
		_add_tone(mix, t, beat * 1.2, f * 5.4, 0.01, 0, 0.001, 2.0)
	return _finish_stream(mix, 0.85, true)


func _make_story_climax_music() -> AudioStreamWAV:
	# Story climax pick: prog rock in 7/8 — driving guitar riff grouped
	# 2+2+3, tom-heavy drums, angular lead. Ducked under the voices.
	var eighth := 60.0 / CLIMAX_BPM * 0.5
	var bars := 16
	var mix := PackedFloat32Array()
	mix.resize(int(eighth * 7.0 * bars * SYNTH_RATE))
	var roots := [38, 38, 41, 43, 38, 38, 46, 43, 38, 38, 41, 43, 36, 38, 41, 43]
	for bar in range(bars):
		var t0 := bar * 7.0 * eighth
		for step in range(7):
			var t := t0 + step * eighth
			var accent := step == 0 or step == 2 or step == 4
			_add_tone(mix, t, eighth * 0.9, _midi_freq(roots[bar]), 0.13 if accent else 0.09, 2, 0.003, 1.1)
			_add_tone(mix, t, eighth * 0.9, _midi_freq(roots[bar] + 7), 0.09 if accent else 0.06, 2, 0.003, 1.1)
			_add_tone(mix, t, eighth * 0.9, _midi_freq(roots[bar] - 12), 0.12, 1, 0.003, 0.9)
			_add_noise(mix, t, 0.03, 0.05 if accent else 0.03, 0.95, 6100 + bar * 7 + step)
			if accent:
				_add_kick(mix, t, 0.22)
		_add_noise(mix, t0 + eighth * 4.0, 0.12, 0.13, 0.6, 6200 + bar)
	var lead := [74, -1, 77, -1, 81, 79, 77, 74, -1, 77, -1, 82, 81, 79,
		74, -1, 77, -1, 81, 79, 77, 86, -1, 82, -1, 81, 79, 77]
	for i in range(lead.size()):
		if lead[i] < 0:
			continue
		# Lead rides the first four bars, then the riff carries alone.
		var t := i * eighth
		_add_tone(mix, t, eighth * 1.7, _midi_freq(lead[i]), 0.1, 2, 0.01, 1.0)
		_add_tone(mix, t + eighth * 7.0 * 8.0, eighth * 1.7, _midi_freq(lead[i]), 0.1, 2, 0.01, 1.0)
	return _finish_stream(mix, 0.88, true)


func _make_victory_music() -> AudioStreamWAV:
	# Victory pick: choir shout triumph, ~3s excerpt (Chen 2027-01-02:
	# shorten to about 3 seconds, five-language shout rides on top) —
	# two choir shouts into a held final chord. One-shot, no loop.
	var mix := PackedFloat32Array()
	mix.resize(int(3.2 * SYNTH_RATE))
	var chords := [[57, 61, 64], [62, 66, 69]]
	for i in range(2):
		var t := i * 0.42
		for midi: int in chords[i]:
			var f := _midi_freq(midi + 12)
			_add_voice_tone(mix, t, 0.4, f * 0.5, 0.16)
			_add_tone(mix, t, 0.4, f, 0.05, 3, 0.03, 0.7)
		_add_kick(mix, t, 0.26, true)
		_add_noise(mix, t, 0.1, 0.1, 0.6, 7100 + i)
	var final_t := 0.9
	for midi: int in [57, 61, 64, 69]:
		var f := _midi_freq(midi + 12)
		_add_voice_tone(mix, final_t, 1.9, f * 0.5, 0.15)
		_add_tone(mix, final_t, 2.1, f, 0.06, 2, 0.04, 0.55)
		_add_tone(mix, final_t, 2.1, f * 1.004, 0.04, 3, 0.05, 0.55)
	_add_tone(mix, final_t, 2.2, _midi_freq(45), 0.14, 3, 0.03, 0.5)
	_add_kick(mix, final_t, 0.3, true)
	_add_noise(mix, final_t, 0.3, 0.12, 0.85, 7200)
	for i in range(4):
		var t := final_t + 0.12 + i * 0.12
		_add_tone(mix, t, 0.45, _midi_freq([69, 73, 76, 81][i]), 0.07, 1, 0.005, 1.4)
	return _finish_stream(mix, 0.9, false)


func _make_defeat_music() -> AudioStreamWAV:
	# Defeat pick: oboe elegy + harp, ~3s excerpt (Chen 2027-01-02) —
	# a falling oboe phrase over harp arpeggio, settling low. No loop.
	var mix := PackedFloat32Array()
	mix.resize(int(3.4 * SYNTH_RATE))
	var melody := [[69, 0.0, 0.65], [67, 0.68, 0.55], [64, 1.26, 0.7],
		[60, 2.0, 0.6], [57, 2.62, 0.75]]
	for note: Array in melody:
		_add_voice_tone(mix, float(note[1]), float(note[2]), _midi_freq(float(note[0])), 0.3)
	var arp := [45, 52, 57, 60, 57, 52, 48, 52]
	for i in range(arp.size()):
		_add_tone(mix, i * 0.36, 0.9, _midi_freq(arp[i] + 12), 0.045, 1, 0.004, 1.2)
	_add_tone(mix, 2.62, 0.78, _midi_freq(33), 0.12, 3, 0.08, 0.5)
	_add_tone(mix, 2.62, 0.78, _midi_freq(45), 0.07, 3, 0.08, 0.5)
	return _finish_stream(mix, 0.85, false)


func _make_fusion_sting() -> AudioStreamWAV:
	# Fusion pick: rock guitar riff sting under the mechanical transform
	# sound (played quieter so the two never fight), ~2.6s.
	var mix := PackedFloat32Array()
	mix.resize(int(2.6 * SYNTH_RATE))
	var riff := [50, 50, 53, 50, 55, 50, 53, 57, 50, 50, 53, 50, 60, 57, 55, 53]
	for i in range(riff.size()):
		var t := i * 0.13
		_add_tone(mix, t, 0.16, _midi_freq(riff[i]), 0.16, 2, 0.003, 1.2)
		_add_tone(mix, t, 0.16, _midi_freq(riff[i] + 7), 0.11, 2, 0.003, 1.2)
		_add_tone(mix, t, 0.16, _midi_freq(riff[i] - 12), 0.13, 1, 0.003, 1.0)
		_add_noise(mix, t, 0.03, 0.04, 0.95, 8100 + i)
		if i % 4 == 0:
			_add_kick(mix, t, 0.24)
		if i % 8 == 4:
			_add_noise(mix, t, 0.12, 0.13, 0.6, 8200 + i)
	_add_sweep(mix, 2.08, 0.4, 660.0, 1320.0, 0.12, 2)
	_add_kick(mix, 2.08, 0.3, true)
	for midi: int in [62, 69, 74]:
		_add_tone(mix, 2.08, 0.48, _midi_freq(midi), 0.1, 2, 0.004, 1.4)
	return _finish_stream(mix, 0.9, false)


# Mechanical rotation / lock-on for fusions and ultimates: accelerating gear
# ratchet, servo sweeps, rotating whoosh, heavy lock clunks, core ignition.
# Duration matches the staging (pair 1.35s, triple 2.6s, quad 3.2s, ult 2.05s).
func _make_mechanical_stream(duration: float, tier: int, ultimate: bool = false) -> AudioStreamWAV:
	var mix := PackedFloat32Array()
	mix.resize(int(duration * SYNTH_RATE))
	var lock_at := duration * 0.78
	# Servo arms swinging in, pitch rising with each tier.
	var servos := tier + (1 if ultimate else 0)
	for i in range(servos):
		var t := duration * (0.04 + 0.13 * float(i))
		_add_sweep(mix, t, duration * 0.3, 240.0 + 90.0 * i, 980.0 + 260.0 * i, 0.11, 1)
		_add_sweep(mix, t + duration * 0.05, duration * 0.26, 1200.0 + 200.0 * i, 420.0, 0.05, 0)
	# Gear ratchet: clicks accelerate as parts spin into place.
	var click_t := 0.03
	var interval := 0.11
	var click_index := 0
	while click_t < lock_at:
		_add_noise(mix, click_t, 0.028, 0.16, 0.8, 3000 + click_index * 17)
		_add_tone(mix, click_t, 0.05, 1500.0 + 700.0 * fposmod(float(click_index) * 0.37, 1.0), 0.07, 1, 0.002, 3.0)
		click_t += interval
		interval = maxf(0.028, interval * 0.88)
		click_index += 1
	# Rotating whoosh: amplitude-modulated noise swelling to the lock.
	var state := [4242]
	var low := 0.0
	var spin_samples := int(lock_at * SYNTH_RATE)
	for n in range(spin_samples):
		var t := float(n) / SYNTH_RATE
		var k := t / lock_at
		low += (_noise_value(state) - low) * 0.08
		var rotation := 0.5 + 0.5 * _sine(t * (2.0 + 7.0 * k))
		mix[n] += low * 0.34 * rotation * sin(PI * clampf(k, 0.0, 1.0))
	# Lock clunks at each part seating, then the core ignites.
	for i in range(tier):
		var t := duration * (0.3 + 0.16 * float(i))
		if t < lock_at:
			_add_sweep(mix, t, 0.16, 220.0, 55.0, 0.3)
			_add_noise(mix, t, 0.06, 0.18, 0.35, 6100 + i)
	_add_sweep(mix, lock_at - duration * 0.12, duration * 0.12, 300.0, 1500.0, 0.14, 2)
	_add_sweep(mix, lock_at, duration * 0.22, 160.0, 38.0, 0.55)
	_add_noise(mix, lock_at, 0.3, 0.22, 0.3, 777)
	for midi: int in [62, 69, 74, 81]:
		_add_tone(mix, lock_at, duration * 0.22, _midi_freq(midi), 0.09, 1, 0.004, 1.8)
	if ultimate:
		_add_sweep(mix, lock_at, duration * 0.2, 900.0, 2600.0, 0.1, 2)
	return _finish_stream(mix, 0.94, false)


# --- attack / element / result voices ---------------------------------------
# Short synthesized one-shots matched to the strike FX vocabulary the
# battle view already uses, so what the player sees is what they hear:
# claws tear, cannons boom, beams hum, ice cracks. Element layers sit
# under the strike; result cues land with the damage beat.
func _make_attack_stream(style: String) -> AudioStreamWAV:
	var dur := 0.45
	match style:
		"blast", "barrage": dur = 0.8
		"beam", "holyblade": dur = 0.7
		"cannon", "ram", "dive", "howl", "storm": dur = 0.6
		"heal", "buff", "mist": dur = 0.55
	var mix := PackedFloat32Array()
	mix.resize(int(dur * SYNTH_RATE))
	match style:
		"claw":
			for i in range(3):
				_add_sweep(mix, i * 0.07, 0.16, 2600.0 - i * 350.0, 700.0, 0.34, 1)
				_add_noise(mix, i * 0.07, 0.12, 0.2, 0.92, 1100 + i)
		"bite":
			_add_sweep(mix, 0.0, 0.3, 180.0, 90.0, 0.3, 2)
			for t: float in [0.02, 0.16]:
				_add_noise(mix, t, 0.05, 0.42, 0.55, 1200 + int(t * 100.0))
				_add_tone(mix, t, 0.09, 2400.0, 0.16, 1, 0.002, 3.0)
		"peck":
			for i in range(3):
				_add_sweep(mix, i * 0.09, 0.08, 3400.0, 1500.0, 0.3, 1)
				_add_noise(mix, i * 0.09, 0.04, 0.22, 0.95, 1300 + i)
		"ram":
			_add_sweep(mix, 0.05, 0.4, 160.0, 40.0, 0.62)
			_add_noise(mix, 0.05, 0.22, 0.34, 0.3, 1400)
			_add_noise(mix, 0.0, 0.08, 0.12, 0.7, 1401)
		"cannon":
			_add_sweep(mix, 0.0, 0.45, 220.0, 45.0, 0.66)
			_add_noise(mix, 0.0, 0.18, 0.44, 0.45, 1500)
			_add_sweep(mix, 0.0, 0.2, 1800.0, 500.0, 0.14, 2)
		"pierce":
			_add_sweep(mix, 0.0, 0.16, 700.0, 2400.0, 0.2, 2)
			_add_sweep(mix, 0.14, 0.26, 3000.0, 900.0, 0.3, 1)
			_add_noise(mix, 0.14, 0.1, 0.16, 0.95, 1600)
		"slash":
			_add_sweep(mix, 0.0, 0.28, 3200.0, 600.0, 0.36, 1)
			_add_noise(mix, 0.02, 0.2, 0.2, 0.9, 1700)
			_add_tone(mix, 0.1, 0.16, 5200.0, 0.08, 0, 0.004, 2.5)
		"dive":
			_add_sweep(mix, 0.0, 0.38, 2400.0, 300.0, 0.3, 1)
			_add_noise(mix, 0.0, 0.36, 0.16, 0.85, 1800)
			_add_sweep(mix, 0.36, 0.2, 180.0, 50.0, 0.5)
			_add_noise(mix, 0.36, 0.14, 0.3, 0.4, 1801)
		"blast":
			_add_sweep(mix, 0.0, 0.65, 200.0, 36.0, 0.7)
			_add_noise(mix, 0.0, 0.5, 0.46, 0.35, 1900)
			_add_noise(mix, 0.03, 0.3, 0.24, 0.8, 1901)
		"beam":
			_add_sweep(mix, 0.0, 0.12, 300.0, 900.0, 0.24, 2)
			_add_tone(mix, 0.08, 0.5, 880.0, 0.2, 2, 0.03, 0.5)
			_add_tone(mix, 0.08, 0.5, 1320.0, 0.12, 2, 0.03, 0.5)
			_add_noise(mix, 0.08, 0.5, 0.1, 0.9, 2000)
		"barrage":
			for i in range(6):
				var t := i * 0.09
				_add_sweep(mix, t, 0.24, 200.0, 48.0, 0.42)
				_add_noise(mix, t, 0.12, 0.28, 0.5, 2100 + i)
		"holyblade":
			_add_sweep(mix, 0.0, 0.34, 3600.0, 800.0, 0.3, 1)
			for i in range(4):
				_add_tone(mix, i * 0.07, 0.4, _midi_freq(74 + i * 4), 0.13, 1, 0.003, 2.0)
		"ice":
			for i in range(5):
				_add_tone(mix, i * 0.05, 0.18, 3600.0 + i * 420.0, 0.14, 0, 0.002, 3.0)
				_add_noise(mix, i * 0.05, 0.05, 0.16, 0.97, 2200 + i)
			_add_sweep(mix, 0.1, 0.3, 1800.0, 500.0, 0.16, 0)
		"storm":
			_add_noise(mix, 0.0, 0.55, 0.3, 0.75, 2300)
			_add_sweep(mix, 0.0, 0.5, 500.0, 1600.0, 0.14, 1)
			_add_noise(mix, 0.3, 0.2, 0.36, 0.6, 2301)
			_add_sweep(mix, 0.3, 0.26, 160.0, 44.0, 0.4)
		"howl":
			_add_sweep(mix, 0.0, 0.5, 140.0, 320.0, 0.42, 2)
			_add_sweep(mix, 0.0, 0.5, 210.0, 470.0, 0.24, 2)
			_add_noise(mix, 0.05, 0.4, 0.12, 0.5, 2400)
		"mist":
			_add_sweep(mix, 0.0, 0.45, 900.0, 1800.0, 0.14, 0)
			_add_noise(mix, 0.0, 0.45, 0.1, 0.85, 2500)
		"heal":
			for i in range(3):
				_add_tone(mix, i * 0.11, 0.34, _midi_freq(69 + i * 5), 0.16, 1, 0.005, 1.6)
		"buff":
			for i in range(4):
				_add_tone(mix, i * 0.08, 0.26, _midi_freq(62 + i * 4), 0.15, 2, 0.004, 1.4)
			_add_sweep(mix, 0.0, 0.34, 400.0, 1400.0, 0.1, 1)
		_:
			_add_sweep(mix, 0.0, 0.24, 2000.0, 500.0, 0.34, 2)
			_add_noise(mix, 0.0, 0.14, 0.24, 0.85, 2600)
	return _finish_stream(mix, 0.92, false)


func _make_element_stream(element: String) -> AudioStreamWAV:
	var mix := PackedFloat32Array()
	mix.resize(int(0.5 * SYNTH_RATE))
	match element:
		"fire":
			_add_noise(mix, 0.0, 0.42, 0.4, 0.55, 3100)
			_add_sweep(mix, 0.0, 0.3, 300.0, 900.0, 0.16, 2)
			for i in range(4):
				_add_noise(mix, 0.08 + i * 0.08, 0.04, 0.14, 0.95, 3101 + i)
		"water":
			_add_noise(mix, 0.0, 0.34, 0.34, 0.7, 3200)
			_add_sweep(mix, 0.02, 0.3, 1100.0, 350.0, 0.2, 0)
			_add_sweep(mix, 0.14, 0.24, 800.0, 300.0, 0.14, 0)
		"wind":
			_add_noise(mix, 0.0, 0.46, 0.36, 0.88, 3300)
			_add_sweep(mix, 0.0, 0.42, 600.0, 1900.0, 0.1, 0)
		"thunder":
			_add_noise(mix, 0.0, 0.09, 0.5, 0.97, 3400)
			_add_sweep(mix, 0.0, 0.16, 3800.0, 900.0, 0.26, 2)
			_add_sweep(mix, 0.06, 0.36, 150.0, 46.0, 0.36)
		"earth":
			_add_noise(mix, 0.0, 0.3, 0.3, 0.3, 3500)
			_add_sweep(mix, 0.04, 0.38, 130.0, 40.0, 0.52)
			for i in range(3):
				_add_noise(mix, 0.1 + i * 0.09, 0.05, 0.16, 0.45, 3501 + i)
		"light":
			for i in range(3):
				_add_tone(mix, i * 0.06, 0.38, _midi_freq(81 + i * 4), 0.15, 1, 0.004, 1.8)
			_add_sweep(mix, 0.0, 0.36, 1600.0, 3200.0, 0.1, 0)
	return _finish_stream(mix, 0.85, false)


func _make_result_stream(result: String) -> AudioStreamWAV:
	var dur := 0.35
	if result == "defeat":
		dur = 0.95
	elif result == "reaction":
		dur = 0.65
	var mix := PackedFloat32Array()
	mix.resize(int(dur * SYNTH_RATE))
	match result:
		"hit":
			_add_sweep(mix, 0.0, 0.2, 320.0, 90.0, 0.5)
			_add_noise(mix, 0.0, 0.12, 0.36, 0.6, 4100)
			_add_tone(mix, 0.0, 0.16, 2100.0, 0.12, 1, 0.002, 3.0)
		"evade":
			_add_noise(mix, 0.0, 0.3, 0.34, 0.92, 4200)
			_add_sweep(mix, 0.0, 0.28, 700.0, 2200.0, 0.12, 0)
		"crit":
			_add_sweep(mix, 0.0, 0.22, 2600.0, 5200.0, 0.3, 2)
			_add_tone(mix, 0.05, 0.26, 4200.0, 0.16, 1, 0.002, 2.4)
			_add_noise(mix, 0.0, 0.1, 0.24, 0.95, 4300)
		"shield":
			_add_tone(mix, 0.0, 0.32, 1560.0, 0.26, 0, 0.003, 1.6)
			_add_tone(mix, 0.0, 0.28, 2340.0, 0.14, 0, 0.003, 1.8)
			_add_noise(mix, 0.0, 0.06, 0.12, 0.9, 4400)
		"defeat":
			_add_sweep(mix, 0.0, 0.8, 210.0, 32.0, 0.72)
			_add_noise(mix, 0.0, 0.6, 0.5, 0.38, 4500)
			_add_noise(mix, 0.05, 0.35, 0.26, 0.85, 4501)
			for i in range(4):
				_add_noise(mix, 0.35 + i * 0.13, 0.06, 0.16, 0.5, 4510 + i)
		"reaction":
			_add_sweep(mix, 0.0, 0.3, 400.0, 1600.0, 0.28, 2)
			_add_sweep(mix, 0.24, 0.36, 240.0, 55.0, 0.5)
			_add_noise(mix, 0.24, 0.32, 0.36, 0.55, 4600)
	return _finish_stream(mix, 0.94, false)


func _ensure_buses() -> void:
	for bus_name: String in ["Music", "SFX", "UI"]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)


func _apply_bus_settings() -> void:
	var mappings := {
		"Master": "audio.master.volume_db",
		"Music": "audio.music.volume_db",
		"SFX": "audio.sfx.volume_db",
		"UI": "audio.ui.volume_db",
	}
	for bus_name: String in mappings:
		var index := AudioServer.get_bus_index(bus_name)
		if index >= 0:
			var duck := 0.0
			if bus_name == "Music":
				# Pause duck and story duck overlap by taking the deeper
				# one, never summing into near-silence.
				duck = maxf(8.0 if _paused else 0.0, -linear_to_db(maxf(_story_duck_factor, 0.01)))
			AudioServer.set_bus_volume_db(index, float(TuningStore.get_value(mappings[bus_name], 0.0)) - duck)
	var music_bus := AudioServer.get_bus_index("Music")
	if music_bus >= 0:
		AudioServer.set_bus_mute(music_bus, not is_music_enabled())
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_mute(master, bool(TuningStore.get_value("audio.master.muted", false)))


func _on_tuning_changed(id: String, _requested: Variant, _active: Variant) -> void:
	if id.begins_with("audio."):
		_apply_bus_settings()
	if id == "audio.music.enabled" or id == "audio.attack_sfx.enabled":
		SaveStore.set_audio_settings(is_music_enabled(), is_attack_sfx_enabled())
	if id == "audio.music.enabled":
		if is_music_enabled():
			var cue_id := _requested_music_cue if not _requested_music_cue.is_empty() else _pending_music_cue
			if not cue_id.is_empty():
				_pending_music_cue = ""
				play_music(cue_id, 0.35)
		else:
			# Keep _requested_music_cue for resume; silence players now.
			_pending_music_cue = _requested_music_cue
			_music_cue = ""
			_kill_music_tween()
			for player: BrowserBgmPlayer in _music_players:
				player.stop()
				player.stream = null
	if id == "audio.attack_sfx.enabled" and not is_attack_sfx_enabled():
		_stop_attack_sfx()


func _on_music_finished(player: BrowserBgmPlayer) -> void:
	if player != _music_players[_music_index] or _music_cue.is_empty() or player.stream == null:
		return
	if bool(CUES.get(_music_cue, {}).get("loop", true)):
		player.play()
	else:
		# Result sting finished: ease back to the general background.
		play_music("music.title", 0.8)
