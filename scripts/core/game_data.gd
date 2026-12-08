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
var balance: Dictionary = {}
var story: Dictionary = {}

const RES_NAMES := {"grain": "зерна", "wood": "дерева", "iron": "железа", "silver": "серебра"}
const RESOURCES := ["grain", "wood", "iron", "silver"]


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
	items = c["items"]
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
		parts.append("%d %s" % [int(cost[k]), RES_NAMES.get(k, k)])
	return ", ".join(parts)
