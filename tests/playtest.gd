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
	get_tree().create_timer(240.0).timeout.connect(func() -> void:
		print("PLAYTEST TIMED OUT")
		get_tree().quit(2))
	_run.call_deferred()


func _run() -> void:
	gs = get_node("/root/GameState")
	gs.persist = false
	for job in gs.all_jobs():
		await _load(job.get_meta("path"))
		print("\n== %s ==" % job.title)
		match job.id:
			"01_dirty_filter": await _job1()
			"02_fan_capacitor": await _job2()
			"03_low_charge": await _job3()
		var problems: PackedStringArray = runner.closeout_problems()
		if not problems.is_empty():
			print("  still open: ", problems)
		var r: Dictionary = runner.finish()
		_check(not r.is_empty(), "job wraps up")
		if not r.is_empty():
			print("  result: %d stars, %d xp" % [r.stars, r.xp])
		site.queue_free()
		await get_tree().process_frame
	print("\nPLAYTEST %s" % ("PASSED" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(1 if fails > 0 else 0)


func _load(path: String) -> void:
	gs.current_job = path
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
	m.cycle_mode()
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
