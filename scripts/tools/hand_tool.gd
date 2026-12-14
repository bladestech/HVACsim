class_name HandTool
extends Tool
## Hands and the screwdriver: both just perform hotspot actions.
## Actions that need a screwdriver only work when it's the held tool.

var _id := "hands"
var _name := "Hands"


func _init(id := "hands", name := "Hands") -> void:
	_id = id
	_name = name


func tool_id() -> String:
	return _id


func display_name() -> String:
	return _name


func accepts(h: Hotspot) -> bool:
	return h.has_kind("action")


func primary(h: Hotspot) -> void:
	player.do_action(h)


func hint(_h: Hotspot) -> String:
	return ""


func readout() -> String:
	if _id == "screwdriver":
		return "[b]6-IN-1 SCREWDRIVER[/b]\nInsulated. Nut drivers, a valve core tool in the handle.\nUse it on panels, capacitors and valve cores."
	return ""
