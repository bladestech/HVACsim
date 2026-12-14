class_name Gauges
extends Tool
## Digital manifold with two hoses and two pipe-clamp thermocouples.
## Calculates saturation temperatures, superheat and subcooling like a real digital manifold.

var low_port := false
var high_port := false
var suction_clamp := false
var liquid_clamp := false


func tool_id() -> String:
	return "gauges"


func display_name() -> String:
	return "Digital gauges"


func accepts(h: Hotspot) -> bool:
	return h.has_kind("port") or h.has_kind("pipe")


func primary(h: Hotspot) -> void:
	if h == null:
		return
	match h.id:
		"port.suction":
			low_port = true
			player.set_marker("hose_low", h.global_position)
			Events.notify("Blue hose on the suction port.")
		"port.liquid":
			high_port = true
			player.set_marker("hose_high", h.global_position)
			Events.notify("Red hose on the liquid port.")
		"pipe.suction":
			suction_clamp = true
			player.set_marker("clamp_suction", h.global_position)
			Events.notify("Temperature clamp on the suction line.")
		"pipe.liquid":
			liquid_clamp = true
			player.set_marker("clamp_liquid", h.global_position)
			Events.notify("Temperature clamp on the liquid line.")
	_emit_timer = 0.0


func secondary(h: Hotspot) -> void:
	if h == null:
		return
	match h.id:
		"port.suction":
			low_port = false
			player.set_marker("hose_low", null)
		"port.liquid":
			high_port = false
			player.set_marker("hose_high", null)
		"pipe.suction":
			suction_clamp = false
			player.set_marker("clamp_suction", null)
		"pipe.liquid":
			liquid_clamp = false
			player.set_marker("clamp_liquid", null)


func hint(h: Hotspot) -> String:
	if h.has_kind("port"):
		return "[LMB] connect hose   [RMB] disconnect"
	if h.has_kind("pipe"):
		return "[LMB] attach temp clamp   [RMB] remove"
	return ""


func readout() -> String:
	var s := "[b]DIGITAL MANIFOLD[/b]   %s\n" % RefrigerationCycle.REFRIGERANT
	s += "[color=#5aa0ff]LOW [/color] "
	if low_port:
		var p := sys.port_pressure("port.suction")
		var sat := Refrigerant.sat_temp(RefrigerationCycle.REFRIGERANT, p)
		s += "[font_size=28]%s[/font_size] psig   evap %s°F\n" % [fmt(p, 1), fmt(sat, 1)]
		if suction_clamp:
			var t := sys.temperature_at("pipe.suction")
			s += "      line %s°F   [b]SH %s°F[/b]\n" % [fmt(t, 1), fmt(t - sat, 1)]
		else:
			s += "      line --   SH --\n"
	else:
		s += "--\n\n"
	s += "[color=#ff5a5a]HIGH[/color] "
	if high_port:
		var p2 := sys.port_pressure("port.liquid")
		var sat2 := Refrigerant.sat_temp(RefrigerationCycle.REFRIGERANT, p2)
		s += "[font_size=28]%s[/font_size] psig   cond %s°F\n" % [fmt(p2, 1), fmt(sat2, 1)]
		if liquid_clamp:
			var t2 := sys.temperature_at("pipe.liquid")
			s += "      line %s°F   [b]SC %s°F[/b]" % [fmt(t2, 1), fmt(sat2 - t2, 1)]
		else:
			s += "      line --   SC --"
	else:
		s += "--"
	return s


func emit_readings() -> void:
	if low_port:
		var p := sys.port_pressure("port.suction")
		Events.reading_taken.emit("pressure", {"side": "low", "value": p})
		if suction_clamp:
			var sat := Refrigerant.sat_temp(RefrigerationCycle.REFRIGERANT, p)
			Events.reading_taken.emit("superheat", {"value": sys.temperature_at("pipe.suction") - sat})
	if high_port:
		var p2 := sys.port_pressure("port.liquid")
		Events.reading_taken.emit("pressure", {"side": "high", "value": p2})
		if liquid_clamp:
			var sat2 := Refrigerant.sat_temp(RefrigerationCycle.REFRIGERANT, p2)
			Events.reading_taken.emit("subcooling", {"value": sat2 - sys.temperature_at("pipe.liquid")})
