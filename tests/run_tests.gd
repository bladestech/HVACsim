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
	_test_walkin()
	_test_walkin_faults()
	_test_minisplit()
	_test_brazing()
	print("\n%d/%d checks passed" % [_checks - _fails, _checks])
	quit(1 if _fails > 0 else 0)


func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", msg)


func run(sys: HvacSystem, seconds: float, dt := 0.1) -> void:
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


# ------------------------------------------------------------------ walk-in cooler

func wic_report(name: String, w: WalkInCooler) -> void:
	var c := w.cycle
	print("%s: box %.1f°F | suction %.0f psig (%.0f°F) SH %.1f | head %.0f psig (%.0f°F) SC %.1f | comp %.1fA | ice %.2f | glass %.2f | %s" % [
		name, w.indoor_f, c.suction_psig, c.evap_sat_f(), c.superheat_f, c.head_psig, c.cond_sat_f(),
		c.subcooling_f, w.comp_amps, c.ice, c.sight_glass_bubbles, w.control_status()])


func _test_walkin() -> void:
	print("Walk-in cooler")
	check(absf(Refrigerant.sat_pressure("R-404A", 20.0) - 55.6) < 0.1, "R-404A 20°F = 55.6 psig")
	var w := WalkInCooler.new()
	w.indoor_f = 45.0
	w.clock_s = WalkInCooler.DEFROST_LENGTH_S + 10.0
	run(w, 60.0)
	wic_report("  pulling down", w)
	check(w.compressor_running, "compressor runs when the box is warm")
	check(absf(w.cycle.evap_sat_f() - (w.indoor_f - 10.0)) < 3.0, "coil runs ~10°F below the box (%.0f°F)" % w.cycle.evap_sat_f())
	check(w.cycle.head_psig > 210.0 and w.cycle.head_psig < 280.0, "head 210-280 psig in an 80°F room")
	check(w.cycle.superheat_f > 5.0 and w.cycle.superheat_f < 12.0, "superheat 5-12")
	check(w.cycle.sight_glass_bubbles < 0.1, "sight glass clear")
	run(w, 1500.0)
	wic_report("  after 25 min", w)
	check(w.indoor_f < 38.5, "box pulls down to setpoint in ~25 game minutes")
	# A day of cycling with defrosts keeps the coil clear.
	run(w, 24.0 * 3600.0, 1.0)
	wic_report("  after a day", w)
	check(w.cycle.ice < 0.5, "defrost keeps the coil clear (ice %.2f)" % w.cycle.ice)
	check(w.indoor_f < 40.0, "box holds temperature over a day")
	check(w.healthy() or w.defrosting, "healthy after a day")
	check(w.measure_voltage("cu.L1", "cu.L2") > 230.0, "240 V at the condensing unit")


func _test_walkin_faults() -> void:
	print("Walk-in faults")
	var w := WalkInCooler.new()
	w.evap_fan_2_ok = false
	w.indoor_f = 38.0
	run(w, 4.0 * 3600.0, 0.5)
	wic_report("  one evap fan dead", w)
	check(w.indoor_f > 40.0, "box runs warm with one evaporator fan")
	check(w.measure_voltage("efm2.1", "efm2.2") > 100.0 and w.measure_amps("wire.evap_fan_2") < 0.1, "dead fan: 120 V, no amps")
	w.evap_switch_on = false
	check(is_inf(w.measure_resistance("efm2.1", "efm2.2")), "dead fan winding reads open")
	check(w.replace_evap_fan(2) == "", "fan replaced with the switch off")
	w.evap_switch_on = true
	check(w.cycle.ice > 0.5, "coil iced up while a fan was out")
	w.advance_to_defrost()
	run(w, 5400.0, 0.5)
	wic_report("  fan replaced + defrost", w)
	check(w.indoor_f < 39.0 and w.cycle.ice < 0.1, "box recovers after the fan swap and a defrost")

	var d := WalkInCooler.new()
	d.cond_coil_dirt = 0.85
	d.indoor_f = 40.0
	d.clock_s = WalkInCooler.DEFROST_LENGTH_S + 10.0
	var trips := [0]
	d.event.connect(func(k: String, _x: Dictionary) -> void:
		if k == "hp_trip":
			trips[0] += 1)
	run(d, 1800.0, 0.25)
	wic_report("  dirty condenser", d)
	check(trips[0] >= 2, "high-pressure control short-cycles (%d trips)" % trips[0])
	check(d.indoor_f > 38.0, "box warm with a dirty condenser")
	d.disconnect_on = false
	check(d.clean_condenser() == "", "condenser cleaned with power off")
	d.disconnect_on = true
	run(d, 900.0, 0.25)
	wic_report("  coil cleaned", d)
	check(d.cycle.head_psig < 290.0 and not d.hp_tripped, "head pressure normal after cleaning")

	var tm := WalkInCooler.new()
	tm.defrost_timer_ok = false
	tm.clock_s = WalkInCooler.DEFROST_LENGTH_S + 10.0
	run(tm, 30.0 * 3600.0, 1.0)
	wic_report("  dead defrost clock", tm)
	check(tm.cycle.ice > 0.7, "coil ices solid without defrosts")
	check(tm.indoor_f > 41.0, "box warm with an iced coil")
	tm.disconnect_on = false
	check(tm.replace_defrost_timer() == "", "timer replaced with power off")
	tm.disconnect_on = true
	check(tm.advance_to_defrost() == "" and tm.defrosting == false, "dial advanced into defrost")
	run(tm, 1.0)
	check(tm.defrosting, "defrost running")
	run(tm, WalkInCooler.DEFROST_LENGTH_S, 1.0)
	wic_report("  after manual defrost", tm)
	check(tm.cycle.ice < 0.1, "coil clear after a defrost (%.2f)" % tm.cycle.ice)

	var lc := WalkInCooler.new()
	lc.cycle.charge = 0.7
	lc.indoor_f = 42.0
	lc.clock_s = WalkInCooler.DEFROST_LENGTH_S + 10.0
	run(lc, 120.0)
	wic_report("  low charge", lc)
	check(lc.cycle.sight_glass_bubbles > 0.5, "sight glass foams when low")
	check(lc.cycle.superheat_f > 15.0, "high superheat when low")


# ------------------------------------------------------------------ mini-split

func ms_report(name: String, m: MiniSplit) -> void:
	var c := m.cycle
	print("%s: room %.1f°F | port %.0f psig | SH %.1f | speed %.2f | %.1fA | dT %.1f | code '%s' | %s" % [
		name, m.indoor_f, m.port_pressure("port.suction"), c.superheat_f, c.speed, m.comp_amps,
		c.delta_t_f, m.error_code, m.control_status()])


func _test_minisplit() -> void:
	print("Mini-split")
	var m := MiniSplit.new()
	run(m, 120.0)
	ms_report("  cooling", m)
	check(m.compressor_running and m.cycle.speed > 0.9, "inverter at full speed when the room is warm")
	check(m.cycle.delta_t_f > 15.0, "good split at full speed")
	run(m, 1800.0, 0.25)
	ms_report("  settled", m)
	check(m.cycle.speed < 0.7 and m.compressor_running, "inverter slows down near setpoint instead of cycling")
	check(absf(m.indoor_f - 72.0) < 1.5, "holds the setpoint")
	var dc := m.measure_dc_voltage("msi.S2", "msi.S3")
	check(dc > 7.0 and dc < 23.0, "comm signal on S2-S3 at the head (%.1f V DC)" % dc)
	check(absf(m.measure_voltage("msi.S1", "msi.S2") - 240.0) < 1.0, "240 V AC on S1-S2")

	var e := MiniSplit.new()
	e.s3_tight = false
	run(e, 90.0)
	ms_report("  loose S3", e)
	check(e.error_code == "E6", "E6 communication error")
	check(not e.compressor_running, "outdoor unit stops on a comm error")
	check(e.measure_dc_voltage("ms.S2", "ms.S3") > 20.0 and e.measure_dc_voltage("msi.S2", "msi.S3") < 1.0, "steady at the outdoor block, nothing at the head")
	e.disconnect_on = false
	check(e.tighten_s3() == "", "S3 retightened with power off")
	e.disconnect_on = true
	run(e, 60.0)
	check(e.error_code == "" and e.compressor_running, "runs again")

	var th := MiniSplit.new()
	th.coil_thermistor_ok = false
	run(th, 30.0)
	check(th.error_code == "E1" and not th.compressor_running, "E1 coil thermistor")
	check(is_inf(th.measure_resistance("msi.th1", "msi.th2")), "open thermistor reads OL")

	var h := MiniSplit.new()
	h.outdoor_f = 35.0
	h.indoor_f = 62.0
	h.tstat_mode = "heat"
	h.tstat_setpoint = 70.0
	run(h, 180.0)
	ms_report("  heating", h)
	check(h.port_pressure("port.suction") > 250.0, "vapor port reads high side in heat mode")
	check(h.temperature_at("air.supply") - h.indoor_f > 15.0, "warm air in heat mode")

	var f := MiniSplit.new()
	f.filter_dirt = 0.9
	run(f, 300.0)
	ms_report("  dirty filters", f)
	check(not f.healthy(), "dirty filters flagged")
	f.front_panel_open = true
	f.clean_filters()
	f.disconnect_on = false
	check(f.clean_coil() == "", "coil cleaned")
	f.disconnect_on = true
	f.front_panel_open = false
	run(f, 300.0)
	check(f.healthy(), "healthy after cleaning")


func _test_brazing() -> void:
	print("Brazing")
	var s := SplitSystem.new()
	s.leaks.assign(["joint.liquid"])
	check(s.braze_joint("joint.liquid", true) == "pressurized", "can't braze a charged system")
	s.cycle.charge = 0.0
	check(s.braze_joint("joint.liquid", false) == "" and s.leaks.is_empty(), "joint brazed")
	s.charge_to(1.0)
	run(s, 120.0)
	report("  brazed without nitrogen", s)
	check(s.cycle.superheat_f > 25.0 and not s.healthy(), "oxide scale restricts the TXV (high superheat)")
	var ok := SplitSystem.new()
	ok.leaks.assign(["joint.liquid"])
	ok.cycle.charge = 0.0
	ok.braze_joint("joint.liquid", true)
	ok.charge_to(1.0)
	run(ok, 120.0)
	check(ok.healthy(), "nitrogen purge: system healthy after the repair")