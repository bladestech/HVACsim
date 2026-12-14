class_name LeakDetector
extends Tool
## Heated-diode refrigerant sniffer. Its tip is wherever you aim (up to arm's length);
## it ticks faster as refrigerant concentration rises.

const RANGE := 0.22   ## Meters from a leak where the tip starts to sense it.

var strength := 0.0
var _beep: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _tick_timer := 0.0
var _tick_left := 0.0
var _phase := 0.0
var _reported := {}


func tool_id() -> String:
	return "leak"


func display_name() -> String:
	return "Leak detector"


func update(delta: float) -> void:
	super.update(delta)
	var tip: Vector3 = player.tool_tip_position()
	strength = 0.0
	var nearest := ""
	for m in player.get_tree().get_nodes_in_group("leak_points"):
		var d := tip.distance_to((m as Node3D).global_position)
		var s := sys.leak_strength(m.get_meta("leak_id")) * clampf(1.0 - d / RANGE, 0.0, 1.0)
		if s > strength:
			strength = s
			nearest = m.get_meta("leak_id")
	if strength > 0.6 and not _reported.has(nearest):
		_reported[nearest] = true
		Events.reading_taken.emit("leak", {"point": nearest})
		Events.notify("The detector screams: leak right here.")
	_audio(delta)


func _audio(delta: float) -> void:
	if _beep == null:
		_beep = AudioStreamPlayer.new()
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = 22050
		gen.buffer_length = 0.1
		_beep.stream = gen
		_beep.volume_db = -10.0
		player.add_child(_beep)
		_beep.play()
		_playback = _beep.get_stream_playback()
	# Idle tick once a second; up to ~12 ticks/s on a big leak.
	_tick_timer -= delta
	if _tick_timer <= 0.0:
		_tick_timer = lerpf(1.0, 0.08, strength)
		_tick_left = 0.025
	var freq := lerpf(1500.0, 3200.0, strength)
	for i in _playback.get_frames_available():
		var s := 0.0
		if _tick_left > 0.0:
			_phase += freq / 22050.0
			s = 0.3 * sign(sin(TAU * _phase))
			_tick_left -= 1.0 / 22050.0
		_playback.push_frame(Vector2(s, s))


func holster() -> void:
	if _beep:
		_beep.queue_free()
		_beep = null
		_playback = null


func hint(_h: Hotspot) -> String:
	return ""


func readout() -> String:
	var bars := int(round(strength * 10.0))
	var col := "#7fe0d8" if strength < 0.6 else "#ff6060"
	return "[b]LEAK DETECTOR[/b]\n[font_size=28][color=%s]%s[/color][color=#333333]%s[/color][/font_size]\nSweep slowly, about an inch per second." % [
		col, "|".repeat(bars), "|".repeat(10 - bars)]
