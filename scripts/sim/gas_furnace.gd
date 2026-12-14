class_name GasFurnace
extends RefCounted
## Induced-draft gas furnace ignition and heating, the way a typical 80/90% furnace control
## board sequences it:
##   W call -> inducer starts -> pressure switch must close (proves the vent is clear)
##   -> hot surface igniter warms up (~17 s) -> gas valve opens for a trial for ignition
##   -> flame must be PROVEN by the flame sensor (flame rectification, microamps DC)
##   -> blower starts after an on-delay -> heat until the call ends -> post-purge.
## Three failed tries put the board in lockout for an hour (or until power is cycled).
## The board's LED blinks a code for whatever is wrong.

signal event(kind: String, data: Dictionary)

enum S { IDLE, PREPURGE, IGNITER, TRIAL, HEATING, POSTPURGE, RETRY_WAIT, LOCKOUT }

const PREPURGE_S := 15.0
const PS_TIMEOUT_S := 60.0      ## Inducer runs this long waiting on the pressure switch.
const IGNITER_S := 17.0
const TRIAL_S := 4.0            ## Gas valve open, waiting to sense flame.
const BLOWER_DELAY_S := 30.0
const POSTPURGE_S := 15.0
const RETRY_WAIT_S := 15.0
const MAX_TRIES := 3
const LOCKOUT_S := 3600.0
const FLAME_UA_GOOD := 4.0      ## Clean sensor in a good flame.
const FLAME_UA_MIN := 1.0       ## Below this the board can't prove flame.
const IGNITER_OHMS := 60.0      ## Silicon-carbide igniter, cold.
const INDUCER_FLA := 0.9
const IGNITER_AMPS := 2.0
const RISE_F := 48.0            ## Temperature rise at full fire (nameplate range 35-65 °F).

# --- Condition (faults change these) ---
var flame_sensor_dirt := 0.0    ## 0 = clean. Oxide coating cuts the flame signal.
var igniter_ok := true          ## false = cracked / open element.
var condensate_blocked := false ## Water backs up into the collector box: pressure switch can't close.

# --- State ---
var state := S.IDLE
var timer := 0.0
var tries := 0
var lockout_reason := ""        ## "ignition" or "pressure"
var inducer_on := false
var pressure_switch_closed := false
var igniter_glow := 0.0         ## 0..1 visual/thermal state of the element.
var gas_valve_open := false
var flame := false
var heat_blower := false        ## The board's own blower demand (heat speed).
var rise_f := 0.0               ## Current supply-minus-return temperature rise.
var _blower_timer := 0.0
var _flash_t := 0.0


func flame_ua() -> float:
	return FLAME_UA_GOOD * (1.0 - flame_sensor_dirt) if flame else 0.0


## Steps the control board. `call_w` is the thermostat heat call, `powered` is 120 V at the
## furnace (service switch), `blower_on` is whether air is actually moving across the
## heat exchanger.
func step(delta: float, call_w: bool, powered: bool, blower_on: bool) -> void:
	_flash_t += delta
	if not powered:
		_reset()
		lockout_reason = ""
		state = S.IDLE
		return
	timer += delta
	match state:
		S.IDLE:
			if call_w:
				tries = 0
				_go(S.PREPURGE)
		S.PREPURGE:
			inducer_on = true
			pressure_switch_closed = not condensate_blocked and timer > 2.0
			if not call_w:
				_go(S.POSTPURGE)
			elif pressure_switch_closed and timer >= PREPURGE_S:
				_go(S.IGNITER)
			elif timer >= PS_TIMEOUT_S:
				lockout_reason = "pressure"
				event.emit("pressure_switch_open", {})
				_go(S.RETRY_WAIT)
		S.IGNITER:
			inducer_on = true
			pressure_switch_closed = not condensate_blocked
			igniter_glow = minf(1.0, igniter_glow + delta / 8.0) if igniter_ok else 0.0
			if not pressure_switch_closed or not call_w:
				_go(S.POSTPURGE)
			elif timer >= IGNITER_S:
				_go(S.TRIAL)
		S.TRIAL:
			gas_valve_open = true
			igniter_glow = 1.0 if igniter_ok else 0.0
			# Burners light within a second if the igniter is hot.
			if igniter_ok and timer > 0.8:
				flame = true
			if timer >= TRIAL_S:
				igniter_glow = 0.0
				if flame and flame_ua() >= FLAME_UA_MIN:
					event.emit("flame_proven", {"ua": flame_ua()})
					_blower_timer = 0.0
					_go(S.HEATING)
				else:
					# No flame signal: shut the gas off and try again.
					event.emit("ignition_failed", {"lit": flame, "ua": flame_ua()})
					gas_valve_open = false
					flame = false
					tries += 1
					if tries >= MAX_TRIES:
						lockout_reason = "ignition"
						event.emit("lockout", {"reason": "ignition"})
						_go(S.LOCKOUT)
					else:
						_go(S.RETRY_WAIT)
		S.HEATING:
			igniter_glow = maxf(0.0, igniter_glow - delta / 4.0)
			gas_valve_open = true
			flame = true
			_blower_timer += delta
			heat_blower = _blower_timer >= BLOWER_DELAY_S
			if not call_w:
				_go(S.POSTPURGE)
			elif condensate_blocked:
				pressure_switch_closed = false
				event.emit("pressure_switch_open", {})
				_go(S.POSTPURGE)
		S.POSTPURGE:
			gas_valve_open = false
			flame = false
			igniter_glow = maxf(0.0, igniter_glow - delta / 4.0)
			inducer_on = timer < POSTPURGE_S
			pressure_switch_closed = inducer_on and not condensate_blocked
			# Blower keeps running to pull the heat out of the heat exchanger.
			heat_blower = timer < 90.0
			if timer >= 90.0:
				_go(S.IDLE)
			elif call_w and timer >= POSTPURGE_S:
				tries = 0
				_go(S.PREPURGE)
		S.RETRY_WAIT:
			gas_valve_open = false
			flame = false
			inducer_on = timer < 10.0
			pressure_switch_closed = inducer_on and not condensate_blocked
			igniter_glow = maxf(0.0, igniter_glow - delta / 4.0)
			if not call_w:
				_go(S.POSTPURGE)
			elif timer >= RETRY_WAIT_S:
				if lockout_reason == "pressure":
					tries += 1
					if tries >= MAX_TRIES:
						event.emit("lockout", {"reason": "pressure"})
						_go(S.LOCKOUT)
						return
				_go(S.PREPURGE)
		S.LOCKOUT:
			_reset()
			if timer >= LOCKOUT_S:
				lockout_reason = ""
				tries = 0
				_go(S.IDLE)

	# Heat output: the rise builds while burning with air moving, decays otherwise.
	var target := RISE_F if (flame and blower_on) else 0.0
	if flame and not blower_on:
		target = 0.0
	rise_f += (target - rise_f) * (1.0 - exp(-delta / 25.0))


func _go(s: S) -> void:
	state = s
	timer = 0.0
	if s == S.PREPURGE or s == S.IGNITER:
		lockout_reason = "" if s == S.IGNITER else lockout_reason


func _reset() -> void:
	inducer_on = false
	pressure_switch_closed = false
	igniter_glow = 0.0
	gas_valve_open = false
	flame = false
	heat_blower = false


## Clears a lockout the way techs do: by cycling power. Returns true if it was locked out.
func power_cycle() -> bool:
	var was := state == S.LOCKOUT
	_reset()
	state = S.IDLE
	timer = 0.0
	tries = 0
	lockout_reason = ""
	return was


## LED on the control board. Returns true when lit at this instant.
## Codes: slow heartbeat = normal standby/operation, steady = heating with flame proven,
## 1 flash = ignition lockout, 3 flashes = pressure switch did not close.
func led_on() -> bool:
	var code := led_code()
	if code == 0:
		return fmod(_flash_t, 2.0) < 1.0
	if code == -1:
		return true
	# Flash `code` times (0.3 s on, 0.3 s off), then a 2 s pause.
	var period := code * 0.6 + 2.0
	var t := fmod(_flash_t, period)
	if t >= code * 0.6:
		return false
	return fmod(t, 0.6) < 0.3


## 0 = heartbeat, -1 = steady (flame proven), N = N flashes.
func led_code() -> int:
	if state == S.LOCKOUT:
		return 3 if lockout_reason == "pressure" else 1
	if lockout_reason == "pressure":
		return 3
	if state == S.HEATING:
		return -1
	return 0


func state_name() -> String:
	return S.keys()[state].to_lower()
