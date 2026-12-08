extends SceneTree
## Автотесты логики без интерфейса.
## Запуск из папки проекта:  godot --headless --script res://tests/run_tests.gd

var failures := 0
var passed := 0


func _init() -> void:
	for t in ["test_start", "test_preview", "test_build_niva", "test_chance", "test_upkeep_and_hunger",
			"test_expedition_runs", "test_full_game_no_crash", "test_prologue", "test_advisors_story",
			"test_name_rolls", "test_data_links", "test_crafting", "test_equip_and_heal", "test_trade_and_rush",
			"test_repeat_mission", "test_chapter_gating", "test_win_ends_game"]:
		call(t)
	print("Тесты: %d прошло, %d упало" % [passed, failures])
	quit(1 if failures > 0 else 0)


func check(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failures += 1
		printerr("ПРОВАЛ: " + what)


func new_game() -> GameState:
	var g := GameState.new(GameData.load_default(), 42)
	g.reset(false)
	return g


func test_start() -> void:
	var g := new_game()
	check(g.r["grain"] == 20 and g.r["wood"] == 6, "стартовые ресурсы")
	check(g.pool.size() == 4, "без пролога все четыре кубика")
	check(g.pool[3]["src"] == "harak", "порядок кубиков как в dice.json")
	check(g.camp().size() == 4, "четыре соратника в лагере")
	check(not g.built("niva"), "нива не построена на старте")
	check(g.next_goal()["id"] == "niva", "первое задание: нива")


func test_preview() -> void:
	var g := new_game()
	g.lvl["niva"] = 1
	g.pool[0]["face"] = "L"
	check(g.preview("niva", 0) == 16, "Труд на ниве: 8×2")
	g.pool[0]["face"] = "B"
	check(g.preview("niva", 0) == 4, "пустая грань: ×0,5")
	g.pool[0]["face"] = "W"
	check(g.preview("niva", 0) == 2, "чужой символ: ×0,25")
	g.pool[3]["face"] = "M"
	g.mill["st"] = "new"
	check(g.preview("rite", 3) == 12, "Характерник с Мистикой на обряде: ×3")


func test_build_niva() -> void:
	var g := new_game()
	check(g.lay_plot("niva"), "заложить ниву за 3 дерева")
	check(g.r["wood"] == 3, "дерево списано")
	g.pool[0]["face"] = "L"
	g.select_die(0)
	g.cell_click("niva:0")
	check(g.job.has("niva:0"), "кубик стоит на участке")
	g.advance(3.0)
	check(g.built("niva"), "нива построена через 3 дня")
	check(not g.die_busy(0), "кубик вернулся")


func test_chance() -> void:
	var req := {"war": 6, "inf": 5}
	check(is_equal_approx(GameState.chance(req, {"war": 6, "inf": 5}, "A"), 0.95), "формула А: всё хватает")
	check(is_equal_approx(GameState.chance(req, {"war": 4, "inf": 5}, "A"), 0.79), "формула А: не хватает 2")
	check(is_equal_approx(GameState.chance(req, {"war": 3, "inf": 5}, "B"), 0.525), "формула Б: слабое звено")
	check(GameState.chance(req, {}, "C") == 0.05, "формула В: минимум 5%")


func test_upkeep_and_hunger() -> void:
	var g := new_game()
	g.advance(3.0)
	check(g.r["grain"] == 16, "через 3 дня съедено 4 зерна")
	g.r["grain"] = 1
	g.advance(3.0)
	check(g.r["grain"] == 0, "зерно не уходит в минус")
	check(g.camp().size() == 3, "от голода один уходит")


func test_expedition_runs() -> void:
	var g := new_game()
	g.lvl["niva"] = 1
	var m := g.data.mission("hutor")
	check(g.mission_available(m), "хутор доступен после нивы")
	g.toggle_squad("mir", 2)
	g.toggle_squad("ost", 2)
	g.launch("hutor")
	check(g.expeditions.size() == 1, "отряд вышел")
	check(g.comp("mir")["away"], "Мирон в пути")
	g.advance(float(g.mission_dur(m)) + 0.1)
	check(g.expeditions.is_empty(), "отряд вернулся")
	check(not g.comp("mir")["away"], "Мирон дома")


func test_full_game_no_crash() -> void:
	var g := new_game()
	g.r["grain"] = 999
	g.lay_plot("niva")
	var steps := 0
	while not g.over and steps < 2000:
		steps += 1
		for i in g.pool.size():
			if g.die_busy(i):
				continue
			for b in g.data.buildings:
				if g.shown(b) and g.has_free_slot(b):
					g.select_die(i)
					g.cell_click(g.first_free_slot(b["id"]))
					break
		g.advance(0.5)
	check(g.over, "партия доходит до конца")
	check(g.day == float(g.end_day()), "день равен последнему")


func test_prologue() -> void:
	var g := GameState.new(GameData.load_default(), 7)
	check(g.camp().is_empty(), "в прологе отряда ещё нет")
	check(not g.shown(g.data.building("niva")), "в части 1 участков не видно")
	g.create_ataman("Богдан", "p1")
	check(g.active_step()["id"] == "s_oath", "первая сценка: клятва")
	g.play_scene("s_oath", 0)
	check(g.comp("ost")["joined"], "Остап присоединился")
	check(g.align["starina"] == 1, "ответ дал очко Старины")
	var m := g.data.mission("konokrady")
	check(g.mission_available(m), "учебное задание доступно")
	g.toggle_squad("ost", 1)
	g.launch("konokrady")
	var tries := 0
	while not g.ms["konokrady"]["done"] and tries < 20:
		tries += 1
		if g.expedition_for("konokrady").is_empty():
			g.toggle_squad("ost", 1)
			g.launch("konokrady")
		g.advance(1.1)
	check(g.ms["konokrady"]["done"], "учебное задание выполнено")
	g.play_scene("s_gramota", 2)
	check(g.current_chapter()["id"] == "p2", "началась часть 2")
	check(g.shown(g.data.building("niva")), "в части 2 Нива видна")
	g.play_scene("s_pisar", 0)
	g.lay_plot("niva")
	g.lvl["niva"] = 1
	g.set_camp_name("Вовчий Яр")
	g.play_scene("s_otryad", 0)
	check(g.camp().size() == 4, "отряд в сборе: четверо")
	check(g.current_chapter()["id"] == "p3", "началась часть 3")
	check(g.pending_background, "ждём выбора происхождения")
	g.choose_background("chumak")
	check(not g.faces["ataman"].has("B") and g.faces["ataman"].count("T") == 2, "грань Пусто стала Торговлей")
	check(g.mission_available(g.data.mission("hutor")), "хутор доступен в части 3")


func test_advisors_story() -> void:
	var g := GameState.new(GameData.load_default(), 11)
	check(g.pool.size() == 1 and g.pool[0]["src"] == "ataman", "в начале только кубик Атамана")
	check(not g.slot_on(g.data.building("reestr")), "Реестр закрыт, пока Писаря нет")
	g.create_ataman("Богдан", "p1")
	g.play_scene("s_oath", 0)
	g.ms["konokrady"]["done"] = true
	g.play_scene("s_gramota", 0)
	g.play_scene("s_pisar", 0)
	check(g.pool.size() == 2 and g.has_advisor("pisar"), "Писарь пришёл со своим кубиком")
	check(g.slot_on(g.data.building("reestr")), "Реестр открылся")
	g.play_scene("s_pisar", 0)
	check(g.pool.size() == 2, "повтор сценки не даёт второй кубик")
	g.lvl["niva"] = 1
	g.set_camp_name("Тест")
	g.play_scene("s_otryad", 0)
	g.choose_background("sech")
	g.ms["hutor"]["done"] = true
	g.lvl["del"] = 1
	g.play_scene("s_harak", 0)
	check(g.has_advisor("harak") and g.pool.size() == 3, "Характерник в совете")
	check(g.current_chapter()["id"] == "p3", "часть 3 ждёт Сотника")
	g.play_scene("s_sotnik", 0)
	check(g.has_advisor("sotnik") and g.pool.size() == 4, "Сотник в совете, кубиков 4")
	check(g.current_chapter()["id"] == "c1", "началась глава 1")


func test_name_rolls() -> void:
	var g := new_game()
	var ok := true
	for i in 20:
		var n := g.roll_camp_name()
		if n.split(" ").size() < 2:
			ok = false
			printerr("плохое название: " + n)
	check(ok, "название урочища из двух слов")
	check(g.roll_ataman_name() != "", "имя атамана сгенерировано")


## Все ссылки в данных указывают на то, что существует (опечатка в JSON сломала бы игру молча).
func test_data_links() -> void:
	var d := GameData.load_default()
	var ok := true
	var known_fx := ["vera", "starina", "join", "advisor", "background", "hire", "item", "win"]
	for ch in d.story["chapters"]:
		for st in ch["steps"]:
			var bad := ""
			match st["type"]:
				"scene":
					if not d.story["scenes"].has(st["scene"]):
						bad = "сценка " + st["scene"]
				"mission":
					if d.mission(st["mission"]).is_empty():
						bad = "задание " + st["mission"]
				"build", "upgrade":
					if d.building(st["building"]).is_empty():
						bad = "постройка " + st["building"]
				"craft":
					if d.recipe(st["recipe"]).is_empty():
						bad = "рецепт " + st["recipe"]
			if st.has("advisor") and d.die_def(st["advisor"]).is_empty():
				bad = "советник " + st["advisor"]
			if bad != "":
				ok = false
				printerr("глава %s, шаг %s: нет %s" % [ch["id"], st["id"], bad])
		for k in ch.get("reward", {}):
			if not d.res_ids.has(k) and not known_fx.has(k):
				ok = false
				printerr("награда главы %s: неизвестно %s" % [ch["id"], k])
	for sid in d.story["scenes"]:
		for c in d.story["scenes"][sid]["choices"]:
			for k in c["fx"]:
				if not d.res_ids.has(k) and not known_fx.has(k):
					ok = false
					printerr("сценка %s: неизвестно %s" % [sid, k])
	for m in d.missions:
		for k in m["rew"]:
			if not d.res_ids.has(k) and not known_fx.has(k):
				ok = false
				printerr("задание %s: неизвестная награда %s" % [m["id"], k])
		if m["rew"].has("item") and not d.items.has(m["rew"]["item"]):
			ok = false
			printerr("задание %s: нет предмета %s" % [m["id"], m["rew"]["item"]])
		if m.has("ch") and d.story["chapters"].filter(func(c): return c["id"] == m["ch"]).is_empty():
			ok = false
			printerr("задание %s: нет главы %s" % [m["id"], m["ch"]])
		for k in m["req"].keys() + m["hid"].keys():
			if not d.stats.has(k):
				ok = false
				printerr("задание %s: нет характеристики %s" % [m["id"], k])
	for rc in d.recipes:
		if d.building(rc["b"]).is_empty():
			ok = false
			printerr("рецепт %s: нет постройки %s" % [rc["id"], rc["b"]])
		if rc.has("item") and not d.items.has(rc["item"]):
			ok = false
			printerr("рецепт %s: нет предмета %s" % [rc["id"], rc["item"]])
		for k in rc["cost"].keys() + rc.get("out", {}).keys():
			if not d.res_ids.has(k):
				ok = false
				printerr("рецепт %s: нет ресурса %s" % [rc["id"], k])
	for b in d.buildings:
		for a in b.get("acts", []):
			if a["kind"] == "res" and not d.res_ids.has(a.get("res", "")):
				ok = false
				printerr("постройка %s: нет ресурса %s" % [b["id"], a.get("res", "")])
	check(ok, "все ссылки в data/*.json сходятся")


func test_crafting() -> void:
	var g := new_game()
	g.lvl["kuz"] = 1
	g.r["iron"] = 2
	g.r["wood"] = 1
	check(g.order_recipe("kuz", "steel"), "заказ стали принят")
	check(g.r["iron"] == 0 and g.r["wood"] == 0, "материалы списаны")
	check(not g.order_recipe("kuz", "saber"), "второй заказ не влезает")
	g.set_action("kuz", "p")
	g.pool[0]["face"] = "C"
	g.select_die(0)
	g.cell_click("kuz:0")
	g.advance(3.1)
	check(g.r["steel"] == 1, "сталь готова: Ремесло даёт 8 очков, нужно 6")
	check(not g.orders.has("kuz"), "заказ закрыт")
	check(g.crafted.get("steel", 0) == 1, "рецепт посчитан")
	g.r["steel"] = 1
	g.r["wood"] = 1
	g.order_recipe("kuz", "saber")
	g.cancel_order("kuz")
	check(g.r["steel"] == 1 and g.r["wood"] == 1, "отмена возвращает материалы")


func test_equip_and_heal() -> void:
	var g := new_game()
	g.stash = ["saber", "coat"]
	var base: int = g.effective(g.comp("ost"))["war"]
	g.equip("ost", "armor", "saber")
	check(g.comp("ost")["gear"].is_empty(), "саблю нельзя надеть как одёжу")
	g.equip("ost", "weapon", "saber")
	g.equip("ost", "armor", "coat")
	check(g.effective(g.comp("ost"))["war"] == base + 2, "сабля +2 Войны")
	check(g.stash.is_empty(), "склад пуст")
	g.equip("ost", "weapon", "")
	check(g.stash == ["saber"], "снятая сабля на складе")
	g.comp("mir")["inj_until"] = 50.0
	g.r["potion"] = 1
	check(g.heal("mir") and g.is_free(g.comp("mir")), "снадобье лечит")


func test_trade_and_rush() -> void:
	var g := new_game()
	g.lvl["yar"] = 1
	g.r["silver"] = 10
	check(g.trade_deal(1) and g.r["leather"] == 1 and g.r["silver"] == 8, "купили кожу за 2 серебра")
	g.lvl["niva"] = 1
	g.select_die(0)
	g.cell_click("niva:0")
	g.r["horilka"] = 1
	var before: int = g.r["grain"]
	check(g.rush("niva:0"), "горилка сработала")
	check(not g.job.has("niva:0") and g.r["grain"] > before, "дело закончено сразу, зерно пришло")


func test_repeat_mission() -> void:
	var g := new_game()
	g.lvl["niva"] = 1
	var m := g.data.mission("travy")
	check(g.mission_available(m), "поручение доступно в главе 1")
	g.formula = "A"
	g.toggle_squad("yar", 1)
	g.launch("travy")
	g.advance(2.1)
	if g.mission_cooldown(m) > 0.0:
		check(not g.mission_available(m), "поручение отдыхает")
		g.advance(float(m["repeat"]) + 0.1)
	check(g.mission_available(m) or g.ms["travy"]["done"] == false, "поручение вернулось")


func test_chapter_gating() -> void:
	var g := new_game()
	g.lvl["niva"] = 1
	check(not g.mission_open(g.data.mission("brod")), "брод в тумане до главы 4")
	check(g.mission_open(g.data.mission("hutor")), "хутор открыт с части 3")
	g.chapter = g.chapter_index("c4")
	check(g.mission_available(g.data.mission("brod")), "в главе 4 брод доступен")


func test_win_ends_game() -> void:
	var g := new_game()
	g.chapter = g.chapter_index("c5")
	g.lvl["niva"] = 1
	for c in g.comps:
		c["joined"] = true
		for k in g.data.stats:
			c["st"][k] = 20
	var tries := 0
	while not g.won and tries < 10:
		tries += 1
		for c in g.comps:
			c["inj_until"] = 0.0
			c["dead"] = false
		for id in ["ost", "mir", "gor", "yar"]:
			g.toggle_squad(id, 4)
		g.launch("serdce")
		g.advance(8.1)
	check(g.won and g.over, "победа заканчивает партию")
