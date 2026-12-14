extends Control
## The shop: your profile, today's dispatch board, the supply house and certification.

const JOB_SCENE := "res://scenes/world/job_site.tscn"
const EXAM_PATH := "res://data/exam/epa608.json"
const TABS := [["calls", "Dispatch board"], ["shop", "Supply house"], ["cert", "Certification"], ["business", "Your own shop"]]
const NO_CERT := "Needs EPA 608 card"

var _tab := "calls"
var _exam: Array = []        ## Drawn questions for the current attempt.
var _exam_i := 0
var _exam_answers: Array = []
var _exam_bank: Dictionary = {}
var _icons: ItemIcons
var _confirm_reset := false  ## Second step of "Reset progress": asks before erasing the save.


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
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 32)
	margin.add_child(cols)
	cols.add_child(_profile())

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 16)
	cols.add_child(right)
	right.add_child(UIKit.tab_bar(TABS, _tab, _pick_tab))
	right.add_child(UIKit.hairline())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	match _tab:
		"calls": _build_calls(body)
		"shop": _build_shop(body)
		"cert": _build_cert(body)
		"business": _build_business(body)


func _pick_tab(id: String) -> void:
	_tab = id
	_build()


# ------------------------------------------------------------------ sidebar

func _profile() -> Control:
	var side := UIKit.card(UIKit.SURFACE, 24)
	side.custom_minimum_size = Vector2(380, 0)
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 16)
	side.add_child(left)

	left.add_child(UIKit.heading("KESTREL COMFORT SERVICES", UIKit.FS_L))
	left.add_child(UIKit.section("Heating · Cooling · Refrigeration"))
	left.add_child(UIKit.hairline())

	var tech := UIKit.card(UIKit.RAISED, 16)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 10)
	tech.add_child(tv)
	tv.add_child(UIKit.section("Technician"))
	tv.add_child(UIKit.heading(GameState.career_title(), UIKit.FS_L))
	var prog := GameState.level_progress()
	tv.add_child(UIKit.bar(prog.x, prog.y, 6))
	tv.add_child(UIKit.label("Level %d  ·  %d XP" % [GameState.level(), GameState.xp], UIKit.FS_S, UIKit.MUTED))
	var nums := HBoxContainer.new()
	nums.add_theme_constant_override("separation", 24)
	nums.add_child(UIKit.stat("Earnings", UIKit.money(GameState.money)))
	nums.add_child(UIKit.stat("Calls run", str(GameState.jobs_done)))
	tv.add_child(nums)
	var certified := GameState.has_cert("epa608")
	tv.add_child(UIKit.chip("EPA 608 certified" if certified else "No refrigerant cert", UIKit.GOOD if certified else UIKit.MUTED))
	left.add_child(tech)

	# The long game: saving toward your own van is the first step to your own shop.
	var goal := UIKit.card(UIKit.RAISED, 16)
	var gv := VBoxContainer.new()
	gv.add_theme_constant_override("separation", 8)
	goal.add_child(gv)
	gv.add_child(UIKit.section("Goal"))
	gv.add_child(UIKit.heading("Your own service van", UIKit.FS_M))
	var have := mini(GameState.money, GameState.VAN_PRICE)
	gv.add_child(UIKit.bar(have, GameState.VAN_PRICE, 6))
	gv.add_child(UIKit.label("%s of %s saved" % [UIKit.money(have), UIKit.money(GameState.VAN_PRICE)], UIKit.FS_S))
	gv.add_child(UIKit.label("A used van, your own tools and a license: that's a business.", UIKit.FS_S, UIKit.MUTED))
	left.add_child(goal)
	if GameState.training_done():
		left.add_child(_today_card())
	left.add_child(_next_card())

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	left.add_child(UIKit.label("Ray rides along on the radio. Ask him for hints from your tablet (J) on site.", UIKit.FS_S, UIKit.MUTED))

	# Footer: Quit is the normal exit. Reset is destructive, so it sits apart as text and asks first.
	left.add_child(UIKit.hairline())
	left.add_child(UIKit.button("Quit", func() -> void: get_tree().quit()))
	if _confirm_reset:
		left.add_child(UIKit.reason("Erase your save? This can't be undone.", UIKit.WARN))
		var row := HBoxContainer.new()
		row.add_child(UIKit.danger("Erase save", func() -> void:
			_confirm_reset = false
			GameState.reset_progress()
			_build()))
		row.add_child(UIKit.ghost("Keep playing", func() -> void:
			_confirm_reset = false
			_build()))
		left.add_child(row)
	else:
		left.add_child(UIKit.ghost("Reset progress", func() -> void:
			_confirm_reset = true
			_build()))
	return side


## What's happening today on the board: how many calls are done, and what the open ones pay.
func _today_card() -> Control:
	var done := 0
	var open := 0
	var pay_open := 0
	for i in GameState.board.size():
		if GameState.board[i].done:
			done += 1
		else:
			open += 1
			var j := GameState.board_job(i)
			if j:
				pay_open += j.pay
	var card := UIKit.card(UIKit.RAISED, 16)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	v.add_child(UIKit.section("Today · day %d" % GameState.day))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.add_child(UIKit.stat("Calls done", "%d of %d" % [done, done + open]))
	row.add_child(UIKit.stat("Pay still open", UIKit.money(pay_open), UIKit.AMBER))
	v.add_child(row)
	return card


## The next thing your career is waiting on: the EPA card, the own-shop level, or the next rank.
func _next_card() -> Control:
	var card := UIKit.card(UIKit.RAISED, 16)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	v.add_child(UIKit.section("Next unlock"))
	var lv := GameState.level()
	var title := ""
	var body := ""
	var show_bar := false
	if not GameState.has_cert("epa608"):
		title = "EPA 608 card"
		body = "Pass the practice exam (%s, level 2 or higher). It unlocks refrigerant work and the recovery gear." % UIKit.money(GameState.EXAM_FEE)
	elif not GameState.has_own_shop() and lv < GameState.OWN_SHOP_LEVEL:
		title = "Journeyman, level %d" % GameState.OWN_SHOP_LEVEL
		body = "At level %d you can buy a van and open your own shop under your own name." % GameState.OWN_SHOP_LEVEL
	elif lv < GameState.LEVEL_XP.size():
		title = GameState.LEVEL_TITLES[mini(lv, GameState.LEVEL_TITLES.size() - 1)]
		body = "%d XP to go. Higher rank means harder calls and better pay." % (GameState.LEVEL_XP[lv] - GameState.xp)
		show_bar = true
	else:
		title = "Top of the ladder"
		body = "You've reached the top rank. Keep taking calls."
	v.add_child(UIKit.heading(title, UIKit.FS_M))
	v.add_child(UIKit.label(body, UIKit.FS_S, UIKit.MUTED))
	if show_bar:
		var prog := GameState.level_progress()
		v.add_child(UIKit.bar(prog.x, prog.y, 6))
	return card


# ------------------------------------------------------------------ calls

func _build_calls(body: VBoxContainer) -> void:
	if not GameState.training_done():
		body.add_child(UIKit.heading("Ride-along week", UIKit.FS_XL))
		body.add_child(UIKit.label("Ray's picked three calls to start you on. Finish them and the dispatch board opens up.", UIKit.FS_M, UIKit.MUTED))
		for j in GameState.training_jobs():
			body.add_child(_training_card(j))
		return
	var head := HBoxContainer.new()
	var ht := VBoxContainer.new()
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ht.add_child(UIKit.heading("%s  ·  Day %d" % [JobGenerator.date_text(GameState.day), GameState.day], UIKit.FS_XL))
	var share := JobGenerator.cooling_share(GameState.day)
	var season := "Cooling season" if share > 0.6 else ("Heating season" if share < 0.4 else "Shoulder season: both")
	ht.add_child(UIKit.section(season))
	head.add_child(ht)
	var open_calls := 0
	for e in GameState.board:
		if not e.done:
			open_calls += 1
	var end_text := "End the day" if open_calls == 0 else "End the day (%d unfinished)" % open_calls
	var end_cb := func() -> void:
		GameState.next_day()
		_build()
	var end_btn := UIKit.primary(end_text, end_cb) if open_calls == 0 else UIKit.button(end_text, end_cb)
	end_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(end_btn)
	body.add_child(head)
	body.add_child(UIKit.hairline())
	for i in GameState.board.size():
		body.add_child(_board_card(i))
	body.add_child(UIKit.hairline())
	body.add_child(UIKit.section("Ride-along calls · replay for practice"))
	for j in GameState.training_jobs():
		body.add_child(_training_card(j, true))


## One call. chips: small outlined tags. side_items: the pay block and the action, on the right.
func _card(title: String, sub: String, complaint: String, chips: Array, side_items: Array, dim := false) -> Control:
	var card := UIKit.card(UIKit.SURFACE, 16)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	card.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 6)
	row.add_child(info)
	if not chips.is_empty():
		var cr := HBoxContainer.new()
		cr.add_theme_constant_override("separation", 6)
		for c in chips:
			cr.add_child(c)
		info.add_child(cr)
	info.add_child(UIKit.heading(title, UIKit.FS_L, UIKit.MUTED if dim else UIKit.TEXT))
	info.add_child(UIKit.label(sub, UIKit.FS_S, UIKit.MUTED))
	if complaint != "":
		info.add_child(UIKit.label("\"%s\"" % complaint, UIKit.FS_M, UIKit.MUTED if dim else UIKit.TEXT))
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(230, 0)
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_theme_constant_override("separation", 10)
	row.add_child(side)
	for s in side_items:
		side.add_child(s)
	return card


func _pay_block(j: JobDef) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	var pay := UIKit.figure(UIKit.money(j.pay), UIKit.FS_XL)
	pay.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(pay)
	var xp := UIKit.label("%d XP" % j.xp, UIKit.FS_S, UIKit.MUTED)
	xp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(xp)
	return v


## "HOUSE" or "RESTAURANT", from the job's site.
func _site_chip(j: JobDef) -> Control:
	return UIKit.chip("Restaurant" if j.site == "restaurant" else "House", UIKit.MUTED)


## What kind of equipment the call is on, from the job's system and heat source.
func _kind_chip(j: JobDef) -> Control:
	var text := "Split AC"
	if j.system == "walkin":
		text = "Walk-in"
	elif j.system == "minisplit":
		text = "Mini-split"
	elif j.heat_source == "heat_pump":
		text = "Heat pump"
	elif j.season == "heating":
		text = "Gas furnace"
	return UIKit.chip(text, UIKit.TEXT)


func _training_card(j: JobDef, compact := false) -> Control:
	var done := GameState.completed.has(j.id)
	var title := j.title + ("   " + UIKit.stars(int(GameState.completed[j.id])) if done else "")
	var go_cb := func() -> void:
		GameState.start_training_job(j.get_meta("path"))
		get_tree().change_scene_to_file(JOB_SCENE)
	var go := UIKit.button("Replay", go_cb) if done else UIKit.primary("Ride along", go_cb)
	var chips := [UIKit.chip("Ride-along", UIKit.MUTED)]
	return _card(title, "%s  ·  outdoor %d°F" % [j.customer, int(j.outdoor_f)], "" if compact else j.complaint, chips, [_pay_block(j), go])


func _board_card(i: int) -> Control:
	var e: Dictionary = GameState.board[i]
	var j := GameState.board_job(i)
	if j == null:
		return Control.new()
	var heat := j.season == "heating"
	var sub := "%s  ·  %s  ·  outdoor %d°F" % [j.customer, String(j.get_meta("address", "")), int(j.outdoor_f)]
	var side: Array = [_pay_block(j)]
	var locked := GameState.level() < j.min_level
	if e.done:
		var done_chip := UIKit.chip("Done", UIKit.GOOD)
		done_chip.size_flags_horizontal = Control.SIZE_SHRINK_END
		side.append(done_chip)
	elif locked:
		side.append(UIKit.reason("Above your level (needs %d)" % j.min_level, UIKit.WARN))
	else:
		side.append(UIKit.primary("Take this call", func() -> void:
			GameState.start_board_job(i)
			get_tree().change_scene_to_file(JOB_SCENE)))
	# The board describes the symptom, not the fix: you find out on site.
	var title := String(j.get_meta("board_title", "Service call"))
	return _card(title, sub, j.complaint, [_site_chip(j), _kind_chip(j)], side, e.done or locked)


# ------------------------------------------------------------------ supply house

func _build_shop(body: VBoxContainer) -> void:
	body.add_child(UIKit.heading("Northside HVAC Supply", UIKit.FS_XL))
	body.add_child(UIKit.label("Your own tools go with you to every call. The company van covers parts; tools are on you.", UIKit.FS_M, UIKit.MUTED))
	if not GameState.has_cert("epa608"):
		body.add_child(UIKit.notice("The counter won't sell you a recovery machine or refrigerant without a certification card.", UIKit.WARN))
	body.add_child(UIKit.hairline())
	for id in GameState.SHOP:
		body.add_child(_shop_card(id))
	body.add_child(UIKit.hairline())
	if GameState.can_do_refrigerant_work():
		body.add_child(UIKit.notice("You have the full refrigerant kit. On leak calls you'll recover, evacuate and weigh in the charge yourself, and you get paid for it.", UIKit.GOOD))
	else:
		body.add_child(UIKit.label("Certification plus all four tools lets you do refrigerant work yourself instead of calling Ray (and paying for his time).", UIKit.FS_S, UIKit.MUTED))


func _shop_card(id: String) -> Control:
	var info: Dictionary = GameState.SHOP[id]
	var card := UIKit.card(UIKit.SURFACE, 16)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	card.add_child(row)
	row.add_child(UIKit.icon_slot(_icons.part_icon(id), 72, String(info.name)))
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 4)
	text.add_child(UIKit.heading(String(info.name), UIKit.FS_L))
	text.add_child(UIKit.label(String(info.desc), UIKit.FS_S, UIKit.MUTED))
	row.add_child(text)
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(200, 0)
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_theme_constant_override("separation", 8)
	var cost := UIKit.figure(UIKit.money(int(info.cost)), UIKit.FS_L)
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	side.add_child(cost)
	if GameState.owns(id):
		var owned := UIKit.chip("Owned", UIKit.GOOD)
		owned.size_flags_horizontal = Control.SIZE_SHRINK_END
		side.add_child(owned)
	else:
		var cert: String = info.cert
		if cert != "" and not GameState.has_cert(cert):
			var need := UIKit.reason(NO_CERT, UIKit.WARN)
			need.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			side.add_child(need)
		elif GameState.money < int(info.cost):
			var broke := UIKit.reason("Not enough money")
			broke.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			side.add_child(broke)
		else:
			side.add_child(UIKit.primary("Buy", func() -> void:
				GameState.buy(id)
				_build()))
	row.add_child(side)
	return card


# ------------------------------------------------------------------ your own shop

func _build_business(body: VBoxContainer) -> void:
	if GameState.has_own_shop():
		body.add_child(UIKit.heading(GameState.company_name, UIKit.FS_XL, UIKit.AMBER))
		body.add_child(UIKit.section("Owner-operator · one van · one tech: you"))
		body.add_child(UIKit.hairline())
		body.add_child(UIKit.rich("Your name is on the door now. Ray says he'll still pick up the radio, \"for a while.\"\n\n[color=#9A968F]Coming next (Phase 3):[/color]\n• An office with a computer: your own call board, customers and reputation\n• Hiring your first tech, and sending them out while you work\n• Pricing your own work, and maintenance agreements that pay every season\n• Bigger commercial contracts", UIKit.FS_M))
		return
	body.add_child(UIKit.heading("Go out on your own", UIKit.FS_XL))
	body.add_child(UIKit.label("Every tech thinks about it. A used van, your own name on the door, your own customers.", UIKit.FS_M, UIKit.MUTED))
	body.add_child(UIKit.hairline())
	var reqs := [
		["Journeyman level (level %d)" % GameState.OWN_SHOP_LEVEL, GameState.level() >= GameState.OWN_SHOP_LEVEL],
		["EPA 608 certification", GameState.has_cert("epa608")],
		["%s for a used van, stocked" % UIKit.money(GameState.VAN_PRICE), GameState.money >= GameState.VAN_PRICE],
	]
	for r in reqs:
		var met: bool = r[1]
		body.add_child(UIKit.label(("●  " if met else "○  ") + r[0], UIKit.FS_M, UIKit.GOOD if met else UIKit.TEXT))
	body.add_child(UIKit.hairline())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label := UIKit.label("Company name", UIKit.FS_M, UIKit.MUTED)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(name_label)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "e.g. Summit Comfort Services"
	name_edit.custom_minimum_size = Vector2(360, 0)
	name_edit.max_length = 40
	row.add_child(name_edit)
	body.add_child(row)
	var status := UIKit.reason("", UIKit.WARN)
	var blocker := GameState.own_shop_blocker()
	var b := UIKit.primary("Buy the van and open the shop", func() -> void:
		var r := GameState.open_own_shop(name_edit.text)
		if r == "":
			_build()
		elif r == "name":
			status.text = "Give your company a name first."
		else:
			status.text = "Not yet.")
	b.disabled = blocker != ""
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	body.add_child(b)
	if blocker != "":
		var why := {"level": "Reach level %d first." % GameState.OWN_SHOP_LEVEL, "cert": NO_CERT, "funds": "Save %s for the van." % UIKit.money(GameState.VAN_PRICE)}
		body.add_child(UIKit.reason(why.get(blocker, ""), UIKit.MUTED))
	body.add_child(status)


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
	body.add_child(UIKit.heading(bank.get("title", "Refrigerant certification"), UIKit.FS_XL))
	if GameState.has_cert("epa608"):
		body.add_child(UIKit.notice("Certified. Your card is in your wallet. Suppliers will sell you refrigerant and recovery gear.", UIKit.GOOD))
		return
	body.add_child(UIKit.rich("In the US you can't legally buy refrigerant or open a sealed system without a [b]Section 608[/b] certification. This is a practice version of that test: [b]%d[/b] questions drawn from a bank, [b]%d%%[/b] to pass. Fee: [b]%s[/b] per attempt." % [int(bank.get("draw", 20)), int(bank.get("pass_pct", 70)), UIKit.money(GameState.EXAM_FEE)], UIKit.FS_M))
	body.add_child(UIKit.label("Your notebook pages on superheat, subcooling, leaks and refrigerant handling cover a lot of it. The rest is safety and the rules.", UIKit.FS_S, UIKit.MUTED))
	if GameState.exam_attempts > 0:
		body.add_child(UIKit.section("Attempts so far: %d" % GameState.exam_attempts))
	var blocked := GameState.money < GameState.EXAM_FEE or GameState.level() < 2
	var b := UIKit.primary("Take the exam (%s)" % UIKit.money(GameState.EXAM_FEE), _start_exam)
	b.disabled = blocked
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	body.add_child(b)
	if GameState.level() < 2:
		body.add_child(UIKit.reason("Ray: \"Get a few calls under your belt first. Level 2.\"", UIKit.WARN))
	elif GameState.money < GameState.EXAM_FEE:
		body.add_child(UIKit.reason("You need %s for the fee." % UIKit.money(GameState.EXAM_FEE), UIKit.WARN))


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
	body.add_child(UIKit.section("Question %d of %d" % [_exam_i + 1, _exam.size()]))
	body.add_child(UIKit.bar(_exam_i, _exam.size(), 4))
	body.add_child(UIKit.heading(q.q, UIKit.FS_L))
	for i in q.a.size():
		var b := UIKit.choice(q.a[i], func() -> void:
			_exam_answers.append(i)
			_exam_i += 1
			_build())
		b.add_theme_font_size_override("font_size", UIKit.FS_M)
		b.custom_minimum_size = Vector2(0, 44)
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
	body.add_child(UIKit.heading("PASSED" if passed else "Not this time", UIKit.FS_XL, UIKit.GOOD if passed else UIKit.WARN))
	body.add_child(UIKit.heading("%d of %d correct (%.0f%%)." % [right, _exam.size(), pct], UIKit.FS_L))
	if passed:
		body.add_child(UIKit.label("Your card comes in the mail. The supply house will now sell you recovery gear, and you can do refrigerant work yourself once you own the tools.", UIKit.FS_M, UIKit.MUTED))
	body.add_child(UIKit.hairline())
	body.add_child(UIKit.section("Review"))
	for i in _exam.size():
		var q: Dictionary = _exam[i]
		var ok := int(_exam_answers[i]) == int(q.c)
		if ok:
			continue
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIKit.edge_style(UIKit.DANGER))
		card.add_child(UIKit.rich("[b]%s[/b]\n[color=#9A968F]You said:[/color] %s\n[color=#5DBB63]Answer:[/color] %s\n[color=#9A968F]%s[/color]" % [q.q, q.a[int(_exam_answers[i])], q.a[int(q.c)], q.why], UIKit.FS_S))
		body.add_child(card)
	body.add_child(UIKit.primary("Done", func() -> void:
		_exam = []
		_build()))
