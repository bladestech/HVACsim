class_name Thermometer
extends Tool
## Dual-probe air thermometer: one probe in the return, one in a supply register.

var points := {}  ## "air.return" / "air.supply" -> true when a probe is placed there


func tool_id() -> String:
	return "thermometer"


func display_name() -> String:
	return "Air thermometer"


func accepts(h: Hotspot) -> bool:
	return h.has_kind("air")


func primary(h: Hotspot) -> void:
	if h and accepts(h):
		points[h.id] = true
		player.set_marker("probe_" + h.id, h.global_position)
		Events.notify("Probe placed: " + h.label)
		_emit_timer = 0.0


func secondary(h: Hotspot) -> void:
	if h and points.has(h.id):
		points.erase(h.id)
		player.set_marker("probe_" + h.id, null)


func hint(h: Hotspot) -> String:
	return "[LMB] place probe   [RMB] remove" if accepts(h) else ""


func readout() -> String:
	var s := "[b]AIR THERMOMETER[/b]\n"
	var ret := sys.temperature_at("air.return")
	var sup := sys.temperature_at("air.supply")
	s += "Return  %s\n" % ("%s°F" % fmt(ret, 1) if points.has("air.return") else "--")
	s += "Supply  %s\n" % ("%s°F" % fmt(sup, 1) if points.has("air.supply") else "--")
	if points.has("air.return") and points.has("air.supply"):
		s += "[font_size=28]ΔT %s°F[/font_size]" % fmt(ret - sup, 1)
	else:
		s += "ΔT --"
	return s


func emit_readings() -> void:
	if points.has("air.return") and points.has("air.supply"):
		Events.reading_taken.emit("delta_t", {"value": sys.temperature_at("air.return") - sys.temperature_at("air.supply")})
