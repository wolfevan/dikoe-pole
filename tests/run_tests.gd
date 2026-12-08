extends SceneTree
## Автотесты логики без интерфейса.
## Запуск из папки проекта:  godot --headless --script res://tests/run_tests.gd

var failures := 0
var passed := 0


func _init() -> void:
	for t in ["test_start", "test_preview", "test_build_niva", "test_chance", "test_upkeep_and_hunger",
			"test_expedition_runs", "test_full_game_no_crash", "test_prologue", "test_advisors_story",
			"test_name_rolls"]:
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
