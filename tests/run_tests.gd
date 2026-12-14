extends SceneTree
## Headless simulation tests. Run:
##   godot --headless --path . -s tests/run_tests.gd

var _fails := 0
var _checks := 0


func _init() -> void:
	_test_pt_chart()
	_test_normal_operation()
	_test_clogged_filter()
	_test_fan_capacitor_failure()
	_test_low_charge()
	_test_meter_readings()
	_test_capacitor_safety()
	print("\n%d/%d checks passed" % [_checks - _fails, _checks])
	quit(1 if _fails > 0 else 0)


func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func run(sys: SplitSystem, seconds: float, dt := 0.1) -> void:
	var t := 0.0
	while t < seconds:
		sys.step(dt)
		t += dt


func report(name: String, s: SplitSystem) -> void:
	var c := s.cycle
	print("%s: suction %.0f psig (%.0f°F) SH %.1f | head %.0f psig (%.0f°F) SC %.1f | dT %.1f | comp %.1fA fan %.1fA | ice %.2f | room %.1f°F" % [
		name, c.suction_psig, c.evap_sat_f(), c.superheat_f, c.head_psig, c.cond_sat_f(), c.subcooling_f,
		c.delta_t_f, s.comp_amps, s.fan_amps, c.ice, s.indoor_f])


func _test_pt_chart() -> void:
	print("P-T chart")
	check(absf(Refrigerant.sat_pressure("R-410A", 40.0) - 118.0) < 0.1, "R-410A 40°F = 118 psig")
	check(absf(Refrigerant.sat_temp("R-410A", 118.0) - 40.0) < 0.1, "R-410A 118 psig = 40°F")
	check(absf(Refrigerant.sat_temp("R-410A", 391.0) - 115.0) < 0.5, "R-410A ~391 psig = 115°F")


func _test_normal_operation() -> void:
	print("Normal operation")
	var s := SplitSystem.new()
	run(s, 90.0)
	report("  normal", s)
	check(s.compressor_running and s.fan_running and s.blower_running, "everything runs on a cooling call")
	check(s.cycle.suction_psig > 120 and s.cycle.suction_psig < 145, "suction ~130 psig")
	check(s.cycle.head_psig > 360 and s.cycle.head_psig < 420, "head ~390 psig")
	check(absf(s.cycle.superheat_f - 10.0) < 3.0, "TXV superheat ~10°F")
	check(absf(s.cycle.subcooling_f - 10.0) < 3.0, "subcooling ~10°F")
	check(s.cycle.delta_t_f > 16 and s.cycle.delta_t_f < 22, "delta T 16-22°F")
	check(s.cycle.ice < 0.01, "no ice")


func _test_clogged_filter() -> void:
	print("Clogged filter")
	var s := SplitSystem.new()
	s.apply_effects({"filter_restriction": 0.8})
	run(s, 600.0)
	report("  clogged", s)
	check(s.cycle.evap_sat_f() < 32.0, "evaporator below freezing")
	check(s.cycle.ice > 0.1, "ice builds")
	s.replace_filter()
	s.tstat_mode = "off"
	s.tstat_fan = "on"
	run(s, 120.0)
	check(s.cycle.ice < 0.01, "fan-only thaws the coil")
	s.tstat_mode = "cool"
	s.tstat_fan = "auto"
	run(s, 90.0)
	report("  fixed", s)
	check(s.cycle.evap_sat_f() > 38.0, "evaporator back above freezing")


func _test_fan_capacitor_failure() -> void:
	print("Failed fan capacitor")
	var s := SplitSystem.new()
	s.apply_effects({"cap_fan_uf": 0.4})
	var tripped := [false]
	s.event.connect(func(k: String, _d: Dictionary) -> void:
		if k == "overload_trip": tripped[0] = true)
	run(s, 20.0)
	report("  20 s", s)
	check(s.fan_stalled and not s.fan_running, "fan hums but does not spin")
	check(s.fan_amps > 2.0, "stalled fan draws high amps")
	run(s, 120.0)
	check(tripped[0], "compressor trips on overload from high head")
	check(absf(s.measure_capacitance("cap.C", "cap.FAN") - 0.4) < 0.01, "meter reads 0.4 µF on FAN")


func _test_low_charge() -> void:
	print("Low charge")
	var s := SplitSystem.new()
	s.apply_effects({"cycle.charge": 0.72, "leaks": ["port.suction_core"], "leak_rate": 0.0005})
	run(s, 120.0)
	report("  low", s)
	check(s.cycle.superheat_f > 20.0, "high superheat")
	check(s.cycle.subcooling_f < 4.0, "low subcooling")
	check(s.leak_strength("port.suction_core") > 0.5, "leak detectable at core")
	check(s.repair_leak("port.suction_core") == "", "core tightened")
	s.recharge()
	run(s, 90.0)
	report("  fixed", s)
	check(absf(s.cycle.superheat_f - 10.0) < 3.0, "superheat back to ~10")


func _test_meter_readings() -> void:
	print("Meter readings")
	var s := SplitSystem.new()
	run(s, 30.0)
	check(absf(s.measure_voltage("cont.L1", "cont.L2") - 240.0) < 1.0, "240 V line side")
	check(absf(s.measure_voltage("cont.L1", "gnd") - 120.0) < 1.0, "120 V leg to ground")
	check(absf(s.measure_voltage("cont.coil_1", "cont.coil_2") - 24.0) < 0.5, "24 V on contactor coil")
	check(s.measure_voltage("cap.C", "cap.HERM") > 300.0, "run cap voltage above line while running")
	s.disconnect_on = false
	run(s, 1.0)
	check(s.measure_voltage("disc.load_L1", "disc.load_L2") < 1.0, "load side dead with disconnect pulled")
	check(absf(s.measure_voltage("disc.line_L1", "disc.line_L2") - 240.0) < 1.0, "line side still live")
	check(absf(s.measure_voltage("cont.coil_1", "cont.coil_2") - 24.0) < 0.5, "24 V still present: separate circuit")


func _test_capacitor_safety() -> void:
	print("Capacitor safety")
	var s := SplitSystem.new()
	s.apply_effects({"cap_fan_uf": 0.4})
	run(s, 5.0)
	check(s.replace_capacitor(45, 5) == "shock_line", "shock when power is on")
	s.disconnect_on = false
	run(s, 1.0)
	check(s.measure_voltage("cap.C", "cap.HERM") > 300.0, "cap still holds charge after power off")
	check(s.replace_capacitor(45, 5) == "shock_cap", "shock from stored charge")
	s.cap_stored_v = 370.0
	s.discharge_capacitor()
	check(s.replace_capacitor(45, 5) == "", "safe replacement after discharge")
	s.disconnect_on = true
	run(s, 30.0)
	check(s.fan_running, "fan runs with new capacitor")
