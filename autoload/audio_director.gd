extends Node

const BrowserBgmPlayer = preload("res://scripts/manus/browser_bgm_player.gd")

const MAX_SFX_VOICES := 8
const MAX_UI_VOICES := 2
# Optional resource paths. Empty means intentionally silent; add project audio
# here or call register_cue() after importing an AudioStream resource.
const CUES := {
	# Chen 2026-12-22: title/command BGM sits at 50-60% volume. The
	# synthesized loops are normalized first, then this linear gain applies.
	"music.title": {"path": "", "kind": "music", "volume_linear": 0.55},
	"music.gameplay": {"path": "", "kind": "music", "volume_linear": 0.58},
	"ui.confirm": {"path": "", "bus": "UI"},
	"ui.cancel": {"path": "", "bus": "UI"},
	"player.action": {"path": "", "bus": "SFX"},
	"fusion.transform": {"path": "", "bus": "SFX"},
	"fusion.transform.tier3": {"path": "", "bus": "SFX"},
	"fusion.transform.tier4": {"path": "", "bus": "SFX"},
	"ultimate.cast": {"path": "", "bus": "SFX"},
	"enemy.impact": {"path": "", "bus": "SFX"},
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
var _last_spoken := {}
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
	if was_locked and not _pending_music_cue.is_empty():
		var cue_id := _pending_music_cue
		_pending_music_cue = ""
		play_music(cue_id, 0.6)


func play_music(cue_id: String, crossfade_seconds: float = 0.35) -> bool:
	var stream: AudioStream = _streams.get(cue_id)
	if stream == null or CUES.get(cue_id, {}).get("kind", "") != "music":
		stop_music(0.0)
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


func play_cue(cue_id: String, pitch_scale: float = 1.0) -> bool:
	var stream: AudioStream = _streams.get(cue_id)
	if stream == null or CUES.get(cue_id, {}).get("kind", "") == "music":
		return false
	if not _unlocked and not _headless:
		return false
	if _headless:
		return true
	var cue: Dictionary = CUES[cue_id]
	var players := _ui_players if str(cue.get("bus", "SFX")) == "UI" else _sfx_players
	var player := _claim_voice(players)
	player.stream = stream
	player.pitch_scale = clampf(pitch_scale, 0.75, 1.35)
	player.play()
	return true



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
	if text.is_empty() or bool(TuningStore.get_value("audio.master.muted", false)):
		return false
	if not _unlocked and not _headless:
		return false
	var lang := voice_locale_for(I18n.current_locale())
	_last_spoken = {"text": text, "lang": lang, "pitch": 0.45, "rate": 0.92}
	if _headless:
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		var script := """
(() => {
  if (!('speechSynthesis' in window)) return false;
  const u = new SpeechSynthesisUtterance(%s);
  u.lang = %s; u.pitch = 0.45; u.rate = 0.92; u.volume = 0.9;
  const voices = speechSynthesis.getVoices();
  const pick = voices.find(v => v.lang === u.lang) || voices.find(v => v.lang && v.lang.startsWith(u.lang.slice(0,2)));
  if (pick) u.voice = pick;
  speechSynthesis.cancel();
  speechSynthesis.speak(u);
  return true;
})()
""" % [JSON.stringify(text), JSON.stringify(lang)]
		return bool(js.eval(script))
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language(lang)
		if voices.is_empty():
			voices = DisplayServer.tts_get_voices_for_language(lang.substr(0, 2))
		var voice_id := str(voices[0]) if not voices.is_empty() else ""
		DisplayServer.tts_stop()
		DisplayServer.tts_speak(text, voice_id, 80, 0.45, 0.92)
		return true
	return false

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
	if not _streams.has("fusion.transform"):
		register_stream("fusion.transform", _make_mechanical_stream(1.35, 2))
	if not _streams.has("fusion.transform.tier3"):
		register_stream("fusion.transform.tier3", _make_mechanical_stream(2.6, 3))
	if not _streams.has("fusion.transform.tier4"):
		register_stream("fusion.transform.tier4", _make_mechanical_stream(3.2, 4))
	if not _streams.has("ultimate.cast"):
		register_stream("ultimate.cast", _make_mechanical_stream(2.05, 3, true))


# --- procedural music -------------------------------------------------------
# One shared heroic motif, two arrangements: title/command is lighter with
# Japanese hot-blooded colour (taiko pulse, shamisen-like plucks, pentatonic
# lead over D-Bm-G-A); battle keeps the motif but drives it with electronic
# rock (saw bass, kick/snare/hats, power-chord stabs, synth arpeggio).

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
	var bpm := 120.0
	var beat := 60.0 / bpm
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	# D - Bm - G - A, twice: bright heroic lift, easy to loop under menus.
	var roots := [50, 47, 43, 45, 50, 47, 43, 45]
	var thirds := [54, 50, 47, 49, 54, 50, 47, 49]
	var fifths := [57, 54, 50, 52, 57, 54, 50, 52]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for midi: int in [roots[bar], thirds[bar], fifths[bar]]:
			_add_tone(mix, t0, beat * 4.0, _midi_freq(midi + 12), 0.055, 3, beat * 0.8, 0.35)
		_add_tone(mix, t0, beat * 1.8, _midi_freq(roots[bar] - 12), 0.16, 0, 0.01, 0.7)
		_add_tone(mix, t0 + beat * 2.0, beat * 1.8, _midi_freq(roots[bar] - 5), 0.12, 0, 0.01, 0.7)
		# Taiko pulse: downbeat + answering hit, kept light for menus.
		_add_kick(mix, t0, 0.34, true)
		_add_kick(mix, t0 + beat * 2.5, 0.2, true)
		for eighth in range(8):
			_add_noise(mix, t0 + eighth * beat * 0.5, 0.05, 0.035 if eighth % 2 == 0 else 0.055, 0.9, 500 + bar * 31 + eighth)
	# Shamisen-like plucked motif (D major pentatonic), one note per eighth;
	# -1 rests. Second half answers higher, like a hot-blooded opening hook.
	var motif := [74, -1, 78, 81, -1, 78, 74, 71, 74, -1, 78, 81, 83, -1, 81, 78,
		74, -1, 78, 81, -1, 86, 83, 81, 78, 81, 83, 86, 81, -1, 78, -1]
	for step in range(motif.size()):
		if motif[step] < 0:
			continue
		var t := step * beat * 0.5
		_add_tone(mix, t, beat * 0.95, _midi_freq(motif[step]), 0.16, 1, 0.004, 2.2)
		_add_tone(mix, t, beat * 0.9, _midi_freq(motif[step] - 12), 0.045, 3, 0.02, 1.4)
	return _finish_stream(mix, 0.9, true)


func _make_battle_music() -> AudioStreamWAV:
	var bpm := 144.0
	var beat := 60.0 / bpm
	var bars := 8
	var mix := PackedFloat32Array()
	mix.resize(int(beat * 4.0 * bars * SYNTH_RATE))
	# Dm - Dm - Bb - C - Dm - Dm - Gm - A: same heroic roots, minor drive.
	var roots := [50, 50, 46, 48, 50, 50, 43, 45]
	var fifths := [57, 57, 53, 55, 57, 57, 50, 52]
	for bar in range(bars):
		var t0 := bar * 4.0 * beat
		for eighth in range(8):
			var t := t0 + eighth * beat * 0.5
			var bass_midi: int = roots[bar] - 12 + (12 if eighth == 6 else 0)
			_add_tone(mix, t, beat * 0.46, _midi_freq(bass_midi), 0.2, 2, 0.004, 0.8)
			_add_noise(mix, t, 0.04, 0.05 if eighth % 2 == 0 else 0.09, 0.95, 900 + bar * 47 + eighth)
		for quarter in range(4):
			_add_kick(mix, t0 + quarter * beat, 0.42)
		for snare_beat: float in [1.0, 3.0]:
			_add_noise(mix, t0 + snare_beat * beat, 0.16, 0.24, 0.65, 700 + bar * 13 + int(snare_beat))
			_add_tone(mix, t0 + snare_beat * beat, 0.09, 190.0, 0.1, 0, 0.003, 2.0)
		# Power-chord stabs on the off-beats (electronic rock guitar).
		for stab: float in [0.5, 1.5, 2.5, 3.5]:
			var t := t0 + stab * beat
			_add_tone(mix, t, beat * 0.42, _midi_freq(roots[bar]), 0.11, 2, 0.004, 1.1)
			_add_tone(mix, t, beat * 0.42, _midi_freq(fifths[bar]), 0.09, 2, 0.004, 1.1)
			_add_tone(mix, t, beat * 0.42, _midi_freq(roots[bar] + 12), 0.06, 2, 0.004, 1.1)
	# Synth arpeggio + lead hook from the title motif, minor-key version.
	var arp := [62, 65, 69, 74, 69, 65, 62, 65, 62, 65, 69, 74, 77, 74, 69, 65,
		58, 62, 65, 70, 65, 62, 60, 64, 67, 72, 67, 64, 62, 65, 69, 73,
		62, 65, 69, 74, 69, 65, 62, 65, 62, 65, 69, 74, 77, 74, 69, 65,
		55, 58, 62, 67, 62, 58, 57, 61, 64, 69, 73, 69, 64, 61, 57, 61]
	for step in range(arp.size()):
		_add_tone(mix, step * beat * 0.5, beat * 0.42, _midi_freq(arp[step] + 12), 0.045, 2, 0.003, 1.6)
	var lead := [74, -1, 77, 81, -1, 77, 74, 69, 74, -1, 77, 81, 82, -1, 81, 77,
		74, -1, 77, 81, -1, 86, 82, 81, 77, 81, 82, 86, 81, -1, 77, -1]
	for step in range(lead.size()):
		if lead[step] < 0:
			continue
		_add_tone(mix, step * beat * 0.5, beat * 0.9, _midi_freq(lead[step]), 0.1, 2, 0.006, 1.5)
	return _finish_stream(mix, 0.92, true)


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
			var duck := 8.0 if bus_name == "Music" and _paused else 0.0
			AudioServer.set_bus_volume_db(index, float(TuningStore.get_value(mappings[bus_name], 0.0)) - duck)
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_mute(master, bool(TuningStore.get_value("audio.master.muted", false)))


func _on_tuning_changed(id: String, _requested: Variant, _active: Variant) -> void:
	if id.begins_with("audio."):
		_apply_bus_settings()


func _on_music_finished(player: BrowserBgmPlayer) -> void:
	if player == _music_players[_music_index] and not _music_cue.is_empty() and player.stream != null:
		player.play()
