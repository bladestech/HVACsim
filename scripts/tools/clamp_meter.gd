class_name ClampMeter
extends Tool
## Clamp-on ammeter: close the jaws around a single conductor to read current.

var wire := ""
var _label := ""


func tool_id() -> String:
	return "clamp"


func display_name() -> String:
	return "Clamp meter"


func accepts(h: Hotspot) -> bool:
	return h.has_kind("wire")


func primary(h: Hotspot) -> void:
	if h and accepts(h):
		wire = h.id
		_label = h.label
		player.set_marker("clamp", h.global_position)
		_emit_timer = 0.0


func secondary(_h: Hotspot) -> void:
	wire = ""
	player.set_marker("clamp", null)


func hint(h: Hotspot) -> String:
	return "[LMB] clamp around wire   [RMB] remove" if accepts(h) else ""


func readout() -> String:
	var amps := sys.measure_amps(wire) if wire != "" else 0.0
	var s := "[b]CLAMP METER[/b]   A AC\n"
	s += "[font_size=34]%s[/font_size]\n" % ("%s A" % fmt(amps, 1) if wire != "" else "- - -")
	s += "on: %s" % (_label if wire != "" else "-")
	return s


func emit_readings() -> void:
	if wire != "":
		Events.reading_taken.emit("amps", {"wire": wire, "value": sys.measure_amps(wire)})
