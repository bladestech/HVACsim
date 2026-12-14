class_name SplitSystem
extends RefCounted
## A residential split system: thermostat, furnace/air handler (blower, 24V transformer,
## control board), outdoor condenser (contactor, dual run capacitor, compressor, fan),
## the refrigerant cycle, and the house it conditions.
##
## Tools never read fields directly; they call the measure_* methods with test point ids,
## the same way a meter only knows what is between its two probes.

signal event(kind: String, data: Dictionary)

const COMP_RLA := 14.1       ## Compressor rated load amps.
const COMP_LRA := 82.0       ## Locked rotor amps.
const FAN_FLA := 1.1
const BLOWER_FLA := 4.2
const CAP_FAIL_RATIO := 0.5  ## Below this fraction of rated µF a motor will not start.

# Phasor voltages (volts, AC). L1 and L2 are 180° apart: 240 V between, 120 V to ground.
const V_L1 := Vector2(120, 0)
const V_L2 := Vector2(-120, 0)
const V_GND := Vector2.ZERO
const V_R := Vector2(24, 0)  ## Transformer secondary; C is grounded at the furnace.

# --- Environment ---
var outdoor_f := 95.0
var indoor_f := 80.0

# --- Controls (player-settable) ---
var breaker_on := true
var disconnect_on := true
var furnace_switch_on := true
var tstat_mode := "cool"   ## "off", "cool" or "heat".
var tstat_fan := "auto"    ## "auto" or "on".
var tstat_setpoint := 72.0
## Installer setting: energize the reversing valve terminal in cool ("O") or in heat ("B").
var tstat_ob := "O"

# --- Equipment configuration ---
## "gas": air conditioner outside, gas furnace inside.
## "heat_pump": heat pump outside (heats and cools); the furnace is only the air handler.
var heat_source := "gas"
## What this brand's reversing valve wants. CALVERN units are "O": valve energized in cool.
var unit_ob := "O"

# --- Component condition (faults change these) ---
var filter_restriction := 0.0   ## 0 = clean, 1 = completely blocked.
var cap_herm_rated := 45.0
var cap_fan_rated := 5.0
var cap_herm_uf := 45.0
var cap_fan_uf := 5.0
var contactor_coil_ok := true
var leaks: Array[String] = []   ## Ids of leak points currently leaking.
var leak_rate := 0.0            ## Charge fraction lost per minute while leaking.
var condenser_panel_on := true
var furnace_door_on := true
var burner_door_on := true      ## Upper furnace door (burner compartment).
var rv_coil_ok := true          ## Reversing valve solenoid coil.
var defrost_sensor_ok := true   ## Heat pump coil thermistor the defrost board reads.

# --- Dynamic state ---
var cooling_call := false
var call_y := false
var call_g := false
var contactor_closed := false
var compressor_running := false
var compressor_stalled := false
var overload_open := false
var fan_running := false
var fan_stalled := false
var blower_running := false
var comp_amps := 0.0
var fan_amps := 0.0
var blower_amps := 0.0
var cap_stored_v := 0.0         ## Charge left on the run capacitor after power is removed.
var heating_call := false
var call_w := false
var ob_energized := false       ## 24 V on the thermostat's O/B wire.
var rv_energized := false       ## Reversing valve solenoid actually pulled in.
var defrosting := false
var _defrost_runtime := 0.0     ## Heating runtime with a cold coil since the last defrost.
var _defrost_time := 0.0
var _stall_time := 0.0
var _overload_cool := 0.0
var _head_heat := 0.0

const DEFROST_INTERVAL_S := 1800.0  ## Board setting: 30 minutes of cold-coil runtime.
const DEFROST_MAX_S := 600.0

var cycle := RefrigerationCycle.new()
var furnace := GasFurnace.new()


func _init() -> void:
	furnace.event.connect(func(k: String, d: Dictionary) -> void: event.emit(k, d))


func is_heat_pump() -> bool:
	return heat_source == "heat_pump"


# ------------------------------------------------------------------ simulation

func line_power() -> bool:
	return breaker_on and disconnect_on


func load_power() -> bool:
	return line_power() and contactor_closed


func transformer_on() -> bool:
	return furnace_switch_on


func step(delta: float) -> void:
	# Thermostat with 1°F differential.
	var powered_24 := transformer_on()
	if tstat_mode == "cool" and powered_24:
		if indoor_f > tstat_setpoint + 0.5:
			cooling_call = true
		elif indoor_f < tstat_setpoint - 0.5:
			cooling_call = false
	else:
		cooling_call = false
	if tstat_mode == "heat" and powered_24:
		if indoor_f < tstat_setpoint - 0.5:
			heating_call = true
		elif indoor_f > tstat_setpoint + 0.5:
			heating_call = false
	else:
		heating_call = false

	if is_heat_pump():
		# Heat pump: Y runs the compressor in both modes; O/B decides which way.
		call_y = cooling_call or heating_call
		call_w = false
		call_g = powered_24 and (call_y or tstat_fan == "on")
		ob_energized = powered_24 and ((tstat_ob == "O" and tstat_mode == "cool") or (tstat_ob == "B" and tstat_mode == "heat"))
	else:
		call_y = cooling_call
		call_w = heating_call
		# With gas heat the furnace board runs the blower itself; G is only fan-on and cooling.
		call_g = powered_24 and (cooling_call or tstat_fan == "on")
		ob_energized = false

	furnace.step(delta, call_w, furnace_switch_on, blower_running)

	blower_running = call_g or furnace.heat_blower
	blower_amps = BLOWER_FLA * (1.0 - 0.25 * filter_restriction) if blower_running else 0.0

	contactor_closed = call_y and contactor_coil_ok

	_step_reversing_valve(delta)
	_step_compressor(delta)
	_step_fan()
	if defrosting:
		# The defrost board stops the outdoor fan so the coil heats up fast.
		fan_running = false
		fan_amps = 0.0

	if load_power():
		cap_stored_v = 370.0
	else:
		cap_stored_v = maxf(0.0, cap_stored_v - delta * 2.0)

	cycle.compressor_running = compressor_running
	cycle.indoor_airflow = (1.0 - 0.7 * filter_restriction) if blower_running else 0.0
	cycle.outdoor_airflow = 1.0 if fan_running else 0.08
	if defrosting:
		# Melting frost soaks up the heat the coil rejects, so head pressure stays sane.
		cycle.outdoor_airflow = 0.9
	if not leaks.is_empty() and leak_rate > 0.0:
		cycle.charge = maxf(0.0, cycle.charge - leak_rate * delta / 60.0)
	cycle.step(delta, outdoor_f, indoor_f, blower_running)
	if defrosting:
		cycle.melt_outdoor_frost(delta, 150.0)
	elif not compressor_running and outdoor_f > 34.0:
		cycle.melt_outdoor_frost(delta, 1800.0)

	# House: heat moves through the walls toward outdoor temperature; the system adds or
	# removes heat. Coefficients are tuned so a working system recovers a few °F in minutes.
	var gain := (outdoor_f - indoor_f) * 0.00012
	var change := 0.0
	if compressor_running and blower_running:
		if cycle.mode == "heat":
			change += cycle.capacity * 0.014
		else:
			change -= cycle.capacity * 0.012
	if blower_running:
		change += furnace.rise_f * 0.0004
	indoor_f += (gain + change) * delta


## Reversing valve and the defrost board (heat pumps only).
func _step_reversing_valve(delta: float) -> void:
	if not is_heat_pump():
		rv_energized = false
		cycle.mode = "cool"
		defrosting = false
		return
	var coil_power := ob_energized
	# Defrost board: counts heating runtime while the coil thermistor reads below 32 °F.
	var heating := compressor_running and cycle.mode == "heat"
	if defrosting:
		_defrost_time += delta
		coil_power = true
		if cycle.outdoor_frost <= 0.0 or _defrost_time >= DEFROST_MAX_S or not compressor_running:
			defrosting = false
			_defrost_runtime = 0.0
			event.emit("defrost_end", {})
	elif heating and defrost_sensor_ok and coil_sensor_f() < 32.0:
		_defrost_runtime += delta
		if _defrost_runtime >= DEFROST_INTERVAL_S:
			start_defrost()
	rv_energized = coil_power and rv_coil_ok and load_power()
	var cool_way := rv_energized if unit_ob == "O" else not rv_energized
	cycle.mode = "cool" if cool_way else "heat"


func start_defrost() -> void:
	if defrosting or not is_heat_pump():
		return
	defrosting = true
	_defrost_time = 0.0
	event.emit("defrost_start", {})


## What the defrost thermistor would read on the outdoor coil (°F).
func coil_sensor_f() -> float:
	if compressor_running and cycle.mode == "heat":
		return cycle.evap_sat_f() + 3.0
	return outdoor_f


func _step_compressor(delta: float) -> void:
	var was_running := compressor_running
	compressor_running = false
	compressor_stalled = false
	comp_amps = 0.0
	if overload_open:
		_overload_cool -= delta
		if _overload_cool <= 0.0:
			overload_open = false
			_head_heat = 0.0
			event.emit("overload_reset", {})
		return
	if not load_power() or cycle.charge <= 0.02:
		_stall_time = 0.0
		return
	if cap_herm_uf < cap_herm_rated * CAP_FAIL_RATIO:
		# Start winding gets no help: locked rotor, hums, then the internal overload opens.
		compressor_stalled = true
		comp_amps = COMP_LRA
		_stall_time += delta
		if _stall_time > 8.0:
			_trip_overload("locked_rotor")
		return
	_stall_time = 0.0
	compressor_running = true
	var weak := maxf(0.0, 0.94 - cap_herm_uf / cap_herm_rated)
	comp_amps = COMP_RLA * cycle.amps_factor * (1.0 + 0.6 * weak)
	# Very high head pressure (no condenser airflow) overheats the compressor.
	# Compared with the air across whichever coil is condensing (indoor coil in heat mode).
	var cond_air := indoor_f if cycle.mode == "heat" else outdoor_f
	if cycle.cond_sat_f() > cond_air + 50.0:
		_head_heat += delta / 75.0
	else:
		_head_heat = maxf(0.0, _head_heat - delta / 30.0)
	if _head_heat >= 1.0:
		_trip_overload("high_head")
	if not was_running and compressor_running:
		event.emit("compressor_started", {})


func _trip_overload(reason: String) -> void:
	overload_open = true
	_overload_cool = 60.0
	compressor_running = false
	compressor_stalled = false
	comp_amps = 0.0
	_stall_time = 0.0
	event.emit("overload_trip", {"reason": reason})


func _step_fan() -> void:
	fan_running = false
	fan_stalled = false
	fan_amps = 0.0
	if not load_power():
		return
	if cap_fan_uf < cap_fan_rated * CAP_FAIL_RATIO:
		fan_stalled = true
		fan_amps = 2.6
	else:
		fan_running = true
		fan_amps = FAN_FLA * (1.0 + 0.5 * maxf(0.0, 0.94 - cap_fan_uf / cap_fan_rated))


# ------------------------------------------------------------------ player actions
## Each returns "" on success or a reason string the caller can show/teach with.

func replace_filter() -> String:
	filter_restriction = 0.0
	event.emit("part_replaced", {"part": "filter"})
	return ""


func discharge_capacitor() -> String:
	cap_stored_v = 0.0
	event.emit("cap_discharged", {})
	return ""


## Replacing the capacitor with power on, or without discharging it, shocks the player.
func replace_capacitor(herm_uf: float, fan_uf: float) -> String:
	if line_power():
		event.emit("shock", {"source": "line"})
		return "shock_line"
	if cap_stored_v > 50.0:
		event.emit("shock", {"source": "capacitor"})
		cap_stored_v = 0.0
		return "shock_cap"
	# The *_rated values are what the motors need (the unit's label), so they stay put.
	cap_herm_uf = herm_uf
	cap_fan_uf = fan_uf
	var correct := is_equal_approx(herm_uf, cap_herm_rated) and is_equal_approx(fan_uf, cap_fan_rated)
	event.emit("part_replaced", {"part": "capacitor", "correct": correct, "herm": herm_uf, "fan": fan_uf})
	return ""


func repair_leak(point: String) -> String:
	if not leaks.has(point):
		return "no_leak"
	leaks.erase(point)
	event.emit("leak_repaired", {"point": point})
	return ""


func recharge() -> void:
	cycle.charge = 1.0
	event.emit("recharged", {})


## Sets the charge to a weighed-in amount (fraction of nameplate) after recovery + vacuum.
func charge_to(fraction: float) -> void:
	cycle.charge = fraction
	event.emit("recharged", {"fraction": fraction})


func replace_contactor() -> String:
	if line_power():
		event.emit("shock", {"source": "line"})
		return "shock_line"
	contactor_coil_ok = true
	event.emit("part_replaced", {"part": "contactor", "correct": true})
	return ""


## Light emery cloth on the flame sensor rod removes the oxide that kills the flame signal.
func clean_flame_sensor() -> String:
	if furnace_switch_on:
		return "power_on"
	furnace.flame_sensor_dirt = 0.04
	event.emit("part_serviced", {"part": "flame_sensor"})
	return ""


func replace_igniter() -> String:
	if furnace_switch_on:
		event.emit("shock", {"source": "line"})
		return "shock_line"
	furnace.igniter_ok = true
	event.emit("part_replaced", {"part": "igniter", "correct": true})
	return ""


## Blowing out the condensate trap and drain lets the collector box drain again.
func clear_condensate() -> String:
	furnace.condensate_blocked = false
	event.emit("part_serviced", {"part": "condensate"})
	return ""


func replace_defrost_sensor() -> String:
	if line_power():
		event.emit("shock", {"source": "line"})
		return "shock_line"
	defrost_sensor_ok = true
	event.emit("part_replaced", {"part": "defrost_sensor", "correct": true})
	return ""


## Shorting the defrost board's TEST pins forces a defrost (unit must be running in heat).
func force_defrost() -> String:
	if not is_heat_pump():
		return "no_board"
	if not (compressor_running and cycle.mode == "heat"):
		return "not_heating"
	start_defrost()
	event.emit("forced_defrost", {})
	return ""


func set_ob(v: String) -> void:
	if tstat_ob == v:
		return
	tstat_ob = v
	event.emit("ob_changed", {"value": v, "correct": v == unit_ob})


# ------------------------------------------------------------------ measurement

## Node potential at a test point, or null when that point is not energized.
func potential(point: String) -> Variant:
	var lp := line_power()
	var ld := load_power()
	match point:
		"gnd", "cond.cabinet":
			return V_GND
		"disc.line_L1":
			return V_L1 if breaker_on else null
		"disc.line_L2":
			return V_L2 if breaker_on else null
		"disc.load_L1", "cont.L1":
			return V_L1 if lp else null
		"disc.load_L2", "cont.L2":
			return V_L2 if lp else null
		"cont.T1":
			return V_L1 if ld else null
		"cont.T2", "cap.C":
			return V_L2 if ld else null
		"cap.HERM":
			if not ld:
				return null
			return V_L2 + Vector2(140, 309) if compressor_running else V_L1
		"cap.FAN":
			if not ld:
				return null
			return V_L2 + Vector2(160, 345) if fan_running else V_L1
		"furn.C", "cont.coil_2":
			return V_GND
		"furn.R":
			return V_R if transformer_on() else null
		"furn.Y", "cont.coil_1":
			return V_R if (transformer_on() and call_y) else null
		"furn.G":
			return V_R if (transformer_on() and call_g) else null
		"furn.W":
			return V_R if (transformer_on() and call_w) else null
		"furn.O", "rv.1":
			return V_R if (transformer_on() and ob_energized) or (defrosting and ld) else null
		"rv.2":
			return V_GND
		"ign.1":
			# The board powers the igniter (120 V) during warm-up and the trial for ignition.
			var on := furnace.state == GasFurnace.S.IGNITER or furnace.state == GasFurnace.S.TRIAL
			return Vector2(120, 0) if (furnace_switch_on and on) else (V_GND if furnace_switch_on else null)
		"ign.2", "furn.N":
			return V_GND
		"gv.MV":
			return V_R if (transformer_on() and furnace.gas_valve_open) else null
		"ps.1":
			return V_R if (transformer_on() and furnace.inducer_on) else null
		"ps.2":
			if transformer_on() and furnace.inducer_on:
				return V_R if furnace.pressure_switch_closed else V_GND
			return null
	return null


func measure_voltage(a: String, b: String) -> float:
	# A capacitor holding charge reads across its terminals even with power off.
	var pair := _pair(a, b)
	if not load_power() and cap_stored_v > 1.0 and (pair == "cap.C|cap.HERM" or pair == "cap.C|cap.FAN"):
		return cap_stored_v
	var pa: Variant = potential(a)
	var pb: Variant = potential(b)
	if pa == null or pb == null:
		return 0.0
	return ((pa as Vector2) - (pb as Vector2)).length()


## True if either point has voltage on it; resistance and capacitance readings are invalid then.
func is_live(a: String, b: String) -> bool:
	for p in [a, b]:
		var v: Variant = potential(p)
		if v != null and (v as Vector2) != V_GND:
			return true
	return measure_voltage(a, b) > 2.0


## Ohms, or INF for an open circuit (meter shows OL).
func measure_resistance(a: String, b: String) -> float:
	if a == b:
		return 0.0
	var net_a := _net(a)
	var net_b := _net(b)
	if net_a != "" and net_a == net_b:
		return 0.2
	match _pair(net_a if net_a != "" else a, net_b if net_b != "" else b):
		"cont.coil_1|cont.coil_2":
			return 14.5 if contactor_coil_ok else INF
		"net_T1|net_T2":
			return 0.9   # compressor common-to-run winding, in parallel with fan
		"cap.HERM|net_T1":
			return 2.8   # compressor common-to-start
		"cap.HERM|net_T2":
			return 3.7   # start-to-run
		"cap.FAN|net_T1":
			return 22.0  # fan motor start winding path
		"ign.1|ign.2":
			return igniter_ohms() if furnace.igniter_ok else INF
		"rv.1|rv.2":
			return 18.0 if rv_coil_ok else INF
		"ps.1|ps.2":
			return 0.3 if furnace.pressure_switch_closed else INF
		"dfs.1|dfs.2":
			if not defrost_sensor_ok:
				return INF
			# 10 kΩ NTC thermistor: resistance rises as the coil gets colder.
			var t := coil_sensor_f()
			return 10000.0 * exp(3950.0 * (1.0 / ((t - 32.0) / 1.8 + 273.15) - 1.0 / 298.15))
	return INF


func igniter_ohms() -> float:
	return GasFurnace.IGNITER_OHMS * (1.0 + 0.3 * furnace.igniter_glow)


func _net(point: String) -> String:
	match point:
		"cont.T1":
			return "net_T1"
		"cont.T2", "cap.C":
			return "net_T2"
		"cont.L1", "disc.load_L1":
			return "net_L1"
		"cont.L2", "disc.load_L2":
			return "net_L2"
		"furn.C", "cont.coil_2":
			return "net_C"
		"furn.Y", "cont.coil_1":
			return "net_Y"
	return ""


## Microfarads across a capacitor's terminals, or -1 if the probes are not across a capacitor.
func measure_capacitance(a: String, b: String) -> float:
	match _pair(a, b):
		"cap.C|cap.HERM":
			return cap_herm_uf
		"cap.C|cap.FAN":
			return cap_fan_uf
	return -1.0


func measure_amps(wire: String) -> float:
	match wire:
		"wire.comp_common":
			return comp_amps
		"wire.fan":
			return fan_amps
		"wire.cond_L1":
			return comp_amps + fan_amps
		"wire.blower":
			return blower_amps
		"wire.Y":
			return 0.35 if contactor_closed else 0.0
		"wire.inducer":
			return GasFurnace.INDUCER_FLA if furnace.inducer_on else 0.0
		"wire.igniter":
			return GasFurnace.IGNITER_AMPS * furnace.igniter_glow if furnace.igniter_ok else 0.0
	return 0.0


## DC microamps with the meter in series between the flame sensor rod and its board lead.
func measure_microamps(a: String, b: String) -> float:
	if _pair(a, b) == "flame.rod|furn.FS":
		return furnace.flame_ua()
	return -1.0


func port_pressure(port: String) -> float:
	match port:
		"port.suction":
			return cycle.suction_psig
		"port.liquid":
			return cycle.head_psig
	return 0.0


func temperature_at(point: String) -> float:
	match point:
		"pipe.suction":
			return cycle.suction_line_f() if cycle.compressor_running else lerpf(cycle.suction_line_f(), outdoor_f, 0.5)
		"pipe.liquid":
			return cycle.liquid_line_f() if cycle.compressor_running else outdoor_f
		"air.return":
			return indoor_f
		"air.supply":
			var coil := cycle.delta_t_f if cycle.mode == "heat" else -cycle.delta_t_f
			return indoor_f + coil + furnace.rise_f
		"air.outdoor":
			return outdoor_f
	return indoor_f


## 0..1 leak detector response for a sniffer held near `point`.
func leak_strength(point: String) -> float:
	return 1.0 if leaks.has(point) and cycle.charge > 0.05 else 0.0


func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


# ------------------------------------------------------------------ faults

## True when the system runs in the thermostat's mode and nothing is wrong with it.
func healthy() -> bool:
	if tstat_mode == "heat" and not is_heat_pump():
		return furnace.state == GasFurnace.S.HEATING and blower_running \
			and furnace.flame_ua() >= 2.0 and filter_restriction < 0.3
	if not (compressor_running and fan_running and blower_running and filter_restriction < 0.3 \
			and cycle.charge > 0.93 and cap_fan_uf >= cap_fan_rated * 0.9 and cap_herm_uf >= cap_herm_rated * 0.9):
		return false
	if tstat_mode == "heat":
		return cycle.mode == "heat" and cycle.outdoor_frost < 0.3 and defrost_sensor_ok
	return cycle.mode == "cool" and cycle.ice < 0.05


## Applies a dictionary of property overrides, e.g. {"filter_restriction": 0.85, "cycle.charge": 0.7}.
func apply_effects(effects: Dictionary) -> void:
	for key: String in effects:
		var value: Variant = effects[key]
		if key.begins_with("cycle."):
			cycle.set(key.substr(6), value)
		elif key.begins_with("furnace."):
			furnace.set(key.substr(8), value)
		elif key == "leaks":
			leaks.assign(value)
		else:
			set(key, value)
