class_name JobGenerator
extends RefCounted
## Turns fault templates into concrete service calls: a customer, an address, a complaint in
## their own words, weather for the date, and a fault of varying severity. Every call is
## rebuilt from (template id, seed), so a save only stores those two.

const TEMPLATES_DIR := "res://data/jobs/templates"
const CALLS_PER_DAY := 4
const SIDING := ["siding", "siding_blue", "siding_sage", "siding_yellow", "siding_gray"]
const FIRST := ["Linda", "Marcus", "Priya", "Dolores", "Kevin", "Aisha", "Tom", "Rosa", "Hiro", "Gail",
	"Darnell", "Megan", "Luis", "Fatima", "Walt", "Jenny", "Omar", "Beth", "Andre", "Carmen", "Ray",
	"Nadia", "Pete", "Keisha", "Stan", "Mei", "Earl", "Tanya", "Victor", "Ingrid"]
const LAST := ["Park", "Webb", "Okafor", "Hernandez", "Nguyen", "Kowalski", "Brooks", "Delgado",
	"Fischer", "Patel", "Monroe", "Sato", "Jensen", "Romero", "Bennett", "Haddad", "Novak", "Price",
	"Ortiz", "Lindqvist", "Coleman", "Abernathy", "Castillo", "Whitaker", "Yilmaz", "Moreau"]
## Restaurants for walk-in calls, and the commercial strip they're on.
const RESTAURANTS := ["Rosa's Taqueria", "Golden Wok", "Bellhaven Diner", "Little Napoli", "Smokehouse 54",
	"Pho Saigon", "The Corner Grill", "Marigold Cafe", "Harbor Fish & Chips", "Sunrise Bagels"]
const COMMERCIAL := ["Commerce Blvd", "Main St", "Industrial Pkwy", "Market St", "Route 9"]
## Short symptom titles for the dispatch board. They describe what the customer sees, never the fix.
const BOARD_TITLES := {
	"cool_brazed_leak": "Not keeping up",
	"cool_contactor": "Outdoor unit silent",
	"cool_dirty_filter": "Runs all day, still warm",
	"cool_fan_capacitor": "Humming outdoor unit",
	"cool_herm_capacitor": "Clicking and humming outside",
	"cool_low_charge": "Weak cooling",
	"heat_condensate": "Furnace hums, no fire",
	"heat_flame_sensor": "Starts, then quits",
	"heat_igniter": "No heat at all",
	"hp_defrost_sensor": "Outdoor unit iced over",
	"hp_ob_setting": "Cold air on heat",
	"ms_comm_error": "Mini-split flashing a code",
	"ms_dirty_coil": "Musty, weak mini-split",
	"ms_dirty_filters": "Mini-split barely cooling",
	"ms_thermistor": "Wall unit flashing E1",
	"wic_defrost_timer": "Walk-in won't hold temp",
	"wic_dirty_condenser": "Walk-in short-cycling",
	"wic_evap_fan": "Walk-in running warm",
}
const STREETS := ["Maple Ct", "Birch Ln", "Sycamore Dr", "Larkspur Way", "Elm St", "Juniper Rd",
	"Pinecrest Ave", "Willow Bend", "Foxtail Dr", "Cedar Hollow Rd", "Aspen Pl", "Hawthorn St"]

static var _templates: Array[JobDef] = []


static func templates() -> Array[JobDef]:
	if _templates.is_empty():
		for f in DirAccess.get_files_at(TEMPLATES_DIR):
			f = f.trim_suffix(".remap")
			if f.ends_with(".tres"):
				var j := load(TEMPLATES_DIR + "/" + f) as JobDef
				if j:
					_templates.append(j)
		_templates.sort_custom(func(a: JobDef, b: JobDef) -> bool: return a.id < b.id)
	return _templates


static func template(id: String) -> JobDef:
	for t in templates():
		if t.id == id:
			return t
	return null


## Calendar: day 1 is June 2; each work day on the board moves the calendar five days, so
## the seasons turn over a career instead of in real time.
static func date_for_day(day: int) -> Dictionary:
	var days_in := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var doy := 152 + (day - 1) * 5   # day-of-year (0 = Jan 1); 152 = June 2
	doy = doy % 365
	var m := 0
	while doy >= days_in[m]:
		doy -= days_in[m]
		m += 1
	return {"month": m + 1, "day": doy + 1}


static func date_text(day: int) -> String:
	var names := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var d := date_for_day(day)
	return "%s %d" % [names[d.month - 1], d.day]


## Chance a call on this date is a cooling call (the rest are heating).
static func cooling_share(day: int) -> float:
	var m: int = date_for_day(day).month
	return [0.0, 0.0, 0.05, 0.25, 0.6, 0.95, 1.0, 1.0, 0.8, 0.35, 0.05, 0.0][m - 1]


## Builds the day's board: [{template, seed, done}].
static func make_board(day: int, level: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("board_%d" % day)
	var board := []
	var cool_share := cooling_share(day)
	for i in CALLS_PER_DAY:
		var season := "cooling" if rng.randf() < cool_share else "heating"
		var pool: Array[JobDef] = []
		var total := 0.0
		for t in templates():
			# Mostly work you can do now, sometimes a call that's a level or two ahead.
			if (t.season == season or t.season == "any") and t.min_level <= level + (2 if i == CALLS_PER_DAY - 1 else 0):
				pool.append(t)
				total += t.weight
		if pool.is_empty():
			continue
		var pick := rng.randf() * total
		var chosen := pool[0]
		for t in pool:
			pick -= t.weight
			if pick <= 0.0:
				chosen = t
				break
		board.append({"template": chosen.id, "seed": rng.randi(), "done": false})
	return board


## A concrete call from a template and a seed.
static func make(t: JobDef, seed_value: int) -> JobDef:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var j: JobDef = t.duplicate(true)
	j.customer = "%s %s" % [FIRST[rng.randi() % FIRST.size()], LAST[rng.randi() % LAST.size()]]
	j.set_meta("address", "%d %s" % [rng.randi_range(100, 9899), STREETS[rng.randi() % STREETS.size()]])
	if t.site == "restaurant":
		j.set_meta("contact", j.customer)
		j.customer = RESTAURANTS[rng.randi() % RESTAURANTS.size()]
		j.set_meta("address", "%d %s" % [rng.randi_range(100, 2999), COMMERCIAL[rng.randi() % COMMERCIAL.size()]])
	j.set_meta("siding", SIDING[rng.randi() % SIDING.size()])
	j.set_meta("template", t.id)
	j.set_meta("board_title", BOARD_TITLES.get(t.id, "Service call"))
	j.set_meta("seed", seed_value)
	if not t.complaints.is_empty():
		j.complaint = t.complaints[rng.randi() % t.complaints.size()]
	j.outdoor_f = roundf(rng.randf_range(t.outdoor_range.x, t.outdoor_range.y))
	j.indoor_f = t.indoor_f + rng.randf_range(-1.5, 1.5)
	var fx: Dictionary = t.effects.duplicate(true)
	for key in t.effect_ranges:
		var r: Variant = t.effect_ranges[key]
		if r is Vector2:
			fx[key] = rng.randf_range(r.x, r.y)
		elif r is Array and not r.is_empty():
			var choice: Variant = r[rng.randi() % r.size()]
			fx[key] = [choice] if key == "leaks" else choice
	j.effects = fx
	j.pay = int(round(t.pay * rng.randf_range(0.9, 1.15) / 5.0) * 5)
	# Shuffle the diagnosis choices so the right answer isn't always in the same slot.
	var order := range(t.diagnosis_options.size())
	for i in range(order.size() - 1, 0, -1):
		var k := rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[k]
		order[k] = tmp
	var opts := PackedStringArray()
	for i in order:
		opts.append(t.diagnosis_options[i])
	j.diagnosis_options = opts
	j.diagnosis_correct = order.find(t.diagnosis_correct)
	return j
