extends Control
## Главный экран: карта поселения, совет советников, кубики и панель справа.
## Интерфейс собирается из кода и перерисовывается, когда меняется состояние игры.

const C_BG := Color("0e1216")
const C_PANEL := Color("171d22")
const C_FIRE := Color("f0773a")
const C_GOLD := Color("d9b44a")
const C_TEXT := Color("e6dfcf")
const C_DIM := Color("9a9484")
const C_OK := Color("8fc28a")
const C_BAD := Color("e9a49d")

var g: GameState
var open := ""           ## что открыто справа: "" сводка, id постройки, "kuren", "q:<id>", "mill", "die:ataman"
var edit_face := {}      ## {"d": id кубика, "i": номер грани} при резьбе
var dirty := true
var live_nodes: Array = []   ## [узел, Callable -> String] для таймеров, обновляются 4 раза в секунду
var live_acc := 0.0

var top_res: HBoxContainer
var top_speed: HBoxContainer
var day_label: Label
var timeline: ProgressBar
var timeline_label: Label
var feed_box: VBoxContainer
var map: Control             ## окно карты (обрезает края)
var world: Control           ## сама карта, больше окна; её двигают мышью
var pan := Vector2.ZERO      ## сдвиг карты в пикселях
var pan_ready := false       ## начальный сдвиг уже выставлен
var dragging := false
var council: HBoxContainer
var tray: HBoxContainer
var detail: VBoxContainer
var detail_scroll: ScrollContainer
var who_label: Label
var store_label: Label        ## «Склад: ...» во второй строке, чтобы верхняя не вылезала за окно
var map_layer: Control       ## над картой: глава слева и подсказка советника
var overlay: Control         ## окна поверх всего: создание атамана, вступление, сценки

# Состояние окон пролога (только интерфейс).
var intro_idx := -1          ## номер слайда вступления, -1 = не показываем
var scene_step := ""         ## id шага-сценки, которая открыта
var naming := false          ## окно «назвать урочище»
var pick_portrait := ""
var pick_name := ""
var hint_holder: VBoxContainer  ## подсказка советника между картой и советом
var book_folded := false     ## список заданий главы свёрнут


func _ready() -> void:
	g = GameState.new()
	g.changed.connect(_mark_dirty)
	g.reported.connect(_on_report)
	theme = _make_theme()
	_build_layout()


func _process(delta: float) -> void:
	_fit_world()
	if not _modal_open():
		g.tick(delta)
	if dirty:
		dirty = false
		_render()
	live_acc += delta
	if live_acc >= 0.25:
		live_acc = 0.0
		_refresh_live()


const PAN_KEYS := {KEY_LEFT: Vector2(-1, 0), KEY_A: Vector2(-1, 0), KEY_RIGHT: Vector2(1, 0), KEY_D: Vector2(1, 0),
	KEY_UP: Vector2(0, -1), KEY_W: Vector2(0, -1), KEY_DOWN: Vector2(0, 1), KEY_S: Vector2(0, 1)}

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or _modal_open():
		return
	if event.keycode == KEY_SPACE and not event.echo:
		g.set_speed(0 if g.speed else 1)
		get_viewport().set_input_as_handled()
	elif PAN_KEYS.has(event.keycode):
		_set_pan(pan + PAN_KEYS[event.keycode] * 80.0)
		get_viewport().set_input_as_handled()


# ================= каркас экрана =================

func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 6)
	add_child(root)
	_margin(root, 10)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	root.add_child(top)
	var title := _lbl("Дикое поле", false)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", C_FIRE)
	top.add_child(title)
	who_label = _lbl("", false)
	who_label.add_theme_color_override("font_color", C_DIM)
	store_label = _lbl("", false)
	store_label.add_theme_color_override("font_color", C_DIM)
	day_label = _lbl("", false)
	top.add_child(day_label)
	top_res = HBoxContainer.new()
	top_res.add_theme_constant_override("separation", 14)
	top.add_child(top_res)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	var fopt := OptionButton.new()
	fopt.tooltip_text = "Формула шанса успеха отряда (для проверки баланса)"
	for pair in [["A", "А. Штраф за дефицит"], ["B", "Б. Слабое звено"], ["C", "В. Среднее покрытие"]]:
		fopt.add_item(pair[1])
		fopt.set_item_metadata(fopt.item_count - 1, pair[0])
	fopt.select(["A", "B", "C"].find(g.formula))
	fopt.item_selected.connect(func(i): _set_formula(fopt.get_item_metadata(i)))
	top.add_child(fopt)
	top_speed = HBoxContainer.new()
	top.add_child(top_speed)

	var tl := HBoxContainer.new()
	tl.add_theme_constant_override("separation", 14)
	root.add_child(tl)
	tl.add_child(who_label)
	tl.add_child(store_label)
	timeline = ProgressBar.new()
	timeline.show_percentage = false
	timeline.custom_minimum_size = Vector2(0, 10)
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tl.add_child(timeline)
	timeline_label = _lbl("", false)
	timeline_label.add_theme_color_override("font_color", C_DIM)
	tl.add_child(timeline_label)

	feed_box = VBoxContainer.new()
	root.add_child(feed_box)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(left)

	map = Control.new()
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.clip_contents = true
	map.mouse_filter = Control.MOUSE_FILTER_STOP
	map.gui_input.connect(_on_map_input)
	left.add_child(map)
	world = Control.new()
	world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.add_child(world)
	map_layer = Control.new()
	map_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.add_child(map_layer)

	hint_holder = VBoxContainer.new()
	left.add_child(hint_holder)

	council = HBoxContainer.new()
	council.add_theme_constant_override("separation", 8)
	left.add_child(council)

	tray = HBoxContainer.new()
	tray.add_theme_constant_override("separation", 8)
	tray.custom_minimum_size = Vector2(0, 86)
	left.add_child(tray)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(460, 0)
	right.add_theme_stylebox_override("panel", _box(C_PANEL, 10))
	body.add_child(right)
	detail_scroll = ScrollContainer.new()
	# SHOW_NEVER, а не DISABLED: при DISABLED широкая кнопка внутри растягивала
	# всю правую панель за край окна.
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	right.clip_contents = true
	right.add_child(detail_scroll)
	detail = VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8)
	detail_scroll.add_child(detail)

	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)


# ================= перерисовка =================

func _render() -> void:
	live_nodes = []
	_render_top()
	_render_feed()
	_render_map()
	_render_council()
	_render_tray()
	_render_detail()
	_render_story_layer()
	_render_overlay()
	_refresh_live()


func _refresh_live() -> void:
	day_label.text = "День %d / %d" % [int(g.day), g.end_day()]
	timeline.max_value = g.end_day()
	timeline.value = g.day
	var spd: String = "пауза" if g.speed == 0 else "×%d, 1 день = %s с" % [g.speed, _d(g.data.num("day_seconds") / float(g.speed))]
	timeline_label.text = "  %s · еда через %s д." % [spd, _d(g.next_week - g.day)]
	for pair in live_nodes:
		var node = pair[0]
		if is_instance_valid(node):
			node.text = pair[1].call()


func _render_top() -> void:
	_clear(top_res)
	var extra: PackedStringArray = []
	for rr in g.data.resources:
		var k: String = rr["id"]
		if rr.get("main", false):
			var l := _lbl("%s: %d" % [rr["n"], g.r[k]], false)
			l.add_theme_color_override("font_color", C_GOLD)
			top_res.add_child(l)
		elif int(g.r.get(k, 0)) > 0:
			extra.append("%s %d" % [rr["n"], g.r[k]])
	store_label.text = "Склад: " + ", ".join(extra) if not extra.is_empty() else ""
	_clear(top_speed)
	for pair in [[0, "⏸ Пауза"], [1, "▶ ×1"], [3, "×3"], [10, "×10"]]:
		var v: int = pair[0]
		var b := _btn(pair[1], func(): g.set_speed(v))
		b.toggle_mode = true
		b.button_pressed = g.speed == v
		b.disabled = g.over
		top_speed.add_child(b)


func _render_feed() -> void:
	_clear(feed_box)
	# Лента показывает последние важные события (отчёты).
	for t in _recent_reports():
		var l := _lbl(t)
		l.add_theme_color_override("font_color", C_FIRE)
		feed_box.add_child(l)


var _reports: Array = []

func _recent_reports() -> Array:
	return _reports.filter(func(x): return g.day - x["day"] < 6.0).map(func(x): return x["t"]).slice(0, 3)


func _on_report(t: String) -> void:
	_reports.push_front({"t": t, "day": g.day})
	_reports = _reports.slice(0, 5)


func _render_map() -> void:
	_clear(world)
	var bgtex := _art("map")
	if bgtex != null:
		var tr := TextureRect.new()
		tr.texture = bgtex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bleed(tr)
		world.add_child(tr)
	else:
		var sky := ColorRect.new()
		sky.color = Color("1a2428")
		sky.set_anchors_preset(Control.PRESET_FULL_RECT)
		sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bleed(sky)
		world.add_child(sky)
		var ground := ColorRect.new()
		ground.color = Color("253125")
		ground.set_anchors_preset(Control.PRESET_FULL_RECT)
		ground.anchor_top = 0.45
		ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bleed(ground)
		ground.offset_top = 0
		world.add_child(ground)

	for b in g.data.buildings:
		if b.has("adv") or not g.shown(b):
			continue
		_render_plaque(b)
	_plaque(36, 85, "Курень", "соратники: %d" % g.camp().size(), "kuren", _kuren_alert(), Callable())
	if g.built("niva"):
		for m in g.data.missions:
			if not m.has("x"):
				continue
			var fog := not g.mission_open(m)
			var e := g.expedition_for(m["id"])
			var sub: String
			var tfn := Callable()
			if fog:
				sub = ""
			elif g.ms[m["id"]]["done"]:
				sub = "пройдено"
			elif not e.is_empty():
				sub = "отряд в пути"
				tfn = func(): return _bar(e["t0"], e["t1"])
			elif g.mission_cooldown(m) > 0.0:
				sub = m["name"]
				tfn = func(): return "снова через %s д." % _d(g.mission_cooldown(m))
			else:
				sub = m["name"] + ("\nпоручение" if m.get("repeat", 0) > 0 else "")
			_plaque(m["x"], m["y"], "Туман" if fog else m["loc"], sub, "q:" + m["id"], g.mission_available(m), tfn, fog)
	if g.mill["st"] != "none":
		var lbl: String = {"new": "решить судьбу" if g.mill["p"] >= g.data.num("mill_points") else "исследование %d/%d" % [g.mill["p"], g.data.num("mill_points")],
			"use": "мелет сама", "holy": "освящена", "burn": "пепелище"}[g.mill["st"]]
		_plaque(88, 68, "Мельница", lbl, "mill", g.mill["st"] == "new" and g.mill["p"] >= g.data.num("mill_points"), Callable())


## Фон заходит за края карты, чтобы при сдвиге за край не было пустоты.
func _bleed(c: Control) -> void:
	c.offset_left = -PAN_MARGIN.x - 40
	c.offset_right = PAN_MARGIN.x + 40
	c.offset_top = -PAN_MARGIN.y - 40
	c.offset_bottom = PAN_MARGIN.y + 40


## Карта больше окна, чтобы её можно было двигать мышью, как в Асенте.
func _fit_world() -> void:
	if map == null or map.size.x <= 0.0:
		return
	var want := Vector2(maxf(map.size.x * 1.6, 1500.0), maxf(map.size.y * 1.5, 760.0))
	if world.size != want:
		world.size = want
	if not pan_ready:
		pan_ready = true
		# Сначала показываем лагерь (Курень внизу по центру).
		pan = Vector2(want.x * 0.40, want.y * 0.72) - map.size / 2.0
	_set_pan(pan)


## Запас по краям: карту можно увести за край, чтобы постройки вышли из-под списка заданий.
const PAN_MARGIN := Vector2(380, 120)

func _set_pan(v: Vector2) -> void:
	var lim := (world.size - map.size).max(Vector2.ZERO) + PAN_MARGIN
	pan = v.clamp(-PAN_MARGIN, lim)
	world.position = -pan


func _on_map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_pan(pan - (Vector2(60, 0) if event.shift_pressed else Vector2(0, 60)))
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_pan(pan + (Vector2(60, 0) if event.shift_pressed else Vector2(0, 60)))
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_LEFT:
			_set_pan(pan - Vector2(60, 0))
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
			_set_pan(pan + Vector2(60, 0))
	elif event is InputEventMouseMotion and dragging:
		_set_pan(pan - event.relative)


func _kuren_alert() -> bool:
	for c in g.comps:
		if c["pts"] > 0 and not c["dead"] and c["joined"]:
			return true
	return not g.comp(g.data.hire["id"])["joined"] and g.r["silver"] >= int(g.data.hire["silver"])


func _render_plaque(b: Dictionary) -> void:
	var id: String = b["id"]
	var can := g.sel >= 0 and g.has_free_slot(b)
	var js := g.jobs_of(id)
	var sub: String
	if not g.built(id):
		if not js.is_empty():
			sub = "строится"
		elif g.laid.get(id, false):
			sub = "заложена · %d/%d" % [int(g.up.get(id, 0)), g.data.num("build_points_needed")]
		else:
			sub = "участок: " + g.data.cost_text(b["cost"])
	else:
		sub = g.act_of(id)["n"] if not js.is_empty() else ("простаивает" if js.size() < g.lvl[id] else "")
	if g.orders.has(id):
		var o: Dictionary = g.orders[id]
		var rc := g.data.recipe(o["r"])
		sub += "\nзаказ: %s %d/%d" % [rc["n"], int(o["p"]), int(rc["w"])]
	if can:
		sub += "\nс кубиком: +%d" % g.preview(id, g.sel)
	var alert := false
	for m in g.data.missions:
		if m.get("inb", "") == id and g.mission_available(m):
			alert = true
			sub += "\n! задание"
	var tfn := Callable()
	if not js.is_empty():
		var j: Dictionary = js[0]
		tfn = func(): return _bar(j["t0"], j["t1"])
	var ptitle: String = b["name"] + (" II" if g.lvl[id] > 1 else "")
	var stp := g.active_step()
	var guided := false
	if not stp.is_empty():
		match stp["type"]:
			"build", "upgrade":
				guided = stp["building"] == id
			"craft":
				guided = g.data.recipe(stp["recipe"]).get("b", "") == id
	_plaque(b["x"], b["y"], ptitle, sub, id, alert or can or guided, tfn)


## Табличка на карте. tfn, если задан, даёт строку таймера, которая обновляется сама.
func _plaque(x, y, title: String, sub: String, key: String, hot: bool, tfn: Callable, dim := false) -> void:
	var p := Button.new()
	p.anchor_left = float(x) / 100.0
	p.anchor_right = p.anchor_left
	p.anchor_top = float(y) / 100.0
	p.anchor_bottom = p.anchor_top
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.custom_minimum_size = Vector2(150, 0)
	var col: Color = C_FIRE if hot else (Color("3a4248") if dim else Color("5b4c36"))
	if open == key:
		col = C_GOLD
	p.add_theme_stylebox_override("normal", _box(Color(0.07, 0.08, 0.09, 0.92), 6, col))
	p.add_theme_stylebox_override("hover", _box(Color(0.12, 0.13, 0.14, 0.95), 6, C_GOLD))
	p.add_theme_stylebox_override("pressed", _box(Color(0.12, 0.13, 0.14, 0.95), 6, C_GOLD))
	var base: String = title + ("\n" + sub if sub != "" else "")
	p.text = base
	var icon_key: String = "places/" + key.substr(2) if key.begins_with("q:") else "buildings/" + key
	var tex: Texture2D = null if dim else _art(icon_key)
	if tex != null:
		p.icon = tex
		p.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		p.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		p.add_theme_constant_override("icon_max_width", 140)
	if tfn.is_valid():
		live_nodes.append([p, func(): return base + "\n" + tfn.call()])
	p.pressed.connect(func(): _open(key))
	world.add_child(p)


func _render_council() -> void:
	_clear(council)
	for d in g.data.dice:
		var did: String = d["id"]
		if not g.has_advisor(did):
			var lock := Button.new()
			lock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lock.alignment = HORIZONTAL_ALIGNMENT_LEFT
			lock.text = "%s\nещё не в совете" % d["name"]
			lock.tooltip_text = "Придёт по сюжету и принесёт свой кубик."
			lock.disabled = true
			council.add_child(lock)
			continue
		var b := {}
		for x in g.data.buildings:
			if x.get("adv", "") == did:
				b = x
		var key: String = b["id"] if not b.is_empty() else "die:ataman"
		var sub: String = d["role"]
		var tfn := Callable()
		if not b.is_empty():
			var js := g.jobs_of(b["id"])
			if js.is_empty():
				sub += " · " + ("свободно" if g.slot_on(b) else "недоступно")
			else:
				var j: Dictionary = js[0]
				tfn = func(): return _bar(j["t0"], j["t1"])
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var hot := not b.is_empty() and g.sel >= 0 and g.has_free_slot(b)
		var col: Color = C_GOLD if open == key else (C_FIRE if hot else Color("3a4248"))
		btn.add_theme_stylebox_override("normal", _box(C_PANEL, 6, col))
		var base: String = d["name"] + "\n" + sub
		btn.text = base
		if tfn.is_valid():
			live_nodes.append([btn, func(): return base + "\n" + tfn.call()])
		btn.pressed.connect(func(): _open(key))
		council.add_child(btn)


func _render_tray() -> void:
	_clear(tray)
	if g.over:
		tray.add_child(_lbl("Партия окончена", false))
		return
	var t := _lbl("Совет\n%d из %d" % [g.pool.size(), g.data.dice.size()], false)
	t.tooltip_text = "Новые советники приходят по сюжету и приносят свои кубики."
	t.mouse_filter = Control.MOUSE_FILTER_PASS
	t.add_theme_color_override("font_color", C_DIM)
	tray.add_child(t)
	for i in g.pool.size():
		var d: Dictionary = g.pool[i]
		var key := ""
		for k in g.place:
			if g.place[k] == i:
				key = k
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(130, 76)
		var dname: String = g.data.die_def(d["src"])["name"]
		var col: Color = C_FIRE if g.sel == i else Color("5b4c36")
		btn.add_theme_stylebox_override("normal", _box(Color("221c15") if key == "" else Color("15181b"), 8, col))
		if key != "":
			var j: Dictionary = g.job[key]
			var bname: String = g.data.building(key.split(":")[0])["name"]
			btn.text = "%s\n%s" % [bname, dname]
			live_nodes.append([btn, func(): return "%s\n%s\n%s" % [bname, _bar(j["t0"], j["t1"]), dname]])
			btn.disabled = true
		else:
			btn.text = "%s\n%s" % [g.data.symbols[d["face"]], dname]
			btn.add_theme_font_size_override("font_size", 18)
			btn.pressed.connect(func(): g.select_die(i))
		tray.add_child(btn)
	var rr := _btn("Переброс атамана" if g.day >= g.reroll_at else "Переброс через %s д." % _d(g.reroll_at - g.day), func(): g.reroll())
	rr.disabled = not g.can_reroll()
	tray.add_child(rr)


# ================= правая панель =================

func _open(key: String) -> void:
	if open != key:
		g.clear_squad()
		edit_face = {}
	open = key
	dirty = true


func _render_detail() -> void:
	_clear(detail)
	if g.over:
		_detail_over()
		return
	if open == "":
		_detail_summary()
		return
	detail.add_child(_btn("← К сводке", func(): _open("")))
	if open == "kuren":
		_detail_kuren()
	elif open == "die:ataman":
		_h("Атаман")
		_p("Твой герой. Раз в %d дня может перебросить любой свободный кубик." % g.week_len())
		_die_faces("ataman")
	elif open.begins_with("q:"):
		_detail_quest(g.data.mission(open.substr(2)))
	elif open == "mill":
		_detail_mill()
	else:
		var b := g.data.building(open)
		if not b.has("adv") and not g.built(open):
			_detail_plot(b)
		else:
			_detail_building(b)


func _detail_over() -> void:
	_h("Брод отбит. Победа." if g.won else "%d дней прошло, брод не отбит." % g.end_day())
	_p("%d зерна, %d дерева, %d железа, %d серебра. Потери: %d." % [g.r["grain"], g.r["wood"], g.r["iron"], g.r["silver"],
		g.comps.filter(func(c): return c["dead"]).size()])
	detail.add_child(_btn("Новая партия", _new_game))
	_log_view()


func _detail_summary() -> void:
	var brod := g.goal_mission()
	_h("День %d из %d" % [int(g.day), g.end_day()])
	_p("Цель: %s." % brod.get("name", ""))
	var stp := g.active_step()
	if not stp.is_empty():
		var ch := g.current_chapter()
		_h3("%s. %s" % [ch["title"], ch["sub"]], C_FIRE)
		_p("Сейчас: " + stp["n"] + ". Список заданий слева на карте.")
	var goal := {} if g.story_on else g.next_goal()
	if not goal.is_empty():
		var st: String
		if not g.jobs_of(goal["id"]).is_empty():
			st = "Строится."
		elif g.laid.get(goal["id"], false):
			st = "Заложена, поставь кубик с Трудом."
		else:
			st = "Заложи участок, потом поставь кубик с Трудом."
		var intro: String = "Первая постройка лагеря: без нивы нечем кормить людей, а вокруг всё в тумане. " if goal["id"] == "niva" else ""
		_h3("Задание: построить «%s»" % goal["name"], C_FIRE)
		_p(intro + st)
		detail.add_child(_btn("Открыть участок", func(): _open(goal["id"])))
	if g.speed == 0:
		_p("Время стоит. Нажми ▶ вверху или пробел, чтобы пошли дни. Расставлять кубики можно и на паузе.", C_FIRE)
	var fr := g.free_dice()
	_h3("1. Свободные кубики: %d из %d" % [fr, g.pool.size()])
	_p("Выбери кубик внизу и поставь на постройку. Каждое дело занимает несколько дней, потом кубик возвращается с новой гранью." if fr > 0 else "Все при деле, жди, пока кто-то освободится.")
	_h3("2. Отряды")
	var av := g.data.missions.filter(func(m): return g.mission_available(m))
	if av.is_empty():
		_p("Сейчас некуда отправить отряд.")
	else:
		var row := HFlowContainer.new()
		for m in av:
			row.add_child(_btn(m.get("loc", m["name"]), func(): _open("q:" + m["id"])))
		detail.add_child(row)
		var idle: PackedStringArray = []
		for c in g.camp():
			if g.is_free(c):
				idle.append(c["n"])
		_p("Свободны: " + (", ".join(idle) if idle.size() > 0 else "никого"))
	var need := g.camp().size()
	_p("Зерно: %d. Каждые %d дня соратники съедают %d." % [g.r["grain"], g.week_len(), need], C_DIM)
	if g.r["grain"] < need * 2:
		_p("Скоро голод, займи Ниву.", C_BAD)
	_log_view()


func _log_view() -> void:
	_h3("Летопись")
	var l := _lbl("\n".join(PackedStringArray(g.log_lines.slice(0, 40))))
	l.add_theme_color_override("font_color", C_DIM)
	l.add_theme_font_size_override("font_size", 13)
	detail.add_child(l)


func _detail_plot(b: Dictionary) -> void:
	var id: String = b["id"]
	_h(b["name"])
	_p(b["desc"])
	_p("Пока это пустой участок.")
	var need := g.data.num("build_points_needed")
	if not g.laid.get(id, false):
		_p("Заложить постройку: %s. Потом нужно %d очков стройки: любой кубик даёт %d за %d дня, кубик с Трудом даёт %d. На участок влезает два кубика." % [
			g.data.cost_text(b["cost"]), need, g.data.num("build_base"), g.duration("build"), g.data.num("build_base") * 2])
		var lay := _btn("Заложить", func(): g.lay_plot(id))
		lay.disabled = not g.can_pay(b["cost"])
		detail.add_child(lay)
		if lay.disabled:
			_p("Не хватает ресурсов.", C_BAD)
		return
	_p("Стройка: %d/%d. Любой кубик даёт %d, Труд даёт %d." % [int(g.up.get(id, 0)), need, g.data.num("build_base"), g.data.num("build_base") * 2])
	_slots(id, g.data.num("plot_slots"))


func _detail_building(b: Dictionary) -> void:
	var id: String = b["id"]
	var ac := g.act_of(id)
	var busy := g.filled(id) > 0
	var title: String = b["name"]
	if b.has("adv"):
		title = g.data.die_def(b["adv"])["name"] + ": " + title
	if g.lvl[id] > 1:
		title += " II"
	_h(title)
	_p(b["desc"])
	if b.has("acts"):
		_h3("Чем занята постройка")
		for a in b["acts"]:
			var ab := _btn("%s  ·  нужен символ %s, %d дн." % [a["n"], g.data.symbols[a["sym"]], g.duration(a["kind"])], func(): g.set_action(id, a["id"]))
			ab.toggle_mode = true
			ab.button_pressed = a["id"] == ac["id"]
			ab.disabled = busy and a["id"] != ac["id"]
			detail.add_child(ab)
		if busy:
			_p("Сменить дело можно, когда постройка освободится.", C_DIM)
	else:
		_p("Нужен символ: %s · %d дн." % [g.data.symbols[b["sym"]], g.duration(id)], C_GOLD)

	if ac["kind"] == "tr":
		var stat: String = ac["stat"]
		var cands := g.camp().filter(func(c): return not c["away"])
		if not cands.is_empty():
			var cur: String = g.train_target.get(id, "")
			if cands.filter(func(c): return c["id"] == cur).is_empty():
				cur = cands[0]["id"]
				g.train_target[id] = cur
			var opt := OptionButton.new()
			for c in cands:
				opt.add_item("%s: %s %d, учёба %d/%d" % [c["n"], g.data.stat_names[stat], c["st"][stat], int(c["tr"].get(stat, 0)), g.data.num("train_points")])
				opt.set_item_metadata(opt.item_count - 1, c["id"])
				if c["id"] == cur:
					opt.select(opt.item_count - 1)
			opt.item_selected.connect(func(i): g.train_target[id] = opt.get_item_metadata(i))
			_p("Кого учить (%s):" % g.data.stat_names[stat])
			detail.add_child(opt)
			_p("%d очков учёбы дают +1 к %s." % [g.data.num("train_points"), g.data.stat_names[stat]])
	if ac["kind"] == "up":
		var bonus: String = " и +1 %s всем соратникам" % g.data.stat_names[b["bonus"]] if b.has("bonus") else ""
		_p("Улучшение: %d/%d очков, потом %d дерева (есть %d) и %d серебра (есть %d). Уровень II даёт вторую ячейку%s." % [
			int(g.up.get(id, 0)), g.data.num("upgrade_points"), g.data.num("upgrade_wood"), g.r["wood"],
			g.data.num("upgrade_silver"), g.r["silver"], bonus])
	elif b.has("bonus") and g.lvl[id] < 2:
		_p("На уровне II постройка даст всем соратникам +1 %s." % g.data.stat_names[b["bonus"]], C_DIM)
	if id == "prep":
		var opt2 := OptionButton.new()
		for k in g.data.stats:
			opt2.add_item(g.data.stat_names[k])
			opt2.set_item_metadata(opt2.item_count - 1, k)
			if k == g.prep_stat:
				opt2.select(opt2.item_count - 1)
		opt2.item_selected.connect(func(i): _set_prep(opt2.get_item_metadata(i)))
		detail.add_child(opt2)
		_p("Готовая подготовка: +%d %s к следующему отряду." % [g.prep_bank, g.data.stat_names[g.prep_stat]])

	if not g.slot_on(b):
		_p("Пока нечего исследовать." if g.mill["st"] == "none" else "Мельница уже решена.")
	else:
		_slots(id, g.lvl[id])

	if id == "scout":
		_p("Очков дозора: %d. Тратятся в окне задания кнопкой «раскрыть»." % g.scout_pts)
	if id == "reestr":
		_p("Реестр: %d/%d." % [g.reg, g.data.num("reestr_points")])
	if id == "rite":
		_p("Исследование %d/%d." % [g.mill["p"], g.data.num("mill_points")])
	if not g.data.recipes_of(id).is_empty():
		_detail_craft(id, ac["kind"] == "craft")
	if id == "yar":
		_h3("Обмен (без кубика)")
		var flow := HFlowContainer.new()
		for i in g.data.trade.size():
			var t: Dictionary = g.data.trade[i]
			var ti: int = i
			var tb := _btn("%s → %s" % [g.data.cost_text(t["give"]), g.data.cost_text(t["get"])], func(): g.trade_deal(ti))
			tb.disabled = not g.can_pay(t["give"])
			flow.add_child(tb)
		detail.add_child(flow)
		for m in g.data.missions:
			if m.get("inb", "") == "yar":
				_h3("Купцы")
				detail.add_child(_btn(m["name"], func(): _open("q:" + m["id"])))
	if b.has("adv"):
		_die_faces(b["adv"])
	if g.sel < 0 and g.slot_on(b) and g.filled(id) < g.slot_count(id):
		var parts: PackedStringArray = []
		for i in g.pool.size():
			if not g.die_busy(i):
				var d: Dictionary = g.pool[i]
				parts.append("%s (%s) → %d" % [g.data.symbols[d["face"]], g.data.die_def(d["src"])["name"], g.preview(id, i)])
		_p("Что даст каждый свободный кубик: " + ("; ".join(parts) if parts.size() > 0 else "свободных кубиков нет") + ".", C_DIM)


## Заказы в постройке (Кузница, Слобода, Знахарня): что можно сделать и что в работе.
func _detail_craft(id: String, active: bool) -> void:
	_h3("Заказ")
	if g.orders.has(id):
		var o: Dictionary = g.orders[id]
		var rc := g.data.recipe(o["r"])
		_p("В работе: %s, %d из %d очков работы." % [rc["n"], int(o["p"]), int(rc["w"])], C_GOLD)
		if not active:
			_p("Чтобы работа шла, выбери выше «%s» и поставь кубик." % _craft_act_name(id), C_FIRE)
		detail.add_child(_btn("Отменить заказ (материалы вернутся)", func(): g.cancel_order(id)))
	else:
		_p("Заказа нет. Выбери, что делать. Материалы спишутся сразу, потом кубики дают очки работы.")
		for rc in g.data.recipes_of(id):
			var rid: String = rc["id"]
			var what: String = g.data.item_text(rc["item"]) if rc.has("item") else g.data.cost_text(rc["out"])
			var ok: bool = g.can_pay(rc["cost"])
			var ob := _btn("%s: %s · работа %d · %s" % [what, g.data.cost_text(rc["cost"]), int(rc["w"]), "хватает" if ok else "не хватает"], func(): g.order_recipe(id, rid))
			ob.alignment = HORIZONTAL_ALIGNMENT_LEFT
			ob.disabled = not ok
			detail.add_child(ob)
	var names: PackedStringArray = []
	for s in g.stash:
		names.append(g.data.items[s]["n"])
	_p("Снаряжение на складе: %s. Надеть можно в Курене." % (", ".join(names) if names.size() > 0 else "пусто"), C_DIM)


func _craft_act_name(id: String) -> String:
	for a in g.data.building(id).get("acts", []):
		if a["kind"] == "craft":
			return a["n"]
	return ""


func _slots(id: String, n: int) -> void:
	var row := HBoxContainer.new()
	for i in n:
		var k := "%s:%d" % [id, i]
		var cell := Button.new()
		cell.custom_minimum_size = Vector2(140, 70)
		if g.place.has(k):
			var j: Dictionary = g.job[k]
			var face: String = g.data.symbols[g.pool[j["di"]]["face"]]
			cell.add_theme_stylebox_override("normal", _box(Color("221c15"), 6, C_GOLD))
			live_nodes.append([cell, func(): return "%s → %d\n%s\nотменить" % [face, j["v"], _bar(j["t0"], j["t1"])]])
			cell.tooltip_text = "Отменить без награды"
			if int(g.r.get("horilka", 0)) > 0:
				var rk: String = k
				var rb := _btn("Горилка:\nзакончить сразу", func(): g.rush(rk))
				rb.tooltip_text = "Тратит 1 горилку, дело заканчивается сейчас."
				row.add_child(cell)
				cell.pressed.connect(func(): g.cell_click(k))
				row.add_child(rb)
				continue
		elif g.sel >= 0:
			cell.text = "поставить\n+%d" % g.preview(id, g.sel)
			cell.add_theme_stylebox_override("normal", _box(Color("221c15"), 6, C_FIRE))
		else:
			cell.text = "пусто\nвыбери кубик"
		cell.pressed.connect(func(): g.cell_click(k))
		row.add_child(cell)
	detail.add_child(row)


func _die_faces(did: String) -> void:
	_h3("Грани кубика: " + g.data.die_def(did)["name"])
	var row := HBoxContainer.new()
	var f: Array = g.faces[did]
	for i in f.size():
		var fb := Button.new()
		fb.text = g.data.symbols[f[i]]
		fb.toggle_mode = true
		fb.button_pressed = edit_face.get("d", "") == did and edit_face.get("i", -1) == i
		fb.pressed.connect(func(): _toggle_face(did, i))
		row.add_child(fb)
	detail.add_child(row)
	var cost := g.carve_cost(did)
	if edit_face.get("d", "") == did:
		var idx: int = edit_face["i"]
		_p("Заменить грань «%s» на:" % g.data.symbols[f[idx]])
		var flow := HFlowContainer.new()
		for sym in g.data.symbols:
			if sym == f[idx]:
				continue
			var sb := _btn(g.data.symbols[sym], func(): _carve(did, idx, sym))
			sb.disabled = g.r["silver"] < cost
			flow.add_child(sb)
		detail.add_child(flow)
		_p("Резьба стоит %d серебра, каждая следующая на этом кубике дороже на %d." % [cost, g.data.num("carve_step")], C_DIM)
	else:
		_p("Нажми на грань, чтобы перерезать её. Сейчас резьба стоит %d серебра." % cost, C_DIM)


func _detail_mill() -> void:
	_h(str(g.mill_text("title")))
	_p(str(g.mill_text("txt")))
	if g.mill["st"] == "new":
		if g.mill["p"] >= g.data.num("mill_points"):
			_p("Характерник разобрался, что это. Решай:")
			detail.add_child(_btn("Пользоваться: +%d зерна каждые %d дня, но иногда кто-то тоскует" % [int(g.data.bal("mill", "use_grain")), g.week_len()], func(): g.mill_choice("use")))
			var hb := _btn("Освятить за %d серебра: +%d зерна каждые %d дня" % [g.data.num("mill_holy_silver"), int(g.data.bal("mill", "holy_grain")), g.week_len()], func(): g.mill_choice("holy"))
			hb.disabled = g.r["silver"] < g.data.num("mill_holy_silver")
			detail.add_child(hb)
			detail.add_child(_btn("Сжечь: сразу +%d дерева" % int(g.data.bal("mill", "burn_wood")), func(): g.mill_choice("burn")))
		else:
			_p("Исследование %d/%d. Поставь кубик на Обряд Характерника." % [g.mill["p"], g.data.num("mill_points")])
	else:
		_p("Решение принято: " + str(g.mill_text("state").get(g.mill["st"], "")) + ".")


func _detail_quest(m: Dictionary) -> void:
	if not g.mission_open(m):
		_h("Туман")
		_p("Сюда пока не пройти. Туман рассеется, когда история пойдёт дальше.")
		return
	_h(m["name"])
	_p(m["txt"])
	var req_parts: PackedStringArray = []
	for k in m["req"]:
		req_parts.append("%s %d" % [g.data.stat_names[k], int(m["req"][k])])
	_p("Требования: " + ", ".join(req_parts), C_GOLD)
	for k in m["hid"]:
		if g.ms[m["id"]]["rev"].get(k, false):
			_p("Раскрыто: %s %d" % [g.data.stat_names[k], int(m["hid"][k])], C_GOLD)
		else:
			var row := HBoxContainer.new()
			row.add_child(_lbl("Скрытое требование", false))
			if g.scout_pts >= g.data.num("scout_reveal_cost"):
				var kk: String = k
				row.add_child(_btn("раскрыть (%d очка дозора)" % g.data.num("scout_reveal_cost"), func(): g.reveal(m["id"], kk)))
			detail.add_child(row)
	_p("Награда: %s · в пути %d д. · до %d чел." % [g.data.reward_text(m), g.mission_dur(m), int(m["slots"])])
	if m.get("repeat", 0) > 0:
		_p("Поручение: после выполнения вернётся через %d д." % int(m["repeat"]), C_DIM)
		if g.mission_cooldown(m) > 0.0:
			_p("Сейчас отдыхает, снова через %s д." % _d(g.mission_cooldown(m)), C_DIM)
	if g.has_hidden(m) and g.scout_pts < g.data.num("scout_reveal_cost"):
		_p("Скрытое требование раскроет Дозорная вышка: %d очка дозора за одно." % g.data.num("scout_reveal_cost"), C_DIM)
	if g.ms[m["id"]]["done"]:
		_p("Задание выполнено.", C_OK)
		return
	var e := g.expedition_for(m["id"])
	if not e.is_empty():
		var names: PackedStringArray = []
		for id in e["ids"]:
			names.append(g.comp(id)["n"])
		var l := _lbl("")
		live_nodes.append([l, func(): return "Отряд в пути: %s. %s" % [", ".join(names), _bar(e["t0"], e["t1"])]])
		detail.add_child(l)
		return
	if not g.mission_available(m):
		_p("Задание пока недоступно.", C_DIM)
		return
	var slots := int(m["slots"])
	var kr := g.known_req(m)
	_h3("Кого отправить (до %d)" % slots)
	var grid := GridContainer.new()
	grid.columns = 2
	for c in g.camp():
		var cid: String = c["id"]
		var picked: bool = g.squad.has(cid)
		var e2 := g.effective(c)
		var info: String
		if c["inj_until"] > g.day:
			info = "ранение"
		elif c["away"]:
			info = "в пути"
		else:
			var parts: PackedStringArray = []
			for k in kr:
				parts.append("%s %d" % [g.data.stat_names[k], e2[k]])
			info = " · ".join(parts)
		var cb := _btn(("✓ " if picked else "") + c["n"] + "\n" + info, func(): g.toggle_squad(cid, slots))
		cb.toggle_mode = true
		cb.button_pressed = picked
		cb.disabled = not g.is_free(c) or (not picked and g.squad.size() >= slots)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cb.custom_minimum_size = Vector2(200, 0)
		grid.add_child(cb)
	detail.add_child(grid)
	var sum := g.squad_sum(g.squad, true)
	_h3("Хватает ли отряда")
	for k in kr:
		var ok: bool = sum[k] >= int(kr[k])
		_p("%s: %d из %d, %s" % [g.data.stat_names[k], sum[k], int(kr[k]), "хватает" if ok else "не хватает %d" % (int(kr[k]) - sum[k])], C_OK if ok else C_BAD)
	if g.prep_bank > 0:
		_p("С учётом подготовки Сотника: +%d %s." % [g.prep_bank, g.data.stat_names[g.prep_stat]], C_DIM)
	var p := GameState.chance(kr, sum, g.formula)
	var big := _lbl("Шанс успеха: " + ("%d%%" % roundi(p * 100.0) if not g.squad.is_empty() else "—"), false)
	big.add_theme_font_size_override("font_size", 24)
	big.add_theme_color_override("font_color", C_FIRE)
	detail.add_child(big)
	if g.has_hidden(m):
		_p("Есть скрытое требование, реальный шанс может быть ниже.", C_DIM)
	var go := _btn("Отправить отряд", func(): g.launch(m["id"]))
	go.disabled = g.squad.is_empty()
	detail.add_child(go)


func _detail_kuren() -> void:
	_h("Курень")
	_p("Здесь живут соратники, тут их вербуют и снаряжают. Учат их в постройках: Муштра на Плацу, выживание на Делянке, торговля на Ярмарке, грамота в Знахарне, пластунское дело на Дозорной вышке. Снаряжение делают в Кузнице, Слободе и Знахарне.")
	for c in g.comps:
		if not c["joined"]:
			continue
		var cid: String = c["id"]
		var state: String
		if c["dead"]:
			state = "нет в живых"
		elif c["inj_until"] > g.day:
			state = "ранение, ещё %s д." % _d(c["inj_until"] - g.day)
		elif c["away"]:
			state = "в пути"
		else:
			state = "в курене"
		_h3("%s, %s · %s · походов %d" % [c["n"], c["role"], state, int(g.trips.get(cid, 0))], C_DIM if c["dead"] else C_TEXT)
		var e := g.effective(c)
		var parts: PackedStringArray = []
		for k in g.data.stats:
			parts.append("%s %d" % [g.data.stat_names[k], e[k]])
		_p(" · ".join(parts))
		if c["dead"]:
			continue
		_p("Опыт %d/%d" % [c["xp"], g.xp_per_point()], C_DIM)
		if c["pts"] > 0:
			var flow := HFlowContainer.new()
			flow.add_child(_lbl("Поднять:", false))
			for k in g.data.stats:
				var kk: String = k
				flow.add_child(_btn(g.data.stat_names[k], func(): g.raise_stat(cid, kk)))
			detail.add_child(flow)
		if c["inj_until"] > g.day and int(g.r.get("potion", 0)) > 0:
			detail.add_child(_btn("Дать снадобье (есть %d)" % int(g.r["potion"]), func(): g.heal(cid)))
		var grid := GridContainer.new()
		grid.columns = 2
		for slot in g.data.slots:
			var sl: String = slot
			grid.add_child(_lbl(g.data.slots[slot] + ":", false))
			var opt := OptionButton.new()
			opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			opt.add_item("нет")
			opt.set_item_metadata(0, "")
			var cur: String = c["gear"].get(slot, "")
			var choices: Array = []
			if cur != "":
				choices.append(cur)
			for it_id in g.stash:
				if not choices.has(it_id) and g.data.items[it_id].get("slot", "") == slot:
					choices.append(it_id)
			for it_id in choices:
				opt.add_item(g.data.item_text(it_id))
				opt.set_item_metadata(opt.item_count - 1, it_id)
				if it_id == cur:
					opt.select(opt.item_count - 1)
			opt.disabled = choices.is_empty()
			opt.item_selected.connect(func(i): g.equip(cid, sl, opt.get_item_metadata(i)))
			grid.add_child(opt)
		detail.add_child(grid)
	_h3("Вербовка")
	var vet := g.comp(g.data.hire["id"])
	if vet["joined"]:
		_p("%s уже в курене." % vet["n"], C_DIM)
	else:
		var price := int(g.data.hire["silver"])
		var hb := _btn("Нанять: %s, %s, за %d серебра" % [vet["n"], vet["role"], price], func(): g.hire_veteran())
		hb.disabled = g.r["silver"] < price
		detail.add_child(hb)


# ================= мелкие помощники =================

func _mark_dirty() -> void:
	dirty = true


func _set_formula(f: String) -> void:
	g.formula = f
	dirty = true


func _set_prep(stat: String) -> void:
	g.prep_stat = stat
	dirty = true


func _new_game() -> void:
	open = ""
	_reports = []
	intro_idx = -1
	scene_step = ""
	naming = false
	pick_portrait = ""
	pick_name = ""
	g.reset()


func _toggle_face(did: String, i: int) -> void:
	if edit_face.get("d", "") == did and edit_face.get("i", -1) == i:
		edit_face = {}
	else:
		edit_face = {"d": did, "i": i}
	dirty = true


func _carve(did: String, idx: int, sym: String) -> void:
	if g.carve_face(did, idx, sym):
		edit_face = {}

func _bar(t0: float, t1: float) -> String:
	var k := clampf((g.day - t0) / maxf(t1 - t0, 0.001), 0.0, 1.0)
	var n := int(round(k * 10.0))
	return "▰".repeat(n) + "▱".repeat(10 - n) + " " + _d(t1 - g.day) + " д."


func _d(x: float) -> String:
	return ("%.1f" % maxf(0.0, x)).replace(".", ",")


func _clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


func _lbl(t: String, wrap := true) -> Label:
	var l := Label.new()
	l.text = t
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.pressed.connect(cb)
	return b


func _h(t: String) -> void:
	var l := _lbl(t)
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", C_GOLD)
	detail.add_child(l)


func _h3(t: String, col := C_TEXT) -> void:
	var l := _lbl(t)
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", col)
	detail.add_child(l)


func _p(t: String, col := C_TEXT) -> void:
	var l := _lbl(t)
	l.add_theme_color_override("font_color", col)
	detail.add_child(l)


func _margin(c: Control, px: int) -> void:
	c.offset_left = px
	c.offset_top = px
	c.offset_right = -px
	c.offset_bottom = -px


func _box(bg: Color, radius: int, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(8)
	if border.a > 0.0:
		s.set_border_width_all(2)
		s.border_color = border
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	t.set_color("font_color", "Label", C_TEXT)
	t.set_color("font_color", "Button", C_TEXT)
	t.set_color("font_disabled_color", "Button", Color("5d5a52"))
	t.set_stylebox("normal", "Button", _box(Color("221c15"), 6, Color("5b4c36")))
	t.set_stylebox("hover", "Button", _box(Color("2c241b"), 6, C_GOLD))
	t.set_stylebox("pressed", "Button", _box(Color("3a2a1a"), 6, C_FIRE))
	t.set_stylebox("disabled", "Button", _box(Color("15181b"), 6, Color("2a2e31")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	return t


# ================= пролог: глава, подсказка, окна =================

func _modal_open() -> bool:
	return not g.created or intro_idx >= 0 or scene_step != "" or naming or g.pending_background


func _render_story_layer() -> void:
	_clear(map_layer)
	_clear(hint_holder)
	var ali: String = g.data.story.get("alignment", {}).get("vera", "Вера")
	var als: String = g.data.story.get("alignment", {}).get("starina", "Старина")
	var who := g.ataman_name
	if g.camp_name != "":
		who += " · " + g.camp_name
	who_label.text = "%s   %s %d · %s %d" % [who, ali, g.align["vera"], als, g.align["starina"]]
	var tip := _lbl("Карту можно двигать: зажми кнопку мыши и тяни, или WASD", false)
	tip.add_theme_color_override("font_color", Color(C_DIM, 0.7))
	tip.add_theme_font_size_override("font_size", 12)
	tip.anchor_left = 1.0
	tip.anchor_right = 1.0
	tip.anchor_top = 1.0
	tip.anchor_bottom = 1.0
	tip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tip.offset_left = -8
	tip.offset_right = -8
	tip.offset_top = -4
	tip.offset_bottom = -4
	map_layer.add_child(tip)
	_render_trips()
	var ch := g.current_chapter()
	if ch.is_empty():
		return
	# Книга главы слева вверху. Её можно свернуть, чтобы не закрывала карту.
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color(0.06, 0.07, 0.08, 0.93), 8, Color("5b4c36")))
	panel.position = Vector2(10, 10)
	panel.custom_minimum_size = Vector2(300, 0)
	map_layer.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	var pr := g.chapter_progress()
	var head := HBoxContainer.new()
	box.add_child(head)
	var t := _lbl("%s · %d/%d" % [ch["title"], pr.x, pr.y], false)
	t.add_theme_color_override("font_color", C_GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var fold := _btn("▸" if book_folded else "▾", func(): _fold_book())
	fold.tooltip_text = "Развернуть список заданий" if book_folded else "Свернуть список заданий"
	head.add_child(fold)
	var act := g.active_step()
	if book_folded:
		panel.custom_minimum_size = Vector2(220, 0)
		if not act.is_empty():
			var al := _lbl("➜ " + act["n"], false)
			al.add_theme_color_override("font_color", C_FIRE)
			box.add_child(al)
		return
	var sub := _lbl(ch["sub"], false)
	sub.add_theme_color_override("font_color", C_DIM)
	box.add_child(sub)
	for st in ch["steps"]:
		var done := g.step_done(st)
		var row := HBoxContainer.new()
		var is_act: bool = st["id"] == act.get("id", "")
		var l := _lbl(("✓ " if done else ("➜ " if is_act else "· ")) + st["n"], false)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_color_override("font_color", C_DIM if done else (C_FIRE if is_act else C_TEXT))
		row.add_child(l)
		if not done:
			var b := _step_button(st)
			if b != null:
				row.add_child(b)
		box.add_child(row)
		var pfn := _step_progress(st)
		if not done and pfn.is_valid():
			var pl := _lbl("", false)
			pl.add_theme_color_override("font_color", C_GOLD)
			live_nodes.append([pl, func(): return "    " + pfn.call()])
			box.add_child(pl)
	# Подсказка советника внизу карты.
	if act.has("hint"):
		var hint: Dictionary = act["hint"]
		var hp := PanelContainer.new()
		hp.add_theme_stylebox_override("panel", _box(Color(0.06, 0.07, 0.08, 0.95), 8, C_FIRE))
		hint_holder.add_child(hp)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		hp.add_child(hb)
		hb.add_child(_portrait(str(hint["who"]).substr(0, 1), Color("5b4c36"), 44, _who_id(str(hint["who"]))))
		var hl := _lbl("%s: «%s»" % [hint["who"], hint["t"]])
		hb.add_child(hl)
		var b2 := _step_button(act)
		if b2 != null:
			hb.add_child(b2)


## Строка прогресса шага прямо в книге главы: отряд в пути или стройка.
func _step_progress(st: Dictionary) -> Callable:
	match st["type"]:
		"mission":
			var e := g.expedition_for(st["mission"])
			if not e.is_empty():
				return func(): return "отряд в пути " + _bar(e["t0"], e["t1"])
		"build":
			var js := g.jobs_of(st["building"])
			if not js.is_empty():
				var j: Dictionary = js[0]
				return func(): return "строится " + _bar(j["t0"], j["t1"])
		"craft":
			var rc := g.data.recipe(st["recipe"])
			var o: Dictionary = g.orders.get(rc.get("b", ""), {})
			if not o.is_empty() and o["r"] == rc["id"]:
				return func(): return "заказ: %d из %d очков" % [int(o["p"]), int(rc["w"])]
		"upgrade":
			var ub: String = st["building"]
			if int(g.up.get(ub, 0)) > 0:
				return func(): return "улучшение: %d из %d" % [int(g.up.get(ub, 0)), g.data.num("upgrade_points")]
	return Callable()


func _fold_book() -> void:
	book_folded = not book_folded
	dirty = true


## Отряды в пути: справа вверху карты, всегда на виду.
func _render_trips() -> void:
	if g.expeditions.is_empty():
		return
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color(0.06, 0.07, 0.08, 0.93), 8, C_GOLD))
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = -10
	panel.offset_right = -10
	panel.offset_top = 10
	panel.custom_minimum_size = Vector2(280, 0)
	map_layer.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	var t := _lbl("Отряды в пути", false)
	t.add_theme_color_override("font_color", C_GOLD)
	box.add_child(t)
	for e in g.expeditions:
		var m := g.data.mission(e["m"])
		var names: PackedStringArray = []
		for id in e["ids"]:
			names.append(g.comp(id)["n"])
		var mid: String = e["m"]
		var base: String = "%s\n%s · шанс %d%%" % [m["name"], ", ".join(names), roundi(e["p"] * 100.0)]
		var b := _btn(base, func(): _open("q:" + mid))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		live_nodes.append([b, func(): return base + "\n" + _bar(e["t0"], e["t1"])])
		box.add_child(b)


func _step_button(st: Dictionary) -> Button:
	match st["type"]:
		"scene":
			var sid: String = st["id"]
			return _btn("Начать", func(): _open_scene(sid))
		"mission":
			var mid: String = st["mission"]
			if g.data.mission(mid).get("story", false) or g.mission_available(g.data.mission(mid)) or not g.expedition_for(mid).is_empty():
				return _btn("Открыть", func(): _open("q:" + mid))
		"build":
			var bid: String = st["building"]
			if g.shown(g.data.building(bid)):
				return _btn("Участок", func(): _open(bid))
		"name_camp":
			return _btn("Назвать", func(): _open_naming())
		"craft":
			var cb: String = g.data.recipe(st["recipe"]).get("b", "")
			if g.built(cb):
				return _btn("Открыть", func(): _open(cb))
		"upgrade":
			var ub: String = st["building"]
			if g.built(ub):
				return _btn("Открыть", func(): _open(ub))
	return null


func _open_scene(sid: String) -> void:
	scene_step = sid
	dirty = true


func _open_naming() -> void:
	naming = true
	dirty = true


func _render_overlay() -> void:
	_clear(overlay)
	if not _modal_open():
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 0)
	panel.add_theme_stylebox_override("panel", _box(Color("171d22"), 10, Color("5b4c36")))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	if not g.created:
		_modal_create(box)
	elif intro_idx >= 0:
		_modal_intro(box)
	elif g.pending_background:
		_modal_background(box)
	elif naming:
		_modal_naming(box)
	elif scene_step != "":
		_modal_scene(box)


func _mh(box: VBoxContainer, t: String) -> void:
	var l := _lbl(t)
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", C_GOLD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)


func _modal_create(box: VBoxContainer) -> void:
	_mh(box, "Кто поведёт отряд?")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var ports: Array = g.data.story.get("portraits", [])
	if pick_portrait == "" and not ports.is_empty():
		pick_portrait = ports[0]["id"]
	var chosen := {}
	for pt in ports:
		var pid: String = pt["id"]
		if pid == pick_portrait:
			chosen = pt
		var b := Button.new()
		b.custom_minimum_size = Vector2(96, 96)
		b.text = pt["letter"]
		b.add_theme_font_size_override("font_size", 40)
		var ptex := _art("portraits/" + pid)
		if ptex != null:
			b.text = ""
			b.icon = ptex
			b.expand_icon = true
			b.custom_minimum_size = Vector2(110, 146)
		var col := Color(pt["color"])
		b.add_theme_stylebox_override("normal", _box(col.darkened(0.4), 48, C_GOLD if pid == pick_portrait else col))
		b.add_theme_stylebox_override("hover", _box(col.darkened(0.2), 48, C_GOLD))
		b.pressed.connect(func(): _pick_portrait(pid))
		row.add_child(b)
	if not chosen.is_empty():
		var d := _lbl(chosen["title"])
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		d.add_theme_color_override("font_color", C_DIM)
		box.add_child(d)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Имя атамана, например: Богдан Сирко"
	name_edit.max_length = 32
	name_edit.custom_minimum_size = Vector2(400, 0)
	name_edit.text = pick_name
	name_edit.text_changed.connect(_set_pick_name)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nrow := HBoxContainer.new()
	nrow.add_child(name_edit)
	nrow.add_child(_btn("Бросить кубик", func(): _roll_ataman(name_edit)))
	box.add_child(nrow)
	var go := _btn("Выйти в поле", func(): _create(name_edit.text))
	box.add_child(go)
	var skip := _btn("Пропустить пролог (сразу к главе 1)", func(): _skip_prologue())
	skip.add_theme_color_override("font_color", C_DIM)
	box.add_child(skip)


func _roll_ataman(e: LineEdit) -> void:
	e.text = g.roll_ataman_name()
	pick_name = e.text


func _set_pick_name(t: String) -> void:
	pick_name = t


func _pick_portrait(pid: String) -> void:
	pick_portrait = pid
	dirty = true


func _create(n: String) -> void:
	g.create_ataman(n, pick_portrait)
	intro_idx = 0
	dirty = true


func _skip_prologue() -> void:
	g.reset(false)
	intro_idx = -1
	dirty = true


func _modal_intro(box: VBoxContainer) -> void:
	var lines: Array = g.data.story.get("intro", [])
	if intro_idx >= lines.size():
		intro_idx = -1
		dirty = true
		return
	_mh(box, "Дикое поле")
	var l := _lbl(lines[intro_idx])
	l.add_theme_font_size_override("font_size", 19)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(640, 0)
	box.add_child(l)
	var last := intro_idx == lines.size() - 1
	box.add_child(_btn("Войти в Дикое поле" if last else "Дальше", func(): _intro_next()))


func _intro_next() -> void:
	var lines: Array = g.data.story.get("intro", [])
	intro_idx += 1
	if intro_idx >= lines.size():
		intro_idx = -1
		var st := g.active_step()
		if not st.is_empty() and st["type"] == "scene":
			scene_step = st["id"]
	dirty = true


func _modal_scene(box: VBoxContainer) -> void:
	var st := {}
	for x in g.current_chapter().get("steps", []):
		if x["id"] == scene_step:
			st = x
	if st.is_empty() or g.step_done(st):
		scene_step = ""
		dirty = true
		return
	var sc := g.scene_def(st["scene"])
	var pic := _art("scenes/" + str(st["scene"]))
	if pic != null:
		var tr := TextureRect.new()
		tr.texture = pic
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.custom_minimum_size = Vector2(720, 300)
		box.add_child(tr)
	_mh(box, sc["title"])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	var pv := VBoxContainer.new()
	pv.add_child(_portrait(sc.get("letter", "?"), Color("5b4c36"), 96, _who_id(str(sc.get("who", "")))))
	var wl := _lbl("%s\n%s" % [sc.get("who", ""), sc.get("who_role", "")], false)
	wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wl.add_theme_color_override("font_color", C_GOLD)
	pv.add_child(wl)
	row.add_child(pv)
	var txt := _lbl(sc["txt"])
	txt.custom_minimum_size = Vector2(560, 0)
	txt.add_theme_font_size_override("font_size", 17)
	row.add_child(txt)
	var choices: Array = sc["choices"]
	for i in choices.size():
		var ch: Dictionary = choices[i]
		var b := _btn(ch["t"] + _fx_text(ch["fx"]), func(): _choose(i))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		box.add_child(b)
	if g.align["vera"] == 0 and g.align["starina"] == 0:
		var h := _lbl(g.data.story.get("alignment", {}).get("hint", ""))
		h.add_theme_color_override("font_color", C_DIM)
		box.add_child(h)


func _fx_text(fx: Dictionary) -> String:
	var parts: PackedStringArray = []
	if fx.has("vera"):
		parts.append("+%d %s" % [int(fx["vera"]), g.data.story["alignment"]["vera"]])
	if fx.has("starina"):
		parts.append("+%d %s" % [int(fx["starina"]), g.data.story["alignment"]["starina"]])
	for k in g.data.res_ids:
		if fx.has(k):
			parts.append("+%d %s" % [int(fx[k]), g.data.res_names[k]])
	return "" if parts.is_empty() else "    [" + ", ".join(parts) + "]"


func _choose(i: int) -> void:
	g.play_scene(scene_step, i)
	scene_step = ""
	dirty = true


func _modal_naming(box: VBoxContainer) -> void:
	_mh(box, "Как назовём урочище?")
	var d := _lbl("Под этим именем лагерь впишут в реестр Сечи.")
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(d)
	var row := HBoxContainer.new()
	box.add_child(row)
	var e := LineEdit.new()
	e.placeholder_text = "Например: Вовчий Яр"
	e.max_length = 32
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(e)
	var dice := _btn("Бросить кубик", func(): _roll_camp(e))
	dice.tooltip_text = "Не можешь придумать? Пусть решит кубик."
	row.add_child(dice)
	box.add_child(_btn("Записать", func(): _name_camp(e.text)))
	box.add_child(_btn("Позже", func(): _close_naming()))


func _roll_camp(e: LineEdit) -> void:
	e.text = g.roll_camp_name()


func _name_camp(n: String) -> void:
	if n.strip_edges() == "":
		return
	g.set_camp_name(n)
	naming = false
	dirty = true


func _close_naming() -> void:
	naming = false
	dirty = true


func _modal_background(box: VBoxContainer) -> void:
	_mh(box, "Кем ты был до поля?")
	var d := _lbl(g.data.story.get("background_hint", ""))
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.add_theme_color_override("font_color", C_DIM)
	box.add_child(d)
	for bg in g.data.story.get("backgrounds", []):
		var bid: String = bg["id"]
		var b := _btn("%s: %s  [грань «%s»]" % [bg["n"], bg["txt"], g.data.symbols[bg["face"]]], func(): g.choose_background(bid))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		box.add_child(b)


func _portrait(letter: String, col: Color, size: int, art_id := "") -> Control:
	var tex := _portrait_art(art_id)
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.custom_minimum_size = Vector2(size, int(size * 1.33))
		return tr
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(size, size)
	p.add_theme_stylebox_override("panel", _box(col.darkened(0.3), int(size / 2.0), C_GOLD))
	var l := _lbl(letter, false)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", int(size * 0.45))
	l.add_theme_color_override("font_color", C_GOLD)
	p.add_child(l)
	return p


# ================= картинки из папки art/ =================
# Если картинки нет, показывается обычная табличка. Имена файлов описаны в art/README.md.

var _art_cache := {}

func _art(path: String) -> Texture2D:
	if _art_cache.has(path):
		return _art_cache[path]
	var tex: Texture2D = null
	for ext in [".png", ".jpg", ".webp"]:
		var full: String = "res://art/" + path + ext
		if ResourceLoader.exists(full):
			tex = load(full)
			break
	_art_cache[path] = tex
	return tex


## id портрета по имени того, кто говорит: советник или соратник.
func _who_id(who: String) -> String:
	for d in g.data.dice:
		if d["name"] == who:
			return "ataman_" + g.portrait if d["id"] == "ataman" else d["id"]
	for c in g.comps:
		if c["n"] == who:
			return c["id"]
	return ""


func _portrait_art(id: String) -> Texture2D:
	if id.begins_with("ataman_"):
		return _art("portraits/" + id.substr(7))
	return _art("portraits/" + id) if id != "" else null
