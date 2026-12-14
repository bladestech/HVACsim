extends Node
## Global signal bus so tools, equipment, the job runner and the HUD stay decoupled.

## A tool produced a reading. kind: "voltage", "resistance", "capacitance", "amps",
## "superheat", "subcooling", "delta_t", "pressure", "leak". data holds ids and values.
signal reading_taken(kind: String, data: Dictionary)
## Short message at the top of the screen.
signal toast(text: String)
## Ray, the mentor, speaking over the radio.
signal mentor_said(text: String)
## The player got shocked (source: "line" or "capacitor").
signal shocked(source: String)
## Ask the HUD to open an overlay: "thermostat", "van", "tablet", "notebook", "pause".
signal open_overlay(which: String)
signal overlay_changed(open: bool)


func say(text: String) -> void:
	mentor_said.emit(text)


func notify(text: String) -> void:
	toast.emit(text)
