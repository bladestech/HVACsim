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
}

var xp := 0
var money := 0
var completed: Dictionary = {}       ## job id -> best star rating
var notes_unlocked: Array = ["tools_intro"]
var mouse_sensitivity := 0.12
var current_job := ""                ## Path of the JobDef being played.
var last_result: Dictionary = {}
var persist := true                  ## Tests turn this off so they never touch the player's save.

var notebook: NotebookDef
var dev_shot := false                ## Running for an automated screenshot: leave the mouse alone.


func _ready() -> void:
	notebook = load(NOTEBOOK_PATH)
	load_game()
	_dev_screenshot()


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
			await get_tree().create_timer(3.5).timeout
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
	completed[job.id] = maxi(int(completed.get(job.id, 0)), stars)
	for n in job.notebook_unlocks:
		unlock_note(n)
	save_game()
	return level() > before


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


func reset_progress() -> void:
	xp = 0
	money = 0
	completed = {}
	notes_unlocked = ["tools_intro"]
	save_game()
