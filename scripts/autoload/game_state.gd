extends Node
## Career progress and save data.

const SAVE_PATH := "user://save.json"
const JOBS_DIR := "res://data/jobs"
const NOTEBOOK_PATH := "res://data/notebook.tres"

const LEVEL_XP := [0, 100, 250, 450, 700, 1000, 1400]
const LEVEL_TITLES := ["Apprentice I", "Apprentice II", "Apprentice III", "Apprentice IV",
	"Junior Technician", "Service Technician", "Senior Technician"]

## Parts the van carries. Cost is what the company pays; wasted parts hurt your rating.
const PARTS := {
	"filter_16x25": {"name": "Filter 16x25x1 MERV 8", "cost": 12},
	"cap_45_5": {"name": "Dual run capacitor 45/5 µF 440 V", "cost": 28, "herm": 45.0, "fan": 5.0},
	"cap_40_5": {"name": "Dual run capacitor 40/5 µF 440 V", "cost": 26, "herm": 40.0, "fan": 5.0},
	"cap_35_5": {"name": "Dual run capacitor 35/5 µF 440 V", "cost": 25, "herm": 35.0, "fan": 5.0},
	"valve_core": {"name": "Schrader valve core (5 pack)", "cost": 6},
	"contactor_30a": {"name": "Contactor 1-pole 30 A, 24 V coil", "cost": 22},
	"igniter": {"name": "Hot surface igniter (silicon carbide)", "cost": 38},
	"emery_cloth": {"name": "Emery cloth strip", "cost": 1},
	"defrost_sensor": {"name": "Defrost sensor, 10 kΩ thermistor", "cost": 19},
	"evap_fan_motor": {"name": "Evaporator fan motor 115 V, 9 W", "cost": 64},
	"defrost_timer": {"name": "Defrost time clock 120 V, 24 h", "cost": 72},
	"coil_cleaner": {"name": "Foaming coil cleaner + rinse bag", "cost": 14},
	"thermistor": {"name": "Mini-split coil thermistor 10 kΩ", "cost": 16},
	"brazing_rod": {"name": "15% silver brazing rod", "cost": 3},
}

## The supply house. Refrigerant gear is only sold to certified techs.
const SHOP := {
	"recovery_machine": {"name": "Recovery machine + recovery cylinder", "cost": 520, "cert": "epa608",
		"desc": "Pulls refrigerant out of a system into a recovery cylinder. Venting it is illegal."},
	"vacuum_pump": {"name": "2-stage vacuum pump", "cost": 290, "cert": "",
		"desc": "Removes air and moisture from a system before it's charged."},
	"micron_gauge": {"name": "Digital micron gauge", "cost": 140, "cert": "",
		"desc": "Proves the vacuum: you want under 500 microns, and it has to hold."},
	"scale": {"name": "Refrigerant charging scale", "cost": 160, "cert": "",
		"desc": "Weigh in the nameplate charge instead of guessing."},
	"torch_kit": {"name": "Air-acetylene torch kit", "cost": 260, "cert": "",
		"desc": "For brazing copper joints. Repairs leaks at brazed joints once the charge is out."},
	"nitrogen": {"name": "Nitrogen cylinder + flow regulator", "cost": 180, "cert": "",
		"desc": "Flow nitrogen through the pipe while you braze, so the inside doesn't scale up. Also for pressure testing."},
}
const EXAM_FEE := 25
const REFRIGERANT_KIT := ["recovery_machine", "vacuum_pump", "micron_gauge", "scale"]
const VAN_PRICE := 9500   ## Phase 3: your own van is the first step to your own shop.

var xp := 0
var money := 0
var completed: Dictionary = {}       ## job id -> best star rating
var notes_unlocked: Array = ["tools_intro"]
var mouse_sensitivity := 0.12
var current_job := ""                ## Path of the JobDef being played (training calls).
var current_job_def: JobDef          ## Or a generated call, set directly.
var current_board_index := -1
var day := 1
var board: Array = []                ## [{template, seed, done}] for today.
var certs: Array = []                ## e.g. ["epa608"]
var owned: Array = []                ## Supply house purchases.
var jobs_done := 0
var exam_attempts := 0
var company_name := ""            ## Set when you buy your own van and go out on your own.
var last_result: Dictionary = {}
var persist := true                  ## Tests turn this off so they never touch the player's save.

var notebook: NotebookDef
var dev_shot := false                ## Running for an automated screenshot: leave the mouse alone.


func _ready() -> void:
	notebook = load(NOTEBOOK_PATH)
	_dev_args()
	load_game()
	if dev_career:
		_apply_dev_career()
	_dev_screenshot()


var dev_career := false


## Dev aids for screenshots: --job=<template> plays a generated call, --career fakes a
## mid-career profile. Shot mode never touches the real save.
func _dev_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			persist = false
		elif a.begins_with("--job="):
			var t := JobGenerator.template(a.trim_prefix("--job="))
			if t:
				current_job_def = JobGenerator.make(t, 1234)
		elif a == "--career":
			dev_career = true


func _apply_dev_career() -> void:
	xp = 2600
	money = 1840
	day = 18
	jobs_done = 23
	for j in all_jobs():
		completed[j.id] = 5
	board = JobGenerator.make_board(day, level())
	board[0].done = true


## Dev aid: "-- --shot=<png>" saves a screenshot of whatever scene runs, then quits.
## In shot mode the window stays off-screen, never takes focus and never grabs the mouse,
## so it can run while someone is working on the same machine.
func _dev_screenshot() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			dev_shot = true
			var w := get_window()
			w.set_flag(Window.FLAG_NO_FOCUS, true)
			w.position = Vector2i(-12000, -12000)
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			var path := a.substr(7)
			await get_tree().create_timer(1.5).timeout
			# --sim=<seconds> runs the system forward; --act=<hotspot id> triggers its action.
			for b in OS.get_cmdline_user_args():
				if b.begins_with("--sim="):
					var host := get_tree().get_first_node_in_group("system_host")
					if host:
						host.fast_forward(float(b.trim_prefix("--sim=")), 0.1)
				elif b.begins_with("--act="):
					for h in get_tree().get_nodes_in_group("hotspots"):
						if h.id == b.trim_prefix("--act="):
							var act: Dictionary = h.get_action()
							if not act.is_empty():
								(act.do as Callable).call()
			await get_tree().create_timer(2.0).timeout
			get_viewport().get_texture().get_image().save_png(path)
			print("screenshot saved: ", path)
			get_tree().quit()


func level() -> int:
	var lv := 1
	for i in LEVEL_XP.size():
		if xp >= LEVEL_XP[i]:
			lv = i + 1
	return lv


func level_title() -> String:
	return LEVEL_TITLES[mini(level() - 1, LEVEL_TITLES.size() - 1)]


## Returns [xp into this level, xp needed for the next level].
func level_progress() -> Vector2i:
	var lv := level()
	if lv >= LEVEL_XP.size():
		return Vector2i(1, 1)
	var base: int = LEVEL_XP[lv - 1]
	return Vector2i(xp - base, LEVEL_XP[lv] - base)


func all_jobs() -> Array[JobDef]:
	var jobs: Array[JobDef] = []
	for f in DirAccess.get_files_at(JOBS_DIR):
		f = f.trim_suffix(".remap")
		if f.ends_with(".tres"):
			var j := load(JOBS_DIR + "/" + f) as JobDef
			if j:
				j.set_meta("path", JOBS_DIR + "/" + f)
				jobs.append(j)
	jobs.sort_custom(func(a: JobDef, b: JobDef) -> bool: return a.id < b.id)
	return jobs


func unlock_note(id: String) -> bool:
	if notes_unlocked.has(id):
		return false
	notes_unlocked.append(id)
	return true


## Records a finished job. Returns true if the player levelled up.
func complete_job(job: JobDef, stars: int, earned_xp: int, pay: int) -> bool:
	var before := level()
	xp += earned_xp
	money += pay
	jobs_done += 1
	completed[job.id] = maxi(int(completed.get(job.id, 0)), stars)
	for n in job.notebook_unlocks:
		unlock_note(n)
	if current_board_index >= 0 and current_board_index < board.size():
		board[current_board_index].done = true
	save_game()
	return level() > before


# ------------------------------------------------------------------ career

func training_jobs() -> Array[JobDef]:
	var out: Array[JobDef] = []
	for j in all_jobs():
		if j.training:
			out.append(j)
	return out


## The training calls come first; the daily board opens once they're done.
func training_done() -> bool:
	for j in training_jobs():
		if not completed.has(j.id):
			return false
	return true


func ensure_board() -> void:
	if board.is_empty():
		board = JobGenerator.make_board(day, level())
		save_game()


## Ends the work day: tomorrow's calls replace whatever is left.
func next_day() -> void:
	day += 1
	board = JobGenerator.make_board(day, level())
	save_game()


## A playable JobDef for a board entry.
func board_job(i: int) -> JobDef:
	var e: Dictionary = board[i]
	var t := JobGenerator.template(e.template)
	return JobGenerator.make(t, int(e.seed)) if t else null


func start_board_job(i: int) -> void:
	current_board_index = i
	current_job_def = board_job(i)
	current_job = ""


func start_training_job(path: String) -> void:
	current_board_index = -1
	current_job_def = null
	current_job = path


func has_cert(c: String) -> bool:
	return certs.has(c)


func owns(item: String) -> bool:
	return owned.has(item)


func has_refrigerant_kit() -> bool:
	for k in REFRIGERANT_KIT:
		if not owned.has(k):
			return false
	return true


## Certified with the gear: you do refrigerant work yourself instead of calling Ray.
func can_do_refrigerant_work() -> bool:
	return has_cert("epa608") and has_refrigerant_kit()


func buy(item: String) -> String:
	var info: Dictionary = SHOP.get(item, {})
	if info.is_empty() or owned.has(item):
		return "unavailable"
	if info.cert != "" and not has_cert(info.cert):
		return "needs_cert"
	if money < int(info.cost):
		return "funds"
	money -= int(info.cost)
	owned.append(item)
	save_game()
	return ""


## Going out on your own: journeyman level, EPA card and the price of a used van.
const OWN_SHOP_LEVEL := 6


func has_own_shop() -> bool:
	return company_name != ""


func own_shop_blocker() -> String:
	if has_own_shop():
		return "open"
	if level() < OWN_SHOP_LEVEL:
		return "level"
	if not has_cert("epa608"):
		return "cert"
	if money < VAN_PRICE:
		return "funds"
	return ""


func open_own_shop(p_name: String) -> String:
	var b := own_shop_blocker()
	if b != "":
		return b
	p_name = p_name.strip_edges()
	if p_name.length() < 3:
		return "name"
	money -= VAN_PRICE
	company_name = p_name
	save_game()
	return ""


func career_title() -> String:
	if has_own_shop():
		return "Owner, " + company_name
	# Certified and experienced: you're a journeyman, whatever the next level is called.
	if has_cert("epa608") and level() >= 5:
		return "Journeyman Technician" if level() < 7 else "Senior Journeyman"
	return level_title()


func save_game() -> void:
	if not persist:
		return
	var data := {
		"version": 1,
		"xp": xp,
		"money": money,
		"completed": completed,
		"notes_unlocked": notes_unlocked,
		"mouse_sensitivity": mouse_sensitivity,
		"day": day,
		"board": board,
		"certs": certs,
		"owned": owned,
		"jobs_done": jobs_done,
		"exam_attempts": exam_attempts,
		"company_name": company_name,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("Save file unreadable, starting fresh.")
		return
	xp = int(data.get("xp", 0))
	money = int(data.get("money", 0))
	completed = data.get("completed", {})
	notes_unlocked = data.get("notes_unlocked", ["tools_intro"])
	mouse_sensitivity = float(data.get("mouse_sensitivity", 0.12))
	day = int(data.get("day", 1))
	board = data.get("board", [])
	for e in board:
		e.seed = int(e.seed)
	certs = data.get("certs", [])
	owned = data.get("owned", [])
	jobs_done = int(data.get("jobs_done", completed.size()))
	exam_attempts = int(data.get("exam_attempts", 0))
	company_name = String(data.get("company_name", ""))


func reset_progress() -> void:
	xp = 0
	money = 0
	completed = {}
	notes_unlocked = ["tools_intro"]
	day = 1
	board = []
	certs = []
	owned = []
	jobs_done = 0
	exam_attempts = 0
	company_name = ""
	save_game()
