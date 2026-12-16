extends SceneTree
func _initialize():call_deferred("run")
func run():
	var failed:=false
	for seed_value in [1907,42,2026,713]:
		var scene:Node3D=load("res://scenes/islands.tscn").instantiate()
		scene.get_node("Archipelago").world_seed=seed_value
		root.add_child(scene)
		await process_frame
		var g=scene.get_node("Strategy")
		g.set_process(false)
		var beach:Dictionary=g.navigation.landing(g.enemy_center,g.player_center)
		var main:Vector2i=g.map.cell_at(g.enemy_center.x,g.enemy_center.z)
		var valid:bool=g.map.cell_main[main.y*160+main.x]==0 and not beach.is_empty()
		print("SEED ",seed_value," enemy ",g.enemy_center," reachable ",valid)
		if not valid:failed=true
		scene.queue_free();await process_frame
	quit(1 if failed else 0)
