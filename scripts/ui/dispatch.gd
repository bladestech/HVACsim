extends Control
## Dispatch board: your profile and today's service calls.

const JOB_SCENE := "res://scenes/world/job_site.tscn"


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = UIKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()


func _build() -> void:
	for c in get_children():
		c.queue_free()
	var bg := ColorRect.new()
	bg.color = Color(0.045, 0.06, 0.068)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var stripe := ColorRect.new()
	stripe.color = UIKit.ACCENT
	stripe.set_anchors_preset(Control.PRESET_TOP_WIDE)
	stripe.custom_minimum_size = Vector2(0, 6)
	add_child(stripe)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	margin.add_child(cols)

	# Left: company and profile.
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(380, 0)
	cols.add_child(left)
	left.add_child(UIKit.label("KESTREL COMFORT SERVICES", 30, UIKit.ACCENT_LIGHT))
	left.add_child(UIKit.label("Heating · Cooling · Refrigeration", 16, UIKit.MUTED))
	left.add_child(HSeparator.new())
	var prof := PanelContainer.new()
	var pv := VBoxContainer.new()
	prof.add_child(pv)
	pv.add_child(UIKit.label("Technician", 14, UIKit.MUTED))
	pv.add_child(UIKit.label(GameState.level_title(), 26))
	var prog := GameState.level_progress()
	var bar := ProgressBar.new()
	bar.max_value = prog.y
	bar.value = prog.x
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 12)
	pv.add_child(bar)
	pv.add_child(UIKit.label("%d XP  ·  level %d" % [GameState.xp, GameState.level()], 15, UIKit.MUTED))
	pv.add_child(UIKit.label("Earnings  $%d" % GameState.money, 20))
	pv.add_child(UIKit.label("Jobs completed  %d" % GameState.completed.size(), 16, UIKit.MUTED))
	left.add_child(prof)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	left.add_child(UIKit.label("Your mentor Ray rides along on the radio. Ask him for hints from your tablet (J) once you're on site.", 15, UIKit.MUTED))
	left.add_child(UIKit.button("Reset progress", func() -> void:
		GameState.reset_progress()
		_build()))
	left.add_child(UIKit.button("Quit", func() -> void: get_tree().quit()))

	# Right: the job board.
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	right.add_child(UIKit.label("Dispatch board", 30))
	right.add_child(UIKit.label("Residential service calls", 16, UIKit.MUTED))
	right.add_child(HSeparator.new())
	for j in GameState.all_jobs():
		right.add_child(_job_card(j))


func _job_card(j: JobDef) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIKit.panel_style(Color(0.08, 0.11, 0.12, 1.0)))
	var row := HBoxContainer.new()
	card.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var locked := GameState.level() < j.min_level
	var done := GameState.completed.has(j.id)
	var title := j.title + ("   " + UIKit.stars(int(GameState.completed[j.id])) if done else "")
	info.add_child(UIKit.label(title, 22, UIKit.MUTED if locked else UIKit.TEXT))
	info.add_child(UIKit.label("%s  ·  outdoor %d°F" % [j.customer, int(j.outdoor_f)], 15, UIKit.MUTED))
	info.add_child(UIKit.label("\"%s\"" % j.complaint, 16, UIKit.MUTED if locked else Color(0.8, 0.84, 0.84)))
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(190, 0)
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(side)
	side.add_child(UIKit.label("$%d  ·  %d XP" % [j.pay, j.xp], 17, UIKit.ACCENT_LIGHT))
	if locked:
		side.add_child(UIKit.label("Unlocks at level %d" % j.min_level, 15, UIKit.WARN))
	else:
		side.add_child(UIKit.button("Replay call" if done else "Take this call", func() -> void:
			GameState.current_job = j.get_meta("path")
			get_tree().change_scene_to_file(JOB_SCENE)))
	return card
