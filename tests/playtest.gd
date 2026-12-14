extends Node
## Bot playtest: loads the real job site for each job and plays it through the same
## tool and action code a player uses, then checks the job can be wrapped up.
##   godot --headless --path . res://tests/playtest.tscn

const SITE := "res://scenes/world/job_site.tscn"

var gs: Node
var site: Node
var player: Node
var runner: JobRunner
var host: SystemHost
var fails := 0


func _ready() -> void:
	get_tree().create_timer(900.0).timeout.connect(func() -> void:
		print("PLAYTEST TIMED OUT")
		get_tree().quit(2))
	_run.call_deferred()


func _run() -> void:
	gs = get_node("/root/GameState")
	gs.persist = false
	for job in gs.training_jobs():
		gs.start_training_job(job.get_meta("path"))
		await _load()
		print("\n== %s ==" % job.title)
		match job.id:
			"01_dirty_filter": await _job1()
			"02_fan_capacitor": await _job2()
			"03_low_charge": await _job3()
		await _wrap_up()
	# Generated calls from the fault templates, one per template.
	var generated := {
		"heat_flame_sensor": _flame_sensor, "heat_igniter": _igniter, "heat_condensate": _condensate,
		"hp_ob_setting": _ob_setting, "hp_defrost_sensor": _defrost_sensor, "cool_contactor": _contactor,
		"cool_low_charge": _certified_charge, "cool_brazed_leak": _brazed_leak,
		"ms_dirty_filters": _ms_filters, "ms_dirty_coil": _ms_coil, "ms_comm_error": _ms_comm,
		"ms_thermistor": _ms_thermistor, "wic_evap_fan": _wic_fan, "wic_dirty_condenser": _wic_condenser,
		"wic_defrost_timer": _wic_timer,
	}
	for id in generated:
		var t := JobGenerator.template(id)
		_check(t != null, "template %s loads" % id)
		if t == null:
			continue
		gs.current_board_index = -1
		gs.current_job = ""
		gs.current_job_def = JobGenerator.make(t, 1234)
		await _load()
		print("\n== %s (%s, %s, %d°F) ==" % [t.title, runner.job.customer, runner.job.get_meta("address"), int(runner.job.outdoor_f)])
		await generated[id].call()
		runner.choose_diagnosis(runner.job.diagnosis_correct)
		await _wrap_up()
	_test_board()
	print("\nPLAYTEST %s" % ("PASSED" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(1 if fails > 0 else 0)


func _wrap_up() -> void:
	var problems: PackedStringArray = runner.closeout_problems()
	if not problems.is_empty():
		print("  still open: ", problems)
	var r: Dictionary = runner.finish()
	_check(not r.is_empty(), "job wraps up")
	if not r.is_empty():
		print("  result: %d stars, %d xp, $%d" % [r.stars, r.xp, r.pay])
	site.queue_free()
	await get_tree().process_frame


func _load() -> void:
	site = load(SITE).instantiate()
	get_tree().root.add_child(site)
	for i in 5:
		await get_tree().process_frame
	player = get_tree().get_first_node_in_group("player")
	runner = get_tree().get_first_node_in_group("job_runner")
	host = get_tree().get_first_node_in_group("system_host")


func _check(ok: bool, msg: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fails += 1


func hs(id: String) -> Hotspot:
	for n in get_tree().get_nodes_in_group("hotspots"):
		if n.id == id:
			return n
	push_error("no hotspot " + id)
	return null


func tool(i: int) -> Tool:
	player.select_tool(i)
	return player.current_tool()


func act(id: String) -> void:
	player.do_action(hs(id))


func sim(seconds: float) -> void:
	host.fast_forward(seconds, 0.1)
	await get_tree().process_frame


func _job1() -> void:
	var sys := host.system
	_check(sys.cycle.ice > 0.2, "coil is iced on arrival (%.2f)" % sys.cycle.ice)
	act("air.return")  # inspect
	player.take_part("filter_16x25")
	act("air.return")  # replace
	_check(runner.fixes.has("filter"), "filter replaced")
	sys.tstat_mode = "off"
	sys.tstat_fan = "on"
	await sim(120)
	_check(sys.cycle.ice < 0.02, "coil thawed with fan only")
	sys.tstat_mode = "cool"
	sys.tstat_fan = "auto"
	await sim(150)
	var t := tool(4)
	t.primary(hs("air.return"))
	t.primary(hs("air.supply"))
	t.emit_readings()
	print("  ", t.readout().replace("\n", " | "))
	_check(runner.verified.has("delta_t"), "delta T verified")
	runner.choose_diagnosis(1)


func _job2() -> void:
	var sys := host.system
	await sim(10)
	_check(sys.fan_stalled, "fan is stalled on arrival")
	tool(6)
	act("cond.panel")
	act("disc.pullout")
	_check(not sys.line_power(), "power off at disconnect")
	var m := tool(1) as Multimeter
	m.primary(hs("cont.L1"))
	m.secondary(hs("cont.L2"))
	m.emit_readings()
	_check(sys.measure_voltage("cont.L1", "cont.L2") < 1.0, "verified dead")
	while Multimeter.MODES[m.mode] != "µF":
		m.cycle_mode()
	m.primary(hs("cap.C"))
	m.secondary(hs("cap.FAN"))
	print("  before discharge: ", m.readout().replace("\n", " | "))
	tool(6)
	act("cap.body")  # discharge
	m = tool(1) as Multimeter
	m.emit_readings()
	print("  after discharge: ", m.readout().replace("\n", " | "))
	_check(runner.verified.has("cap_test"), "capacitor tested")
	player.take_part("cap_45_5")
	tool(0)
	act("cap.body")  # replace
	_check(runner.fixes.has("capacitor"), "capacitor replaced")
	tool(6)
	act("cond.panel")
	act("disc.pullout")
	await sim(90)
	_check(sys.fan_running and sys.compressor_running, "fan and compressor running")
	var c := tool(2)
	c.primary(hs("wire.fan"))
	c.emit_readings()
	_check(runner.verified.has("fan_amps"), "fan amps verified")
	runner.choose_diagnosis(1)


func _job3() -> void:
	var sys := host.system
	var g := tool(3) as Gauges
	for id in ["port.suction", "port.liquid", "pipe.suction", "pipe.liquid"]:
		g.primary(hs(id))
	print("  ", g.readout().replace("\n", " | "))
	_check(sys.leak_strength("port.suction_core") > 0.5, "leak detector can find the suction core")
	tool(6)
	act("port.suction")
	_check(runner.fixes.has("leak"), "leak fixed at suction core")
	runner.request_recharge()
	await sim(120)
	g = tool(3) as Gauges
	g.emit_readings()
	print("  ", g.readout().replace("\n", " | "))
	_check(runner.verified.has("superheat") and runner.verified.has("subcooling"), "superheat and subcooling verified")
	runner.choose_diagnosis(2)


# ------------------------------------------------------------------ generated calls

func measure_rise(key: String) -> void:
	var t := tool(4)
	t.primary(hs("air.return"))
	t.primary(hs("air.supply"))
	t.emit_readings()
	print("  ", t.readout().replace("\n", " | "))
	_check(runner.verified.has(key), key + " verified")


func meter(mode_name: String) -> Multimeter:
	var m := tool(1) as Multimeter
	while Multimeter.MODES[m.mode] != mode_name:
		m.cycle_mode()
	return m


func _flame_sensor() -> void:
	var sys := host.system
	print("  furnace: %s, LED code %d, tries %d" % [sys.furnace.state_name(), sys.furnace.led_code(), sys.furnace.tries])
	_check(not sys.furnace.heat_blower, "no heat on arrival")
	# Reset the lockout and read the flame signal through a few trials.
	act("furn.switch")
	act("furn.switch")
	var best := 0.0
	for i in 60:
		await sim(1)
		best = maxf(best, sys.measure_microamps("flame.rod", "furn.FS"))
	print("  best flame signal before cleaning: %.2f µA" % best)
	_check(best < 1.0, "weak flame signal")
	act("furn.switch")  # off
	player.take_part("emery_cloth")
	tool(6)
	act("flame.body")
	_check(runner.fixes.has("flame_sensor"), "flame sensor cleaned")
	act("furn.switch")  # on
	await sim(150)
	_check(sys.furnace.flame and sys.furnace.heat_blower, "burners lit and blower on")
	var m := meter("µA")
	m.primary(hs("flame.rod"))
	m.secondary(hs("furn.FS"))
	m.emit_readings()
	print("  ", m.readout().replace("\n", " | "))
	_check(runner.verified.has("flame_ua"), "flame signal verified")
	await sim(120)
	measure_rise("temp_rise")


func _igniter() -> void:
	var sys := host.system
	act("furn.switch")  # off
	var m := meter("Ω")
	m.primary(hs("ign.1"))
	m.secondary(hs("ign.2"))
	m.emit_readings()
	print("  igniter: ", m.readout().replace("\n", " | "))
	_check(is_inf(sys.measure_resistance("ign.1", "ign.2")), "igniter reads open")
	player.take_part("igniter")
	tool(0)
	act("ign.body")
	_check(runner.fixes.has("igniter"), "igniter replaced")
	act("furn.switch")
	await sim(170)
	_check(sys.furnace.heat_blower, "heating after igniter swap")
	await sim(100)
	measure_rise("temp_rise")


func _condensate() -> void:
	var sys := host.system
	print("  LED code %d, pressure switch closed: %s" % [sys.furnace.led_code(), sys.furnace.pressure_switch_closed])
	_check(not sys.furnace.pressure_switch_closed, "pressure switch open on arrival")
	tool(0)
	act("furn.trap")
	_check(runner.fixes.has("condensate"), "trap cleared")
	act("furn.switch")
	act("furn.switch")
	await sim(170)
	_check(sys.furnace.heat_blower, "heating after clearing the trap")
	await sim(100)
	measure_rise("temp_rise")


func _ob_setting() -> void:
	var sys := host.system
	await sim(30)
	print("  before: supply %.1f, return %.1f" % [sys.temperature_at("air.supply"), sys.temperature_at("air.return")])
	_check(sys.temperature_at("air.supply") < sys.temperature_at("air.return"), "blowing cold in heat mode")
	sys.set_ob("O")
	_check(runner.fixes.has("ob_setting"), "O/B corrected")
	await sim(240)
	measure_rise("hp_rise")


func _defrost_sensor() -> void:
	var sys := host.system
	print("  frost %.2f, suction %.0f psig" % [sys.cycle.outdoor_frost, sys.cycle.suction_psig])
	_check(sys.cycle.outdoor_frost > 0.8, "outdoor coil iced on arrival")
	tool(6)
	act("cond.panel")
	act("disc.pullout")
	var m := meter("Ω")
	m.primary(hs("dfs.1"))
	m.secondary(hs("dfs.2"))
	m.emit_readings()
	print("  sensor: ", m.readout().replace("\n", " | "))
	player.take_part("defrost_sensor")
	tool(0)
	act("dfs.body")
	_check(runner.fixes.has("defrost_sensor"), "defrost sensor replaced")
	tool(6)
	act("disc.pullout")
	await sim(60)
	act("dfb.test")
	_check(sys.defrosting, "forced defrost started")
	await sim(240)
	await get_tree().process_frame
	_check(runner.fixes.has("defrost"), "coil cleared (frost %.2f)" % sys.cycle.outdoor_frost)
	act("cond.panel")
	await sim(240)
	measure_rise("hp_rise")


func _contactor() -> void:
	var sys := host.system
	_check(sys.call_y and not sys.contactor_closed, "calling but contactor open")
	tool(6)
	act("cond.panel")
	act("disc.pullout")
	var m := meter("Ω")
	m.primary(hs("cont.coil_1"))
	m.secondary(hs("cont.coil_2"))
	m.emit_readings()
	print("  coil: ", m.readout().replace("\n", " | "))
	player.take_part("contactor_30a")
	tool(6)
	act("cont.body")
	_check(runner.fixes.has("contactor"), "contactor replaced")
	act("cond.panel")
	act("disc.pullout")
	await sim(120)
	var c := tool(2)
	c.primary(hs("wire.comp_common"))
	c.emit_readings()
	print("  ", c.readout().replace("\n", " | "))
	_check(runner.verified.has("comp_amps"), "compressor amps verified")


## The certified path: recover, evacuate, decay test, weigh in.
func _certified_charge() -> void:
	var sys := host.system
	gs.certs = ["epa608"]
	gs.owned = gs.REFRIGERANT_KIT.duplicate()
	var g := tool(3) as Gauges
	for id in ["port.suction", "port.liquid", "pipe.suction", "pipe.liquid"]:
		g.primary(hs(id))
	var leak: String = runner.job.effects.leaks[0]
	print("  leak at ", leak)
	if leak.begins_with("port."):
		tool(6)
		act(leak.trim_suffix("_core"))
	else:
		sys.repair_leak(leak)  # brazed joint repair has no hotspot yet
	_check(runner.fixes.has("leak"), "leak fixed")
	_check(not runner.can_request_recharge(), "certified tech doesn't call Ray")
	sys.tstat_mode = "off"
	await sim(20)
	var w := runner.refrigerant
	_check(w.blocker() == "", "ready to recover (%s)" % w.blocker())
	w.start_recovery()
	for i in 200:
		w._process(1.0)
	w.start_evacuation()
	for i in 200:
		w._process(1.0)
	w.start_decay_test()
	for i in 200:
		w._process(1.0)
	print("  ", w.message)
	_check(w.step == RefrigerantWork.Step.CHARGE, "vacuum held")
	w.weigh_in(w.nameplate())
	_check(runner.fixes.has("recharge"), "charge weighed in")
	sys.tstat_mode = "cool"
	await sim(240)
	g = tool(3) as Gauges
	g.emit_readings()
	print("  ", g.readout().replace("\n", " | "))
	_check(runner.verified.has("superheat") and runner.verified.has("subcooling"), "superheat and subcooling verified")
	gs.certs = []
	gs.owned = []


## Leak at a brazed joint, certified with a torch and nitrogen: recover, braze, vac, weigh in.
func _brazed_leak() -> void:
	var sys := host.system
	gs.certs = ["epa608"]
	gs.owned = gs.REFRIGERANT_KIT.duplicate()
	gs.owned.append_array(["torch_kit", "nitrogen"])
	var g := tool(3) as Gauges
	for id in ["port.suction", "port.liquid", "pipe.suction", "pipe.liquid"]:
		g.primary(hs(id))
	var leak: String = runner.job.effects.leaks[0]
	print("  leak at ", leak)
	_check(leak.begins_with("joint."), "leak is at a brazed joint")
	Events.reading_taken.emit("leak", {"point": leak})   # what the detector reports there
	tool(0)
	act(leak)
	_check(sys.leaks.has(leak), "can't braze a charged system")
	sys.tstat_mode = "off"
	await sim(20)
	var w := runner.refrigerant
	_check(w.blocker() == "" and runner.can_start_recovery(), "ready to recover (%s)" % w.blocker())
	w.start_recovery()
	for i in 200:
		w._process(1.0)
	player.take_part("brazing_rod")
	act(leak)
	_check(runner.fixes.has("leak") and not runner.no_nitrogen, "joint brazed with nitrogen")
	w.start_evacuation()
	for i in 200:
		w._process(1.0)
	w.start_decay_test()
	for i in 200:
		w._process(1.0)
	_check(w.step == RefrigerantWork.Step.CHARGE, "vacuum held")
	w.weigh_in(w.nameplate())
	sys.tstat_mode = "cool"
	await sim(240)
	g = tool(3) as Gauges
	g.emit_readings()
	print("  ", g.readout().replace("\n", " | "))
	_check(runner.verified.has("superheat") and runner.verified.has("subcooling"), "superheat and subcooling verified")
	gs.certs = []
	gs.owned = []


func _ms_filters() -> void:
	var sys := host.system as MiniSplit
	print("  %s, room %.1f" % [sys.control_status(), sys.indoor_f])
	tool(0)
	act("msi.front")
	act("msi.filters")
	_check(runner.fixes.has("ms_filters"), "filters washed")
	act("msi.front")
	await sim(900)
	measure_rise("ms_dt")


func _ms_coil() -> void:
	var sys := host.system as MiniSplit
	tool(0)
	act("msi.front")
	act("msi.filters")
	act("msd.pullout")
	player.take_part("coil_cleaner")
	act("msi.coil")
	_check(runner.fixes.has("ms_coil") and sys.filter_dirt == 0.0, "coil and wheel cleaned")
	act("msd.pullout")
	act("msi.front")
	await sim(900)
	measure_rise("ms_dt")


func _ms_comm() -> void:
	var sys := host.system as MiniSplit
	print("  display: %s" % sys.control_status())
	_check(sys.error_code == "E6", "E6 on arrival")
	tool(6)
	act("ms.panel")
	tool(0)
	act("msi.front")
	var m := meter("V DC")
	m.primary(hs("ms.S2"))
	m.secondary(hs("ms.S3"))
	m.emit_readings()
	print("  outdoor S2-S3: ", m.readout().replace("\n", " | "))
	m.primary(hs("msi.S2"))
	m.secondary(hs("msi.S3"))
	m.emit_readings()
	print("  indoor S2-S3: ", m.readout().replace("\n", " | "))
	tool(0)
	act("msd.pullout")
	tool(6)
	act("msi.S3")
	_check(runner.fixes.has("s3"), "S3 tightened")
	tool(0)
	act("msd.pullout")
	await sim(90)
	_check(sys.error_code == "" and sys.compressor_running, "running again")
	m = meter("V DC")
	m.primary(hs("msi.S2"))
	m.secondary(hs("msi.S3"))
	m.emit_readings()
	_check(runner.verified.has("comm_dc"), "communication verified")
	tool(6)
	act("ms.panel")
	tool(0)
	act("msi.front")
	await sim(240)
	measure_rise("hp_rise")


func _ms_thermistor() -> void:
	var sys := host.system as MiniSplit
	_check(sys.error_code == "E1", "E1 on arrival")
	tool(0)
	act("msi.front")
	act("msd.pullout")
	var m := meter("Ω")
	m.primary(hs("msi.th1"))
	m.secondary(hs("msi.th2"))
	m.emit_readings()
	print("  thermistor: ", m.readout().replace("\n", " | "))
	player.take_part("thermistor")
	tool(0)
	act("msi.th_body")
	_check(runner.fixes.has("thermistor"), "thermistor replaced")
	act("msd.pullout")
	act("msi.front")
	await sim(900)
	measure_rise("ms_dt")


func wait_box() -> void:
	for i in 24:
		if runner.verified.has("box_temp"):
			break
		runner.wait_minutes(15.0)
		await get_tree().process_frame
	var sys := host.system as WalkInCooler
	print("  box %.1f °F, ice %.2f, %s" % [sys.indoor_f, sys.cycle.ice, sys.control_status()])
	_check(runner.verified.has("box_temp"), "box back to temperature")


func sight_glass() -> void:
	var sys := host.system as WalkInCooler
	for i in 8:
		if sys.compressor_running:
			break
		runner.wait_minutes(5.0)
	tool(0)
	act("wic.sight")
	_check(runner.verified.has("sight_glass"), "sight glass verified clear")


func _wic_fan() -> void:
	var sys := host.system as WalkInCooler
	print("  box %.1f °F, ice %.2f, fans %d" % [sys.indoor_f, sys.cycle.ice, sys.evap_fans_running()])
	_check(sys.indoor_f > 41.0, "box warm on arrival")
	tool(0)
	act("wic.evap_switch")
	var m := meter("Ω")
	m.primary(hs("efm2.1"))
	m.secondary(hs("efm2.2"))
	m.emit_readings()
	print("  fan 2: ", m.readout().replace("\n", " | "))
	player.take_part("evap_fan_motor")
	tool(6)
	act("wic.fan2")
	_check(runner.fixes.has("evap_fan_motor"), "fan motor replaced")
	tool(0)
	act("wic.evap_switch")
	act("wic.timer")
	await sim(1)
	_check(sys.defrosting or sys.cycle.ice < 0.05, "defrost started")
	await wait_box()
	_check(runner.fixes.has("coil_defrost"), "coil cleared")
	sight_glass()


func _wic_condenser() -> void:
	var sys := host.system as WalkInCooler
	print("  box %.1f °F, %s, head %.0f psig" % [sys.indoor_f, sys.control_status(), sys.cycle.head_psig])
	tool(0)
	act("wic.disc")
	player.take_part("coil_cleaner")
	act("wic.cond_coil")
	_check(runner.fixes.has("cond_coil"), "condenser cleaned")
	act("wic.disc")
	await wait_box()
	sight_glass()


func _wic_timer() -> void:
	var sys := host.system as WalkInCooler
	print("  box %.1f °F, ice %.2f, %s" % [sys.indoor_f, sys.cycle.ice, sys.control_status()])
	_check(sys.cycle.ice > 0.7, "coil iced on arrival")
	tool(0)
	act("wic.timer")
	_check(not sys.defrosting, "dead clock won't start a defrost")
	act("wic.disc")
	player.take_part("defrost_timer")
	tool(6)
	act("wic.timer")
	_check(runner.fixes.has("defrost_timer"), "time clock replaced")
	tool(0)
	act("wic.disc")
	act("wic.timer")
	await sim(1)
	_check(sys.defrosting, "manual defrost started")
	await wait_box()
	_check(runner.fixes.has("coil_defrost"), "coil cleared")


func _test_board() -> void:
	print("\n== Dispatch board ==")
	for day in [1, 20, 45]:
		var b := JobGenerator.make_board(day, 5)
		var names := []
		for e in b:
			names.append(e.template)
		print("  %s: %s" % [JobGenerator.date_text(day), ", ".join(names)])
		_check(b.size() == JobGenerator.CALLS_PER_DAY, "board has %d calls" % b.size())
	var a := JobGenerator.make(JobGenerator.template("cool_fan_capacitor"), 99)
	var b2 := JobGenerator.make(JobGenerator.template("cool_fan_capacitor"), 99)
	_check(a.customer == b2.customer and a.effects == b2.effects, "same seed rebuilds the same call")
