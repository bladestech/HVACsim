class_name Tool
extends RefCounted
## Base class for hand tools. The player forwards input and the aimed hotspot;
## tools read the SplitSystem only through its measure_* methods.

var player: Node        ## The Player node (scripts/player/player.gd).
var sys: SplitSystem
var _emit_timer := 0.0


func tool_id() -> String:
	return ""


func display_name() -> String:
	return ""


## Whether this tool can do something with the hotspot (used for aiming and highlights).
func accepts(_h: Hotspot) -> bool:
	return false


func primary(_h: Hotspot) -> void:
	pass


func secondary(_h: Hotspot) -> void:
	pass


func cycle_mode() -> void:
	pass


## Short control hint shown under the crosshair when aiming at `h`.
func hint(_h: Hotspot) -> String:
	return ""


## BBCode readout for the tool panel.
func readout() -> String:
	return ""


## Called every frame while the tool is held. Readings are emitted twice a second.
func update(delta: float) -> void:
	_emit_timer -= delta
	if _emit_timer <= 0.0:
		_emit_timer = 0.5
		emit_readings()


func emit_readings() -> void:
	pass


## Called when the player switches away (most tools stay connected; meters keep their leads).
func holster() -> void:
	pass


static func fmt(v: float, decimals := 1) -> String:
	return ("%." + str(decimals) + "f") % v
