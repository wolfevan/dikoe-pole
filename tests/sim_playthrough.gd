extends SceneTree
## Бот проходит всю партию через GameState и печатает, на какой день началась каждая глава.
## Нужен для проверки темпа и баланса, это не тест.
## Запуск: godot --headless --path . --script res://tests/sim_playthrough.gd

var g: GameState
var chapter_days := {}


func _init() -> void:
	for seed_value in [1, 2, 3]:
		run(seed_value)
	quit(0)


func run(seed_value: int) -> void:
	g = GameState.new(GameData.load_default(), seed_value)
	g.create_ataman("Бот", "p1")
	chapter_days = {}
	var last_ch := -1
	var guard := 0
	while not g.over and guard < 20000:
		guard += 1
		if g.chapter != last_ch:
			last_ch = g.chapter
			var ch := g.current_chapter()
			chapter_days[ch.get("id", "конец")] = int(g.day)
		think()
		g.advance(0.25)
	var parts: PackedStringArray = []
	for k in chapter_days:
		parts.append("%s: д.%d" % [k, chapter_days[k]])
	print("seed %d · %s · итог: день %d, %s, люди %d, ресурсы %s" % [seed_value, ", ".join(parts), int(g.day),
		"ПОБЕДА" if g.won else "без победы", g.camp().size(), str(g.r)])


func think() -> void:
	if g.pending_background:
		g.choose_background("sech")
	var st := g.active_step()
	if not st.is_empty():
		match st["type"]:
			"scene":
				g.play_scene(st["id"], 0)
			"name_camp":
				g.set_camp_name(g.roll_camp_name())
			"build":
				var b := g.data.building(st["building"])
				if g.shown(b) and not g.laid.get(b["id"], false):
					_get(b["cost"])
					g.lay_plot(b["id"])
			"craft":
				var rc := g.data.recipe(st["recipe"])
				if g.built(rc["b"]) and not g.orders.has(rc["b"]):
					_prepare(rc)
			"upgrade":
				g.set_action(st["building"], "up")
	_feed_dice(st)
	_gear()
	_missions(st)


## Не хватает материалов: сначала стали из Кузницы, остальное купить на Ярмарке.
func _prepare(rc: Dictionary) -> void:
	if int(rc["cost"].get("steel", 0)) > g.r["steel"] and rc["id"] != "steel" and g.built("kuz") and not g.orders.has("kuz"):
		_get({"iron": 2, "wood": 1})
		g.order_recipe("kuz", "steel")
		return
	_get(rc["cost"])
	g.order_recipe(rc["b"], rc["id"])


func _get(cost: Dictionary) -> void:
	for k in cost:
		var guard := 0
		while g.r.get(k, 0) < int(cost[k]) and guard < 20:
			guard += 1
			var done := false
			for i in g.data.trade.size():
				var t: Dictionary = g.data.trade[i]
				if t["get"].has(k) and not t["give"].has(k) and g.trade_deal(i):
					done = true
					break
			if not done:
				break


## Кубики: на шаг главы, потом на еду, дерево, серебро, кожу и травы.
func _feed_dice(st: Dictionary) -> void:
	var want: Array = []
	if not st.is_empty():
		match st["type"]:
			"build", "upgrade":
				want.append(st["building"])
			"craft":
				want.append(g.data.recipe(st["recipe"])["b"])
	if g.r["grain"] < g.camp().size() * 3:
		want.push_front("niva")
	for id in ["kuz", "sloboda", "znahar"]:
		if g.orders.has(id):
			var a := _act(id, "craft")
			if a != "" and g.filled(id) == 0:
				g.set_action(id, a)
			want.append(id)
	want += ["del", "yar", "niva", "plac", "reestr", "prep", "sloboda", "znahar"]
	for i in g.pool.size():
		if g.die_busy(i):
			continue
		for bid in want:
			var b := g.data.building(bid)
			if b.is_empty() or not g.shown(b) or not g.has_free_slot(b):
				continue
			if bid in ["sloboda", "znahar"] and not g.orders.has(bid) and g.filled(bid) == 0:
				g.set_action(bid, "p")
			if bid == "plac" and g.filled(bid) == 0 and g.act_of(bid)["kind"] != "up":
				var cand := g.camp().filter(func(c): return not c["away"])
				if not cand.is_empty():
					g.train_target["plac"] = cand[0]["id"]
			g.select_die(i)
			g.cell_click(g.first_free_slot(bid))
			break


func _act(bid: String, kind: String) -> String:
	for a in g.data.building(bid).get("acts", []):
		if a["kind"] == kind:
			return a["id"]
	return ""


## Надеть всё со склада тому, у кого ячейка пуста.
func _gear() -> void:
	for it_id in g.stash.duplicate():
		var slot: String = g.data.items[it_id]["slot"]
		for c in g.camp():
			if c["gear"].get(slot, "") == "":
				g.equip(c["id"], slot, it_id)
				break
	for c in g.camp():
		if c["inj_until"] > g.day and g.r.get("potion", 0) > 0:
			g.heal(c["id"])


## Отряды: сначала задание главы, потом поручения. Берём самых сильных по нужным статам.
func _missions(st: Dictionary) -> void:
	var order: Array = []
	if not st.is_empty() and st["type"] == "mission":
		order.append(g.data.mission(st["mission"]))
	for m in g.data.missions:
		if m.get("repeat", 0) > 0:
			order.append(m)
	for m in order:
		if not g.mission_available(m):
			continue
		var req := g.full_req(m)
		var free := g.camp().filter(func(c): return g.is_free(c))
		free.sort_custom(func(a, b): return _score(a, req) > _score(b, req))
		g.clear_squad()
		for c in free.slice(0, int(m["slots"])):
			g.toggle_squad(c["id"], int(m["slots"]))
		if g.squad.is_empty():
			continue
		var p := GameState.chance(req, g.squad_sum(g.squad, true), g.formula)
		if p >= 0.6 or (m.get("story", false) and p >= 0.3):
			g.launch(m["id"])
		else:
			g.clear_squad()


func _score(c: Dictionary, req: Dictionary) -> int:
	var e := g.effective(c)
	var s := 0
	for k in req:
		s += e[k]
	return s
