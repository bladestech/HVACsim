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
	"temp_rise": "Measure the furnace temperature rise (35-65 °F)",
	"flame_ua": "Read a healthy flame signal (µA)",
	"hp_rise": "Measure the heat pump's supply air rise",
	"box_temp": "Box back under 38 °F with the unit healthy",
	"sight_glass": "Check the sight glass: clear with the unit running",
	"ms_dt": "Measure the mini-split's coil split (return vs discharge air)",
	"comm_dc": "Read the S2-S3 communication signal at the indoor unit",
}
const FIX_LABELS := {
	"filter": "Replace the air filter",
	"capacitor": "Replace the failed capacitor (correct rating)",
	"contactor": "Replace the failed contactor",
	"leak": "Find and fix the leak",
	"recharge": "Restore the refrigerant charge",
	"flame_sensor": "Clean the flame sensor",
	"igniter": "Replace the hot surface igniter",
	"condensate": "Clear the plugged condensate trap",
	"defrost_sensor": "Replace the failed defrost sensor",
	"defrost": "Clear the iced outdoor coil",
	"ob_setting": "Fix the thermostat's reversing valve setting",
	"brazed_joint": "Repair the leaking brazed joint",
	"evap_fan_motor": "Replace the failed evaporator fan motor",
	"defrost_timer": "Replace the failed defrost time clock",
	"coil_defrost": "Clear the iced evaporator coil",
	"cond_coil": "Clean the condenser coil",
	"ms_filters": "Wash the indoor unit's filters",
	"ms_coil": "Clean the indoor coil and blower wheel",
	"s3": "Fix the loose S3 communication wire",
	"thermistor": "Replace the failed coil thermistor",
}
## Ray charges the company for his time when he does work you can't do yourself yet.
const RAY_RECHARGE_FEE := 45
const SELF_RECHARGE_BONUS := 70

var job: JobDef
var sys: HvacSystem
var split: SplitSystem   ## The same system when it's a house split system, else null.
var _site_kind := "house"
var host: SystemHost
var refrigerant: RefrigerantWork
var fixes := {}         ## fix id -> true
var verified := {}      ## verify id -> true
var hints_shown := 0
var diagnosis_choice := -1
var shocks := 0
var wrong_parts := 0
var elapsed := 0.0
var done := false
var ray_recharged := false
var no_nitrogen := false     ## Brazed without a nitrogen purge.
var self_recharged := false
var _said := {}
var _was_iced := false
var _lit_fails := 0


func _enter_tree() -> void:
	add_to_group("job_runner")


static func make_system(j: JobDef) -> HvacSystem:
	match j.system:
		"walkin":
			return WalkInCooler.new()
		"minisplit":
			return MiniSplit.new()
	return SplitSystem.new()


func _ready() -> void:
	host = SystemHost.find(self)
	sys = host.system
	if GameState.current_job_def:
		job = GameState.current_job_def
	else:
		var path := GameState.current_job
		if path == "":
			path = GameState.all_jobs()[0].get_meta("path")
		job = load(path)
	host.system = JobRunner.make_system(job)
	sys = host.system
	_site_kind = job.site
	split = sys as SplitSystem
	if split:
		split.heat_source = job.heat_source
	sys.outdoor_f = job.outdoor_f
	sys.indoor_f = job.indoor_f
	if job.season == "heating":
		sys.tstat_mode = "heat"
		sys.tstat_setpoint = 70.0
	elif sys.kind() == "walkin":
		sys.tstat_setpoint = 36.0
	sys.apply_effects(job.effects)
	host.fast_forward(job.prerun_seconds, 0.5 if job.prerun_seconds > 1200.0 else 0.25)
	# The space is at least as far off as the customer described when you arrive.
	if job.season == "heating":
		sys.indoor_f = minf(sys.indoor_f, job.indoor_f)
	else:
		sys.indoor_f = maxf(sys.indoor_f, job.indoor_f)
	_was_iced = sys.cycle.ice > 0.05
	refrigerant = RefrigerantWork.new()
	add_child(refrigerant)
	sys.event.connect(_on_sys_event)
	Events.reading_taken.connect(_on_reading)
	get_tree().create_timer(1.5).timeout.connect(func() -> void: Events.say(job.mentor_intro))
	get_tree().create_timer(9.0).timeout.connect(func() -> void:
		if job.training and not GameState.completed.has(job.id) and job.id.begins_with("01"):
			Events.say("Tools are on 1 through 7. J opens your tablet with the job details, Tab is your notebook. If you get stuck, ask me for a hint from the tablet."))
	# The gauges tool lives on the player, which is created after us.
	get_tree().process_frame.connect(_late_setup, CONNECT_ONE_SHOT)


func _late_setup() -> void:
	var player := get_tree().get_first_node_in_group("player")
	var g: Gauges = null
	if player:
		for t in player.tools:
			if t is Gauges:
				g = t
	refrigerant.setup(sys, g)


func _process(delta: float) -> void:
	if done:
		return
	elapsed += delta
	if _was_iced and sys.cycle.ice < 0.02 and fixes.has("filter"):
		_was_iced = false
		_say_once("thawed", "That suction line looks clear now. Coil should be thawed. Put it back in cool and check your split.")
	if job.required_fixes.has("defrost") and not fixes.has("defrost") and fixes.has("defrost_sensor") \
			and sys.cycle.outdoor_frost < 0.05:
		fixes["defrost"] = true
		_say_once("defrost_clear", "Coil's clean. Watch it run a while: it should heat now and defrost itself when it needs to.")
		checklist_changed.emit()
	if job.verify.has("box_temp") and not verified.has("box_temp") and sys.kind() == "walkin" \
			and sys.indoor_f < 38.0 and sys.healthy() and _fixes_done():
		_verify("box_temp", "Box is at %.0f. That walk-in's holding. The cook will be happy." % sys.indoor_f)
		checklist_changed.emit()
	# Walk-in: the coil has to be clear of ice (a defrost after the repair) before it can recover.
	if job.required_fixes.has("coil_defrost") and not fixes.has("coil_defrost") and sys.cycle.ice < 0.05:
		fixes["coil_defrost"] = true
		_say_once("wic_clear", "Coil's clear. Now let it pull the box back down.")
		checklist_changed.emit()


## Skip ahead (walk-ins take game hours to pull down). Refrigerant work in progress keeps
## its own clock, so this only runs the system.
func wait_minutes(m: float) -> void:
	host.fast_forward(m * 60.0, 0.5)
	Events.notify("%d minutes later. Box is at %.1f °F, %s." % [int(m), sys.indoor_f, sys.control_status()])
	_process(0.0)


func _say_once(key: String, text: String) -> void:
	if not _said.has(key):
		_said[key] = true
		Events.say(text)


func _fix(id: String) -> void:
	if job.required_fixes.has(id):
		fixes[id] = true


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
						_say_once("cap_ok", "Nice clean swap. Put the panel back, power it up and let's see it run.")
					elif not data.correct:
						wrong_parts += 1
						Events.say("Hold on. That's a %d/%d. The label says %d/%d. A wrong capacitor will run the motor hot or weak. Get the right one." % [int(data.herm), int(data.fan), int(sys.rated_capacitance("cap.C", "cap.HERM")), int(sys.rated_capacitance("cap.C", "cap.FAN"))])
				"contactor":
					_fix("contactor")
					_say_once("contactor_ok", "New contactor's in. Panel on, power up, and watch it pull in.")
				"igniter":
					_fix("igniter")
					_say_once("igniter_ok", "New igniter. Hope you held it by the base. Power up and watch it light.")
				"defrost_sensor":
					_fix("defrost_sensor")
					_say_once("dfs_ok", "Sensor's in. That coil's still iced though. Get it running in heat and force a defrost with the TEST pins.")
				_:
					if job.required_fixes.has(String(data.part)) and data.get("correct", true):
						_fix(String(data.part))
						_say_once(String(data.part) + "_ok", "Good swap. Put it back together and let's watch it run.")
					else:
						wrong_parts += 1
						Events.say("That part wasn't the problem. Test before you replace.")
		"part_serviced":
			match data.part:
				"flame_sensor":
					_fix("flame_sensor")
					_say_once("fs_ok", "Shiny. Put it back, power up, and read your microamps while it runs.")
				"condensate":
					if job.required_fixes.has("condensate"):
						fixes["condensate"] = true
						_say_once("cond_ok", "Hear that water go? That trap was packed. Power cycle it and watch the pressure switch close.")
				_:
					_fix(String(data.part))
		"ob_changed":
			if data.correct:
				_fix("ob_setting")
				_say_once("ob_ok", "That's it, O for this brand. Give it a minute in heat and feel the supply.")
			else:
				Events.say("B? Check the outdoor unit. CALVERN energizes the valve in cooling.")
		"leak_repaired":
			if data.get("brazed", false) and not data.get("nitrogen", true):
				no_nitrogen = true
				Events.say("Did you have nitrogen flowing through that pipe while you brazed? Without it, the inside of the copper scales up, and those flakes end up in the metering device. Watch your superheat.")
			if job.required_fixes.has("leak"):
				fixes["leak"] = true
				if data.get("brazed", false):
					_say_once("leak", "Joint's brazed. Now pull it down, prove the vacuum holds, and weigh in the charge.")
				elif GameState.can_do_refrigerant_work():
					_say_once("leak", "Found it. Now do it right: recover what's left, pull a vacuum, prove it holds, and weigh in the nameplate charge. Tablet has your refrigerant workflow.")
				else:
					_say_once("leak", "Found it. Now call me from the tablet and I'll recover, vac and weigh in a fresh charge. Once you're EPA certified and have the gear, that's your job.")
		"recharged":
			fixes["recharge"] = true
		"shock":
			shocks += 1
			Events.shocked.emit(data.source)
			if data.source == "line":
				Events.say("Whoa! That's still live! Kill the power and VERIFY it's dead with your meter before your hands go in there.")
			else:
				Events.say("That capacitor bit you. It holds a charge after power's off. Always discharge it with your insulated screwdriver first.")
		"overload_trip":
			if data.reason == "high_head":
				_say_once("trip_head", "Hear that? Compressor just shut itself off. It overheated with no fan pulling heat out of the coil.")
			else:
				_say_once("trip_lr", "Compressor tried to start, hummed and tripped on its overload.")
		"ignition_failed":
			if data.lit:
				_lit_fails += 1
				if _lit_fails == 1:
					_say_once("lit_dropout", "See that? Burners lit and dropped out a few seconds later. The board didn't believe there was a flame.")
			else:
				_say_once("no_light", "Gas valve opened and nothing lit. Did the igniter glow?")
		"lockout":
			_say_once("lockout_" + String(data.reason), "Board's locked out now. Count the flashes. Cycling power at the furnace switch resets it.")
		"pressure_switch_open":
			_say_once("ps_open", "Inducer's running but the board never got its pressure switch. No proven draft, no gas. That's a safety doing its job.")
		"flame_proven":
			if fixes.has("flame_sensor") or fixes.has("igniter") or fixes.has("condensate"):
				_say_once("proven", "Flame proven. Blower will come on in about thirty seconds once the heat exchanger warms up.")
		"defrost_start":
			_say_once("defrost_start", "There it goes: defrost. Valve shifts to cooling, outdoor fan stops, and the hot gas melts the coil. Steam is normal.")
	checklist_changed.emit()


func _on_reading(kind: String, data: Dictionary) -> void:
	var v: float = data.get("value", 0.0)
	var ok := sys.healthy() and _fixes_done()
	match kind:
		"delta_t":
			if job.verify.has("delta_t") and ok and v >= 15.0 and v <= 23.0:
				_verify("delta_t", "%.0f degree split. That's right where it should be." % v)
			if job.verify.has("ms_dt") and ok and v >= 5.0 + 10.0 * sys.cycle.speed and v <= 35.0:
				_verify("ms_dt", "%.0f degrees across the coil. Remember the inverter: the closer the room gets to setpoint, the slower it runs and the smaller that split gets." % v)
		"dc_voltage":
			var pr := _pair(data.a, data.b)
			if pr == "msi.S2|msi.S3":
				if v > 1.0 and job.verify.has("comm_dc") and ok:
					_verify("comm_dc", "See it bouncing around? That's the two boards talking. A steady number, or nothing at all, means they aren't.")
				elif v < 1.0 and sys.line_power():
					_say_once("s3_dead", "Nothing on S3 at the head. Go check what the outdoor unit is sending on its S2-S3.")
			elif pr == "ms.S2|ms.S3" and v > 1.0:
				_say_once("s3_out", "Steady %.0f volts at the outdoor block and it isn't bouncing. The outdoor board's calling out and nobody answers. Follow that wire." % v if v > 23.0 else "That's the signal bouncing. The outdoor side is talking.")
		"sight_glass":
			if v > 0.3:
				_say_once("bubbles", "Bubbles in the glass. On a system with a receiver, that means liquid isn't filling the line. Usually short of charge. Back it up with superheat before you add anything.")
			if job.verify.has("sight_glass") and ok and v < 0.1:
				_verify("sight_glass", "Clear glass, dry indicator. Solid liquid feeding the valve.")
		"temp_rise":
			if job.verify.has("temp_rise") and ok and v >= 35.0 and v <= 65.0:
				_verify("temp_rise", "%.0f degree rise. Inside the nameplate range of 35 to 65. Good." % v)
			if job.verify.has("hp_rise") and ok and v >= 15.0 and v <= 35.0:
				_verify("hp_rise", "Supply's %.0f degrees warmer than return. For a heat pump in this weather, that's healthy. It won't feel as hot as a furnace, and that's normal." % v)
		"amps":
			if data.wire == "wire.fan" and job.verify.has("fan_amps") and ok and v > 0.8 and v < 1.5:
				_verify("fan_amps", "%.1f amps on the fan. That motor's happy." % v)
			if data.wire == "wire.comp_common" and job.verify.has("comp_amps") and ok and v > 8.0 and v < 18.0:
				_verify("comp_amps", "%.1f amps on the compressor. Under its 14.1 RLA. Running right." % v)
		"capacitance":
			if job.verify.has("cap_test") and (data.a.begins_with("cap.") and data.b.begins_with("cap.")):
				var side := "FAN" if (data.a == "cap.FAN" or data.b == "cap.FAN") else "HERM"
				var rated := sys.rated_capacitance(data.a, data.b)
				if v >= 0.0:
					var pct := v / rated * 100.0
					var msg := "%s side reads %.2f µF on a %d µF rating. That's %.0f%%." % [side, v, int(rated), pct]
					if pct < 94.0:
						msg += " Out of spec. There's your problem."
					else:
						msg += " Within spec."
					_verify("cap_test", msg)
		"microamps":
			if v >= 0.0 and v < 1.0 and split != null and split.furnace.flame:
				_say_once("low_ua", "%.1f µA. The board needs about one to prove flame. That sensor's dirty." % v)
			if job.verify.has("flame_ua") and v >= 2.0:
				_verify("flame_ua", "%.1f microamps. Solid flame signal." % v)
		"superheat":
			if job.verify.has("superheat") and ok and v > 5.0 and v < 15.0:
				_verify("superheat", "%.0f superheat. TXV's feeding the coil right." % v)
		"subcooling":
			if job.verify.has("subcooling") and ok and v > 5.0 and v < 15.0:
				_verify("subcooling", "%.0f subcooling. Charge looks good." % v)
		"voltage":
			if (data.a == "cont.L1" and data.b == "cont.L2") or (data.a == "cont.L2" and data.b == "cont.L1"):
				if v < 2.0 and not sys.line_power():
					_say_once("verified_dead", "Zero volts L1 to L2. Good habit, verifying it dead.")
			if _pair(data.a, data.b) == "cont.coil_1|cont.coil_2" and v > 20.0 and not sys.load_power():
				_say_once("coil_v", "24 volts on the coil and it's not pulling in. What does that tell you?")
			if _pair(data.a, data.b) in ["efm1.1|efm1.2", "efm2.1|efm2.2"] and v > 100.0:
				_say_once("efm_v", "120 volts at the motor. If it has power and isn't turning, test the winding: switch off, ohms.")
			if _pair(data.a, data.b) == "ms.L1|ms.L2" and v < 2.0 and not sys.line_power():
				_say_once("ms_dead", "Zero volts at the outdoor block. Good, it's dead. Now you can work on it.")
			if _pair(data.a, data.b) == "ign.1|ign.2" and v > 100.0 and split != null and not split.furnace.igniter_ok:
				_say_once("ign_v", "120 at the igniter and no glow. The board's doing its part.")
		"resistance":
			if _pair(data.a, data.b) == "ign.1|ign.2" and is_inf(v):
				_say_once("ign_ol", "OL across the igniter. It's open. Cracked element.")
			if _pair(data.a, data.b) == "dfs.1|dfs.2" and is_inf(v):
				_say_once("dfs_ol", "Open thermistor. The board thinks that coil is warm, so it never defrosts.")
			if _pair(data.a, data.b) == "cont.coil_1|cont.coil_2" and is_inf(v):
				_say_once("coil_ol", "Open coil. That contactor's done.")
			if _pair(data.a, data.b) in ["efm1.1|efm1.2", "efm2.1|efm2.2"]:
				if is_inf(v):
					_say_once("efm_ol", "Open winding. That fan motor's burned out. Usually the internal thermal protector gave up.")
				else:
					_say_once("efm_ok", "%.0f ohms. That winding's intact." % v)
			if _pair(data.a, data.b) == "msi.th1|msi.th2":
				if is_inf(v):
					_say_once("th_ol", "OL. An open thermistor. The board can't read the coil, so it shuts everything down and flashes the code. That matches.")
				else:
					_say_once("th_ok", "%.1f k. Check that against the chart on the cover for the coil temperature: that one's reading right." % (v / 1000.0))
		"leak":
			located_leaks[String(data.get("point", ""))] = true
			if String(data.get("point", "")).begins_with("joint."):
				_say_once("joint_leak", "That's a brazed joint. You can't tighten that: the charge has to come out, then it gets cut or re-brazed with nitrogen flowing, then vacuum and a fresh charge.")
			_say_once("leak_found", "Got a hit? Confirm where it's strongest, then fix it.")


static func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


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


## Leaks at brazed joints can't be fixed with refrigerant in the system: the charge has to
## come out first. These are leak points the tech has pinpointed with the detector.
var located_leaks := {}


## Recovery can start once the leak is fixed, or when the leak is a brazed joint (which can't be
## fixed until the charge is out).
func can_start_recovery() -> bool:
	return not job.required_fixes.has("leak") or fixes.has("leak") or brazed_leak_located()


func brazed_leak_located() -> bool:
	for p in sys.leaks:
		if p.begins_with("joint.") and located_leaks.has(p):
			return true
	return false


func needs_recharge() -> bool:
	if not job.required_fixes.has("recharge") or fixes.has("recharge"):
		return false
	return fixes.has("leak") or brazed_leak_located()


func can_request_recharge() -> bool:
	return needs_recharge() and not GameState.can_do_refrigerant_work()


func request_recharge() -> void:
	if not can_request_recharge():
		return
	ray_recharged = true
	var brazed := ""
	for p in sys.leaks.duplicate():
		if p.begins_with("joint.") and located_leaks.has(p):
			brazed = p
			sys.cycle.charge = 0.0
			sys.braze_joint(p, true)
	var what := "recovered what was left, "
	if brazed != "":
		what += "brazed that joint with nitrogen flowing, "
	Events.say("On my way. ... Okay: %spulled a vacuum to 400 microns, held it, and weighed in %s of %s. All yours. Check it again." % [what, RefrigerantWork.lb_oz(sys.nameplate_lb()), sys.refrigerant()])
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
	p.append_array(sys.closeout_problems(job.season))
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
	mult -= 0.15 if no_nitrogen else 0.0
	mult = clampf(mult, 0.3, 1.25)
	var stars := 5
	stars -= 1 if not correct else 0
	stars -= mini(hints_shown, 2)
	stars -= shocks * 2
	stars -= wrong_parts
	stars -= 1 if no_nitrogen else 0
	stars = clampi(stars, 1, 5)
	var player := get_tree().get_first_node_in_group("player")
	var parts_cost := 0
	if player:
		for p in player.parts_taken:
			parts_cost += int(GameState.PARTS[p].cost) * int(player.parts_taken[p])
	var earned_xp := int(round(job.xp * mult))
	self_recharged = refrigerant.step == RefrigerantWork.Step.DONE
	var pay := job.pay
	if ray_recharged:
		pay -= RAY_RECHARGE_FEE
	elif self_recharged:
		pay += SELF_RECHARGE_BONUS
		earned_xp += 40
	var new_notes := []
	for n in job.notebook_unlocks:
		if not GameState.notes_unlocked.has(n):
			new_notes.append(n)
	var leveled := GameState.complete_job(job, stars, earned_xp, pay)
	var result := {
		"job": job, "stars": stars, "xp": earned_xp, "pay": pay, "parts_cost": parts_cost,
		"diagnosis_correct": correct, "hints": hints_shown, "shocks": shocks, "wrong_parts": wrong_parts,
		"minutes": elapsed / 60.0, "new_notes": new_notes, "leveled": leveled,
		"ray_recharged": ray_recharged, "no_nitrogen": no_nitrogen, "self_recharged": self_recharged,
	}
	GameState.last_result = result
	finished.emit(result)
	return result
