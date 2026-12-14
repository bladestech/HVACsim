class_name JobRunner
extends Node
## Runs one service call: applies the fault, tracks repairs and verification readings,
## voices the mentor, and scores the job.

signal checklist_changed
signal finished(result: Dictionary)

const VERIFY_LABELS := {
	"delta_t": "Measure the temperature split (ΔT) with the system healthy",
	"fan_amps": "Clamp the fan lead: healthy amp draw",
	"comp_amps": "Clamp the compressor common: healthy amp draw",
	"cap_test": "Test the run capacitor (µF)",
	"superheat": "Read superheat on a healthy system",
	"subcooling": "Read subcooling on a healthy system",
}
const FIX_LABELS := {
	"filter": "Replace the air filter",
	"capacitor": "Replace the failed capacitor (correct rating)",
	"leak": "Find and fix the leak",
	"recharge": "Have Ray recover and recharge the system",
}

var job: JobDef
var sys: SplitSystem
var host: SystemHost
var fixes := {}         ## fix id -> true
var verified := {}      ## verify id -> true
var hints_shown := 0
var diagnosis_choice := -1
var shocks := 0
var wrong_parts := 0
var elapsed := 0.0
var done := false
var _said := {}
var _was_iced := false


func _enter_tree() -> void:
	add_to_group("job_runner")


func _ready() -> void:
	host = SystemHost.find(self)
	sys = host.system
	var path := GameState.current_job
	if path == "":
		path = GameState.all_jobs()[0].get_meta("path")
	job = load(path)
	sys.outdoor_f = job.outdoor_f
	sys.indoor_f = job.indoor_f
	sys.apply_effects(job.effects)
	host.fast_forward(job.prerun_seconds)
	# The house warms back up toward the complaint while it struggled.
	sys.indoor_f = maxf(sys.indoor_f, job.indoor_f)
	_was_iced = sys.cycle.ice > 0.05
	sys.event.connect(_on_sys_event)
	Events.reading_taken.connect(_on_reading)
	get_tree().create_timer(1.5).timeout.connect(func() -> void: Events.say(job.mentor_intro))
	get_tree().create_timer(9.0).timeout.connect(func() -> void:
		if not GameState.completed.has(job.id) and job.id.begins_with("01"):
			Events.say("Tools are on 1 through 7. J opens your tablet with the job details, Tab is your notebook. If you get stuck, ask me for a hint from the tablet."))


func _process(delta: float) -> void:
	if done:
		return
	elapsed += delta
	if _was_iced and sys.cycle.ice < 0.02 and fixes.has("filter"):
		_was_iced = false
		_say_once("thawed", "That suction line looks clear now. Coil should be thawed. Put it back in cool and check your split.")


func _say_once(key: String, text: String) -> void:
	if not _said.has(key):
		_said[key] = true
		Events.say(text)


func _on_sys_event(kind: String, data: Dictionary) -> void:
	match kind:
		"part_replaced":
			match data.part:
				"filter":
					if job.required_fixes.has("filter"):
						fixes["filter"] = true
						if sys.cycle.ice > 0.05:
							_say_once("filter", "Good. Now that coil's still a block of ice. Thermostat to OFF, fan to ON, and let the house air melt it.")
				"capacitor":
					if data.correct and job.required_fixes.has("capacitor"):
						fixes["capacitor"] = true
						_say_once("cap_ok", "Nice clean swap. Put the panel back, power it up and let's see that fan spin.")
					elif not data.correct:
						wrong_parts += 1
						Events.say("Hold on. That's a %d/%d. The label says 45/5. A wrong capacitor will run the motor hot or weak. Get the right one." % [int(data.herm), int(data.fan)])
		"leak_repaired":
			if job.required_fixes.has("leak"):
				fixes["leak"] = true
				_say_once("leak", "Found it. Loose core, that's a classic. Now call me from the tablet and I'll recover, vac and weigh in a fresh charge.")
		"recharged":
			fixes["recharge"] = true
		"shock":
			shocks += 1
			Events.shocked.emit(data.source)
			if data.source == "line":
				Events.say("Whoa! That unit is still live! Pull the disconnect and VERIFY it's dead with your meter before your hands go in there.")
			else:
				Events.say("That capacitor bit you. It holds a charge after power's off. Always discharge it with your insulated screwdriver first.")
		"overload_trip":
			if data.reason == "high_head":
				_say_once("trip_head", "Hear that? Compressor just shut itself off. It overheated with no fan pulling heat out of the coil.")
			else:
				_say_once("trip_lr", "Compressor tried to start, hummed and tripped on its overload.")
	checklist_changed.emit()


func _on_reading(kind: String, data: Dictionary) -> void:
	var v: float = data.get("value", 0.0)
	var ok := sys.healthy() and _fixes_done()
	match kind:
		"delta_t":
			if job.verify.has("delta_t") and ok and v >= 15.0 and v <= 23.0:
				_verify("delta_t", "%.0f degree split. That's right where it should be." % v)
		"amps":
			if data.wire == "wire.fan" and job.verify.has("fan_amps") and ok and v > 0.8 and v < 1.5:
				_verify("fan_amps", "%.1f amps on the fan. That motor's happy." % v)
			if data.wire == "wire.comp_common" and job.verify.has("comp_amps") and ok:
				_verify("comp_amps", "")
		"capacitance":
			if job.verify.has("cap_test") and (data.a.begins_with("cap.") and data.b.begins_with("cap.")):
				var side := "FAN" if (data.a == "cap.FAN" or data.b == "cap.FAN") else "HERM"
				var rated := sys.cap_fan_rated if side == "FAN" else sys.cap_herm_rated
				if v >= 0.0:
					var pct := v / rated * 100.0
					var msg := "%s side reads %.2f µF on a %d µF rating. That's %.0f%%." % [side, v, int(rated), pct]
					if pct < 94.0:
						msg += " Out of spec. There's your problem."
					else:
						msg += " Within spec."
					_verify("cap_test", msg)
		"superheat":
			if job.verify.has("superheat") and ok and v > 5.0 and v < 15.0:
				_verify("superheat", "%.0f superheat. TXV's feeding the coil right." % v)
		"subcooling":
			if job.verify.has("subcooling") and ok and v > 5.0 and v < 15.0:
				_verify("subcooling", "%.0f subcooling. Charge looks good." % v)
		"voltage":
			if (data.a == "cont.L1" and data.b == "cont.L2") or (data.a == "cont.L2" and data.b == "cont.L1"):
				if v < 2.0 and not sys.disconnect_on:
					_say_once("verified_dead", "Zero volts L1 to L2. Good habit, verifying it dead.")
		"leak":
			_say_once("leak_found", "Got a hit? Confirm where it's strongest, then fix it.")


func _verify(id: String, msg: String) -> void:
	if verified.has(id):
		return
	verified[id] = true
	if msg != "":
		Events.say(msg)
	checklist_changed.emit()


func _fixes_done() -> bool:
	for f in job.required_fixes:
		if not fixes.has(f):
			return false
	return true


## [{text, done}] for the HUD objectives panel.
func checklist() -> Array:
	var out := []
	for f in job.required_fixes:
		out.append({"text": FIX_LABELS.get(f, f), "done": fixes.has(f)})
	for v in job.verify:
		out.append({"text": VERIFY_LABELS.get(v, v), "done": verified.has(v)})
	out.append({"text": "Diagnose the problem (tablet)", "done": diagnosis_choice >= 0})
	return out


func next_hint() -> String:
	if hints_shown >= job.hints.size():
		return ""
	var h := job.hints[hints_shown]
	hints_shown += 1
	Events.say(h)
	return h


func choose_diagnosis(i: int) -> void:
	if diagnosis_choice >= 0:
		return
	diagnosis_choice = i
	if i == job.diagnosis_correct:
		Events.say("That's what I'd say too. Good call. Now prove it with your fix.")
	else:
		Events.say("Hmm, I don't think so. Look at your readings again. The answer's in what you measured.")
	checklist_changed.emit()


func can_request_recharge() -> bool:
	return job.required_fixes.has("recharge") and fixes.has("leak") and not fixes.has("recharge")


func request_recharge() -> void:
	if not can_request_recharge():
		return
	Events.say("On my way. ... Okay: recovered what was left, pulled a vacuum to 400 microns, held it, and weighed in 7 pounds 12 ounces of R-410A. All yours. Check it again.")
	sys.recharge()


## Things still wrong at the site before you can leave. Empty when ready.
func closeout_problems() -> PackedStringArray:
	var p := PackedStringArray()
	for f in job.required_fixes:
		if not fixes.has(f):
			p.append(FIX_LABELS.get(f, f))
	for v in job.verify:
		if not verified.has(v):
			p.append(VERIFY_LABELS.get(v, v))
	if diagnosis_choice < 0:
		p.append("Give your diagnosis on the tablet")
	if not sys.condenser_panel_on:
		p.append("Reinstall the condenser service panel")
	if not sys.furnace_door_on:
		p.append("Reinstall the furnace blower door")
	if not sys.disconnect_on:
		p.append("Put the disconnect back in")
	if not sys.furnace_switch_on:
		p.append("Turn the furnace switch back on")
	if sys.tstat_mode != "cool" or sys.tstat_fan != "auto":
		p.append("Set the thermostat back to COOL, fan AUTO")
	return p


func finish() -> Dictionary:
	if done:
		return {}
	var problems := closeout_problems()
	if not problems.is_empty():
		Events.say("Not yet. " + problems[0] + ".")
		return {}
	done = true
	var mult := 1.0
	var correct := diagnosis_choice == job.diagnosis_correct
	if correct:
		mult += 0.25
	mult -= 0.1 * hints_shown
	mult -= 0.25 * shocks
	mult -= 0.1 * wrong_parts
	mult = clampf(mult, 0.3, 1.25)
	var stars := 5
	stars -= 1 if not correct else 0
	stars -= mini(hints_shown, 2)
	stars -= shocks * 2
	stars -= wrong_parts
	stars = clampi(stars, 1, 5)
	var player := get_tree().get_first_node_in_group("player")
	var parts_cost := 0
	if player:
		for p in player.parts_taken:
			parts_cost += int(GameState.PARTS[p].cost) * int(player.parts_taken[p])
	var earned_xp := int(round(job.xp * mult))
	var new_notes := []
	for n in job.notebook_unlocks:
		if not GameState.notes_unlocked.has(n):
			new_notes.append(n)
	var leveled := GameState.complete_job(job, stars, earned_xp, job.pay)
	var result := {
		"job": job, "stars": stars, "xp": earned_xp, "pay": job.pay, "parts_cost": parts_cost,
		"diagnosis_correct": correct, "hints": hints_shown, "shocks": shocks, "wrong_parts": wrong_parts,
		"minutes": elapsed / 60.0, "new_notes": new_notes, "leveled": leveled,
	}
	GameState.last_result = result
	finished.emit(result)
	return result
