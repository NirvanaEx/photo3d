extends Node3D

signal changed
signal selection_updated
signal message(text: String)

const Rules := preload("res://scripts/islands/placement_rules.gd")
const Navigation := preload("res://scripts/islands/strategy_navigation.gd")
const UI := preload("res://scripts/islands/strategy_ui.gd")
const SHIPS := {
	"cutter":{"title":"Лодья","capacity":6,"seconds":15.0,"wood":70,"gold":15,"hp":180.0,"speed":3.8},
	"cog":{"title":"Когг","capacity":12,"seconds":25.0,"wood":120,"gold":35,"hp":300.0,"speed":3.1},
	"transport":{"title":"Транспорт","capacity":24,"seconds":40.0,"wood":200,"gold":60,"hp":440.0,"speed":2.6}}
const TROOPS := {
	"infantry":{"title":"Пехотинец","seconds":6.0,"cost":{"food":10,"gold":5},"hp":90.0,"range":.5,"damage":12.0},
	"archer":{"title":"Лучник","seconds":8.0,"cost":{"wood":8,"food":10,"gold":8},"hp":55.0,"range":4.5,"damage":8.0}}

var world
var builder
var map
var camera: Camera3D
var rig
var navigation := Navigation.new()
var entities: Dictionary = {}
var selected: Array = []
var build_id := ""
var rotation_angle := 0.0
var auto_shore := true
var snap := false
var attack_mode := false
var ghost: Node3D
var ghost_material: StandardMaterial3D
var hover_point := Vector3.ZERO
var placement_reason := ""
var enemy_center := Vector3.ZERO
var player_center := Vector3.ZERO
var capitals: Dictionary = {}
var queues: Dictionary = {}
var projectiles: Array = []
var clock := 0.0
var tick := 0.0
var income_tick := 0.0
var raid_tick := 0.0
var reinforcement_tick := 0.0
var result := ""
var _next_id := 1
var _down := Vector2.ZERO
var _selection_visuals: Node3D
var _cache: Dictionary = {}
var ui: CanvasLayer

func _ready() -> void:
	world=get_parent().get_node("Archipelago")
	builder=get_parent().get_node("Buildings")
	rig=get_parent().get_node("CameraRig")
	camera=rig.get_node("Arm/Camera3D")
	rig.edge_pan=false
	world.set_process_unhandled_input(false)
	world.set_process(false)
	world.get_node("CellCursor").hide()
	var old_hud:=get_parent().get_node_or_null("HUD")
	if old_hud: old_hud.queue_free()
	_selection_visuals=Node3D.new();add_child(_selection_visuals)
	ui=CanvasLayer.new();ui.set_script(UI);ui.set("game",self);add_child(ui)
	builder.placed.connect(func(_id,_cell):_sync_buildings())
	builder.settlement_changed.connect(_sync_buildings)
	builder.notice.connect(func(text):message.emit(text))
	builder.refused.connect(func(text):message.emit(text))
	world.world_ready.connect(_begin_world)
	_begin_world(world.map)

func _begin_world(new_map) -> void:
	map=new_map
	for e in entities.values():
		if e.get("owned_node",false) and is_instance_valid(e["node"]): e["node"].queue_free()
	for projectile in projectiles:
		if is_instance_valid(projectile["node"]):projectile["node"].queue_free()
	entities.clear();selected.clear();queues.clear();projectiles.clear();capitals.clear()
	result="";raid_tick=0;reinforcement_tick=0
	navigation.setup(map)
	player_center=map.start_pos
	var capital:=get_parent().get_node("StartPoint") as Node3D
	capitals[0]=_register(capital,"capital",0,"Ратуша",Vector2(3.4,3.0),3.0,false)
	capitals[0]["hp"]=1200.0;capitals[0]["max_hp"]=1200.0
	# Select a genuinely separate island using the generator's flood-filled main mask.
	var score := -INF
	var coastal_regions:Dictionary={}
	for beach in navigation.beaches:
		var cell:Vector2i=navigation.land_cell(beach["land"])
		coastal_regions[navigation.regions.get(cell,-1)]=true
	for y in range(5,155):
		for x in range(5,155):
			var idx:=y*160+x
			if map.cell_main[idx]!=0 or not map.is_land(x,y):continue
			var region:int=navigation.regions.get(navigation.land_cell(navigation.world(Vector2i(x,y))),-1)
			if not coastal_regions.has(region) or navigation.region_sizes.get(region,0)<30:continue
			var p:=navigation.world(Vector2i(x,y))
			if p.y<.65 or map.cell_slope(x,y)>.25:continue
			var value:float=minf(p.y,2.0)-map.cell_slope(x,y)*5+minf(navigation.region_sizes.get(region,0),600)*.01
			if value>score:score=value;enemy_center=p
	var fort:=_model_root("res://assets/kits/archipelago/castle.glb",enemy_center)
	capitals[1]=_register(fort,"capital",1,"Крепость противника",Vector2(3.4,3.0),3,true)
	capitals[1]["hp"]=900.0;capitals[1]["max_hp"]=900.0
	_badge(fort,"ВРАЖЕСКИЙ ОСТРОВ",Color(.96,.42,.31),3.3)
	for i in 2:
		var p:=_dry(enemy_center+Vector3(4 if i==0 else -4,0,1))
		var tower:=_model_root("res://assets/kits/archipelago/tower.glb",p)
		_register(tower,"tower",1,"Дозорная башня",Vector2(1.6,1.6),3,true)
	for i in 6:spawn_troop("archer" if i%3==0 else "infantry",1,_dry(enemy_center+Vector3((i%3-1)*1.1,0,3+(i/3)*.8)))
	builder.blockers=[{"pos":player_center,"size":Vector2(3.8,3.8)},{"pos":enemy_center,"size":Vector2(3.8,3.8)}]
	world.clear_area(enemy_center,Vector2(6,6),0)
	_sync_buildings()
	get_parent().get_node("Citizens").shared_navigation=navigation
	selection_updated.emit();changed.emit()
	message.emit("Постройте верфь, обучите отряд и отправьте корабль к вражескому острову")

func _register(node: Node3D, kind: String, team: int, title: String, size: Vector2, height: float, owned: bool) -> Dictionary:
	var e:Dictionary={"id":_next_id,"node":node,"kind":kind,"team":team,"title":title,"size":size,"height":height,"hp":300.0,"max_hp":300.0,"alive":true,"state":"idle","cooldown":0.0,"owned_node":owned}
	_next_id+=1;entities[e["id"]]=e;return e

func _model_root(path: String, pos: Vector3, scale_factor := 1.0) -> Node3D:
	if not _cache.has(path):_cache[path]=load(path)
	var node:=Node3D.new();add_child(node);node.position=pos
	var model:Node3D=_cache[path].instantiate();model.scale=Vector3.ONE*scale_factor;node.add_child(model)
	return node

func _sync_buildings() -> void:
	if map==null:return
	for site in builder._sites.values():
		if site.has("entity_id") and entities.has(site["entity_id"]):continue
		var spec:Dictionary=builder.type_by_id(site["type"])
		var e:=_register(site["root"],site["type"],0,spec["title"],site.get("size",Rules.size_for(site["type"])),2.4,false)
		e["site"]=site;site["entity_id"]=e["id"]
		if site["type"]=="tower":site["hp"]=450.0;site["max_hp"]=450.0
	for e in entities.values():
		if e.has("site") and not is_instance_valid(e["node"]):e["alive"]=false
	_update_land_obstacles()
	selection_updated.emit();changed.emit()

func _update_land_obstacles() -> void:
	navigation.reset_obstacles()
	for site in builder._sites.values():
		navigation.block_footprint(site["root"].position,site["size"],site["root"].rotation.y)
	for e in entities.values():
		if e["alive"] and not e.has("site") and e["kind"] in ["capital","tower"]:
			navigation.block_footprint(e["node"].position,e["size"],e["node"].rotation.y)
	navigation.rebuild_regions()

func _dry(p: Vector3) -> Vector3:
	var cell:=navigation.nearest(p,navigation.land)
	return navigation.land_world(cell) if cell.x>=0 else p

func _badge(node: Node3D, text: String, color: Color, height: float) -> Label3D:
	var label:=Label3D.new();label.text=text;label.modulate=color;label.font_size=32;label.pixel_size=.004
	label.pixel_size=.007
	label.position.y=height;label.billboard=BaseMaterial3D.BILLBOARD_ENABLED;node.add_child(label);return label

func spawn_troop(kind: String, team: int, pos: Vector3) -> Dictionary:
	var spec:Dictionary=TROOPS[kind]
	var standing:=_dry(pos)
	for attempt in 24:
		if not _troops(team).any(func(e):return e["node"].position.distance_to(standing)<.30):break
		var a:=attempt*2.4
		standing=_dry(pos+Vector3(cos(a),0,sin(a))*(.7+attempt*.09))
	var node:=_model_root("res://assets/kits/islands_v2/"+kind+".glb",standing,1.0/3.5)
	var e:=_register(node,kind,team,spec["title"],Vector2(.25,.25),.53,true)
	e["hp"]=spec["hp"];e["max_hp"]=spec["hp"];e["route"]=[];e["order"]=false;e["repath"]=0.0
	var anim:=node.find_child("AnimationPlayer",true,false) as AnimationPlayer
	e["anim"]=anim
	if anim:
		for name in anim.get_animation_list():anim.get_animation(name).loop_mode=Animation.LOOP_NONE if String(name).ends_with("Death") else Animation.LOOP_LINEAR
	for mi in node.find_children("*","MeshInstance3D",true,false):
		for i in mi.mesh.get_surface_count():
			var source:Material=mi.mesh.surface_get_material(i)
			if source is StandardMaterial3D and source.resource_name.begins_with("Shirt"):
				var m:StandardMaterial3D=source.duplicate();m.albedo_color=Color(.16,.34,.43) if team==0 else Color(.48,.13,.09);mi.set_surface_override_material(i,m)
	_anim(e,"Idle");return e

func spawn_ship(kind: String, team: int, pos: Vector3, dock_id := -1) -> Dictionary:
	var spec:Dictionary=SHIPS[kind]
	var node:=_model_root("res://assets/kits/islands_v2/ship_"+kind+".glb",pos)
	var e:=_register(node,"ship",team,spec["title"],Vector2(1.4,3.5),2.7,true)
	e.merge({"class":kind,"capacity":spec["capacity"],"hp":spec["hp"],"max_hp":spec["hp"],"crew":[],"route":[],"dock_id":dock_id,"speed":spec["speed"],"state":"docked","home":pos},true)
	e["label"]=_badge(node,"0 / %d"%spec["capacity"],Color(.69,.88,.90) if team==0 else Color(.96,.40,.28),2.8)
	changed.emit();return e

func _anim(e: Dictionary, clip: String) -> void:
	var ap:AnimationPlayer=e.get("anim")
	if not ap:return
	for name in ap.get_animation_list():
		if String(name).ends_with(clip) and ap.current_animation!=name:ap.play(name,.15);return

func _process(delta: float) -> void:
	if map==null:return
	clock+=delta
	if build_id!="":_update_ghost()
	_update_queues(delta)
	_update_ships(delta)
	_update_projectiles(delta)
	for e in entities.values():
		if not e["alive"] or not is_instance_valid(e["node"]):continue
		if e["kind"] in TROOPS and e["state"]!="embarked":_move_unit(e,delta)
	tick+=delta;income_tick+=delta;raid_tick+=delta;reinforcement_tick+=delta
	if tick>=.2:
		_combat(tick);tick=0;_redraw_selection()
	if income_tick>=10:_income();income_tick=0
	if reinforcement_tick>=35 and result=="":
		reinforcement_tick=0
		if _troops(1).size()<14:spawn_troop("archer" if int(clock)%2 else "infantry",1,_dry(enemy_center+Vector3(2,0,3)))
	if raid_tick>=90 and result=="":raid_tick=0;_bot_raid()

func _income() -> void:
	for e in entities.values():
		if not usable(e) or e["team"]!=0:continue
		var resource:String={"farm":"food","sawmill":"wood","forester":"wood","quarry":"stone","market":"gold"}.get(e["kind"],"")
		if resource!="":builder.stock[resource]+=4 if e["kind"]!="forester" else 3
		if e["kind"]=="forester" and int(clock/10)%3==0:_plant_sapling(e)
	builder.stock_changed.emit(builder.stock);changed.emit()

func _plant_sapling(e: Dictionary) -> void:
	if int(e.get("planted",0))>=8:return
	for attempt in 12:
		var a:=randf()*TAU
		var p:Vector3=e["node"].position+Vector3(cos(a),0,sin(a))*randf_range(3,7)
		var c:Vector2i=map.cell_at(p.x,p.z)
		if not map.inside(c.x,c.y) or builder._taken.has(c) or map.cell_tree[c.y*160+c.x]!=0 or map.cell_height(c.x,c.y)<.5:continue
		p.y=map.height_at(p.x,p.z)
		world._add_multimesh(world.get_node("Trees"),"islands_v2/oak.glb",[Transform3D(Basis().scaled(Vector3.ONE*.55),p)])
		map.cell_tree[c.y*160+c.x]=1;e["planted"]=int(e.get("planted",0))+1;return

func usable(e: Dictionary) -> bool:
	return e.get("alive",false) and is_instance_valid(e.get("node")) and (not e.has("site") or e["site"]["state"]=="done")

func _pay(cost: Dictionary) -> bool:
	for r in cost:
		if builder.stock.get(r,0)<cost[r]:message.emit("Не хватает ресурсов");return false
	for r in cost:builder.stock[r]-=cost[r]
	builder.stock_changed.emit(builder.stock);return true

func enqueue(e: Dictionary, kind: String, ship := false) -> bool:
	if not usable(e) or e["team"]!=0:return false
	if e["kind"]!=("dock" if ship else "barracks"):return false
	var jobs:Array=queues.get(e["id"],[])
	if jobs.size()>=5:message.emit("В очереди уже пять заказов");return false
	var spec:Dictionary=SHIPS[kind] if ship else TROOPS[kind]
	var cost:Dictionary={"wood":spec["wood"],"gold":spec["gold"]} if ship else spec["cost"]
	if not _pay(cost):return false
	jobs.append({"kind":kind,"ship":ship,"remaining":spec["seconds"],"duration":spec["seconds"],"cost":cost.duplicate()})
	queues[e["id"]]=jobs;message.emit("Заказ принят: "+spec["title"]);selection_updated.emit();return true

func _update_queues(delta: float) -> void:
	for id in queues.keys():
		var e:Dictionary=entities.get(id,{})
		var jobs:Array=queues[id]
		if not usable(e):
			# Interrupted production refunds unfulfilled orders, including the current one.
			for job in jobs:
				for r in job["cost"]:builder.stock[r]+=job["cost"][r]
			if is_instance_valid(e.get("progress")):e["progress"].text=""
			queues.erase(id);continue
		if jobs.is_empty():continue
		jobs[0]["remaining"]-=delta
		if not e.has("progress") or not is_instance_valid(e["progress"]):e["progress"]=_badge(e["node"],"",Color(.82,.88,.71),2.8)
		e["progress"].text=("Корабль" if jobs[0]["ship"] else "Обучение")+" · "+builder.Lifecycle.time_label(jobs[0]["remaining"])
		if jobs[0]["remaining"]>0:continue
		var job:Dictionary=jobs.pop_front()
		if job["ship"]:
			var p:=Rules.point(e["node"].position,e["node"].rotation.y,0,4.5)
			var cell:=navigation.nearest(p,navigation.sea)
			if cell.x<0:jobs.push_front(job);job["remaining"]=1;continue
			p=navigation.world(cell);p.y=.08
			# Berths fan out into navigable water; ships never spawn inside each other.
			for attempt in 30:
				var occupied:bool=entities.values().any(func(v):return v["alive"] and v["kind"]=="ship" and v["node"].position.distance_to(p)<3.5)
				if not occupied:break
				var offset:=Rules.point(e["node"].position,e["node"].rotation.y,((attempt%5)-2)*3.5,5.0+(attempt/5)*2.5)
				cell=navigation.nearest(offset,navigation.sea)
				if cell.x>=0:p=navigation.world(cell);p.y=.08
			var vessel:=spawn_ship(job["kind"],0,p,e["id"]);vessel["node"].rotation.y=e["node"].rotation.y
		else:spawn_troop(job["kind"],0,_dry(e["node"].position+Vector3(2,0,2)))
		message.emit("Готово: "+(SHIPS[job["kind"]]["title"] if job["ship"] else TROOPS[job["kind"]]["title"]))
		if jobs.is_empty():e["progress"].text=""
		selection_updated.emit();changed.emit()

func _troops(team: int) -> Array:
	return entities.values().filter(func(e):return e["alive"] and e["team"]==team and e["kind"] in TROOPS and e["state"]!="embarked")

func load_troops(ship: Dictionary) -> int:
	if not usable(ship) or ship["kind"]!="ship" or ship["state"] not in ["docked","anchored"]:return 0
	var dock:Dictionary=entities.get(ship["dock_id"],{})
	if not usable(dock) or ship["node"].position.distance_to(ship["home"])>5:
		message.emit("Погрузка доступна у своей верфи · верните корабль домой");return 0
	var count:=0
	for troop in _troops(ship["team"]):
		if ship["crew"].size()>=ship["capacity"]:break
		var approach:=Rules.point(dock["node"].position,dock["node"].rotation.y,0,-4.0)
		if navigation.route(troop["node"].position,approach).is_empty():continue
		troop["state"]="embarked";troop["node"].hide();troop["route"]=[];ship["crew"].append(troop["id"]);count+=1
	message.emit("Погружено: %d · на борту %d/%d"%[count,ship["crew"].size(),ship["capacity"]]);selection_updated.emit();return count

func order_attack(ship: Dictionary, target: Vector3) -> bool:
	if not usable(ship) or ship["kind"]!="ship" or ship["crew"].is_empty():message.emit("Сначала погрузите отряд на корабль");return false
	var beach:=navigation.landing(target,ship["node"].position)
	if beach.is_empty():message.emit("Не найден безопасный морской путь и место высадки");return false
	ship["route"]=beach["route"];ship["landing"]=beach["land"];ship["target"]=target;ship["state"]="sailing"
	message.emit("Приказ принят: переход, высадка и атака");attack_mode=false;selection_updated.emit();return true

func return_ship(ship: Dictionary) -> void:
	var path:=navigation.route(ship["node"].position,ship["home"],true)
	if path.is_empty():message.emit("Путь к верфи недоступен");return
	ship["route"]=path;ship["state"]="returning";selection_updated.emit()

func _update_ships(delta: float) -> void:
	for e in entities.values():
		if not e["alive"] or e["kind"]!="ship":continue
		var node:Node3D=e["node"]
		node.position.y=.08+sin(clock*1.7+e["id"])*.035
		node.rotation.z=sin(clock*1.2+e["id"])*.012
		e["label"].text="%d / %d"%[e["crew"].size(),e["capacity"]]
		var path:Array=e["route"]
		if path.is_empty():continue
		var direction:Vector3=path[0]-node.position;direction.y=0
		if direction.length()<e["speed"]*delta:
			path.pop_front()
			if path.is_empty():
				if e["state"]=="sailing":
					for i in e["crew"].size():
						var troop:Dictionary=entities[e["crew"][i]]
						troop["node"].position=_dry(e["landing"]+Vector3((i%3-1)*.68,0,(i/3)*.68))
						troop["node"].show();troop["state"]="idle";troop["order"]=true;troop["objective"]=e["target"]
					e["crew"].clear();e["state"]="anchored";message.emit("Отряд высадился и атакует самостоятельно")
				else:e["state"]="docked"
				selection_updated.emit()
		else:
			node.position+=direction.normalized()*e["speed"]*delta
			node.rotation.y=lerp_angle(node.rotation.y,atan2(direction.x,direction.z),minf(delta*3,1))

func _move_unit(e: Dictionary, delta: float) -> void:
	var path:Array=e.get("route",[])
	if path.is_empty():return
	var node:Node3D=e["node"]
	var direction:Vector3=path[0]-node.position;direction.y=0
	if direction.length()<delta*.70:path.pop_front()
	else:
		node.position+=direction.normalized()*delta*.70;node.position.y=map.height_at(node.position.x,node.position.z)
		node.rotation.y=lerp_angle(node.rotation.y,atan2(direction.x,direction.z),minf(delta*9,1));_anim(e,"Walk")
	for other in _troops(e["team"]):
		if other==e:continue
		var separation:Vector3=node.position-other["node"].position;separation.y=0
		var distance:=separation.length()
		if distance<.001 or distance>.22:continue
		var candidate:=node.position+separation.normalized()*minf(.22-distance,delta*.35)
		var cell:=navigation.land_cell(candidate)
		if navigation.land.is_in_boundsv(cell) and not navigation.land.is_point_solid(cell):node.position=candidate

func _enemy_for(e: Dictionary, distance: float) -> Dictionary:
	var best:Dictionary={};var closest:=distance
	for target in entities.values():
		if not usable(target) or target["team"]==e["team"] or target["state"]=="embarked":continue
		var d:float=e["node"].position.distance_to(target["node"].position)
		if d<closest:closest=d;best=target
	return best

func _combat(delta: float) -> void:
	if result!="":return
	for e in entities.values():
		if not usable(e) or e["state"]=="embarked" or (e["kind"] not in TROOPS and e["kind"]!="tower"):continue
		e["cooldown"]-=delta
		var tower:bool=e["kind"]=="tower"
		var spec:Dictionary={} if tower else TROOPS[e["kind"]]
		var target:=_enemy_for(e,11.0 if tower else (35.0 if e.get("order",false) else 9.0))
		if target.is_empty():
			if not tower and e.get("order",false) and e.get("route",[]).is_empty():
				e["route"]=navigation.route(e["node"].position,e.get("objective",enemy_center))
			elif not tower and e.get("route",[]).is_empty():_anim(e,"Idle")
			continue
		var range_value:float=11.0 if tower else spec["range"]
		if target["kind"] not in TROOPS and target["kind"]!="ship":range_value+=target["size"].x*.45
		var d:float=e["node"].position.distance_to(target["node"].position)
		if d>range_value:
			if not tower:
				e["repath"]=float(e.get("repath",0))-delta
				if e["repath"]<=0:e["route"]=navigation.route(e["node"].position,target["node"].position);e["repath"]=2.0
			continue
		if not tower:e["route"]=[];_anim(e,"Attack")
		if e["cooldown"]>0:continue
		e["cooldown"]=1.5 if tower else 1.0
		if tower or e["kind"]=="archer":_arrow(e,target,18.0 if tower else spec["damage"])
		else:_hit(target,spec["damage"])

func _arrow(source: Dictionary, target: Dictionary, damage: float) -> void:
	var from:Vector3=source["node"].position+Vector3(0,2.0 if source["kind"]=="tower" else .36,0)
	var to:Vector3=target["node"].position+Vector3(0,.25,0)
	var arrow:=MeshInstance3D.new();var mesh:=CylinderMesh.new();mesh.top_radius=.007;mesh.bottom_radius=.010;mesh.height=.24;mesh.radial_segments=5;arrow.mesh=mesh
	var material:=StandardMaterial3D.new();material.albedo_color=Color(.60,.40,.14);arrow.material_override=material;add_child(arrow)
	projectiles.append({"node":arrow,"from":from,"to":to,"target":target,"damage":damage,"t":0.0,"duration":maxf(.15,from.distance_to(to)/9)})

func _update_projectiles(delta: float) -> void:
	for projectile in projectiles.duplicate():
		projectile["t"]+=delta
		var k:float=minf(1,projectile["t"]/projectile["duration"])
		var arrow:MeshInstance3D=projectile["node"]
		var from:Vector3=projectile["from"];var to:Vector3=projectile["to"]
		arrow.position=from.lerp(to,k)+Vector3.UP*sin(k*PI)*.40
		arrow.quaternion=Quaternion(Vector3.UP,(to-from).normalized())
		if k>=1:
			_hit(projectile["target"],projectile["damage"]);arrow.queue_free();projectiles.erase(projectile)

func _hit(e: Dictionary, damage: float) -> void:
	if not usable(e):return
	if e.has("site"):
		e["site"]["hp"]-=damage
		if e["site"]["hp"]<=0:builder.Lifecycle.collapse(e["site"]);builder.settlement_changed.emit()
		elif e["site"]["hp"]<e["site"]["max_hp"]*.20:builder._ignite(e["site"])
	else:
		e["hp"]-=damage
		if e["hp"]<=0:
			e["alive"]=false
			if e["kind"] in TROOPS:
				_anim(e,"Death")
				get_tree().create_timer(1.8).timeout.connect(func():
					if is_instance_valid(e["node"]):e["node"].hide())
			else:e["node"].hide()
			if e["kind"]=="ship":
				for id in e["crew"]:entities[id]["alive"]=false
			if e["kind"]=="capital":
				result="Победа · вражеская крепость захвачена" if e["team"]==1 else "Поражение · ратуша разрушена"
				message.emit(result);changed.emit()

func _bot_raid() -> void:
	if not capitals[1]["alive"]:return
	var troops:=_troops(1)
	if troops.size()<3:return
	var candidates:=navigation.beaches.duplicate()
	candidates.sort_custom(func(a,b):return a["land"].distance_squared_to(enemy_center)<b["land"].distance_squared_to(enemy_center))
	for beach in candidates.slice(0,20):
		if navigation.route(beach["land"],enemy_center).is_empty():continue
		var ship:=spawn_ship("cog",1,beach["sea"])
		for troop in troops.slice(0,4):troop["state"]="embarked";troop["node"].hide();ship["crew"].append(troop["id"])
		if order_attack(ship,player_center):message.emit("Разведка: противник отправил десант!")
		else:
			for id in ship["crew"]:entities[id]["state"]="idle";entities[id]["node"].show()
			ship["alive"]=false;ship["node"].hide()
		return

func start_build(id: String) -> void:
	build_id=id;attack_mode=false;builder.select(id)
	if is_instance_valid(ghost):ghost.queue_free()
	var spec:Dictionary=builder.type_by_id(id)
	ghost=_model_root("res://assets/kits/"+spec["body"],Vector3.ZERO)
	ghost_material=StandardMaterial3D.new();ghost_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;ghost_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	for mi in ghost.find_children("*","MeshInstance3D",true,false):mi.material_override=ghost_material;mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	selected.clear();selection_updated.emit();changed.emit()

func cancel() -> void:
	build_id="";attack_mode=false;builder.select("")
	if is_instance_valid(ghost):ghost.queue_free()
	ghost=null;changed.emit()

func ray_point(screen: Vector2) -> Vector3:
	var origin:=camera.project_ray_origin(screen);var direction:=camera.project_ray_normal(screen)
	var previous:=origin
	for i in 900:
		var point:=origin+direction*(i*1.0)
		if point.y<=maxf(0,map.height_at(point.x,point.z)):
			var low:=previous;var high:=point
			for j in 12:
				var mid:Vector3=(low+high)*.5
				if mid.y<=maxf(0,map.height_at(mid.x,mid.z)):high=mid
				else:low=mid
			return (low+high)*.5
		previous=point
	return Vector3(1000,0,1000)

func _update_ghost() -> void:
	hover_point=ray_point(get_viewport().get_mouse_position())
	if snap:hover_point.x=snappedf(hover_point.x,.64);hover_point.z=snappedf(hover_point.z,.64)
	if build_id=="dock" and auto_shore:rotation_angle=Rules.shore_yaw(map,hover_point)
	placement_reason=builder.check_at(build_id,hover_point,rotation_angle)
	if is_instance_valid(ghost):
		ghost.position=hover_point;ghost.rotation.y=rotation_angle
		ghost.position.y=Rules.base_height(map,build_id,hover_point,rotation_angle)
		ghost_material.albedo_color=Color(.22,.81,.60,.48) if placement_reason=="" else Color(.95,.28,.22,.48)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed:_down=event.position
			elif _down.distance_to(event.position)<7:
				if build_id!="":
					var site:Dictionary=builder.place_at(build_id,hover_point,rotation_angle)
					if not site.is_empty() and not event.shift_pressed:cancel();select_entity(entities[site["entity_id"]])
				elif attack_mode:
					var target:=pick(event.position)
					if not target.is_empty() and target.get("team",0)==1:
						for ship in selected:
							if ship["kind"]=="ship":order_attack(ship,target["node"].position)
					else:message.emit("Укажите объект на вражеском острове")
				else:select_entity(pick(event.position),event.shift_pressed)
		elif event.button_index==MOUSE_BUTTON_RIGHT and not event.pressed and not rig.turned():cancel()
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R:
				if build_id!="":auto_shore=false;rotation_angle+=deg_to_rad(-15 if event.shift_pressed else 15);changed.emit()
			KEY_ESCAPE:cancel();selected.clear();selection_updated.emit()
			KEY_DELETE:delete_selected()
			KEY_F:rig.focus_on(player_center)
			KEY_B:ui.toggle_build()

func pick(screen: Vector2) -> Dictionary:
	var origin:=camera.project_ray_origin(screen);var direction:=camera.project_ray_normal(screen)
	var best:Dictionary={};var distance:=INF
	for e in entities.values():
		if not e["alive"] or not is_instance_valid(e["node"]) or not e["node"].visible:continue
		var node:Node3D=e["node"]
		var dim:Vector2=e["size"]
		var basis:=Basis(Vector3.UP,-node.rotation.y)
		var hit=AABB(Vector3(-dim.x*.5,0,-dim.y*.5),Vector3(dim.x,e["height"],dim.y)).intersects_ray(basis*(origin-node.position),basis*direction)
		if hit is Vector3:
			var d:float=(hit-basis*(origin-node.position)).length()
			if d<distance:distance=d;best=e
	for folk in get_parent().get_node("Citizens")._folk:
		var node:Node3D=folk["node"]
		if not is_instance_valid(node) or not node.visible:continue
		var hit=AABB(node.position-Vector3(.12,0,.12),Vector3(.24,.53,.24)).intersects_ray(origin,direction)
		if hit is Vector3 and origin.distance_to(hit)<distance:
			distance=origin.distance_to(hit)
			best={"id":node.get_instance_id(),"node":node,"kind":"citizen","team":0,"title":"Житель","size":Vector2(.25,.25),"height":.53,"hp":30.0,"max_hp":30.0,"state":"idle","folk":folk,"alive":true}
	# Natural instances remain batched, but can be selected and removed individually.
	for parent in [world.get_node("Trees"),world.get_node("Props")]:
		for child in parent.get_children():
			if not child is MultiMeshInstance3D:continue
			var mm:MultiMesh=child.multimesh
			for i in mm.instance_count:
				var tr:=mm.get_instance_transform(i)
				if absf(tr.basis.determinant())<.00001:continue
				var tree:bool=parent.name=="Trees"
				var box:=AABB(tr.origin-Vector3(.35,0,.35),Vector3(.7,2.7 if tree else .4,.7))
				var hit=box.intersects_ray(origin,direction)
				if hit is Vector3 and origin.distance_to(hit)<distance:
					distance=origin.distance_to(hit);best={"id":-child.get_instance_id()-i,"kind":"tree" if tree else "nature","team":0,"title":"Дерево" if tree else "Растительность / камень","mm":mm,"index":i,"pos":tr.origin,"size":Vector2(.7,.7)}
	return best

func select_entity(e: Dictionary, additive := false) -> void:
	if not additive:selected.clear()
	if not e.is_empty():
		if selected.has(e):selected.erase(e)
		else:selected.append(e)
	selection_updated.emit();_redraw_selection()

func delete_selected() -> void:
	for e in selected:
		if e.get("team",0)!=0:continue
		if e.has("mm"):
			var tr:Transform3D=e["mm"].get_instance_transform(e["index"])
			e["mm"].set_instance_transform(e["index"],Transform3D(Basis().scaled(Vector3.ZERO),tr.origin))
			var c:Vector2i=map.cell_at(tr.origin.x,tr.origin.z)
			if map.inside(c.x,c.y):map.cell_tree[c.y*160+c.x]=0
		elif e.has("folk"):
			get_parent().get_node("Citizens")._folk.erase(e["folk"]);e["node"].queue_free()
		elif e.has("site"):builder.remove_site(e["site"])
		elif e["kind"]!="capital":_hit(e,100000)
	selected.clear();selection_updated.emit();changed.emit()

func _redraw_selection() -> void:
	for child in _selection_visuals.get_children():child.queue_free()
	for e in selected:
		var pos:Vector3=e.get("pos",Vector3.ZERO)
		if e.has("node"):
			if not is_instance_valid(e["node"]) or not e.get("alive",true):continue
			pos=e["node"].position
		var ring:=MeshInstance3D.new();var torus:=TorusMesh.new()
		var radius:float=maxf(.2,e["size"].length()*.4)
		torus.inner_radius=radius;torus.outer_radius=radius+.025;torus.rings=24;torus.ring_segments=4;ring.mesh=torus
		var m:=StandardMaterial3D.new();m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;m.albedo_color=Color(.2,.84,.78) if e["team"]==0 else Color(.95,.35,.25);ring.material_override=m
		ring.position=pos+Vector3(0,.08,0);_selection_visuals.add_child(ring)
