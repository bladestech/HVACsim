class_name Multimeter
extends Tool
## Digital multimeter: AC volts, ohms, capacitance and DC microamps. Red and black probes go on test points.
## In µA mode the meter goes IN SERIES: red on the flame sensor rod, black on its board lead.

const MODES := ["V", "V DC", "Ω", "µF", "µA"]

var mode := 0
var red := ""
var black := ""
var _red_label := ""
var _black_label := ""


func tool_id() -> String:
	return "multimeter"


func display_name() -> String:
	return "Multimeter"


func accepts(h: Hotspot) -> bool:
	return h.has_kind("electric")


func primary(h: Hotspot) -> void:
	if h and accepts(h):
		red = h.id
		_red_label = h.label
		player.set_marker("red", h.global_position)
		_emit_timer = 0.0


func secondary(h: Hotspot) -> void:
	if h and accepts(h):
		black = h.id
		_black_label = h.label
		player.set_marker("black", h.global_position)
		_emit_timer = 0.0
	else:
		clear()


func clear() -> void:
	red = ""
	black = ""
	player.set_marker("red", null)
	player.set_marker("black", null)


func cycle_mode() -> void:
	mode = (mode + 1) % MODES.size()
	_emit_timer = 0.0


func hint(h: Hotspot) -> String:
	if accepts(h):
		return "[LMB] red probe   [RMB] black probe   [R] mode"
	return ""


func _display() -> String:
	if red == "" or black == "":
		return "- - - -"
	match MODES[mode]:
		"V":
			var v := sys.measure_voltage(red, black)
			var dc := not sys.load_power() and v > 1.0 and red.begins_with("cap.") and black.begins_with("cap.")
			return "%s V %s" % [fmt(v, 1), "DC" if dc else "AC"]
		"V DC":
			return "%s V DC" % fmt(sys.measure_dc_voltage(red, black), 1)
		"Ω":
			if sys.is_live(red, black):
				return "[color=#ff5050]LIVE - turn power off[/color]"
			var r := sys.measure_resistance(red, black)
			return "OL" if is_inf(r) else "%s Ω" % fmt(r, 1)
		"µF":
			if sys.is_live(red, black):
				return "[color=#ff5050]LIVE - turn power off[/color]"
			var c := sys.measure_capacitance(red, black)
			return "OL" if c < 0.0 else "%s µF" % fmt(c, 2)
		"µA":
			var ua := sys.measure_microamps(red, black)
			return "0.0 µA DC" if ua < 0.0 else "%s µA DC" % fmt(ua, 1)
	return ""


func readout() -> String:
	var s := "[b]MULTIMETER[/b]   mode: [color=#7fe0d8]%s[/color]  [R]\n" % MODES[mode]
	s += "[font_size=34]%s[/font_size]\n" % _display()
	s += "[color=#ff6060]RED[/color]  %s\n" % (_red_label if red != "" else "-")
	s += "[color=#b0b0b0]BLK[/color]  %s" % (_black_label if black != "" else "-")
	return s


func emit_readings() -> void:
	if red == "" or black == "":
		return
	var data := {"a": red, "b": black}
	match MODES[mode]:
		"V":
			data.value = sys.measure_voltage(red, black)
			Events.reading_taken.emit("voltage", data)
		"V DC":
			data.value = sys.measure_dc_voltage(red, black)
			Events.reading_taken.emit("dc_voltage", data)
		"Ω":
			if not sys.is_live(red, black):
				data.value = sys.measure_resistance(red, black)
				Events.reading_taken.emit("resistance", data)
		"µF":
			if not sys.is_live(red, black):
				data.value = sys.measure_capacitance(red, black)
				Events.reading_taken.emit("capacitance", data)
		"µA":
			data.value = sys.measure_microamps(red, black)
			Events.reading_taken.emit("microamps", data)
