class_name HvacSystem
extends RefCounted
## Base for every system a tech services: a house split system, a ductless mini-split, a
## walk-in cooler. Tools and the job runner only use what's declared here; each kind of
## system answers with its own wiring, test points and refrigerant.
##
## Tools never read fields directly; they call the measure_* methods with test point ids,
## the same way a meter only knows what is between its two probes.

signal event(kind: String, data: Dictionary)

# Phasor voltages (volts, AC). L1 and L2 are 180° apart: 240 V between, 120 V to ground.
const V_L1 := Vector2(120, 0)
const V_L2 := Vector2(-120, 0)
const V_GND := Vector2.ZERO
const V_R := Vector2(24, 0)

# --- Environment ---
var outdoor_f := 95.0
## The conditioned space: the house, the room, or the inside of the walk-in box.
var indoor_f := 80.0

# --- User controls: thermostat, remote control or temperature controller ---
var tstat_mode := "cool"   ## "off", "cool" or "heat".
var tstat_fan := "auto"    ## "auto" or "on".
var tstat_setpoint := 72.0
var cooling_call := false
var heating_call := false
var defrosting := false

# --- Refrigerant circuit ---
var cycle := RefrigerationCycle.new()
var leaks: Array[String] = []   ## Ids of leak points currently leaking.
var leak_rate := 0.0            ## Charge fraction lost per minute while leaking.
var compressor_running := false
## A brazed repair made without nitrogen flowing leaves oxide scale that later plugs the
## metering device. 0 = clean, 1 = badly restricted.
var scale_restriction := 0.0


## "split", "minisplit" or "walkin".
func kind() -> String:
	return ""


func step(_delta: float) -> void:
	pass


## One line for the control's live display, e.g. "calling for cooling".
func control_status() -> String:
	if cooling_call:
		return "calling for cooling"
	if heating_call:
		return "calling for heat" + ("  ·  defrost" if defrosting else "")
	return "idle"


## Nameplate refrigerant charge in pounds.
func nameplate_lb() -> float:
	return 7.75


func refrigerant() -> String:
	return cycle.refrigerant


func line_power() -> bool:
	return false


func load_power() -> bool:
	return false


## True when the system runs normally and nothing is wrong with it.
func healthy() -> bool:
	return false


## Things left undone at the equipment before the tech can leave (panels off, power off...).
func closeout_problems(_season: String) -> PackedStringArray:
	return PackedStringArray()


# ------------------------------------------------------------------ measurement

func potential(_point: String) -> Variant:
	return null


func measure_voltage(a: String, b: String) -> float:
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


func measure_resistance(_a: String, _b: String) -> float:
	return INF


func measure_capacitance(_a: String, _b: String) -> float:
	return -1.0


## The µF printed on the capacitor between these terminals (0 if none).
func rated_capacitance(_a: String, _b: String) -> float:
	return 0.0


func measure_amps(_wire: String) -> float:
	return 0.0


## DC microamps with the meter in series, or -1 when that makes no sense.
func measure_microamps(_a: String, _b: String) -> float:
	return -1.0


## DC volts (mini-split communication lines). Most points have none.
func measure_dc_voltage(_a: String, _b: String) -> float:
	return 0.0


func port_pressure(port: String) -> float:
	match port:
		"port.suction":
			return cycle.suction_psig
		"port.liquid":
			return cycle.head_psig
	return 0.0


func temperature_at(_point: String) -> float:
	return indoor_f


## 0..1 leak detector response for a sniffer held near `point`.
func leak_strength(point: String) -> float:
	return 1.0 if leaks.has(point) and cycle.charge > 0.05 else 0.0


# ------------------------------------------------------------------ refrigerant work

## Valve cores and flare nuts can be tightened with refrigerant in the system.
func repair_leak(point: String) -> String:
	if not leaks.has(point):
		return "no_leak"
	leaks.erase(point)
	event.emit("leak_repaired", {"point": point})
	return ""


## A brazed joint can only be repaired with the system open (refrigerant recovered).
## Without nitrogen flowing through the pipe, the heat leaves oxide scale inside it.
func braze_joint(point: String, nitrogen: bool) -> String:
	if cycle.charge > 0.02:
		return "pressurized"
	if not nitrogen:
		scale_restriction = minf(1.0, scale_restriction + 0.6)
	leaks.erase(point)
	event.emit("leak_repaired", {"point": point, "brazed": true, "nitrogen": nitrogen})
	return ""


func recharge() -> void:
	cycle.charge = 1.0
	event.emit("recharged", {})


## Sets the charge to a weighed-in amount (fraction of nameplate) after recovery + vacuum.
func charge_to(fraction: float) -> void:
	cycle.charge = fraction
	event.emit("recharged", {"fraction": fraction})


static func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


## Applies a dictionary of property overrides, e.g. {"filter_restriction": 0.85, "cycle.charge": 0.7}.
func apply_effects(effects: Dictionary) -> void:
	for key: String in effects:
		var value: Variant = effects[key]
		if key.begins_with("cycle."):
			cycle.set(key.substr(6), value)
		elif key == "leaks":
			leaks.assign(value)
		elif key.contains("."):
			var obj: Variant = get(key.get_slice(".", 0))
			if obj is Object:
				(obj as Object).set(key.get_slice(".", 1), value)
		else:
			set(key, value)
