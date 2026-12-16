extends Node3D

var shared_navigation

# Жители поселения: обновлённые модели Quaternius (CC0), рабочая одежда,
# скелетные циклы с плавным смешиванием и маршруты AStarGrid2D.
# Геометрия и анимации воспроизводятся scripts/build_archipelago_folk.py.

const IslandMap := preload("res://scripts/islands/island_map.gd")

# Модели. Несколько нарочно: один и тот же силуэт, размноженный тридцать раз,
# читается копипастой даже при разной одежде.
const MODELS: Array[String] = ["res://assets/kits/islands_v2/villager_male.glb", "res://assets/kits/islands_v2/villager_female.glb"]

# Одна единица мира = 3.5 м. Рост взрослого .50 = 1.75 м;
# дверной проём новых моделей .62 = 2.17 м. Масштаб тела не меняется в ходьбе.
const HEIGHT := 0.50
const MODEL_HEIGHT := 1.75

## Сколько горожан на одну постройку.
@export var per_building := 1.6
## Потолок: на большом посёлке толпа съедает кадр и ничего не добавляет.
@export var max_count := 34
## Скорость шага, единиц в секунду. Считается ОТ РОСТА: полторы единицы в
## секунду для фигурки в полметра это три роста в секунду, то есть спринт.
@export var speed := 0.42
@export var world_path: NodePath
@export var builder_path: NodePath

# Одежда. Тёплая приглушённая гамма под стать домам: у моделей рубаха, штаны и
# волосы - отдельные материалы, поэтому красится именно одежда, а не человек
# целиком (у прежней модели материал был один на всё, и горожанин выходил
# монохромным).
const SHIRTS: Array[Color] = [
	Color(0.72, 0.36, 0.28), Color(0.38, 0.46, 0.62), Color(0.44, 0.54, 0.34),
	Color(0.76, 0.62, 0.32), Color(0.52, 0.40, 0.56), Color(0.80, 0.76, 0.66),
	Color(0.62, 0.44, 0.30), Color(0.34, 0.52, 0.50),
]
const PANTS: Array[Color] = [
	Color(0.34, 0.28, 0.23), Color(0.28, 0.30, 0.36), Color(0.45, 0.38, 0.28),
	Color(0.24, 0.24, 0.26), Color(0.40, 0.32, 0.30),
]
const HAIRS: Array[Color] = [
	Color(0.16, 0.12, 0.09), Color(0.32, 0.20, 0.11), Color(0.52, 0.36, 0.18),
	Color(0.68, 0.56, 0.36), Color(0.46, 0.45, 0.44),
]
# Материалы, которые НЕ красим: кожа и глаза. Красить их - верный способ
# получить зелёных людей.
const KEEP: Array[String] = ["Skin", "Eyes"]

# Где жильё, а где работа. Разделение нужно только распорядку: горожанин должен
# уходить из дома в одно место, а возвращаться в другое.
const HOMES: Array[String] = ["house"]

# Насколько близко к зданию горожанин подходить не должен - половина стороны
# площадки самого мелкого здания.

var _world: Node3D
var _builder: Node3D
var _map: IslandMap
var _folk: Array = []
var _doors: Array = []           # {pos, type, cell} - обновляется на постройке
var _homes: Array = []
var _jobs: Array = []
var _solid := {}                 # Vector2i занятых клеток - для обхода
var _rng := RandomNumberGenerator.new()
var _scenes := {}
var _nav := AStarGrid2D.new()
var _nav_ready := false


func _ready() -> void:
	_world = get_node_or_null(world_path)
	_builder = get_node_or_null(builder_path)
	_rng.seed = 20260803
	for path in MODELS:
		if ResourceLoader.exists(path):
			_scenes[path] = load(path)
		else:
			push_warning("нет модели %s - горожан станет меньше. Проверь импорт" % path)
	if _scenes.is_empty():
		push_warning("моделей горожан нет вовсе - посёлок останется пустым")

	if _world != null:
		_world.connect("world_ready", _on_world_ready)
		if _world.get("map") != null:
			_on_world_ready(_world.get("map"))
	if _builder != null and _builder.has_signal("placed"):
		_builder.connect("placed", func(_id, _cell): _sync())
		_builder.connect("settlement_changed", _sync)


func _on_world_ready(map) -> void:
	_map = map
	_nav.region = Rect2i(0, 0, IslandMap.CELLS, IslandMap.CELLS)
	_nav.cell_size = Vector2.ONE * IslandMap.CELL
	_nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_nav.update()
	_nav_ready = true
	for f in _folk:
		var n: Node3D = f["node"]
		if is_instance_valid(n):
			n.queue_free()
	_folk.clear()
	_sync()


# --------------------------------------------------------------------------- #
# Население
# --------------------------------------------------------------------------- #

func _sync() -> void:
	if _map == null or _builder == null or _scenes.is_empty():
		return
	_doors = []
	_solid = {}
	if _builder.has_method("entrances"):
		_doors = _builder.call("entrances")
	if _builder.has_method("occupied_cells"):
		for cell in _builder.call("occupied_cells"):
			_solid[cell] = true
	_homes = []
	_jobs = []
	for d in _doors:
		if String(d["type"]) in HOMES:
			_homes.append(d)
		else:
			_jobs.append(d)
	_rebuild_navigation()
	if _doors.is_empty():
		# No occupied building means no valid destination; hide safely until completion.
		for f in _folk:
			(f["node"] as Node3D).visible = false
		return

	var want := mini(int(round(float(_doors.size()) * per_building)), max_count)
	while _folk.size() > want:
		var f: Dictionary = _folk.pop_back()
		var n: Node3D = f["node"]
		if is_instance_valid(n):
			n.queue_free()
	while _folk.size() < want:
		_folk.append(_spawn())
	# Дом или работа могли сгореть - тогда прежняя цель ведёт в пустоту.
	for f in _folk:
		_reassign(f)


func _spawn() -> Dictionary:
	var keys := _scenes.keys()
	var node := (_scenes[keys[_rng.randi() % keys.size()]] as PackedScene).instantiate() as Node3D
	node.scale = Vector3.ONE * (HEIGHT / MODEL_HEIGHT)
	_dress(node)

	var f := {
		"node": node,
		"home": _homes[_rng.randi() % _homes.size()] if not _homes.is_empty() else null,
		"job": _jobs[_rng.randi() % _jobs.size()] if not _jobs.is_empty() else null,
		"anim": node.find_child("AnimationPlayer", true, false) as AnimationPlayer,
		"names": {},
		"state": "wait", "t": 0.0, "dur": 1.0, "wait": _rng.randf_range(0.2, 4.0),
		"stage": _rng.randi() % 3,
		"speed": speed * _rng.randf_range(0.85, 1.15),
		"from": Vector3.ZERO, "to": Vector3.ZERO,
	}
	var ap: AnimationPlayer = f["anim"]
	if ap != null:
		for want in ["Walk", "Idle", "Standing", "Sitting", "Clapping"]:
			var found := _find_anim(ap, want)
			if found != "":
				(f["names"] as Dictionary)[want] = found
				ap.get_animation(found).loop_mode = Animation.LOOP_LINEAR
		# Сдвиг фазы у каждого свой: шеренга людей, шагающих в ногу, сразу
		# выдаёт одну анимацию на всех.
		ap.speed_scale = _rng.randf_range(0.9, 1.15)

	var start: Vector3 = _doors[_rng.randi() % _doors.size()]["pos"]
	var start_cell := _walkable_near(start)
	if start_cell.x >= 0:
		start = _map.cell_center(start_cell.x,start_cell.y)
		start += Vector3(_rng.randf_range(-.28,.28),0,_rng.randf_range(-.28,.28))
		start.y = _map.height_at(start.x,start.z)
	node.position = start
	f["from"] = start
	f["to"] = start
	add_child(node)
	_play(f, "Idle")
	if ap != null:
		ap.advance(_rng.randf() * 1.5)
	return f


# Одежда: рубаха, штаны и волосы - каждому свои. Материал КОПИРУЕТСЯ на каждого
# отдельно, иначе перекрасился бы весь посёлок разом: у загруженной модели
# материал общий.
func _dress(node: Node3D) -> void:
	var shirt := SHIRTS[_rng.randi() % SHIRTS.size()]
	var pants := PANTS[_rng.randi() % PANTS.size()]
	var hair := HAIRS[_rng.randi() % HAIRS.size()]
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i) as BaseMaterial3D
			if src == null:
				continue
			var name := src.resource_name
			if name in KEEP:
				continue
			var mat := src.duplicate() as BaseMaterial3D
			if name.begins_with("Shirt") or name == "Details" or name == "TieTexture":
				mat.albedo_color = shirt
			elif name.begins_with("Pants") or name == "Shoes" or name == "Socks":
				mat.albedo_color = pants
			elif name.begins_with("Hair"):
				mat.albedo_color = hair
			else:
				continue
			mat.roughness = 0.94
			m.set_surface_override_material(i, mat)


func _find_anim(ap: AnimationPlayer, want: String) -> String:
	for name in ap.get_animation_list():
		var s := String(name)
		if s == want or s.ends_with(want):
			return s
	return ""


func _play(f: Dictionary, want: String) -> void:
	var ap: AnimationPlayer = f["anim"]
	if ap == null:
		return
	var names: Dictionary = f["names"]
	var pick := String(names.get(want, names.get("Idle", "")))
	if pick != "" and ap.current_animation != pick:
		ap.play(pick, .22)
		ap.speed_scale = float(f["speed"]) / .42 if want == "Walk" else 1.0


# Дом или работа сгорели - выдаём новые. Без этого горожанин ходил бы к двери,
# которой больше нет, и стоял бы там до конца партии.
func _reassign(f: Dictionary) -> void:
	if not _alive(f["home"]):
		f["home"] = _homes[_rng.randi() % _homes.size()] if not _homes.is_empty() else null
	if not _alive(f["job"]):
		f["job"] = _jobs[_rng.randi() % _jobs.size()] if not _jobs.is_empty() else null


func _alive(door) -> bool:
	if door == null:
		return false
	for d in _doors:
		if d["cell"] == door["cell"]:
			return true
	return false


# --------------------------------------------------------------------------- #
# Распорядок
# --------------------------------------------------------------------------- #

func _process(delta: float) -> void:
	if _map == null or _folk.is_empty() or _doors.is_empty():
		return
	for f in _folk:
		_step(f, delta)


func _step(f: Dictionary, delta: float) -> void:
	var node: Node3D = f["node"]
	if not is_instance_valid(node):
		return

	match String(f["state"]):
		"inside":
			# Внутри здания: фигурка спрятана, идёт отсчёт до выхода.
			node.visible = false
			f["wait"] = float(f["wait"]) - delta
			if float(f["wait"]) <= 0.0:
				_depart(f)
		"wait":
			# Стоит снаружи: у двери, на площади, у костра. Именно эти паузы и
			# отличают «идёт по делу» от «мечется»: без них горожанин движется
			# непрерывно и читается заводной игрушкой.
			node.visible = true
			f["wait"] = float(f["wait"]) - delta
			if float(f["wait"]) <= 0.0:
				_depart(f)
		_:
			node.visible = true
			_walk(f, delta)


func _walk(f: Dictionary, delta: float) -> void:
	var node: Node3D = f["node"]
	var path: Array = f.get("route", [])
	if path.is_empty():
		_arrive(f)
		return
	var target: Vector3 = path[0]
	var flat := Vector3(target.x-node.position.x, 0, target.z-node.position.z)
	var step := float(f["speed"]) * delta
	# Local personal space complements A*: the route handles buildings, this handles people.
	for other in _folk:
		if other == f: continue
		var neighbor: Node3D = other["node"]
		if not neighbor.visible: continue
		var separation := node.position - neighbor.position
		separation.y = 0
		var distance := separation.length()
		if distance > .001 and distance < .17:
			var candidate := node.position + separation.normalized() * minf(.17-distance, delta*.18)
			var cell := _map.cell_at(candidate.x,candidate.z)
			if shared_navigation!=null:
				var fine_cell:Vector2i=shared_navigation.land_cell(candidate)
				if shared_navigation.land.is_in_boundsv(fine_cell) and not shared_navigation.land.is_point_solid(fine_cell):node.position=candidate
			elif _nav.is_in_boundsv(cell) and not _nav.is_point_solid(cell): node.position = candidate
	if flat.length() <= step:
		node.position = target
		path.pop_front()
		if path.is_empty(): _arrive(f)
		return
	node.position += flat.normalized() * step
	node.position.y = _map.height_at(node.position.x, node.position.z)
	var heading := atan2(flat.x, flat.z)
	node.rotation.y = lerp_angle(node.rotation.y, heading, minf(delta * 9, 1))


# Пришли. Если цель - дверь, заходим внутрь; если площадь или поле, стоим.
func _arrive(f: Dictionary) -> void:
	if bool(f.get("enter", false)):
		f["state"] = "inside"
		f["wait"] = _rng.randf_range(3.0, 12.0)
		(f["node"] as Node3D).visible = false
		_play(f, "Idle")
	else:
		f["state"] = "wait"
		f["wait"] = _rng.randf_range(2.0, 9.0)
		# У стояния три вида: просто стоять, сидеть, хлопать. Три разных позы на
		# площади читаются людьми, одна - манекенами.
		_play(f, ["Standing", "Sitting", "Clapping", "Idle"][_rng.randi() % 4])


# Выбор следующей цели. Порядок один и тот же: дом -> работа -> площадь -> дом.
#
# Это и есть «осознанность»: маршрут повторяется, у каждого свои дом и работа,
# и по посёлку видно, куда человек идёт. Полноценного поиска пути тут нет и не
# нужно - здания стоят на равнине, а стены обходятся выталкиванием.
func _depart(f: Dictionary) -> void:
	var node: Node3D = f["node"]
	var stage := int(f["stage"])
	var goal = null
	var enter := true
	match stage:
		0:
			goal = f["job"]
			if goal == null:
				goal = _near(node.position, _doors)
		1:
			# Между работой и домом - прогулка: площадь, чужое крыльцо или
			# просто открытое место неподалёку.
			if _rng.randf() < 0.45:
				goal = _stroll(node.position)
				enter = false
			else:
				goal = _near(node.position, _doors)
		_:
			goal = f["home"]
			if goal == null:
				goal = _near(node.position, _homes if not _homes.is_empty() else _doors)
	f["stage"] = (stage + 1) % 3

	var to: Vector3 = node.position
	if goal is Dictionary:
		to = goal["pos"]
	elif goal is Vector3:
		to = goal
	else:
		enter = false
	# Цель за морем или слишком далеко - идти туда по прямой значило бы шагать
	# по волнам. Проверяется и САМА ЦЕЛЬ: у верфи дверь выходит на помост, то
	# есть стоит над водой, и без этой проверки горожанин уходил бы в море.
	if to.distance_to(node.position) > 34.0 or _map.height_at(to.x, to.z) <= 0.05:
		to = _stroll(node.position)
		enter = false

	var route := _route(node.position, to)
	if route.is_empty():
		f["state"] = "wait"
		f["wait"] = _rng.randf_range(1.5, 3.0)
		_play(f, "Idle")
		return
	f["route"] = route
	f["from"] = node.position
	f["to"] = route.back()
	f["enter"] = enter
	f["dur"] = maxf(to.distance_to(node.position) / float(f["speed"]), 0.5)
	f["t"] = 0.0
	f["state"] = "walk"
	_play(f, "Walk")


# Ближайшая из дверей, но не та, у которой стоим.
func _near(from: Vector3, list: Array):
	var best = null
	var best_d := INF
	for d in list:
		var v: Vector3 = d["pos"]
		var dist := v.distance_to(from)
		if dist < 1.2 or dist > 34.0:
			continue
		if dist < best_d:
			best_d = dist
			best = d
	return best


# Точка для прогулки: открытое место в нескольких шагах, обязательно на суше и
# не внутри чужого дома.
func _stroll(from: Vector3) -> Vector3:
	for tries in 12:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(2.5, 9.0)
		var p := from + Vector3(cos(a) * r, 0.0, sin(a) * r)
		if _map.height_at(p.x, p.z) <= 0.15:
			continue
		var cell := _map.cell_at(p.x, p.z)
		if _solid.has(cell):
			continue
		return Vector3(p.x, _map.height_at(p.x, p.z), p.z)
	return from


# Grid rebuilt only when the settlement changes. Engine A* avoids walls and water;
# diagonal corner cutting is forbidden so a shoulder cannot pass through a wall.
func _rebuild_navigation() -> void:
	if not _nav_ready: return
	for y in IslandMap.CELLS:
		for x in IslandMap.CELLS:
			var cell := Vector2i(x,y)
			var p := _map.cell_center(x,y)
			_nav.set_point_solid(cell, _solid.has(cell) or _map.height_at(p.x,p.z) <= .15 or _map.cell_slope(x,y) > .65)
	for f in _folk:
		if f["state"] == "walk":
			f["state"] = "wait"
			f["wait"] = .25
			_play(f, "Idle")


func _walkable_near(p: Vector3) -> Vector2i:
	var center := _map.cell_at(p.x,p.z)
	var best := Vector2i(-1,-1)
	var dist := INF
	for y in range(-3,4):
		for x in range(-3,4):
			var cell := center + Vector2i(x,y)
			if not _nav.is_in_boundsv(cell) or _nav.is_point_solid(cell): continue
			var point := _map.cell_center(cell.x,cell.y)
			point.y = _map.height_at(point.x,point.z)
			var d := point.distance_squared_to(p)
			if d < dist: best = cell; dist = d
	return best


func _route(from: Vector3, to: Vector3) -> Array:
	if shared_navigation!=null:return shared_navigation.route(from,to)
	var a := _walkable_near(from)
	var b := _walkable_near(to)
	if a.x < 0 or b.x < 0: return []
	var ids := _nav.get_id_path(a,b)
	var result: Array = []
	for id in ids:
		var p := _map.cell_center(id.x,id.y)
		p.y = _map.height_at(p.x,p.z)
		result.append(p)
	return result
