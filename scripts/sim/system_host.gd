class_name SystemHost
extends Node
## Owns the HvacSystem for the current job site and steps it at a fixed rate.
## Equipment and tools find it through the "system_host" group.

var system: HvacSystem = SplitSystem.new()
## Sim speed multiplier (1 = real time). The mentor fast-forwards waits like thawing.
var time_scale := 1.0


func _enter_tree() -> void:
	add_to_group("system_host")


func _physics_process(delta: float) -> void:
	system.step(delta * time_scale)


## Runs the simulation forward quickly, without rendering (used before the player arrives).
func fast_forward(seconds: float, dt := 0.5) -> void:
	var t := 0.0
	while t < seconds:
		system.step(dt)
		t += dt


static func find(node: Node) -> SystemHost:
	return node.get_tree().get_first_node_in_group("system_host") as SystemHost
