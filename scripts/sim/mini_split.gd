class_name MiniSplit
extends HvacSystem
## A ductless mini-split heat pump (CALVERN CMS-12, 12,000 BTU, R-410A).
##
## The outdoor unit takes 240 V on L1/L2 and feeds the indoor head over a 3-wire
## interconnect: S1-S2 carries 240 V AC power, S2-S3 carries the indoor/outdoor
## communication signal (a DC voltage that jumps around 0-24 V while they talk).
## The inverter compressor ramps its speed to hold the setpoint, so the system rarely
## shuts off. When something is wrong, the indoor board stops the system and shows an error
## code on the display.

const COMP_RLA := 7.8
const OUT_FAN_FLA := 0.45
const COMM_TIMEOUT_S := 60.0

# --- Controls (the remote) ---
var disconnect_on := true
var outdoor_cover_on := true       ## Cover over the outdoor terminal block and service valves.
var front_panel_open := false      ## Indoor head front cover lifted (filters exposed).

# --- Component condition ---
var filter_dirt := 0.0             ## Indoor filters, coil face and blower wheel.
var s3_tight := true               ## S3 terminal screw at the indoor head.
var coil_thermistor_ok := true     ## Indoor coil thermistor (10 kΩ at 77 °F).

# --- State ---
var error_code := ""               ## "" or a CALVERN code shown on the indoor display.
var comm_ok := true
var out_fan_running := false
var indoor_fan_running := false
var comp_amps := 0.0
var _comm_lost_s := 0.0
var _t := 0.0


func _init() -> void:
	outdoor_f = 92.0
	indoor_f = 78.0
	tstat_setpoint = 72.0
	tstat_mode = "cool"


func kind() -> String:
	return "minisplit"


func nameplate_lb() -> float:
	return 2.4


func line_power() -> bool:
	return disconnect_on


func load_power() -> bool:
	return disconnect_on and compressor_running


func step(delta: float) -> void:
	_t += delta
	var powered := disconnect_on
	# Indoor board: watches the communication line and its coil thermistor.
	comm_ok = powered and s3_tight
	if powered and not comm_ok:
		_comm_lost_s += delta
	else:
		_comm_lost_s = 0.0
	var new_code := ""
	if powered:
		if not coil_thermistor_ok:
			new_code = "E1"
		elif _comm_lost_s > COMM_TIMEOUT_S:
			new_code = "E6"
	if new_code != error_code:
		error_code = new_code
		if error_code != "":
			event.emit("error_code", {"code": error_code})

	# Inverter control: speed follows how far the room is from the setpoint.
	var want := tstat_mode in ["cool", "heat"] and powered and error_code == "" and comm_ok
	var err := 0.0
	if tstat_mode == "cool":
		err = indoor_f - tstat_setpoint
		cooling_call = want and err > -1.0
		heating_call = false
	elif tstat_mode == "heat":
		err = tstat_setpoint - indoor_f
		heating_call = want and err > -1.0
		cooling_call = false
	else:
		cooling_call = false
		heating_call = false
	var running := cooling_call or heating_call
	cycle.speed = clampf(0.25 + 0.3 * err, 0.2, 1.0) if running else 0.0
	cycle.mode = "heat" if tstat_mode == "heat" else "cool"

	var was := compressor_running
	compressor_running = running and cycle.charge > 0.05
	out_fan_running = compressor_running
	indoor_fan_running = powered and (running or tstat_mode == "fan") and error_code == ""
	comp_amps = COMP_RLA * cycle.amps_factor if compressor_running else 0.0
	if compressor_running and not was:
		event.emit("compressor_started", {})

	if not leaks.is_empty() and leak_rate > 0.0:
		cycle.charge = maxf(0.0, cycle.charge - leak_rate * delta / 60.0)
	cycle.compressor_running = compressor_running
	cycle.indoor_airflow = (1.0 - 0.75 * filter_dirt) if indoor_fan_running else 0.0
	cycle.outdoor_airflow = 1.0 if out_fan_running else 0.08
	cycle.restriction = scale_restriction
	cycle.step(delta, outdoor_f, indoor_f, indoor_fan_running)
	# The inverter board runs its own defrost; frost never gets far on a mini-split.
	cycle.melt_outdoor_frost(delta, 600.0)

	# One room (bonus room over the garage): smaller, so it moves faster than the whole house.
	var gain := (outdoor_f - indoor_f) * 0.00015
	var change := 0.0
	if compressor_running and indoor_fan_running:
		change = cycle.capacity * (0.016 if cycle.mode == "heat" else -0.014)
	indoor_f += (gain + change) * delta


func control_status() -> String:
	if error_code != "":
		return "display flashing %s" % error_code
	if not disconnect_on:
		return "no power"
	if compressor_running:
		return "%s, compressor at %d%%" % [cycle.mode + "ing" if cycle.mode == "cool" else "heating", int(cycle.speed * 100.0)]
	return "fan only" if indoor_fan_running else "idle"


func healthy() -> bool:
	return compressor_running and indoor_fan_running and filter_dirt < 0.3 and cycle.charge > 0.93 \
		and error_code == "" and scale_restriction < 0.2


func closeout_problems(season: String) -> PackedStringArray:
	var p := PackedStringArray()
	if front_panel_open:
		p.append("Close the indoor unit's front panel")
	if not outdoor_cover_on:
		p.append("Reinstall the outdoor unit's service cover")
	if not disconnect_on:
		p.append("Turn the mini-split disconnect back on")
	var want := "heat" if season == "heating" else "cool"
	if tstat_mode != want:
		p.append("Set the remote back to %s" % want.to_upper())
	return p


# ------------------------------------------------------------------ actions

func clean_filters() -> String:
	if not front_panel_open:
		return "closed"
	filter_dirt = maxf(0.0, filter_dirt - 0.55)
	event.emit("part_serviced", {"part": "ms_filters"})
	return ""


## Coil and blower wheel: foaming cleaner and a rinse bag. Power has to be off.
func clean_coil() -> String:
	if disconnect_on:
		return "power_on"
	if not front_panel_open:
		return "closed"
	filter_dirt = 0.0
	event.emit("part_serviced", {"part": "ms_coil"})
	return ""


func tighten_s3() -> String:
	if disconnect_on:
		event.emit("shock", {"source": "line"})
		return "shock_line"
	s3_tight = true
	event.emit("part_serviced", {"part": "s3"})
	return ""


func replace_thermistor() -> String:
	if disconnect_on:
		event.emit("shock", {"source": "line"})
		return "shock_line"
	var was_bad := not coil_thermistor_ok
	coil_thermistor_ok = true
	event.emit("part_replaced", {"part": "thermistor", "correct": was_bad})
	return ""


# ------------------------------------------------------------------ measurement

func coil_f() -> float:
	if not compressor_running:
		return indoor_f
	return cycle.evap_sat_f() if cycle.mode == "cool" else cycle.cond_sat_f()


func potential(point: String) -> Variant:
	var p := disconnect_on
	match point:
		"gnd", "ms.ground", "msi.ground":
			return V_GND
		"ms.L1", "ms.S1":
			return V_L1 if p else null
		"ms.L2", "ms.S2", "msi.S2":
			return V_L2 if p else null
		"msi.S1":
			return V_L1 if p else null
	return null


## AC volts. S3 carries DC communication, which an AC meter mostly ignores.
func measure_voltage(a: String, b: String) -> float:
	if a.ends_with(".S3") or b.ends_with(".S3"):
		return 0.0
	return super(a, b)


func measure_dc_voltage(a: String, b: String) -> float:
	var pair := _pair(a, b)
	if not disconnect_on:
		return 0.0
	match pair:
		"ms.S2|ms.S3":
			# The outdoor board talks; if the indoor never answers, the line sits steady.
			if comm_ok:
				return 8.0 + 14.0 * absf(sin(_t * 7.3) * cos(_t * 2.9))
			return 24.0
		"msi.S2|msi.S3":
			if comm_ok:
				return 8.0 + 14.0 * absf(sin(_t * 7.3) * cos(_t * 2.9))
			return 0.0   # loose S3 at the head: nothing arrives
	return 0.0


func measure_resistance(a: String, b: String) -> float:
	if a == b:
		return 0.0
	if _pair(a, b) == "msi.th1|msi.th2":
		if not coil_thermistor_ok:
			return INF
		var t := coil_f()
		return 10000.0 * exp(3950.0 * (1.0 / ((t - 32.0) / 1.8 + 273.15) - 1.0 / 298.15))
	return INF


func is_live(a: String, b: String) -> bool:
	if _pair(a, b) == "msi.th1|msi.th2":
		return false   # 5 V sensor circuit: safe to read in place
	return super(a, b)


func measure_amps(wire: String) -> float:
	match wire:
		"wire.ms_L1":
			return comp_amps + (OUT_FAN_FLA if out_fan_running else 0.0) + (0.3 if indoor_fan_running else 0.0)
		"wire.ms_S1":
			return 0.3 if indoor_fan_running else 0.05 if disconnect_on else 0.0
	return 0.0


## The only service port is on the vapor line valve. In heat mode that line carries hot
## discharge gas, so the port reads high-side pressure: a classic surprise for new techs.
func port_pressure(port: String) -> float:
	if port == "port.suction":
		return cycle.head_psig if (compressor_running and cycle.mode == "heat") else cycle.suction_psig
	return 0.0


func temperature_at(point: String) -> float:
	match point:
		"pipe.suction":
			return cycle.suction_line_f() if compressor_running else outdoor_f
		"pipe.liquid":
			return cycle.liquid_line_f() if compressor_running else outdoor_f
		"air.return":
			return indoor_f
		"air.supply":
			var coil := cycle.delta_t_f if cycle.mode == "heat" else -cycle.delta_t_f
			return indoor_f + coil
		"air.outdoor":
			return outdoor_f
	return indoor_f
