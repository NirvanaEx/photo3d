extends SceneTree

var scene:Node3D
var g
var failed:=false
var out:="D:/Projects/Personal/photo3d/data/"

func _initialize():call_deferred("run")
func check(value:bool,text:String):
	print(("PASS " if value else "FAIL ")+text)
	if not value:failed=true

func capture(name:String):
	for i in 15:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+"islands-v2-"+name+".png")

func view(p:Vector3,offset:Vector3):
	g.camera.global_position=p+offset;g.camera.look_at(p)

func spot(kind:String,angle:float) -> Vector3:
	var choices:Array=[]
	for y in range(3,157):
		for x in range(3,157):
			if g.map.cell_main[y*160+x]==0:continue
			var p:Vector3=g.navigation.world(Vector2i(x,y))+Vector3(.13,0,.27)
			p.y=g.map.height_at(p.x,p.z)
			if p.y<.3:continue
			if g.builder.check_at(kind,p,angle,false)=="":choices.append(p)
	choices.sort_custom(func(a,b):return a.distance_squared_to(g.player_center)<b.distance_squared_to(g.player_center))
	return choices[0] if not choices.is_empty() else Vector3(1000,0,1000)

func complete(site:Dictionary):
	g.builder.Lifecycle.advance_construction(site,100)
	g.builder.settlement_changed.emit()

func run():
	scene=load("res://scenes/islands.tscn").instantiate()
	scene.get_node("Archipelago").world_seed=1907
	scene.get_node("Buildings").demo_village=16
	root.add_child(scene);current_scene=scene
	for i in 8:await process_frame
	g=scene.get_node("Strategy");g.message.connect(func(t):print("NOTICE ",t));g.set_process(false);g.rig.set_process(false);g.builder.set_process(false)
	g.builder.stock={"wood":3000,"stone":1500,"gold":1500,"food":1500}
	check(g.entities.size()>=25,"settlement and enemy registered")
	check(g.navigation.route(g.player_center,g.enemy_center).is_empty(),"enemy occupies a separate island")
	check(g.ui.build_panel.size.y<500,"catalog fits above minimap at 720p")
	var p:=spot("forester",deg_to_rad(37))
	var wood:int=g.builder.stock.wood
	var site:Dictionary=g.builder.place_at("forester",p,deg_to_rad(37))
	check(not site.is_empty(),"free off-grid placement accepted")
	if site.is_empty():quit(1);return
	check(is_equal_approx(site.root.position.x,p.x) and is_equal_approx(site.root.rotation.y,deg_to_rad(37)),"exact position and 37 degree rotation preserved")
	check(g.builder.stock.wood==wood-45,"construction costs charged once")
	check(g.builder.check_at("house",p,0,false)!="","oriented building overlap rejected")
	g.builder.Lifecycle.advance_construction(site,3)
	check(site.scaffold.get_node("Progress").text.contains("11 с"),"remaining construction time shown above building")
	g.select_entity(g.entities[site.entity_id]);view(p+Vector3(0,.8,0),Vector3(6,6,8));await capture("construction")
	complete(site)
	check(site.state=="done","construction completes on time")
	var forest_e:Dictionary=g.entities[site.entity_id]
	view(site.root.position,Vector3(.01,18,.01))
	var click_point:Vector2=g.camera.unproject_position(site.root.position+Vector3(0,.5,0))
	var picked:Dictionary=g.pick(click_point)
	check(picked.get("id",-1)==forest_e.id,"ray selection finds the rotated building")
	for pressed in [true,false]:
		var click:=InputEventMouseButton.new();click.button_index=MOUSE_BUTTON_LEFT;click.position=click_point;click.pressed=pressed
		root.push_input(click)
		await process_frame
	check(g.selected.size()==1 and g.selected[0].id==forest_e.id,"left click opens selected building properties")
	wood=g.builder.stock.wood;g._income();check(g.builder.stock.wood>wood,"forester produces wood")
	g._plant_sapling(forest_e);check(forest_e.get("planted",0)>0,"forester plants on available terrain")
	var docks:Array=[]
	for y in range(2,158):
		for x in range(2,158):
			var q:Vector3=g.navigation.world(Vector2i(x,y))
			if abs(q.y)>.6 or g.map.cell_main[y*160+x]==0:continue
			var a:float=g.Rules.shore_yaw(g.map,q)
			if g.builder.check_at("dock",q,a,false)=="":docks.append({"p":q,"a":a})
	docks.sort_custom(func(a,b):return a.p.distance_squared_to(g.player_center)<b.p.distance_squared_to(g.player_center))
	check(not docks.is_empty(),"valid coast sites found")
	if docks.is_empty():quit(1);return
	var d:Dictionary=docks[0]
	var docksite:Dictionary=g.builder.place_at("dock",d.p,d.a);complete(docksite)
	var dock:Dictionary=g.entities[docksite.entity_id]
	check(g.builder.check_at("dock",d.p,d.a+PI,false)!="","reversed sea-to-land shipyard rejected")
	var back:Vector3=g.Rules.point(d.p,d.a,0,-2)
	var front:Vector3=g.Rules.point(d.p,d.a,0,2.7)
	check(g.map.height_at(back.x,back.z)>.12 and g.map.height_at(front.x,front.z)<-.18,"shipyard spans land and sea")
	var barracks:Dictionary={}
	for e in g.entities.values():
		if e.kind=="barracks" and e.team==0:barracks=e;break
	if barracks.is_empty():
		var b:Dictionary=g.builder.place_at("barracks",spot("barracks",0),0);complete(b);barracks=g.entities[b.entity_id]
	for i in 8:
		check(g.enqueue(barracks,"infantry" if i%2==0 else "archer"),"train order accepted")
		g._update_queues(10)
	check(g._troops(0).size()==8,"eight soldiers trained")
	for kind in ["cutter","cog","transport"]:
		check(g.enqueue(dock,kind,true),kind+" ship order accepted")
		g._update_queues(50)
	var ships:Array=g.entities.values().filter(func(e):return e.kind=="ship" and e.team==0)
	check(ships.size()==3,"all three ship classes produced")
	var ship:Dictionary=ships[0]
	check(ships[0].capacity==6 and ships[1].capacity==12 and ships[2].capacity==24,"ship capacities 6 / 12 / 24")
	check(g.load_troops(ship)==6,"instant boarding respects six-seat capacity")
	check(g._troops(0).size()==2,"embarked soldiers removed from active land troops")
	check(ships[0].node.position.distance_to(ships[1].node.position)>3,"new ships use separate berths")
	g.select_entity(dock);view(dock.node.position+Vector3(0,.5,0),Vector3(7,8,10));await capture("shipyard")
	check(g.order_attack(ship,g.enemy_center),"attack order finds sailing route and landing beach")
	for i in 1800:
		g.clock+=.2;g._update_ships(.2)
		if ship.state=="anchored":break
	check(ship.state=="anchored" and ship.crew.is_empty(),"ship arrives and disembarks all troops")
	var landed:Array=g._troops(0).filter(func(e):return e.get("order",false))
	check(landed.size()==6,"landed troops receive autonomous attack objective")
	for soldier in landed:
		var c:Vector2i=g.map.cell_at(soldier.node.position.x,soldier.node.position.z)
		check(g.map.cell_main[c.y*160+c.x]==0 and g.map.height_at(soldier.node.position.x,soldier.node.position.z)>.15 and not g.navigation.land.is_point_solid(g.navigation.land_cell(soldier.node.position)),"troop landed on enemy dry land")
	g._combat(.3)
	check(landed.any(func(e):return not e.route.is_empty()),"troops path toward enemy without direct control")
	g.select_entity(ship);view(ship.node.position,Vector3(8,9,11));await capture("landing")
	var tower:Dictionary={}
	for e in g.entities.values():
		if e.kind=="tower" and e.team==0:tower=e;break
	var invader:Dictionary=g.spawn_troop("infantry",1,g._dry(tower.node.position+Vector3(4,0,0)))
	var hp:float=invader.hp
	g._combat(2)
	check(not g.projectiles.is_empty(),"defending tower fires physical arrow projectiles")
	g._update_projectiles(5)
	check(invader.hp<hp,"tower arrow damages enemy")
	g._bot_raid()
	check(g.entities.values().any(func(e):return e.kind=="ship" and e.team==1 and e.state=="sailing"),"enemy bot launches naval raid")
	g.return_ship(ship)
	for i in 1800:
		g.clock+=.2;g._update_ships(.2)
		if ship.state=="docked":break
	check(ship.state=="docked" and ship.node.position.distance_to(ship.home)<1.5,"ship returns to its home berth")
	# Render the four original character rigs together at their actual game scale.
	g.ui.hide();scene.get_node("Citizens").set_process(false)
	var stage:Vector3=g._dry(g.player_center+Vector3(4,0,4))
	g.world.clear_area(stage,Vector2(4,4),0)
	for i in 4:
		var model:Node3D=g._model_root("res://assets/kits/islands_v2/"+["villager_male","villager_female","infantry","archer"][i]+".glb",stage+Vector3((i-1.5)*.48,0,0),1.0/3.5)
		var ap:AnimationPlayer=model.find_child("AnimationPlayer",true,false)
		check(ap.has_animation("Walk") and ap.has_animation("Attack"),"new character rig imports movement and action clips")
		ap.play("Walk" if i==0 else "Idle")
	view(stage+Vector3(0,.25,0),Vector3(1.0,.65,2.7));await capture("people")
	g.ui.show()
	g.select_entity(forest_e);g.delete_selected();check(site.state=="collapsing","delete begins building dismantling")
	g.builder.Lifecycle.advance_collapse(site,3);check(site.state=="ruin","dismantling leaves removable rubble")
	g.select_entity(forest_e);g.delete_selected();check(not g.builder._sites.has(site.cell),"second delete clears rubble and footprint")
	var food_before:int=g.builder.stock.food
	g.enqueue(barracks,"infantry");g.builder.remove_site(barracks.site);g._update_queues(.1)
	check(g.builder.stock.food==food_before and not g.queues.has(barracks.id),"destroyed production building refunds pending orders")
	g._hit(g.capitals[1],2000)
	check(g.result.begins_with("Победа"),"enemy fortress defeat completes the match")
	print("STRATEGY_REVIEW "+("FAILED" if failed else "PASSED"));quit(1 if failed else 0)
