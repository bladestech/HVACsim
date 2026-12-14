class_name RefrigerantWork
extends Node
## The certified-tech way to restore a charge: recover what's left, pull a deep vacuum and
## prove it holds, then weigh in the nameplate charge. Each step runs in game time while
## you watch the gauges. Without certification and the gear, Ray does it for you.

signal changed

enum Step { CONNECT, RECOVER, EVACUATE, DECAY, CHARGE, DONE }

const RECOVER_S := 45.0
const EVAC_TARGET := 350.0        ## Microns a good vacuum pulls down to.
const DECAY_S := 30.0             ## Compressed decay test (a real one runs 10+ minutes).
const DECAY_LIMIT := 500.0

var sys: HvacSystem
var step := Step.CONNECT
var busy := false
var progress := 0.0               ## 0..1 of the running step.
var microns := 760000.0           ## Atmospheric pressure, in microns of mercury.
var recovered_lb := 0.0
var charged_lb := 0.0
var message := ""
var _gauges: Gauges


func setup(system: HvacSystem, gauges: Gauges) -> void:
	sys = system
	_gauges = gauges


## Nameplate charge in pounds, from the unit's data plate.
func nameplate() -> float:
	return sys.nameplate_lb()


## Mini-splits have a single service port on the vapor line.
func hoses_on() -> bool:
	if _gauges == null or not _gauges.low_port:
		return false
	return _gauges.high_port or sys.kind() == "minisplit"


func step_name() -> String:
	return ["Connect", "Recover", "Evacuate", "Decay test", "Weigh in charge", "Done"][step]


## Why the current step can't start, or "" if it can.
func blocker() -> String:
	if busy:
		return "Working..."
	match step:
		Step.CONNECT, Step.RECOVER:
			if not hoses_on():
				return "Connect your gauge hoses to the service ports first."
			if sys.compressor_running:
				return "Shut the system off first (thermostat OFF or pull the disconnect)."
		Step.EVACUATE:
			if not hoses_on():
				return "Hoses came off. Reconnect both."
		Step.CHARGE:
			if not hoses_on():
				return "Hoses came off. Reconnect both."
	return ""


func start_recovery() -> void:
	if blocker() != "" or step > Step.RECOVER:
		return
	step = Step.RECOVER
	recovered_lb = nameplate() * sys.cycle.charge
	_run()
	message = "Recovering into the recovery cylinder..."


func start_evacuation() -> void:
	if blocker() != "" or step != Step.EVACUATE:
		return
	microns = 760000.0
	_run()
	message = "Vacuum pump running..."


func start_decay_test() -> void:
	if busy or step != Step.DECAY:
		return
	_run()
	message = "Valved off. Watching the micron gauge..."


## Weighs in `lb` pounds of refrigerant.
func weigh_in(lb: float) -> void:
	if blocker() != "" or step != Step.CHARGE:
		return
	charged_lb = lb
	sys.charge_to(lb / nameplate())
	step = Step.DONE
	var diff := lb - nameplate()
	if absf(diff) <= 0.1:
		message = "Weighed in %s. Right on the nameplate." % lb_oz(lb)
	else:
		message = "Weighed in %s (nameplate is %s). Check superheat and subcooling." % [lb_oz(lb), lb_oz(nameplate())]
	changed.emit()


func _run() -> void:
	busy = true
	progress = 0.0
	changed.emit()


func _process(delta: float) -> void:
	if not busy or sys == null:
		return
	match step:
		Step.RECOVER:
			progress = minf(1.0, progress + delta / RECOVER_S)
			sys.cycle.charge = maxf(0.0, sys.cycle.charge * (1.0 - progress))
			if progress >= 1.0:
				sys.cycle.charge = 0.0
				busy = false
				step = Step.EVACUATE
				message = "Recovered %s. System at 0 psig." % lb_oz(recovered_lb)
				Events.say("That's the right way: every ounce into the recovery cylinder. Now get the air and moisture out.")
		Step.EVACUATE:
			progress = minf(1.0, progress + delta / 60.0)
			# A leak (or a hose off) keeps it from pulling down.
			var floor_m := EVAC_TARGET if sys.leaks.is_empty() else 2600.0
			microns = lerpf(760000.0, floor_m, 1.0 - exp(-progress * 9.0))
			if progress >= 1.0:
				busy = false
				step = Step.DECAY
				message = "Pump down to %d microns. Isolate the pump and do a decay test." % int(microns)
		Step.DECAY:
			progress = minf(1.0, progress + delta / DECAY_S)
			var rise := 60.0 if sys.leaks.is_empty() else 4000.0
			microns = (EVAC_TARGET if sys.leaks.is_empty() else 2600.0) + rise * progress
			if progress >= 1.0:
				busy = false
				if microns <= DECAY_LIMIT:
					step = Step.CHARGE
					message = "Held at %d microns. Tight and dry. Ready to charge." % int(microns)
					Events.say("Vacuum held. That's a tight system. Weigh in the nameplate charge.")
				else:
					step = Step.EVACUATE
					message = "Rose to %d microns. It's leaking. Find and fix the leak, then pull it down again." % int(microns)
					Events.say("Vacuum won't hold. Something's still leaking. Don't charge into a leak.")
	changed.emit()


static func lb_oz(lb: float) -> String:
	var whole := int(floor(lb))
	var oz := int(round((lb - whole) * 16.0))
	if oz == 16:
		whole += 1
		oz = 0
	return "%d lb %d oz" % [whole, oz]
