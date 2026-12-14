extends Control
## The shop: your profile, today's dispatch board, the supply house and certification.

const JOB_SCENE := "res://scenes/world/job_site.tscn"
const EXAM_PATH := "res://data/exam/epa608.json"

var _tab := "calls"
var _exam: Array = []        ## Drawn questions for the current attempt.
var _exam_i := 0
var _exam_answers: Array = []
var _exam_bank: Dictionary = {}
var _icons: ItemIcons


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = UIKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_icons = ItemIcons.new()
	add_child(_icons)
	if GameState.training_done():
		GameState.ensure_board()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tab="):
			_tab = a.trim_prefix("--tab=")
	_build()


func _build() -> void:
	for c in get_children():
		if c != _icons:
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
		margin.add_theme_constant_override("margin_" + side, 48)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	margin.add_child(cols)
	cols.add_child(_profile())

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var tabs := HBoxContainer.new()
	for t in [["calls", "Dispatch board"], ["shop", "Supply house"], ["cert", "Certification"], ["business", "Your own shop"]]:
		var b := UIKit.button(t[1], func() -> void:
			_tab = t[0]
			_build())
		b.disabled = _tab == t[0]
		b.add_theme_font_size_override("font_size", 20)
		tabs.add_child(b)
	right.add_child(tabs)
	right.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	match _tab:
		"calls": _build_calls(body)
		"shop": _build_shop(body)
		"cert": _build_cert(body)
		"business": _build_business(body)


func _profile() -> Control:
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(380, 0)
	left.add_child(UIKit.label("KESTREL COMFORT SERVICES", 30, UIKit.ACCENT_LIGHT))
	left.add_child(UIKit.label("Heating · Cooling · Refrigeration", 16, UIKit.MUTED))
	left.add_child(HSeparator.new())
	var prof := PanelContainer.new()
	var pv := VBoxContainer.new()
	prof.add_child(pv)
	pv.add_child(UIKit.label("Technician", 14, UIKit.MUTED))
	pv.add_child(UIKit.label(GameState.career_title(), 26))
	var prog := GameState.level_progress()
	var bar := ProgressBar.new()
	bar.max_value = prog.y
	bar.value = prog.x
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 12)
	pv.add_child(bar)
	pv.add_child(UIKit.label("%d XP  ·  level %d" % [GameState.xp, GameState.level()], 15, UIKit.MUTED))
	pv.add_child(UIKit.label("Earnings  $%d" % GameState.money, 20))
	pv.add_child(UIKit.label("Calls run  %d" % GameState.jobs_done, 16, UIKit.MUTED))
	var cert_txt := "EPA 608 certified" if GameState.has_cert("epa608") else "Not yet refrigerant certified"
	pv.add_child(UIKit.label(cert_txt, 15, UIKit.GOOD if GameState.has_cert("epa608") else UIKit.MUTED))
	left.add_child(prof)

	# The long game: saving toward your own van is the first step to your own shop.
	var goal := PanelContainer.new()
	goal.add_theme_stylebox_override("panel", UIKit.panel_style(Color(0.08, 0.1, 0.11, 1.0)))
	var gv := VBoxContainer.new()
	goal.add_child(gv)
	gv.add_child(UIKit.label("Goal: your own service van", 16, UIKit.ACCENT_LIGHT))
	var gb := ProgressBar.new()
	gb.max_value = GameState.VAN_PRICE
	gb.value = mini(GameState.money, GameState.VAN_PRICE)
	gb.show_percentage = false
	gb.custom_minimum_size = Vector2(0, 10)
	gv.add_child(gb)
	gv.add_child(UIKit.label("$%d of $%d. A used van, your own tools and a license: that's a business." % [mini(GameState.money, GameState.VAN_PRICE), GameState.VAN_PRICE], 14, UIKit.MUTED))
	left.add_child(goal)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	left.add_child(UIKit.label("Ray rides along on the radio. Ask him for hints from your tablet (J) on site.", 15, UIKit.MUTED))
	var reset := UIKit.button("Reset progress", func() -> void: pass)
	reset.pressed.connect(func() -> void:
		if reset.text == "Reset progress":
			reset.text = "Click again to erase your save"
		else:
			GameState.reset_progress()
			_build())
	left.add_child(reset)
	left.add_child(UIKit.button("Quit", func() -> void: get_tree().quit()))
	return left


# ------------------------------------------------------------------ calls

func _build_calls(body: VBoxContainer) -> void:
	if not GameState.training_done():
		body.add_child(UIKit.label("Ride-along week", 28))
		body.add_child(UIKit.label("Ray's picked three calls to start you on. Finish them and the dispatch board opens up.", 16, UIKit.MUTED))
		for j in GameState.training_jobs():
			body.add_child(_training_card(j))
		return
	var head := HBoxContainer.new()
	var ht := VBoxContainer.new()
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ht.add_child(UIKit.label("%s  ·  Day %d" % [JobGenerator.date_text(GameState.day), GameState.day], 28))
	var share := JobGenerator.cooling_share(GameState.day)
	var season := "Cooling season" if share > 0.6 else ("Heating season" if share < 0.4 else "Shoulder season: both")
	ht.add_child(UIKit.label(season, 16, UIKit.MUTED))
	head.add_child(ht)
	var open_calls := 0
	for e in GameState.board:
		if not e.done:
			open_calls += 1
	head.add_child(UIKit.button("End the day" if open_calls == 0 else "End the day (%d unfinished)" % open_calls, func() -> void:
		GameState.next_day()
		_build()))
	body.add_child(head)
	body.add_child(HSeparator.new())
	for i in GameState.board.size():
		body.add_child(_board_card(i))
	body.add_child(HSeparator.new())
	body.add_child(UIKit.label("Ride-along calls (replay for practice)", 18, UIKit.MUTED))
	for j in GameState.training_jobs():
		body.add_child(_training_card(j, true))


func _card(title: String, sub: String, complaint: String, side_items: Array, dim := false) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIKit.panel_style(Color(0.08, 0.11, 0.12, 1.0)))
	var row := HBoxContainer.new()
	card.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(UIKit.label(title, 22, UIKit.MUTED if dim else UIKit.TEXT))
	info.add_child(UIKit.label(sub, 15, UIKit.MUTED))
	if complaint != "":
		info.add_child(UIKit.label("\"%s\"" % complaint, 16, UIKit.MUTED if dim else Color(0.8, 0.84, 0.84)))
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(210, 0)
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(side)
	for s in side_items:
		side.add_child(s)
	return card


func _training_card(j: JobDef, compact := false) -> Control:
	var done := GameState.completed.has(j.id)
	var title := j.title + ("   " + UIKit.stars(int(GameState.completed[j.id])) if done else "")
	var go := UIKit.button("Replay" if done else "Ride along", func() -> void:
		GameState.start_training_job(j.get_meta("path"))
		get_tree().change_scene_to_file(JOB_SCENE))
	var pay := UIKit.label("$%d  ·  %d XP" % [j.pay, j.xp], 17, UIKit.ACCENT_LIGHT)
	return _card(title, "%s  ·  outdoor %d°F" % [j.customer, int(j.outdoor_f)], "" if compact else j.complaint, [pay, go])


func _board_card(i: int) -> Control:
	var e: Dictionary = GameState.board[i]
	var j := GameState.board_job(i)
	if j == null:
		return Control.new()
	var heat := j.season == "heating"
	var kind := "Central AC"
	if j.heat_source == "heat_pump":
		kind = "Heat pump"
	elif heat:
		kind = "Gas furnace"
	var sub := "%s  ·  %s  ·  %s  ·  outdoor %d°F" % [j.customer, String(j.get_meta("address", "")), kind, int(j.outdoor_f)]
	var pay := UIKit.label("$%d  ·  %d XP" % [j.pay, j.xp], 17, UIKit.ACCENT_LIGHT)
	var items: Array = [pay]
	var locked := GameState.level() < j.min_level
	if e.done:
		items.append(UIKit.label("Done", 16, UIKit.GOOD))
	elif locked:
		items.append(UIKit.label("Above your level (needs %d)" % j.min_level, 15, UIKit.WARN))
	else:
		items.append(UIKit.button("Take this call", func() -> void:
			GameState.start_board_job(i)
			get_tree().change_scene_to_file(JOB_SCENE)))
	# The board describes the symptom, not the fix: you find out on site.
	var title := "No heat" if heat else "Cooling problem"
	return _card(title, sub, j.complaint, items, e.done or locked)


# ------------------------------------------------------------------ supply house

func _build_shop(body: VBoxContainer) -> void:
	body.add_child(UIKit.label("Northside HVAC Supply", 28))
	body.add_child(UIKit.label("Your own tools go with you to every call. The company van covers parts; tools are on you.", 16, UIKit.MUTED))
	if not GameState.has_cert("epa608"):
		body.add_child(UIKit.label("The counter won't sell you a recovery machine or refrigerant without a certification card.", 15, UIKit.WARN))
	body.add_child(HSeparator.new())
	for id in GameState.SHOP:
		var info: Dictionary = GameState.SHOP[id]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIKit.panel_style(Color(0.08, 0.11, 0.12, 1.0)))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		card.add_child(row)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(72, 72)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _icons.part_icon(id)
		row.add_child(icon)
		var info_box := VBoxContainer.new()
		info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_box.add_child(UIKit.label(info.name, 20))
		info_box.add_child(UIKit.label(info.desc, 15, UIKit.MUTED))
		row.add_child(info_box)
		var side := VBoxContainer.new()
		side.custom_minimum_size = Vector2(180, 0)
		side.alignment = BoxContainer.ALIGNMENT_CENTER
		side.add_child(UIKit.label("$%d" % info.cost, 18, UIKit.ACCENT_LIGHT))
		if GameState.owns(id):
			side.add_child(UIKit.label("Owned", 16, UIKit.GOOD))
		else:
			var b := UIKit.button("Buy", func() -> void:
				GameState.buy(id)
				_build())
			var cert: String = info.cert
			if cert != "" and not GameState.has_cert(cert):
				b.disabled = true
				b.text = "Needs certification"
			elif GameState.money < int(info.cost):
				b.disabled = true
				b.text = "Not enough money"
			side.add_child(b)
		row.add_child(side)
		body.add_child(card)
	body.add_child(HSeparator.new())
	if GameState.can_do_refrigerant_work():
		body.add_child(UIKit.label("You have the full refrigerant kit. On leak calls you'll recover, evacuate and weigh in the charge yourself, and you get paid for it.", 16, UIKit.GOOD))
	else:
		body.add_child(UIKit.label("Certification plus all four tools lets you do refrigerant work yourself instead of calling Ray (and paying for his time).", 15, UIKit.MUTED))


# ------------------------------------------------------------------ your own shop

func _build_business(body: VBoxContainer) -> void:
	if GameState.has_own_shop():
		body.add_child(UIKit.label(GameState.company_name, 30, UIKit.ACCENT_LIGHT))
		body.add_child(UIKit.label("Owner-operator · one van · one tech: you", 17, UIKit.MUTED))
		body.add_child(HSeparator.new())
		body.add_child(UIKit.rich("Your name is on the door now. Ray says he'll still pick up the radio, \"for a while.\"\n\n[color=#9aa5a6]Coming next (Phase 3):[/color]\n• An office with a computer: your own call board, customers and reputation\n• Hiring your first tech, and sending them out while you work\n• Pricing your own work, and maintenance agreements that pay every season\n• Bigger commercial contracts", 17))
		return
	body.add_child(UIKit.label("Go out on your own", 28))
	body.add_child(UIKit.label("Every tech thinks about it. A used van, your own name on the door, your own customers.", 16, UIKit.MUTED))
	body.add_child(HSeparator.new())
	var reqs := [
		["Journeyman level (level %d)" % GameState.OWN_SHOP_LEVEL, GameState.level() >= GameState.OWN_SHOP_LEVEL],
		["EPA 608 certification", GameState.has_cert("epa608")],
		["$%s for a used van, stocked" % _money_text(GameState.VAN_PRICE), GameState.money >= GameState.VAN_PRICE],
	]
	for r in reqs:
		body.add_child(UIKit.rich(("[color=#70d080]✔[/color] " if r[1] else "[color=#ff7070]✘[/color] ") + r[0], 18))
	body.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(UIKit.label("Company name:", 18))
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "e.g. Summit Comfort Services"
	name_edit.custom_minimum_size = Vector2(360, 0)
	name_edit.max_length = 40
	row.add_child(name_edit)
	body.add_child(row)
	var status := UIKit.label("", 15, UIKit.WARN)
	var b := UIKit.button("Buy the van and open the shop", func() -> void:
		var r := GameState.open_own_shop(name_edit.text)
		if r == "":
			_build()
		elif r == "name":
			status.text = "Give your company a name first."
		else:
			status.text = "Not yet.")
	b.disabled = GameState.own_shop_blocker() != ""
	body.add_child(b)
	body.add_child(status)


func _money_text(v: int) -> String:
	var s := str(v)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


# ------------------------------------------------------------------ certification

func _bank() -> Dictionary:
	if _exam_bank.is_empty():
		var f := FileAccess.open(EXAM_PATH, FileAccess.READ)
		if f:
			_exam_bank = JSON.parse_string(f.get_as_text())
	return _exam_bank


func _build_cert(body: VBoxContainer) -> void:
	var bank := _bank()
	if not _exam.is_empty():
		_build_exam_question(body)
		return
	body.add_child(UIKit.label(bank.get("title", "Refrigerant certification"), 26))
	if GameState.has_cert("epa608"):
		body.add_child(UIKit.label("Certified. Your card is in your wallet. Suppliers will sell you refrigerant and recovery gear.", 17, UIKit.GOOD))
		return
	body.add_child(UIKit.rich("In the US you can't legally buy refrigerant or open a sealed system without a [b]Section 608[/b] certification. This is a practice version of that test: [b]%d[/b] questions drawn from a bank, [b]%d%%[/b] to pass. Fee: [b]$%d[/b] per attempt." % [int(bank.get("draw", 20)), int(bank.get("pass_pct", 70)), GameState.EXAM_FEE], 17))
	body.add_child(UIKit.label("Your notebook pages on superheat, subcooling, leaks and refrigerant handling cover a lot of it. The rest is safety and the rules.", 15, UIKit.MUTED))
	if GameState.exam_attempts > 0:
		body.add_child(UIKit.label("Attempts so far: %d" % GameState.exam_attempts, 15, UIKit.MUTED))
	var b := UIKit.button("Take the exam ($%d)" % GameState.EXAM_FEE, _start_exam)
	b.disabled = GameState.money < GameState.EXAM_FEE or GameState.level() < 2
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	body.add_child(b)
	if GameState.level() < 2:
		body.add_child(UIKit.label("Ray: \"Get a few calls under your belt first. Level 2.\"", 15, UIKit.WARN))
	elif GameState.money < GameState.EXAM_FEE:
		body.add_child(UIKit.label("You need $%d for the fee." % GameState.EXAM_FEE, 15, UIKit.WARN))


func _start_exam() -> void:
	var bank := _bank()
	GameState.money -= GameState.EXAM_FEE
	GameState.exam_attempts += 1
	GameState.save_game()
	var qs: Array = bank.questions.duplicate()
	qs.shuffle()
	_exam = qs.slice(0, int(bank.get("draw", 20)))
	_exam_i = 0
	_exam_answers = []
	_build()


func _build_exam_question(body: VBoxContainer) -> void:
	if _exam_i >= _exam.size():
		_build_exam_result(body)
		return
	var q: Dictionary = _exam[_exam_i]
	body.add_child(UIKit.label("Question %d of %d" % [_exam_i + 1, _exam.size()], 16, UIKit.MUTED))
	var bar := ProgressBar.new()
	bar.max_value = _exam.size()
	bar.value = _exam_i
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	body.add_child(bar)
	body.add_child(UIKit.label(q.q, 22))
	for i in q.a.size():
		var b := UIKit.button(q.a[i], func() -> void:
			_exam_answers.append(i)
			_exam_i += 1
			_build())
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 18)
		body.add_child(b)


func _build_exam_result(body: VBoxContainer) -> void:
	var bank := _bank()
	var right := 0
	for i in _exam.size():
		if int(_exam_answers[i]) == int(_exam[i].c):
			right += 1
	var pct := 100.0 * right / _exam.size()
	var passed := pct >= float(bank.get("pass_pct", 70))
	if passed and not GameState.has_cert("epa608"):
		GameState.certs.append("epa608")
		GameState.unlock_note("refrigerant_rules")
		GameState.save_game()
	body.add_child(UIKit.label("PASSED" if passed else "Not this time", 34, UIKit.GOOD if passed else UIKit.WARN))
	body.add_child(UIKit.label("%d of %d correct (%.0f%%)." % [right, _exam.size(), pct], 20))
	if passed:
		body.add_child(UIKit.label("Your card comes in the mail. The supply house will now sell you recovery gear, and you can do refrigerant work yourself once you own the tools.", 16, UIKit.MUTED))
	body.add_child(HSeparator.new())
	body.add_child(UIKit.label("Review", 20, UIKit.ACCENT_LIGHT))
	for i in _exam.size():
		var q: Dictionary = _exam[i]
		var ok := int(_exam_answers[i]) == int(q.c)
		if ok:
			continue
		body.add_child(UIKit.rich("[color=#ff8a80]✗[/color] %s\n[color=#9aa5a6]You said:[/color] %s\n[color=#70d080]Answer:[/color] %s\n[color=#9aa5a6]%s[/color]" % [q.q, q.a[int(_exam_answers[i])], q.a[int(q.c)], q.why], 15))
	body.add_child(UIKit.button("Done", func() -> void:
		_exam = []
		_build()))
