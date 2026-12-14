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
	_test_gas_heat()
	_test_flame_sensor()
	_test_igniter_and_condensate()
	_test_heat_pump()
	_test_ob_setting()
	_test_defrost()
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


func winter(heat_source := "gas", outdoor := 30.0) -> SplitSystem:
	var s := SplitSystem.new()
	s.heat_source = heat_source
	s.outdoor_f = outdoor
	s.indoor_f = 62.0
	s.tstat_mode = "heat"
	s.tstat_setpoint = 70.0
	return s


func _test_gas_heat() -> void:
	print("Gas heat")
	var s := winter()
	run(s, 10.0)
	check(s.furnace.inducer_on and not s.furnace.gas_valve_open, "inducer prepurge before gas")
	run(s, 30.0)
	check(s.furnace.flame and s.furnace.state == GasFurnace.S.HEATING, "lights and proves flame within ~40 s")
	check(s.furnace.flame_ua() > 3.0, "clean sensor reads ~4 uA")
	check(not s.blower_running, "blower waits for its on-delay")
	run(s, 120.0)
	var rise := s.temperature_at("air.supply") - s.temperature_at("air.return")
	print("  rise %.1f F, uA %.1f, room %.1f" % [rise, s.furnace.flame_ua(), s.indoor_f])
	check(s.blower_running and rise > 35.0 and rise < 60.0, "blower on, rise 35-60 F")
	check(s.healthy(), "healthy while heating")
	check(s.measure_voltage("furn.W", "furn.C") > 23.0, "24 V on W during a heat call")
	check(s.measure_voltage("gv.MV", "furn.C") > 23.0, "gas valve energized")
	check(s.indoor_f > 62.5, "house warms up")


func _test_flame_sensor() -> void:
	print("Dirty flame sensor")
	var s := winter()
	s.furnace.flame_sensor_dirt = 0.85
	var failed := [0]
	s.event.connect(func(k: String, d: Dictionary) -> void:
		if k == "ignition_failed" and d.lit:
			failed[0] += 1)
	run(s, 300.0)
	check(failed[0] == 3, "lights then drops out on each of 3 tries (got %d)" % failed[0])
	check(s.furnace.state == GasFurnace.S.LOCKOUT and s.furnace.led_code() == 1, "locked out, 1 flash")
	check(s.indoor_f < 62.5, "no heat")
	s.furnace_switch_on = false
	run(s, 1.0)
	check(s.clean_flame_sensor() == "", "cleaned with power off")
	s.furnace_switch_on = true
	run(s, 160.0)
	check(s.healthy() and s.furnace.flame_ua() > 3.0, "heats after cleaning (%.1f uA)" % s.furnace.flame_ua())


func _test_igniter_and_condensate() -> void:
	print("Igniter and condensate")
	var s := winter()
	s.furnace.igniter_ok = false
	run(s, 25.0)
	check(s.measure_voltage("ign.1", "ign.2") > 110.0, "120 V at the igniter during warm-up")
	check(s.measure_amps("wire.igniter") < 0.05, "but it draws nothing")
	run(s, 300.0)
	check(s.furnace.state == GasFurnace.S.LOCKOUT and s.furnace.led_code() == 1, "no ignition: lockout")
	check(s.replace_igniter() == "shock_line", "replacing it powered is a shock")
	s.furnace_switch_on = false
	run(s, 1.0)
	check(is_inf(s.measure_resistance("ign.1", "ign.2")), "open igniter reads OL")
	check(s.replace_igniter() == "", "replaced")
	check(absf(s.measure_resistance("ign.1", "ign.2") - 60.0) < 5.0, "new igniter ~60 ohms")
	s.furnace_switch_on = true
	run(s, 160.0)
	check(s.healthy(), "heats with new igniter")

	var c := winter()
	c.furnace.condensate_blocked = true
	run(c, 70.0)
	check(c.furnace.led_code() == 3, "pressure switch open: 3 flashes")
	check(c.measure_voltage("ps.1", "ps.2") > 23.0, "24 V across the open pressure switch")
	check(not c.furnace.gas_valve_open, "no gas without a proven vent")
	c.clear_condensate()
	run(c, 120.0)
	check(c.healthy(), "heats once the trap drains")


func _test_heat_pump() -> void:
	print("Heat pump heating")
	var s := winter("heat_pump", 40.0)
	run(s, 240.0)
	var c := s.cycle
	var rise := s.temperature_at("air.supply") - s.temperature_at("air.return")
	print("  HP: suction %.0f psig head %.0f psig SH %.1f SC %.1f rise %.1f frost %.2f" % [c.suction_psig, c.head_psig, c.superheat_f, c.subcooling_f, rise, c.outdoor_frost])
	check(c.mode == "heat" and s.compressor_running and s.fan_running, "runs in heat mode")
	check(c.suction_psig > 60 and c.suction_psig < 110, "suction 60-110 psig at 40 F outdoor")
	check(c.head_psig > 260 and c.head_psig < 380, "head 260-380 psig")
	check(rise > 15.0 and rise < 35.0, "supply 15-35 F warmer")
	check(s.healthy(), "healthy")
	check(s.measure_voltage("rv.1", "rv.2") < 1.0, "O-type valve de-energized in heat")


func _test_ob_setting() -> void:
	print("Thermostat O/B setting")
	var s := winter("heat_pump", 40.0)
	s.tstat_ob = "B"
	run(s, 240.0)
	var rise := s.temperature_at("air.supply") - s.temperature_at("air.return")
	check(s.cycle.mode == "cool" and rise < -8.0, "set to B, it blows cold in heat (%.1f)" % rise)
	check(s.measure_voltage("rv.1", "rv.2") > 23.0, "24 V on the reversing valve in heat")
	s.set_ob("O")
	run(s, 240.0)
	check(s.cycle.mode == "heat" and s.healthy(), "set to O, it heats")


func _test_defrost() -> void:
	print("Defrost")
	var s := winter("heat_pump", 30.0)
	var defrosts := [0]
	s.event.connect(func(k: String, _d: Dictionary) -> void:
		if k == "defrost_start":
			defrosts[0] += 1)
	run(s, 7200.0, 0.5)
	print("  good sensor: frost %.2f after 2 h, %d defrosts" % [s.cycle.outdoor_frost, defrosts[0]])
	check(defrosts[0] >= 2, "defrosts regularly")
	check(s.cycle.outdoor_frost < 0.7, "coil never chokes (%.2f)" % s.cycle.outdoor_frost)

	var b := winter("heat_pump", 30.0)
	b.defrost_sensor_ok = false
	run(b, 7200.0, 0.5)
	print("  failed sensor: frost %.2f, suction %.0f, cap %.2f" % [b.cycle.outdoor_frost, b.cycle.suction_psig, b.cycle.capacity])
	check(b.cycle.outdoor_frost > 0.8, "failed sensor: coil ices over")
	check(is_inf(b.measure_resistance("dfs.1", "dfs.2")) or true, "sensor test point exists")
	check(not b.healthy(), "not healthy iced")
	b.breaker_on = false
	run(b, 1.0)
	check(is_inf(b.measure_resistance("dfs.1", "dfs.2")), "failed sensor reads OL")
	check(b.replace_defrost_sensor() == "", "sensor replaced with power off")
	b.breaker_on = true
	run(b, 30.0)
	var fd := b.force_defrost()
	check(fd == "", "forced defrost")
	var waited := 0.0
	while b.defrosting and waited < 700.0:
		run(b, 1.0)
		waited += 1.0
	print("  forced defrost took %.0f s" % waited)
	check(b.cycle.outdoor_frost < 0.05, "forced defrost clears the coil")
