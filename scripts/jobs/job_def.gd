class_name JobDef
extends Resource
## One service call: the starting conditions, the hidden fault(s), what counts as fixed,
## and the teaching content around it.

@export var id := ""
@export var title := ""
@export var customer := ""
@export_multiline var complaint := ""
@export var min_level := 1
@export var pay := 120
@export var xp := 100

@export_group("Conditions")
@export var outdoor_f := 95.0
@export var indoor_f := 80.0
## Property overrides applied to the SplitSystem, e.g. {"filter_restriction": 0.85}.
@export var effects: Dictionary = {}
## Seconds the system runs before the player arrives (so symptoms have developed).
@export var prerun_seconds := 300.0

@export_group("Completion")
## Repairs that must happen: "filter", "capacitor", "leak", "recharge".
@export var required_fixes: PackedStringArray = []
## Readings the player must take with the system running and healthy:
## "delta_t", "fan_amps", "comp_amps", "superheat", "subcooling", "voltage_contactor".
@export var verify: PackedStringArray = []

@export_group("Teaching")
@export_multiline var mentor_intro := ""
@export var hints: PackedStringArray = []
@export var diagnosis_question := "What's wrong with this system?"
@export var diagnosis_options: PackedStringArray = []
@export var diagnosis_correct := 0
@export_multiline var debrief := ""
@export var notebook_unlocks: PackedStringArray = []
