class_name JobDef
extends Resource
## One service call: the starting conditions, the hidden fault(s), what counts as fixed,
## and the teaching content around it. Training calls are played as written; templates
## (data/jobs/templates) are turned into many different daily calls by JobGenerator.

@export var id := ""
@export var title := ""
@export var customer := ""
@export_multiline var complaint := ""
@export var min_level := 1
@export var pay := 120
@export var xp := 100

@export_group("Conditions")
## "cooling" or "heating": decides the thermostat mode the job ends in.
@export var season := "cooling"
## "gas" (AC + gas furnace) or "heat_pump".
@export var heat_source := "gas"
## What gets serviced: "split" (house system), "minisplit" (ductless, in the bonus room),
## or "walkin" (restaurant walk-in cooler).
@export var system := "split"
## Where: "house" or "restaurant".
@export var site := "house"
@export var outdoor_f := 95.0
@export var indoor_f := 80.0
## Property overrides applied to the SplitSystem, e.g. {"filter_restriction": 0.85}.
## Keys can reach into parts: "cycle.charge", "furnace.flame_sensor_dirt".
@export var effects: Dictionary = {}
## Seconds the system runs before the player arrives (so symptoms have developed).
@export var prerun_seconds := 300.0

@export_group("Completion")
## Repairs that must happen: "filter", "capacitor", "leak", "recharge", "contactor",
## "flame_sensor", "igniter", "condensate", "defrost_sensor", "defrost", "ob_setting".
@export var required_fixes: PackedStringArray = []
## Readings the player must take with the system running and healthy:
## "delta_t", "fan_amps", "comp_amps", "superheat", "subcooling", "cap_test",
## "temp_rise", "flame_ua", "hp_rise".
@export var verify: PackedStringArray = []

@export_group("Teaching")
@export_multiline var mentor_intro := ""
@export var hints: PackedStringArray = []
@export var diagnosis_question := "What's wrong with this system?"
@export var diagnosis_options: PackedStringArray = []
@export var diagnosis_correct := 0
@export_multiline var debrief := ""
@export var notebook_unlocks: PackedStringArray = []

@export_group("Generation")
## Training calls show up once, in order, before the daily board opens.
@export var training := false
## Alternative ways customers describe this problem. One is picked per generated call.
@export var complaints: PackedStringArray = []
## Outdoor temperature range for generated calls (°F).
@export var outdoor_range := Vector2(85, 100)
## Effect ranges, e.g. {"filter_restriction": Vector2(0.75, 0.9)}: a random value is
## picked per call, overriding `effects` for that key.
@export var effect_ranges: Dictionary = {}
## Relative chance of this template appearing on a board in its season.
@export var weight := 1.0
