extends Control
var game
var texture: ImageTexture
var seed_value := -1
var elapsed := 0.0

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_STOP
	tooltip_text="Клик по карте — переместить камеру"

func _process(delta: float) -> void:
	if game==null or game.map==null:return
	elapsed+=delta
	if elapsed<.3:return
	elapsed=0
	if seed_value!=game.map.seed:
		seed_value=game.map.seed
		var img:=Image.create(160,160,false,Image.FORMAT_RGB8)
		for y in 160:
			for x in 160:
				var h:float=game.map.cell_height(x,y)
				img.set_pixel(x,y,Color(.10,.21,.25) if h<0 else (Color(.63,.58,.39) if h<.6 else Color(.29,.40,.29)))
		texture=ImageTexture.create_from_image(img)
	queue_redraw()

func location(p: Vector3) -> Vector2:
	return Vector2((p.x+102.4)/204.8*size.x,(p.z+102.4)/204.8*size.y)

func _draw() -> void:
	if texture:draw_texture_rect(texture,Rect2(Vector2.ZERO,size),false)
	if game==null:return
	for e in game.entities.values():
		if not e.get("alive",false) or not is_instance_valid(e["node"]):continue
		var p:Vector2=location(e["node"].position)
		draw_circle(p,3.2 if e["kind"]=="capital" else 1.6,Color(.25,.90,.78) if e["team"]==0 else Color(.98,.37,.25))
	if game.rig:draw_arc(location(game.rig.position),7,0,TAU,24,Color(.93,.95,.85),1.4)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		var p:=Vector3(event.position.x/size.x*204.8-102.4,0,event.position.y/size.y*204.8-102.4)
		p.y=maxf(0,game.map.height_at(p.x,p.z));game.rig.focus_on(p);accept_event()
