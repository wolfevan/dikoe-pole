class_name GameState
extends RefCounted
## Вся логика партии без интерфейса: время, кубики, постройки, отряды.
## Перенесено из браузерного симулятора (simulator/index.html).

signal changed            ## что-то изменилось, интерфейсу пора перерисоваться
signal reported(text: String)  ## важное событие для ленты отчётов

const BUILD_ACT := {"id": "b", "n": "Строить", "sym": "L", "base": 4, "kind": "build"}

var data: GameData
var rng := RandomNumberGenerator.new()

var day := 0.0
var speed := 0
var next_week := 0.0
var r := {}
var lvl := {}
var laid := {}
var faces := {}
var edits := {}
var reg := 0
var bact := {}
var train_target := {}
var up := {}
var pool: Array = []
var advisors: Array = []   ## id кубиков советников, которые уже в совете
var sel := -1
var place := {}
var job := {}
var reroll_at := 0.0
var prep_bank := 0
var prep_stat := "war"
var scout_pts := 0
var orders := {}        ## заказы в постройках: id постройки -> {"r": id рецепта, "p": очки работы}
var crafted := {}       ## сколько раз сделан каждый рецепт
var stash: Array = []   ## снаряжение на складе (id предметов)
var mill := {}
var ms := {}
var expeditions: Array = []
var log_lines: Array = []
var won := false
var over := false
var squad: Array = []
var trips := {}
var unl := {}
var comps: Array = []
var formula := "A"

# ----- пролог и главы -----
var story_on := true
var chapter := 0
var steps_done := {}
var ataman_name := ""
var portrait := ""
var camp_name := ""
var align := {"vera": 0, "starina": 0}
var background := ""
var pending_background := false
var created := false   ## атаман создан, вступление просмотрено


func _init(game_data: GameData = null, seed_value: int = -1) -> void:
	data = game_data if game_data != null else GameData.load_default()
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	reset()


# ---------- настройка партии ----------

func reset(with_prologue: bool = true) -> void:
	day = 0.0
	speed = 0
	next_week = float(week_len())
	r = {}
	var sr: Dictionary = data.balance["start_resources"]
	for k in data.res_ids:
		r[k] = int(sr.get(k, 0))
	lvl = {}
	for b in data.buildings:
		lvl[b["id"]] = 1 if b.has("adv") else 0
	laid = {}
	faces = {}
	edits = {}
	for d in data.dice:
		faces[d["id"]] = (d["faces"] as Array).duplicate()
	reg = 0
	bact = {}
	train_target = {}
	up = {}
	pool = []
	advisors = []
	sel = -1
	place = {}
	job = {}
	reroll_at = 0.0
	prep_bank = 0
	prep_stat = "war"
	scout_pts = 0
	orders = {}
	crafted = {}
	stash = []
	mill = {"st": "none", "p": 0, "weeks": 0}
	ms = {}
	unl = {}
	for m in data.missions:
		ms[m["id"]] = {"done": false, "rev": {}, "next": 0.0}
		if mission_from(m) <= 0:
			unl[m["id"]] = true
	expeditions = []
	log_lines = []
	won = false
	over = false
	squad = []
	trips = {}
	formula = str(data.balance.get("success_formula", "A"))
	comps = []
	for c in data.companions:
		var st := {}
		for i in data.stats.size():
			st[data.stats[i]] = int(c["st"][i])
		comps.append({"id": c["id"], "n": c["n"], "role": c["role"], "st": st, "tr": {},
			"gear": {}, "xp": 0, "pts": 0, "inj_until": 0.0, "away": false,
			"joined": bool(c["joined"]), "dead": false})
	story_on = true
	steps_done = {}
	camp_name = ""
	align = {"vera": 0, "starina": 0}
	background = ""
	pending_background = false
	created = false
	if with_prologue:
		chapter = 0
		for c in comps:
			c["joined"] = false
	else:
		chapter = chapter_index("c1")
		created = true
		camp_name = str(data.story.get("default_camp_name", "Урочище у брода"))
	# Совет: стартовые кубики плюс советники из уже пройденных глав (если пролог пропущен).
	var earned := advisors_before(chapter)
	for d in data.dice:
		if d.get("start", false) or earned.has(d["id"]):
			_add_advisor(d["id"])
	add_log(str(data.story.get("start_log", "День 0. Отряд разбил лагерь в Диком поле.")))
	_emit()


# ---------- справочные функции ----------

func week_len() -> int:
	return data.num("week")


func end_day() -> int:
	return data.num("end_day")


func duration(kind: String) -> int:
	return int(data.balance["durations"].get(kind, 3))


func mission_from(m: Dictionary) -> int:
	return (int(m.get("from", 1)) - 1) * week_len()


func mission_dur(m: Dictionary) -> int:
	if m.has("days"):
		return int(m["days"])
	return int(m["dur"]) * week_len()


func comp(id: String) -> Dictionary:
	for c in comps:
		if c["id"] == id:
			return c
	return {}


func camp() -> Array:
	return comps.filter(func(c): return c["joined"] and not c["dead"])


func is_free(c: Dictionary) -> bool:
	return not c["away"] and not (c["inj_until"] > day)


## Характеристики с учётом снаряжения и бонусов построек II уровня.
func effective(c: Dictionary) -> Dictionary:
	var e: Dictionary = (c["st"] as Dictionary).duplicate()
	for slot in c["gear"]:
		var it: Dictionary = data.items.get(c["gear"][slot], {})
		for k in it.get("st", {}):
			e[k] += int(it["st"][k])
	for b in data.buildings:
		if b.has("bonus") and lvl[b["id"]] >= 2:
			e[b["bonus"]] += 1
	return e


func built(id: String) -> bool:
	return lvl.get(id, 0) > 0


func shown(b: Dictionary) -> bool:
	if not b.has("adv") and story_on and current_chapter().get("plots_hidden", false):
		return false
	return not b.has("need") or built(b["need"])


func next_goal() -> Dictionary:
	for id in data.build_order:
		var b := data.building(id)
		if shown(b) and not built(id):
			return b
	return {}


func slot_count(id: String) -> int:
	return lvl[id] if built(id) else data.num("plot_slots")


func act_of(bid: String) -> Dictionary:
	var b := data.building(bid)
	if not built(bid):
		return BUILD_ACT
	if not b.has("acts"):
		return {"id": "x", "n": b["name"], "sym": b["sym"], "base": b["base"], "kind": bid}
	for a in b["acts"]:
		if a["id"] == bact.get(bid, ""):
			return a
	return b["acts"][0]


static func coef(face: String, sym: String) -> float:
	if face == "B":
		return 0.5
	if face == sym:
		return 2.0
	return 0.25


## Сколько очков даст кубик di на постройке bid.
func preview(bid: String, di: int) -> int:
	var d: Dictionary = pool[di]
	var a := act_of(bid)
	var k: float
	if a["kind"] == "build":
		k = 2.0 if d["face"] == a["sym"] else 1.0
	else:
		k = coef(d["face"], a["sym"])
	if bid == "rite" and d["src"] == "harak" and d["face"] == "M":
		k = 3.0
	var v := int(floor(float(a["base"]) * k))
	if bid == "prep" and d["src"] == "sotnik" and d["face"] == "W":
		v += 1
	if bid == "yar" and a["kind"] == "silver" and d["src"] == "pisar" and d["face"] == "T":
		v += 2
	return v


func keys_of(id: String) -> Array:
	return place.keys().filter(func(k): return str(k).begins_with(id + ":"))


func filled(id: String) -> int:
	return keys_of(id).size()


## Ключ первой свободной ячейки постройки или "" если всё занято.
func first_free_slot(bid: String) -> String:
	for i in slot_count(bid):
		var k := "%s:%d" % [bid, i]
		if not place.has(k):
			return k
	return ""


func die_busy(i: int) -> bool:
	return place.values().has(i)


func free_dice() -> int:
	var n := 0
	for i in pool.size():
		if not die_busy(i):
			n += 1
	return n


func slot_on(b: Dictionary) -> bool:
	if b.has("adv") and not advisors.has(b["adv"]):
		return false
	return b["id"] != "rite" or mill["st"] == "new"


func has_free_slot(b: Dictionary) -> bool:
	return slot_on(b) and (built(b["id"]) or laid.get(b["id"], false)) and filled(b["id"]) < slot_count(b["id"])


func jobs_of(id: String) -> Array:
	var out: Array = []
	for k in keys_of(id):
		if job.has(k):
			out.append(job[k])
	out.sort_custom(func(a, b): return a["t1"] < b["t1"])
	return out


func can_pay(cost: Dictionary) -> bool:
	for k in cost:
		if r[k] < int(cost[k]):
			return false
	return true


func pay(cost: Dictionary) -> void:
	for k in cost:
		r[k] -= int(cost[k])


func carve_cost(did: String) -> int:
	return data.num("carve_base") + data.num("carve_step") * int(edits.get(did, 0))


# ---------- отряды ----------

## Шанс успеха. Формулы А/Б/В как в симуляторе.
static func chance(req: Dictionary, sum: Dictionary, f: String) -> float:
	if req.is_empty():
		return 0.95
	var cov: Array = []
	for k in req:
		cov.append(minf(float(sum.get(k, 0)) / float(req[k]), 1.0))
	var p: float
	if f == "A":
		var deficit := 0.0
		for k in req:
			deficit += maxf(0.0, float(req[k]) - float(sum.get(k, 0)))
		p = 0.95 - 0.08 * deficit
	elif f == "B":
		var lo := 1.0
		for v in cov:
			lo = minf(lo, v)
		p = 0.10 + 0.85 * lo
	else:
		var avg := 0.0
		for v in cov:
			avg += v
		avg /= cov.size()
		p = 0.05 + 0.90 * avg * avg
	return clampf(p, 0.05, 0.95)


func squad_sum(ids: Array, with_prep: bool) -> Dictionary:
	var s := {}
	for k in data.stats:
		s[k] = 0
	for id in ids:
		var e := effective(comp(id))
		for k in data.stats:
			s[k] += e[k]
	if with_prep and prep_bank > 0:
		s[prep_stat] += prep_bank
	return s


func full_req(m: Dictionary) -> Dictionary:
	var out: Dictionary = (m["req"] as Dictionary).duplicate()
	out.merge(m["hid"], true)
	return out


func known_req(m: Dictionary) -> Dictionary:
	var out: Dictionary = (m["req"] as Dictionary).duplicate()
	for k in m["hid"]:
		if ms[m["id"]]["rev"].get(k, false):
			out[k] = m["hid"][k]
	return out


func has_hidden(m: Dictionary) -> bool:
	for k in m["hid"]:
		if not ms[m["id"]]["rev"].get(k, false):
			return true
	return false


func expedition_for(mid: String) -> Dictionary:
	for e in expeditions:
		if e["m"] == mid:
			return e
	return {}


## Задание видно на карте: его глава уже наступила (иначе там туман).
func mission_open(m: Dictionary) -> bool:
	if m.get("story", false):
		return story_mission_open(m["id"])
	if m.has("ch") and chapter < chapter_index(m["ch"]):
		return false
	return day >= mission_from(m)


## Поручение отдыхает после выполнения: сколько дней ещё ждать.
func mission_cooldown(m: Dictionary) -> float:
	return maxf(0.0, float(ms[m["id"]].get("next", 0.0)) - day)


func mission_available(m: Dictionary) -> bool:
	if ms[m["id"]]["done"] or not expedition_for(m["id"]).is_empty():
		return false
	if m.get("story", false):
		return story_mission_open(m["id"])
	return built("niva") and mission_open(m) and mission_cooldown(m) <= 0.0 \
		and (not m.has("inb") or built(m["inb"]))


# ---------- пролог и главы ----------

func chapter_index(id: String) -> int:
	var chs: Array = data.story.get("chapters", [])
	for i in chs.size():
		if chs[i]["id"] == id:
			return i
	return chs.size()


func current_chapter() -> Dictionary:
	var chs: Array = data.story.get("chapters", [])
	if not story_on or chapter >= chs.size():
		return {}
	return chs[chapter]


func step_done(st: Dictionary) -> bool:
	match st["type"]:
		"scene":
			return steps_done.get(st["id"], false)
		"mission":
			return ms.has(st["mission"]) and ms[st["mission"]]["done"]
		"build":
			return built(st["building"])
		"name_camp":
			return camp_name != ""
		"craft":
			return int(crafted.get(st["recipe"], 0)) > 0
		"upgrade":
			return int(lvl.get(st["building"], 0)) >= int(st.get("level", 2))
	return false


func chapter_progress() -> Vector2i:
	var ch := current_chapter()
	if ch.is_empty():
		return Vector2i.ZERO
	var n := 0
	for st in ch["steps"]:
		if step_done(st):
			n += 1
	return Vector2i(n, ch["steps"].size())


## Первый невыполненный шаг текущей главы (на него указывает подсказка советника).
func active_step() -> Dictionary:
	var ch := current_chapter()
	if ch.is_empty():
		return {}
	for st in ch["steps"]:
		if not step_done(st):
			return st
	return {}


func story_mission_open(mid: String) -> bool:
	var ch := current_chapter()
	if ch.is_empty():
		return false
	for st in ch["steps"]:
		if st["type"] == "mission" and st["mission"] == mid:
			return true
	return false


func scene_def(sid: String) -> Dictionary:
	return data.story.get("scenes", {}).get(sid, {})


func create_ataman(n: String, portrait_id: String) -> void:
	ataman_name = n.strip_edges() if n.strip_edges() != "" else "Безымянный"
	portrait = portrait_id
	created = true
	add_log("Атаман %s выходит в Дикое поле." % ataman_name)
	_emit()


func play_scene(step_id: String, choice: int) -> void:
	var st := {}
	for x in current_chapter().get("steps", []):
		if x["id"] == step_id:
			st = x
	if st.is_empty() or st["type"] != "scene" or step_done(st):
		return
	var sc := scene_def(st["scene"])
	var fx: Dictionary = sc["choices"][choice]["fx"]
	_apply_fx(fx)
	if st.has("advisor"):
		join_advisor(st["advisor"])
	steps_done[step_id] = true
	add_log("Сценка: «%s»." % sc["title"])
	_emit()


func _apply_fx(fx: Dictionary) -> void:
	for k in ["vera", "starina"]:
		if fx.has(k):
			align[k] += int(fx[k])
	for k in data.res_ids:
		if fx.has(k):
			r[k] += int(fx[k])
	if fx.has("advisor"):
		join_advisor(str(fx["advisor"]))
	if fx.has("join"):
		var ids: Array = fx["join"] if fx["join"] is Array else [fx["join"]]
		for id in ids:
			var c := comp(id)
			if not c.is_empty() and not c["joined"]:
				c["joined"] = true
				report("%s, %s, присоединяется к отряду." % [c["n"], c["role"]])


# ---------- совет ----------

func has_advisor(did: String) -> bool:
	return advisors.has(did)


## Советники, которых дают главы до номера ch (для пропуска пролога).
func advisors_before(ch: int) -> Array:
	var out: Array = []
	var chs: Array = data.story.get("chapters", [])
	for i in mini(ch, chs.size()):
		for st in chs[i]["steps"]:
			if st.has("advisor"):
				out.append(st["advisor"])
		var rew: Dictionary = chs[i].get("reward", {})
		if rew.has("advisor"):
			out.append(rew["advisor"])
	return out


func _add_advisor(did: String) -> void:
	if advisors.has(did) or data.die_def(did).is_empty():
		return
	advisors.append(did)
	pool.append({"src": did, "face": _roll_face(did)})


## Советник входит в совет и приносит свой кубик.
func join_advisor(did: String) -> void:
	if advisors.has(did) or data.die_def(did).is_empty():
		return
	_add_advisor(did)
	report("%s входит в совет. Кубиков у тебя теперь: %d." % [data.die_def(did)["name"], pool.size()])


# ---------- генераторы имён ----------

## Случайное название урочища: «прилагательное + существительное» в одном роде.
func roll_camp_name() -> String:
	var cn: Dictionary = data.story.get("camp_names", {})
	var adj: Array = cn.get("adj", [])
	var noun: Array = cn.get("noun", [])
	if adj.is_empty() or noun.is_empty():
		return ""
	var nn: Dictionary = noun[rng.randi_range(0, noun.size() - 1)]
	var aa: Dictionary = adj[rng.randi_range(0, adj.size() - 1)]
	return "%s %s" % [aa.get(nn["g"], aa["m"]), nn["t"]]


## Случайное имя атамана: «имя прозвище».
func roll_ataman_name() -> String:
	var an: Dictionary = data.story.get("ataman_names", {})
	var f: Array = an.get("first", [])
	var l: Array = an.get("last", [])
	if f.is_empty() or l.is_empty():
		return ""
	return "%s %s" % [f[rng.randi_range(0, f.size() - 1)], l[rng.randi_range(0, l.size() - 1)]]


func set_camp_name(n: String) -> void:
	n = n.strip_edges()
	if n == "":
		return
	camp_name = n
	add_log("Урочище названо: %s." % n)
	_emit()


func choose_background(bg_id: String) -> void:
	if not pending_background:
		return
	for bg in data.story.get("backgrounds", []):
		if bg["id"] == bg_id:
			background = bg_id
			var f: Array = faces["ataman"]
			var i := f.find("B")
			if i >= 0:
				f[i] = bg["face"]
			pending_background = false
			report("Происхождение атамана: %s. Грань «Пусто» стала «%s»." % [bg["n"], data.symbols[bg["face"]]])
	_emit()


func _check_story() -> void:
	var guard := 0
	while guard < 10:
		guard += 1
		var ch := current_chapter()
		if ch.is_empty():
			return
		var p := chapter_progress()
		if p.x < p.y:
			return
		var rew: Dictionary = ch.get("reward", {})
		_apply_fx(rew)
		if rew.get("background", false):
			pending_background = true
		report("Завершено: %s «%s»." % [ch["title"], ch["sub"]])
		chapter += 1
		var nx := current_chapter()
		if not nx.is_empty():
			report("Начинается: %s «%s»." % [nx["title"], nx["sub"]])
			for m in data.missions:
				if m.get("ch", "") == nx["id"] and not m.get("story", false):
					report("Туман рассеялся: «%s»." % m.get("loc", m["name"]))


func _emit() -> void:
	_check_story()
	changed.emit()


# ---------- журнал ----------

func add_log(t: String) -> void:
	log_lines.push_front("д. %d  %s" % [int(day), t])
	if log_lines.size() > 300:
		log_lines.resize(300)


func report(t: String) -> void:
	add_log(t)
	reported.emit(t)


# ---------- действия игрока ----------

func select_die(i: int) -> void:
	if over or die_busy(i):
		return
	sel = -1 if sel == i else i
	_emit()


func set_speed(v: int) -> void:
	if over:
		return
	speed = v
	_emit()


func lay_plot(bid: String) -> bool:
	var b := data.building(bid)
	if over or laid.get(bid, false) or not can_pay(b["cost"]):
		return false
	pay(b["cost"])
	laid[bid] = true
	add_log("Заложена постройка: %s." % b["name"])
	_emit()
	return true


func set_action(bid: String, act_id: String) -> void:
	if filled(bid) > 0:
		return
	bact[bid] = act_id
	_emit()


## Нажатие на ячейку: поставить выбранный кубик или отменить дело.
func cell_click(key: String) -> void:
	if over:
		return
	var bid := key.split(":")[0]
	var b := data.building(bid)
	if place.has(key):
		add_log("%s: дело отменено." % b["name"])
		place.erase(key)
		job.erase(key)
	elif sel >= 0 and slot_on(b):
		var ac := act_of(bid)
		var kind: String = ac["kind"]
		job[key] = {"di": sel, "v": preview(bid, sel), "kind": kind, "stat": ac.get("stat", ""), "res": ac.get("res", ""),
			"tr": train_target.get(bid, ""), "t0": day, "t1": day + duration(kind)}
		place[key] = sel
		sel = -1
	else:
		return
	_emit()


func carve_face(did: String, idx: int, sym: String) -> bool:
	var cost := carve_cost(did)
	if over or r["silver"] < cost:
		return false
	r["silver"] -= cost
	var old: String = faces[did][idx]
	faces[did][idx] = sym
	edits[did] = int(edits.get(did, 0)) + 1
	add_log("Резьба: кубик %s, грань %s → %s." % [data.die_def(did)["name"], data.symbols[old], data.symbols[sym]])
	_emit()
	return true


func can_reroll() -> bool:
	return not over and day >= reroll_at and sel >= 0 and not die_busy(sel)


func reroll() -> void:
	if not can_reroll():
		return
	var d: Dictionary = pool[sel]
	d["face"] = _roll_face(d["src"])
	reroll_at = day + week_len()
	add_log("Атаман перебросил кубик: %s." % data.symbols[d["face"]])
	_emit()


func reveal(mid: String, stat: String) -> void:
	if scout_pts < data.num("scout_reveal_cost"):
		return
	ms[mid]["rev"][stat] = true
	scout_pts -= data.num("scout_reveal_cost")
	_emit()


## Обмен на Ярмарке: сделка номер i из crafting.json → trade.
func trade_deal(i: int) -> bool:
	if i < 0 or i >= data.trade.size() or not built("yar"):
		return false
	var t: Dictionary = data.trade[i]
	if not can_pay(t["give"]):
		return false
	pay(t["give"])
	for k in t["get"]:
		r[k] += int(t["get"][k])
	_emit()
	return true


func hire_veteran() -> void:
	var c := comp(data.hire["id"])
	var price := int(data.hire["silver"])
	if c["joined"] or r["silver"] < price:
		return
	r["silver"] -= price
	c["joined"] = true
	add_log("%s нанят." % c["n"])
	_emit()


# ---------- крафт ----------

## Заказать рецепт в постройке: материалы списываются сразу, кубики потом дают очки работы.
func order_recipe(bid: String, rid: String) -> bool:
	var rc := data.recipe(rid)
	if over or rc.is_empty() or rc["b"] != bid or orders.has(bid) or not built(bid) or not can_pay(rc["cost"]):
		return false
	pay(rc["cost"])
	orders[bid] = {"r": rid, "p": 0}
	add_log("%s: заказ «%s»." % [data.building(bid)["name"], rc["n"]])
	_emit()
	return true


## Отменить заказ: материалы возвращаются, сделанная работа пропадает.
func cancel_order(bid: String) -> void:
	if not orders.has(bid):
		return
	var rc := data.recipe(orders[bid]["r"])
	for k in rc.get("cost", {}):
		r[k] += int(rc["cost"][k])
	orders.erase(bid)
	_emit()


func _craft_progress(bid: String, v: int) -> void:
	if not orders.has(bid):
		return
	var o: Dictionary = orders[bid]
	o["p"] += v
	var rc := data.recipe(o["r"])
	if o["p"] < int(rc["w"]):
		return
	orders.erase(bid)
	crafted[rc["id"]] = int(crafted.get(rc["id"], 0)) + 1
	for k in rc.get("out", {}):
		r[k] += int(rc["out"][k])
	if rc.has("item"):
		stash.append(rc["item"])
	report("%s: готово «%s»." % [data.building(bid)["name"], rc["n"]])


## Горилка: дело в ячейке заканчивается сразу.
func rush(key: String) -> bool:
	if over or not job.has(key) or int(r.get("horilka", 0)) <= 0:
		return false
	r["horilka"] -= 1
	job[key]["t1"] = day
	add_log("Горилка: дело закончено досрочно.")
	advance(0.0)
	_emit()
	return true


## Снадобье лечит рану соратника.
func heal(cid: String) -> bool:
	var c := comp(cid)
	if c.is_empty() or int(r.get("potion", 0)) <= 0 or c["inj_until"] <= day:
		return false
	r["potion"] -= 1
	c["inj_until"] = 0.0
	report("%s снова в строю: снадобье Ярины помогло." % c["n"])
	_emit()
	return true


func mill_choice(v: String) -> void:
	if mill["st"] != "new" or mill["p"] < data.num("mill_points"):
		return
	if v == "holy":
		if r["silver"] < data.num("mill_holy_silver"):
			return
		r["silver"] -= data.num("mill_holy_silver")
	if v == "burn":
		r["wood"] += int(data.bal("mill", "burn_wood"))
	mill["st"] = v
	for k in keys_of("rite"):
		place.erase(k)
		job.erase(k)
	var chose: Variant = mill_text("chose")
	add_log(str(chose.get(v, "")) if chose is Dictionary else "")
	_emit()


func toggle_squad(id: String, slots: int) -> void:
	if squad.has(id):
		squad.erase(id)
	elif squad.size() < slots and is_free(comp(id)):
		squad.append(id)
	_emit()


func clear_squad() -> void:
	squad = []


func launch(mid: String) -> void:
	var m := data.mission(mid)
	if squad.is_empty() or not mission_available(m):
		return
	var p := chance(full_req(m), squad_sum(squad, true), formula)
	prep_bank = 0
	expeditions.append({"m": mid, "ids": squad.duplicate(), "t0": day, "t1": day + mission_dur(m), "p": p})
	var names: PackedStringArray = []
	for id in squad:
		comp(id)["away"] = true
		trips[id] = int(trips.get(id, 0)) + 1
		names.append(comp(id)["n"])
	add_log("Отряд (%s) выступил: «%s»." % [", ".join(names), m["name"]])
	squad = []
	_emit()


func raise_stat(cid: String, stat: String) -> void:
	var c := comp(cid)
	if c["pts"] <= 0:
		return
	c["st"][stat] += 1
	c["pts"] -= 1
	_emit()


## Надеть предмет в ячейку (оружие, одёжа, оберег). item_id "" снимает.
func equip(cid: String, slot: String, item_id: String) -> void:
	var c := comp(cid)
	if c.is_empty():
		return
	if item_id != "" and (not stash.has(item_id) or data.items.get(item_id, {}).get("slot", "") != slot):
		return
	var old: String = c["gear"].get(slot, "")
	if old != "":
		stash.append(old)
	c["gear"].erase(slot)
	if item_id != "":
		stash.erase(item_id)
		c["gear"][slot] = item_id
	_emit()


# ---------- течение времени ----------

## Вызывается каждый кадр: delta в секундах реального времени.
func tick(delta: float) -> void:
	if over or speed == 0 or delta <= 0.0:
		return
	advance(delta * speed / float(data.num("day_seconds")))


## Продвинуть время на dd дней, обработав все события по порядку.
## Возвращает true, если случилось что-то, что меняет интерфейс.
func advance(dd: float) -> bool:
	var target := minf(float(end_day()), day + dd)
	var ch := false
	while true:
		var ev := _next_event()
		if ev.is_empty() or ev["t"] > target:
			break
		day = maxf(day, ev["t"])
		ch = true
		match ev["type"]:
			"job":
				_finish_job(ev["key"])
			"exp":
				expeditions.erase(ev["e"])
				_finish_expedition(ev["e"])
			"week":
				next_week += week_len()
				_week()
			"mill":
				mill["st"] = "new"
				report(str(mill_text("appear")))
			"unlock":
				var m: Dictionary = ev["m"]
				unl[m["id"]] = true
				report("Туман рассеялся: «%s»." % m.get("loc", m["name"]))
	day = target
	if (day >= end_day() or won) and not over:
		over = true
		speed = 0
		report("Партия окончена победой." if won else "Партия окончена.")
		ch = true
	if ch:
		squad = squad.filter(func(id): return is_free(comp(id)))
		if sel >= 0 and die_busy(sel):
			sel = -1
		_emit()
	return ch


func _next_event() -> Dictionary:
	var evs: Array = []
	for k in job:
		evs.append({"t": float(job[k]["t1"]), "type": "job", "key": k})
	for e in expeditions:
		evs.append({"t": float(e["t1"]), "type": "exp", "e": e})
	evs.append({"t": next_week, "type": "week"})
	if mill["st"] == "none":
		evs.append({"t": float(data.num("mill_day")), "type": "mill"})
	for m in data.missions:
		if not unl.get(m["id"], false):
			evs.append({"t": float(mission_from(m)), "type": "unlock", "m": m})
	var best := {}
	for ev in evs:
		if best.is_empty() or ev["t"] < best["t"]:
			best = ev
	return best


func _roll_face(did: String) -> String:
	var f: Array = faces[did] if faces.has(did) else data.die_def(did)["faces"]
	return f[rng.randi_range(0, f.size() - 1)]


func _finish_job(key: String) -> void:
	var j: Dictionary = job[key]
	var id := key.split(":")[0]
	var b := data.building(id)
	var v: int = j["v"]
	match j["kind"]:
		"grain":
			r["grain"] += v
			add_log("%s: +%d зерна." % [b["name"], v])
		"wood":
			r["wood"] += v
			add_log("%s: +%d дерева." % [b["name"], v])
		"silver":
			r["silver"] += v
			add_log("%s: +%d серебра." % [b["name"], v])
		"craft":
			_craft_progress(id, v)
		"res":
			var res_id: String = j.get("res", "")
			if res_id != "":
				r[res_id] = int(r.get(res_id, 0)) + v
				add_log("%s: +%d %s." % [b["name"], v, data.res_names.get(res_id, res_id)])
		"up":
			up[id] = int(up.get(id, 0)) + v
			if up[id] >= data.num("upgrade_points"):
				if r["wood"] >= data.num("upgrade_wood") and r["silver"] >= data.num("upgrade_silver"):
					r["wood"] -= data.num("upgrade_wood")
					r["silver"] -= data.num("upgrade_silver")
					up[id] = 0
					lvl[id] += 1
					var extra := ""
					if b.has("bonus") and lvl[id] == 2:
						extra = ": +1 %s всем соратникам" % data.stat_names[b["bonus"]]
					report("Постройка «%s» улучшена до уровня %d%s." % [b["name"], lvl[id], extra])
				else:
					report("%s: улучшение ждёт %d дерева и %d серебра." % [b["name"], data.num("upgrade_wood"), data.num("upgrade_silver")])
		"tr":
			var c := comp(j["tr"])
			if not c.is_empty() and not c["dead"] and c["joined"]:
				var stat: String = j["stat"]
				c["tr"][stat] = int(c["tr"].get(stat, 0)) + v
				while c["tr"][stat] >= data.num("train_points"):
					c["tr"][stat] -= data.num("train_points")
					c["st"][stat] += 1
					report("%s: %s +1 (%s)." % [c["n"], data.stat_names[stat], b["name"]])
		"build":
			if not built(id):
				up[id] = int(up.get(id, 0)) + v
				if up[id] >= data.num("build_points_needed"):
					up[id] = 0
					lvl[id] = 1
					report("Построено: %s." % b["name"])
		"scout":
			scout_pts += v
			add_log("Дозор: +%d очков." % v)
		"prep":
			prep_bank += v
			report("Сотник подготовил отряд: +%d %s к следующему выходу." % [prep_bank, data.stat_names[prep_stat]])
		"reestr":
			reg += v
			if reg >= data.num("reestr_points"):
				var nx := ""
				for rid in data.recruits:
					var rc := comp(rid)
					if not rc["joined"] and not rc["dead"]:
						nx = rid
						break
				if nx != "":
					reg -= data.num("reestr_points")
					comp(nx)["joined"] = true
					report("В курень пришёл новобранец: %s, %s." % [comp(nx)["n"], comp(nx)["role"]])
				else:
					reg = data.num("reestr_points")
		"rite":
			if mill["st"] == "new":
				var p0: int = mill["p"]
				mill["p"] += v
				if p0 < data.num("mill_points") and mill["p"] >= data.num("mill_points"):
					report(str(mill_text("solved")))
	var d: Dictionary = pool[j["di"]]
	place.erase(key)
	job.erase(key)
	d["face"] = _roll_face(d["src"])
	add_log("Кубик %s свободен: %s." % [data.die_def(d["src"])["name"], data.symbols[d["face"]]])


func _week() -> void:
	var g := 0
	if built("niva") and filled("niva") == 0:
		g += data.num("idle_niva_grain")
	if mill["st"] == "use":
		g += int(data.bal("mill", "use_grain"))
	if mill["st"] == "holy":
		g += int(data.bal("mill", "holy_grain"))
	r["grain"] += g
	if mill["st"] == "use":
		mill["weeks"] += 1
		if mill["weeks"] % maxi(1, int(data.bal("mill", "longing_every"))) == 0:
			var cs := camp().filter(func(c): return not c["away"])
			if not cs.is_empty():
				var c: Dictionary = cs[rng.randi_range(0, cs.size() - 1)]
				if rng.randf() < data.bal("mill", "vanish_chance"):
					c["dead"] = true
					report(str(mill_text("vanish")).format({"name": c["n"]}))
				else:
					c["st"]["end"] = maxi(0, c["st"]["end"] - 1)
					report(str(mill_text("longing")).format({"name": c["n"]}))
	var eaters := camp().size()
	r["grain"] -= eaters
	add_log("Припасы: +%d зерна, съедено %d." % [g, eaters])
	if r["grain"] < 0:
		r["grain"] = 0
		var cs2 := camp().filter(func(c): return not c["away"])
		if not cs2.is_empty():
			var c2: Dictionary = cs2[rng.randi_range(0, cs2.size() - 1)]
			c2["joined"] = false
			report("Голод: %s уходит из лагеря." % c2["n"])


func _apply_reward(rew: Dictionary, half: bool) -> void:
	for k in data.res_ids:
		if rew.has(k):
			var v := int(rew[k])
			r[k] += floori(v / 2.0) if half else v
	if half:
		return
	if rew.has("item"):
		stash.append(rew["item"])
	if rew.has("hire"):
		var c := comp(rew["hire"])
		c["joined"] = true
		report("%s присоединяется к отряду." % c["n"])


func _finish_expedition(e: Dictionary) -> void:
	var m := data.mission(e["m"])
	var roll := rng.randi_range(1, 100)
	var p := int(round(e["p"] * 100.0))
	for id in e["ids"]:
		comp(id)["away"] = false
	if roll <= p:
		_apply_reward(m["rew"], false)
		ms[m["id"]]["done"] = true
		if m.get("repeat", 0) > 0:
			ms[m["id"]]["done"] = false
			ms[m["id"]]["next"] = day + float(m["repeat"])
		if m["rew"].has("win"):
			won = true
		for id in e["ids"]:
			comp(id)["xp"] += int(data.bal("xp", "success"))
		report("Успех: «%s» (бросок %d, шанс %d%%). Награда: %s." % [m["name"], roll, p, data.reward_text(m)])
	elif roll <= p + int(data.bal("risk", "partial_band")):
		_apply_reward(m["rew"], true)
		if m.get("repeat", 0) > 0:
			ms[m["id"]]["next"] = day + float(m["repeat"])
		for id in e["ids"]:
			comp(id)["xp"] += int(data.bal("xp", "partial"))
		report("Частичный успех: «%s» (бросок %d, шанс %d%%). Половина награды." % [m["name"], roll, p])
	else:
		var t: PackedStringArray = []
		for id in e["ids"]:
			var c := comp(id)
			c["xp"] += int(data.bal("xp", "fail"))
			if rng.randf() < data.bal("risk", "death"):
				c["dead"] = true
				t.append(c["n"] + ": гибель")
			elif rng.randf() < data.bal("risk", "injury"):
				c["inj_until"] = day + data.num("injury_days")
				t.append(c["n"] + ": ранение")
		var tail: String = ", ".join(t) if t.size() > 0 else "Все вернулись целыми"
		report("Провал: «%s» (бросок %d, шанс %d%%). %s." % [m["name"], roll, p, tail])
	for id in e["ids"]:
		var c := comp(id)
		while c["xp"] >= xp_per_point():
			c["xp"] -= xp_per_point()
			c["pts"] += 1


func xp_per_point() -> int:
	return maxi(1, int(data.bal("xp", "per_point")))


func mill_text(key: String) -> Variant:
	return data.story.get("mill", {}).get(key, "")


func goal_mission() -> Dictionary:
	return data.mission(str(data.story.get("goal_mission", "brod")))
