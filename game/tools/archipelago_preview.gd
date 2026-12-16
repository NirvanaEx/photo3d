extends SceneTree

# Playable showcase; the regular launcher still starts a fresh settlement.
func _initialize() -> void:call_deferred("open_settlement")

func open_settlement() -> void:
 var game:Node3D=load("res://scenes/islands.tscn").instantiate()
 game.get_node("Archipelago").world_seed=1907
 game.get_node("Buildings").demo_village=16
 game.get_node("CameraRig/Arm/Camera3D").position.z=25
 root.add_child(game);current_scene=game
 var g=game.get_node("Strategy")
 var starting_stock:Dictionary=g.builder.stock.duplicate()
 var harbor:Dictionary={}
 for kind in ["dock","forester"]:
  var best:Dictionary={};var distance:=INF
  for y in range(3,157):
   for x in range(3,157):
    if g.map.cell_main[y*160+x]==0:continue
    var p:Vector3=g.navigation.world(Vector2i(x,y))
    if (kind=="dock" and absf(p.y)>.6) or (kind!="dock" and p.y<.4):continue
    var angle:float=g.Rules.shore_yaw(g.map,p) if kind=="dock" else deg_to_rad(25)
    var d:float=p.distance_squared_to(g.player_center)
    if d<distance and g.builder.check_at(kind,p,angle,false)=="":best={"p":p,"angle":angle};distance=d
  if best.is_empty():continue
  var site:Dictionary=g.builder.place_at(kind,best.p,best.angle)
  g.builder.Lifecycle.advance_construction(site,100);g.builder.settlement_changed.emit()
  if kind=="dock":harbor=g.entities[site.entity_id]
 g.builder.stock=starting_stock;g.builder.stock_changed.emit(starting_stock)
 if not harbor.is_empty():
  var launch:Vector3=g.Rules.point(harbor.node.position,harbor.node.rotation.y,0,4.5)
  var cell:Vector2i=g.navigation.nearest(launch,g.navigation.sea)
  launch=g.navigation.world(cell);launch.y=.08
  var ship:Dictionary=g.spawn_ship("cog",0,launch,harbor.id);ship.node.rotation.y=harbor.node.rotation.y
  for i in 6:g.spawn_troop("infantry" if i<3 else "archer",0,g.player_center+Vector3(4,0,3))
  g.rig.focus_on(harbor.node.position)
  g.select_entity(ship)
  g.message.emit("Готовы верфь, корабль и 6 бойцов · выберите «Погрузить отряд»")
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--shot="):
   for i in 90:await process_frame
   await RenderingServer.frame_post_draw
   root.get_texture().get_image().save_png(arg.substr(7));quit()
