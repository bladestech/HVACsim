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
var tstat_mode := "cool"   ## "off" or "cool".
var tstat_fan := "auto"    ## "auto" or "on".
var tstat_setpoint := 72.0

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
var _stall_time := 0.0
var _overload_cool := 0.0
var _head_heat := 0.0

var cycle := RefrigerationCycle.new()


# ------------------------------------------------------------------ simulation

func line_power() -> bool:
	return breaker_on and disconnect_on


func load_power() -> bool:
	return line_power() and contactor_closed


func transformer_on() -> bool:
	return furnace_switch_on


func step(delta: float) -> void:
	# Thermostat with 1°F differential.
	if tstat_mode == "cool" and transformer_on():
		if indoor_f > tstat_setpoint + 0.5:
			cooling_call = true
		elif indoor_f < tstat_setpoint - 0.5:
			cooling_call = false
	else:
		cooling_call = false
	call_y = cooling_call
	call_g = transformer_on() and (cooling_call or tstat_fan == "on")

	blower_running = call_g
	blower_amps = BLOWER_FLA * (1.0 - 0.25 * filter_restriction) if blower_running else 0.0

	contactor_closed = call_y and contactor_coil_ok

	_step_compressor(delta)
	_step_fan()

	if load_power():
		cap_stored_v = 370.0
	else:
		cap_stored_v = maxf(0.0, cap_stored_v - delta * 2.0)

	cycle.compressor_running = compressor_running
	cycle.indoor_airflow = (1.0 - 0.7 * filter_restriction) if blower_running else 0.0
	cycle.outdoor_airflow = 1.0 if fan_running else 0.08
	if not leaks.is_empty() and leak_rate > 0.0:
		cycle.charge = maxf(0.0, cycle.charge - leak_rate * delta / 60.0)
	cycle.step(delta, outdoor_f, indoor_f, blower_running)

	# House: heat soaks in from outside, the system removes it.
	var gain := (outdoor_f - indoor_f) * 0.0004
	var removal := cycle.capacity * 0.012 if (compressor_running and blower_running) else 0.0
	indoor_f += (gain - removal) * delta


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
	if cycle.cond_sat_f() > outdoor_f + 50.0:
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
	return INF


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
	return 0.0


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
			return indoor_f - cycle.delta_t_f
		"air.outdoor":
			return outdoor_f
	return indoor_f


## 0..1 leak detector response for a sniffer held near `point`.
func leak_strength(point: String) -> float:
	return 1.0 if leaks.has(point) and cycle.charge > 0.05 else 0.0


func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


# ------------------------------------------------------------------ faults

## True when the system runs and nothing is wrong with it.
func healthy() -> bool:
	return compressor_running and fan_running and blower_running and cycle.ice < 0.05 \
		and filter_restriction < 0.3 and cycle.charge > 0.93 and cap_fan_uf >= cap_fan_rated * 0.9 \
		and cap_herm_uf >= cap_herm_rated * 0.9


## Applies a dictionary of property overrides, e.g. {"filter_restriction": 0.85, "cycle.charge": 0.7}.
func apply_effects(effects: Dictionary) -> void:
	for key: String in effects:
		var value: Variant = effects[key]
		if key.begins_with("cycle."):
			cycle.set(key.substr(6), value)
		elif key == "leaks":
			leaks.assign(value)
		else:
			set(key, value)
