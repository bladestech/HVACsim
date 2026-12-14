class_name WalkInCooler
extends HvacSystem
## A restaurant walk-in cooler: an 8 x 10 ft box held at 35-38 °F by a top-mounted R-404A
## condensing unit (compressor, condenser fan, receiver, sight glass, high-pressure control)
## and a ceiling unit cooler (evaporator, two fans) with off-cycle defrost on a time clock.
##
## indoor_f is the box air temperature; outdoor_f is the back-room air the condensing unit
## breathes. The temperature controller switches the contactor coil (24 V) through the
## high-pressure control.

const COMP_RLA := 9.6
const COMP_LRA := 52.0
const COND_FAN_FLA := 0.9
const EVAP_FAN_FLA := 0.55
const CAP_RATED := 35.0
const DEFROST_EVERY_S := 6.0 * 3600.0   ## Time clock: 4 defrosts a day.
const DEFROST_LENGTH_S := 30.0 * 60.0
const DIFFERENTIAL := 1.0                ## Controller cut-in/cut-out ± around the setpoint.
const V_115 := Vector2(120, 0)

# --- Controls ---
var disconnect_on := true          ## Fused disconnect on the condensing unit.
var evap_switch_on := true         ## Service switch at the unit cooler (115 V fans).
var cu_panel_on := true            ## Condensing unit electrical cover.

# --- Component condition ---
var cond_coil_dirt := 0.0          ## 0 clean .. 1 matted with grease and lint.
var evap_fan_1_ok := true
var evap_fan_2_ok := true
var defrost_timer_ok := true       ## A stopped clock motor never starts a defrost.
var contactor_coil_ok := true
var cap_uf := CAP_RATED

# --- State ---
var contactor_closed := false
var cond_fan_running := false
var hp_tripped := false            ## High-pressure control open (auto reset).
var comp_amps := 0.0
var cap_stored_v := 0.0
var clock_s := 0.0                 ## Time clock position, seconds since the last defrost start.
var dial_s := 0.0                  ## Total time the clock motor has turned the 24 h dial.
var _hp_reset := 0.0


func _init() -> void:
	cycle.refrigerant = "R-404A"
	cycle.application = "refrig"
	outdoor_f = 80.0
	indoor_f = 37.0
	tstat_setpoint = 36.0
	tstat_mode = "cool"


func kind() -> String:
	return "walkin"


func nameplate_lb() -> float:
	return 8.5


func line_power() -> bool:
	return disconnect_on


func load_power() -> bool:
	return disconnect_on and contactor_closed


func evap_fans_running() -> int:
	if not evap_switch_on:
		return 0
	return int(evap_fan_1_ok) + int(evap_fan_2_ok)


func step(delta: float) -> void:
	# Defrost time clock. A dead clock motor stops the dial, so the next defrost never comes.
	if defrost_timer_ok:
		clock_s += delta
		dial_s += delta
		if clock_s >= DEFROST_EVERY_S:
			clock_s -= DEFROST_EVERY_S
	var was_defrosting := defrosting
	defrosting = clock_s < DEFROST_LENGTH_S and defrost_timer_ok
	if defrosting and not was_defrosting:
		event.emit("defrost_start", {})
	elif was_defrosting and not defrosting:
		event.emit("defrost_end", {})

	# Temperature controller with a differential, locked out during defrost.
	if tstat_mode == "cool" and disconnect_on:
		if indoor_f > tstat_setpoint + DIFFERENTIAL:
			cooling_call = true
		elif indoor_f < tstat_setpoint - DIFFERENTIAL:
			cooling_call = false
	else:
		cooling_call = false
	var call := cooling_call and not defrosting

	# High-pressure control in series with the contactor coil: opens on very high head,
	# closes again by itself once pressure falls (short cycling).
	if hp_tripped:
		_hp_reset -= delta
		if _hp_reset <= 0.0 and cycle.head_psig < Refrigerant.sat_pressure(cycle.refrigerant, outdoor_f + 40.0):
			hp_tripped = false
			event.emit("hp_reset", {})
	contactor_closed = call and contactor_coil_ok and not hp_tripped and disconnect_on

	var was_running := compressor_running
	compressor_running = load_power() and cycle.charge > 0.02 and cap_uf > CAP_RATED * 0.5
	cond_fan_running = load_power()
	comp_amps = 0.0
	if load_power() and not compressor_running and cycle.charge > 0.02:
		comp_amps = COMP_LRA   # weak capacitor: locked rotor
	elif compressor_running:
		comp_amps = COMP_RLA * cycle.amps_factor
	if compressor_running and not was_running:
		event.emit("compressor_started", {})
	if compressor_running and cycle.cond_sat_f() > outdoor_f + 50.0:
		hp_tripped = true
		_hp_reset = 90.0
		compressor_running = false
		contactor_closed = false
		comp_amps = 0.0
		event.emit("hp_trip", {})

	cap_stored_v = 330.0 if load_power() else maxf(0.0, cap_stored_v - delta * 2.0)

	if not leaks.is_empty() and leak_rate > 0.0:
		cycle.charge = maxf(0.0, cycle.charge - leak_rate * delta / 60.0)
	cycle.compressor_running = compressor_running
	cycle.indoor_airflow = evap_fans_running() / 2.0
	cycle.outdoor_airflow = (1.0 - 0.8 * cond_coil_dirt) if cond_fan_running else 0.05
	cycle.restriction = scale_restriction
	cycle.step(delta, outdoor_f, indoor_f, evap_fans_running() > 0)
	# Off-cycle defrost: compressor off, fans keep moving 36 °F box air over the coil. Short
	# off cycles between runs only nibble at the frost; the timed defrost clears it.
	if not compressor_running and indoor_f > 33.0:
		var rate := (indoor_f - 32.0) / 200000.0
		if defrosting:
			rate = 1.0 / (700.0 if evap_fans_running() > 0 else 3000.0)
		cycle.ice = maxf(0.0, cycle.ice - delta * rate)

	# Box: heat leaks in through the panels and door; the evaporator pulls it out.
	var gain := (outdoor_f - indoor_f) * 0.00007
	var removed := 0.0
	if compressor_running and evap_fans_running() > 0:
		removed = cycle.capacity * 0.008
	indoor_f += (gain - removed) * delta


func control_status() -> String:
	if defrosting:
		return "defrost (time clock)"
	if hp_tripped:
		return "calling, but the unit is off"
	return "cooling" if compressor_running else ("calling for cooling" if cooling_call else "satisfied")


func healthy() -> bool:
	return evap_fans_running() == 2 and cond_coil_dirt < 0.3 and cycle.charge > 0.93 \
		and cycle.ice < 0.3 and defrost_timer_ok and not hp_tripped and scale_restriction < 0.2 \
		and (compressor_running or indoor_f <= tstat_setpoint + DIFFERENTIAL + 0.5)


func closeout_problems(_season: String) -> PackedStringArray:
	var p := PackedStringArray()
	if not cu_panel_on:
		p.append("Reinstall the condensing unit's electrical cover")
	if not disconnect_on:
		p.append("Turn the condensing unit disconnect back on")
	if not evap_switch_on:
		p.append("Turn the evaporator fan switch back on")
	if tstat_mode != "cool":
		p.append("Turn the temperature controller back on")
	if absf(tstat_setpoint - 36.0) > 2.0:
		p.append("Set the controller back to 36 °F")
	return p


# ------------------------------------------------------------------ actions

func clean_condenser() -> String:
	if disconnect_on:
		return "power_on"
	cond_coil_dirt = 0.0
	event.emit("part_serviced", {"part": "cond_coil"})
	return ""


func replace_evap_fan(which: int) -> String:
	if evap_switch_on:
		event.emit("shock", {"source": "line"})
		return "shock_line"
	var was_bad := not (evap_fan_1_ok if which == 1 else evap_fan_2_ok)
	if which == 1:
		evap_fan_1_ok = true
	else:
		evap_fan_2_ok = true
	event.emit("part_replaced", {"part": "evap_fan_motor", "correct": was_bad})
	return ""


func replace_defrost_timer() -> String:
	if disconnect_on:
		event.emit("shock", {"source": "line"})
		return "shock_line"
	var was_bad := not defrost_timer_ok
	defrost_timer_ok = true
	clock_s = DEFROST_LENGTH_S + 1.0
	event.emit("part_replaced", {"part": "defrost_timer", "correct": was_bad})
	return ""


## Turning the dial to the next defrost pin starts a defrost right now.
func advance_to_defrost() -> String:
	if not defrost_timer_ok:
		return "dead"
	dial_s += DEFROST_EVERY_S - clock_s
	clock_s = 0.0
	return ""


func discharge_capacitor() -> String:
	cap_stored_v = 0.0
	return ""


# ------------------------------------------------------------------ measurement

func potential(point: String) -> Variant:
	var lp := line_power()
	var ld := load_power()
	match point:
		"gnd", "cu.cabinet", "efm1.2", "efm2.2", "evap.N":
			return V_GND
		"cu.L1":
			return V_L1 if lp else null
		"cu.L2":
			return V_L2 if lp else null
		"cu.T1":
			return V_L1 if ld else null
		"cu.T2", "cap.C":
			return V_L2 if ld else null
		"cap.HERM":
			if not ld:
				return null
			return V_L2 + Vector2(130, 300) if compressor_running else V_L1
		"cu.coil_2", "hps.2_C":
			return V_GND
		"cu.coil_1", "hps.2":
			return V_R if (disconnect_on and cooling_call and not defrosting and not hp_tripped) else (V_GND if disconnect_on else null)
		"hps.1":
			return V_R if (disconnect_on and cooling_call and not defrosting) else (V_GND if disconnect_on else null)
		"efm1.1", "efm2.1", "evap.L":
			return V_115 if evap_switch_on else null
	return null


func measure_voltage(a: String, b: String) -> float:
	if not load_power() and cap_stored_v > 1.0 and _pair(a, b) == "cap.C|cap.HERM":
		return cap_stored_v
	return super(a, b)


func measure_resistance(a: String, b: String) -> float:
	if a == b:
		return 0.0
	match _pair(a, b):
		"cu.coil_1|cu.coil_2":
			return 16.0 if contactor_coil_ok else INF
		"efm1.1|efm1.2":
			return 58.0 if evap_fan_1_ok else INF
		"efm2.1|efm2.2":
			return 58.0 if evap_fan_2_ok else INF
		"cu.T1|cu.T2":
			return 1.6
		"hps.1|hps.2":
			return INF if hp_tripped else 0.3
	return INF


func measure_capacitance(a: String, b: String) -> float:
	return cap_uf if _pair(a, b) == "cap.C|cap.HERM" else -1.0


func rated_capacitance(a: String, b: String) -> float:
	return CAP_RATED if _pair(a, b) == "cap.C|cap.HERM" else 0.0


func measure_amps(wire: String) -> float:
	match wire:
		"wire.comp_common":
			return comp_amps
		"wire.cond_fan":
			return COND_FAN_FLA if cond_fan_running else 0.0
		"wire.cu_L1":
			return comp_amps + (COND_FAN_FLA if cond_fan_running else 0.0)
		"wire.evap_fan_1":
			return EVAP_FAN_FLA if (evap_switch_on and evap_fan_1_ok) else 0.0
		"wire.evap_fan_2":
			return EVAP_FAN_FLA if (evap_switch_on and evap_fan_2_ok) else 0.0
	return 0.0


func temperature_at(point: String) -> float:
	match point:
		"pipe.suction":
			return cycle.suction_line_f() if compressor_running else lerpf(cycle.suction_line_f(), indoor_f, 0.5)
		"pipe.liquid":
			return cycle.liquid_line_f() if compressor_running else outdoor_f
		"air.return", "air.box":
			return indoor_f
		"air.supply":
			return indoor_f - cycle.delta_t_f
		"air.outdoor", "air.room":
			return outdoor_f
	return indoor_f


## What a tech sees in the sight glass on the liquid line.
func sight_glass() -> String:
	if not compressor_running:
		return "The glass is full of still liquid. Look while it's running."
	var b := cycle.sight_glass_bubbles
	if b < 0.1:
		return "Clear, solid liquid. The moisture indicator dot is green (dry)."
	if b < 0.5:
		return "A steady stream of bubbles in the glass."
	return "Mostly foam. Not enough liquid is reaching the valve."
