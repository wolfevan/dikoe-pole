class_name GameData
extends RefCounted
## Загружает таблицы баланса из папки data/. Логика игры читает числа только отсюда.

var symbols: Dictionary = {}
var dice: Array = []
var buildings: Array = []
var build_order: Array = []
var missions: Array = []
var stats: Array = []
var stat_names: Dictionary = {}
var companions: Array = []
var recruits: Array = []
var hire: Dictionary = {}
var items: Dictionary = {}
var recipes: Array = []
var resources: Array = []      ## [{id, n, gen, main?}] из crafting.json
var res_ids: Array = []        ## id ресурсов по порядку
var res_names: Dictionary = {} ## id -> родительный падеж («зерна»)
var res_titles: Dictionary = {} ## id -> название («Зерно»)
var slots: Dictionary = {}
var trade: Array = []
var balance: Dictionary = {}
var story: Dictionary = {}



static func load_default() -> GameData:
	return GameData.new().load_from("res://data")


func load_from(dir: String) -> GameData:
	var d := _read(dir + "/dice.json")
	symbols = d["symbols"]
	dice = d["dice"]
	var b := _read(dir + "/buildings.json")
	buildings = b["buildings"]
	build_order = b["build_order"]
	missions = _read(dir + "/missions.json")["missions"]
	var c := _read(dir + "/companions.json")
	stats = c["stats"]
	stat_names = c["stat_names"]
	companions = c["companions"]
	recruits = c["recruits"]
	hire = c["hire"]
	var cr := _read(dir + "/crafting.json")
	items = cr.get("items", {})
	recipes = cr.get("recipes", [])
	resources = cr.get("resources", [])
	slots = cr.get("slots", {})
	trade = cr.get("trade", [])
	res_ids = []
	res_names = {}
	res_titles = {}
	for rr in resources:
		res_ids.append(rr["id"])
		res_names[rr["id"]] = rr["gen"]
		res_titles[rr["id"]] = rr["n"]
	balance = _read(dir + "/balance.json")
	story = _read(dir + "/story.json")
	return self


func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Не открыть файл данных: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Ошибка в JSON: " + path)
		return {}
	return parsed


## Целое число из баланса (JSON отдаёт числа как float).
func num(key: String) -> int:
	return int(balance.get(key, 0))


## Число из вложенной группы баланса, например bal("xp", "per_point").
func bal(group: String, key: String) -> float:
	return float(balance.get(group, {}).get(key, 0))


func building(id: String) -> Dictionary:
	for b in buildings:
		if b["id"] == id:
			return b
	return {}


func mission(id: String) -> Dictionary:
	for m in missions:
		if m["id"] == id:
			return m
	return {}


func die_def(id: String) -> Dictionary:
	for d in dice:
		if d["id"] == id:
			return d
	return {}


func cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k in cost:
		if res_names.has(k):
			parts.append("%d %s" % [int(cost[k]), res_names[k]])
	return ", ".join(parts)


func recipe(id: String) -> Dictionary:
	for rc in recipes:
		if rc["id"] == id:
			return rc
	return {}


func recipes_of(bid: String) -> Array:
	return recipes.filter(func(rc): return rc["b"] == bid)


## Текст награды задания: rt из данных или собранный из rew.
func reward_text(m: Dictionary) -> String:
	if m.has("rt"):
		return m["rt"]
	var rew: Dictionary = m.get("rew", {})
	var parts: PackedStringArray = []
	var res := cost_text(rew)
	if res != "":
		parts.append(res)
	if rew.has("item") and items.has(rew["item"]):
		parts.append(items[rew["item"]]["n"])
	if rew.has("hire"):
		for c in companions:
			if c["id"] == rew["hire"]:
				parts.append("%s присоединяется" % c["n"])
	if rew.has("win"):
		parts.append("победа")
	return ", ".join(parts)


## Описание бонусов предмета: «+2 Война».
func item_text(item_id: String) -> String:
	var it: Dictionary = items.get(item_id, {})
	var parts: PackedStringArray = []
	for k in it.get("st", {}):
		parts.append("+%d %s" % [int(it["st"][k]), stat_names.get(k, k)])
	return "%s (%s)" % [it.get("n", item_id), ", ".join(parts)]
