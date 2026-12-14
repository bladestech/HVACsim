class_name RefrigerationCycle
extends RefCounted
## Simplified steady-state vapor-compression cycle for a residential split system.
## Targets come from rules of thumb techs use in the field; the gauges then ease
## toward those targets so readings move the way they do on a real job.
##
## Nominal design point: 3-ton R-410A, TXV metering, 400 CFM/ton,
## evaporator ~35°F below return air, condenser ~20°F above outdoor air.

var refrigerant := "R-410A"

# --- Inputs (set by the owning system each step) ---
## "comfort" (house AC/heat pump/mini-split) or "refrig" (medium-temp walk-in cooler with a
## receiver: the evaporator runs ~10 °F below box air, and the receiver keeps subcooling small).
var application := "comfort"
## Inverter compressor speed 0.3..1.0 (fixed-speed units stay at 1).
var speed := 1.0
## Metering device restriction 0..1 (oxide scale from brazing without nitrogen, debris).
var restriction := 0.0
## Refrigeration: liquid flashing in the sight glass (0 = clear, 1 = all foam).
var sight_glass_bubbles := 0.0
var charge := 1.0               ## Fraction of nameplate charge.
var indoor_airflow := 1.0       ## Fraction of design airflow across the evaporator.
var outdoor_airflow := 1.0      ## Fraction of design airflow across the condenser.
var metering := "txv"           ## "txv" or "piston".
var compressor_running := false
## Which way refrigerant flows, set by the reversing valve on a heat pump. In "heat" the
## outdoor coil is the evaporator and the indoor coil is the condenser.
var mode := "cool"

# --- State / outputs ---
var suction_psig := 0.0
var head_psig := 0.0
var superheat_f := 0.0
var subcooling_f := 0.0
var capacity := 0.0             ## 0..1 fraction of rated cooling.
var delta_t_f := 0.0            ## Return minus supply air temperature.
var amps_factor := 1.0          ## Multiplier on compressor rated load amps.
var ice := 0.0                  ## 0..1 frost/ice on evaporator coil and suction line.
var outdoor_frost := 0.0        ## 0..1 frost on the outdoor coil (heat pump heating).
var _initialized := false


func evap_sat_f() -> float:
	return Refrigerant.sat_temp(refrigerant, suction_psig)


func cond_sat_f() -> float:
	return Refrigerant.sat_temp(refrigerant, head_psig)


func suction_line_f() -> float:
	return evap_sat_f() + superheat_f


func liquid_line_f() -> float:
	return cond_sat_f() - subcooling_f


## Effective evaporator airflow after ice blocks the coil.
func effective_indoor_airflow() -> float:
	return indoor_airflow * (1.0 - (0.85 if application == "refrig" else 0.6) * ice)


func step(delta: float, outdoor_f: float, return_air_f: float, blower_on: bool) -> void:
	var et := 0.0
	var ct := 0.0
	var t_sh := 0.0
	var t_sc := 0.0
	var t_cap := 0.0
	var t_suction: float
	var t_head: float
	var tau := 12.0
	var air_in := effective_indoor_airflow()
	var low := maxf(0.0, 1.0 - charge)   # undercharge fraction
	var high := maxf(0.0, charge - 1.0)  # overcharge fraction
	var running := compressor_running and charge > 0.05
	# Inverter: at low speed the coils work less hard, so suction sits higher and head lower.
	var spd := clampf(speed, 0.2, 1.0)
	var work := 0.55 + 0.45 * spd

	if running and application == "refrig":
		# Medium-temp walk-in: box air in, ~10 °F coil TD; condensing unit ~25 °F over room air.
		# A receiver stores spare liquid, so subcooling stays small until the charge runs short,
		# and then the sight glass shows bubbles.
		et = return_air_f - 10.0 - 22.0 * (1.0 - air_in) - 28.0 * low
		ct = outdoor_f + 25.0 + 50.0 * (1.0 - outdoor_airflow) - 12.0 * low + 30.0 * high
		ct = maxf(ct, et + 30.0)
		t_sh = 8.0 + 80.0 * maxf(0.0, 0.8 - charge) - 4.0 * (1.0 - air_in)
		t_sc = 5.0 - 25.0 * maxf(0.0, 0.92 - charge) + 40.0 * high
		t_cap = clampf(1.0 - 1.6 * maxf(0.0, 0.85 - charge), 0.0, 1.0) * (0.05 + 0.95 * air_in)
		t_cap *= 1.0 - 0.4 * (1.0 - outdoor_airflow)
		amps_factor = 1.0 + 0.012 * (ct - (outdoor_f + 25.0)) - 0.4 * low
		sight_glass_bubbles = clampf((0.92 - charge) * 6.0, 0.0, 1.0)
		# Coil below freezing collects frost from the box air; defrost clears it.
		if et < 32.0:
			ice = minf(1.0, ice + delta * (32.0 - et) / 150000.0)
	elif running and mode == "heat":
		# Outdoor coil is the evaporator: it runs ~15-20 °F below outdoor air, colder as frost
		# chokes its airflow. Indoor coil condenses ~30 °F above return air.
		var out_air := outdoor_airflow * (1.0 - 0.85 * outdoor_frost)
		et = outdoor_f - 16.0 * work - 30.0 * (1.0 - out_air) - 30.0 * low + 5.0 * high
		ct = return_air_f + 30.0 * work + 40.0 * (1.0 - air_in) - 15.0 * low + 25.0 * high
		ct = maxf(ct, et + 25.0)
		t_sh = 8.0 + 110.0 * maxf(0.0, 0.85 - charge) - 4.0 * (1.0 - out_air)
		t_sc = 8.0 - 30.0 * low + 40.0 * high
		# Heating capacity falls as it gets colder outside.
		t_cap = clampf(0.62 + 0.011 * (outdoor_f - 17.0), 0.35, 1.05)
		t_cap *= clampf(1.0 - 1.3 * low - 0.4 * high, 0.0, 1.0)
		t_cap *= 0.3 + 0.7 * out_air
		amps_factor = 0.85 + 0.01 * (ct - (return_air_f + 30.0)) - 0.4 * low
		# Frost builds while the outdoor coil runs below ~28 °F in moist winter air.
		if et < 28.0:
			outdoor_frost = minf(1.0, outdoor_frost + delta * (28.0 - et) / 60000.0)
		ice = maxf(0.0, ice - delta / 120.0)
	elif running:
		et = return_air_f - 35.0 * work - 28.0 * (1.0 - air_in) - 30.0 * low + 6.0 * high
		ct = outdoor_f + 20.0 * work + 45.0 * (1.0 - outdoor_airflow) - 18.0 * low + 25.0 * high
		ct = maxf(ct, et + 25.0)
		if metering == "txv":
			# TXV holds superheat until it runs out of liquid to feed.
			t_sh = 10.0 + 120.0 * maxf(0.0, 0.85 - charge) - 6.0 * (1.0 - air_in)
			t_sc = 10.0 - 35.0 * low + 40.0 * high
		else:
			t_sh = 12.0 + 70.0 * low - 25.0 * (1.0 - air_in) - 30.0 * high
			t_sc = 8.0 - 28.0 * low + 35.0 * high
		t_cap = clampf(1.0 - 1.3 * low - 0.5 * high, 0.0, 1.0)
		t_cap *= 0.55 + 0.45 * air_in
		t_cap *= 1.0 - 0.5 * (1.0 - outdoor_airflow)
		amps_factor = 1.0 + 0.012 * (ct - (outdoor_f + 20.0)) - 0.45 * low

	if running:
		# A restricted metering device starves the evaporator: low suction, high superheat,
		# liquid backs up in the condenser (higher subcooling), less capacity.
		et -= 25.0 * restriction
		t_sh += 45.0 * restriction
		t_sc += 10.0 * restriction
		t_cap *= 1.0 - 0.55 * restriction
		t_cap *= spd
		amps_factor *= 0.35 + 0.65 * spd
		t_sh = clampf(t_sh, 0.0, 60.0)
		t_sc = clampf(t_sc, 0.0, 30.0)
		t_suction = Refrigerant.sat_pressure(refrigerant, et)
		t_head = Refrigerant.sat_pressure(refrigerant, ct)
		if application == "comfort" and mode == "cool":
			# Ice builds while the coil runs below freezing.
			if et < 31.0:
				ice = minf(1.0, ice + delta * (31.0 - et) / 900.0)
			else:
				ice = maxf(0.0, ice - delta / 240.0)
	else:
		# Off: pressures equalize to the saturation pressure at roughly the warmer side.
		var standing := Refrigerant.sat_pressure(refrigerant, outdoor_f) * clampf(charge * 1.5, 0.0, 1.0)
		t_suction = standing
		t_head = standing
		t_sh = 0.0
		t_sc = 0.0
		tau = 35.0
		amps_factor = 1.0
		if application == "comfort":
			# Ice melts; much faster with the blower moving warm air across it.
			ice = maxf(0.0, ice - delta / (45.0 if blower_on else 300.0))

	if not _initialized:
		suction_psig = t_suction
		head_psig = t_head
		_initialized = true
	var k := 1.0 - exp(-delta / tau)
	suction_psig += (t_suction - suction_psig) * k
	head_psig += (t_head - head_psig) * k
	superheat_f += (t_sh - superheat_f) * k
	subcooling_f += (t_sc - subcooling_f) * k
	capacity += (t_cap - capacity) * k
	# delta_t_f is always "how much the coil changes the air": cooling drop in cool mode,
	# heating rise in heat mode.
	var target_dt := 0.0
	if blower_on:
		var per := 26.0 if mode == "heat" else (9.0 if application == "refrig" else 19.0)
		target_dt = clampf(per * capacity / maxf(air_in, 0.25), 0.0, 40.0)
	delta_t_f += (target_dt - delta_t_f) * k

## Melts outdoor frost (defrost cycle running, or the unit off on a mild day).
func melt_outdoor_frost(delta: float, rate_s: float) -> void:
	outdoor_frost = maxf(0.0, outdoor_frost - delta / rate_s)
