extends CanvasLayer

const MiniMap := preload("res://scripts/islands/strategy_minimap.gd")
const INK := Color("e3ede6")
const MUTED := Color("a1b4b1")
const ACCENT := Color("6dd6bb")
var game
var root:Control
var build_panel:PanelContainer
var inspector:PanelContainer
var settings:VBoxContainer
var cards:VBoxContainer
var details:VBoxContainer
var stock:Label
var objective:Label
var hint:Label
var toast:Label
var build_info:Label
var state:Label
var health:ProgressBar
var job:Label
var category := "Поселение"
var time := 0.0
var toast_time := 0.0
var angle:HSlider
var shore:CheckBox

func style(color := Color("142b32"), border := Color("345057")) -> StyleBoxFlat:
	var s:=StyleBoxFlat.new();s.bg_color=color;s.border_color=border;s.set_border_width_all(1);s.set_corner_radius_all(10)
	s.content_margin_left=14;s.content_margin_right=14;s.content_margin_top=9;s.content_margin_bottom=9;return s

func label(text: String, size := 14, color := INK) -> Label:
	var l:=Label.new();l.text=text;l.add_theme_font_size_override("font_size",size);l.add_theme_color_override("font_color",color);l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;return l

func button(text: String, action: Callable) -> Button:
	var b:=Button.new();b.text=text;b.custom_minimum_size.y=36;b.focus_mode=Control.FOCUS_NONE;b.pressed.connect(action);return b

func panel(parent:Node) -> PanelContainer:
	var p:=PanelContainer.new();p.add_theme_stylebox_override("panel",style());parent.add_child(p);return p

func column(parent:Node) -> VBoxContainer:
	var box:=VBoxContainer.new();box.add_theme_constant_override("separation",9);parent.add_child(box);return box

func _ready() -> void:
	root=Control.new();root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);root.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(root)
	var theme:=Theme.new();theme.default_font_size=14
	for state_name in ["normal","hover","pressed","disabled"]:
		theme.set_stylebox(state_name,"Button",style(Color("203c43") if state_name=="normal" else (Color("315c5e") if state_name!="disabled" else Color("192c30"))))
	theme.set_color("font_color","Button",INK);theme.set_color("font_hover_color","Button",Color.WHITE)
	theme.set_stylebox("panel","PanelContainer",style());theme.set_color("font_color","Label",INK);theme.set_color("font_color","CheckBox",INK);root.theme=theme
	var top:=panel(root);top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE);top.offset_left=16;top.offset_right=-16;top.offset_top=14;top.offset_bottom=74
	var top_row:=HBoxContainer.new();top_row.add_theme_constant_override("separation",20);top.add_child(top_row)
	var brand:=label("АРХИПЕЛАГ",19,ACCENT);brand.custom_minimum_size.x=145;top_row.add_child(brand)
	stock=label("",15);stock.size_flags_horizontal=Control.SIZE_EXPAND_FILL;top_row.add_child(stock)
	top_row.add_child(button("Строить · B",toggle_build))
	top_row.add_child(button("Наш остров",func():game.rig.focus_on(game.player_center)))
	top_row.add_child(button("Противник",func():game.rig.focus_on(game.enemy_center)))
	top_row.add_child(button("Меню",func():get_tree().change_scene_to_file("res://scenes/launcher.tscn")))
	build_panel=panel(root);build_panel.position=Vector2(16,90);build_panel.size=Vector2(290,435)
	var bc:=column(build_panel);bc.add_child(label("СТРОИТЕЛЬСТВО",12,ACCENT))
	var tabs:=HBoxContainer.new();bc.add_child(tabs)
	for text in ["Поселение","Море","Оборона"]:
		var b:=button(text,func():category=text;_cards());b.add_theme_font_size_override("font_size",12);b.size_flags_horizontal=Control.SIZE_EXPAND_FILL;tabs.add_child(b)
	var scroll:=ScrollContainer.new();scroll.custom_minimum_size=Vector2(230,120);scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;bc.add_child(scroll)
	cards=column(scroll);cards.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	settings=column(bc);settings.hide()
	settings.add_child(label("Размещение и поворот",13,MUTED))
	angle=HSlider.new();angle.min_value=0;angle.max_value=359;angle.step=1;angle.custom_minimum_size.y=22;angle.value_changed.connect(func(v):game.rotation_angle=deg_to_rad(v);game.auto_shore=false);settings.add_child(angle)
	shore=CheckBox.new();shore.text="Верфь: поперёк берега";shore.button_pressed=true;shore.toggled.connect(func(v):game.auto_shore=v);settings.add_child(shore)
	var grid:=CheckBox.new();grid.text="Привязка к сетке · 0,64";grid.toggled.connect(func(v):game.snap=v);settings.add_child(grid)
	build_info=label("Выберите здание. Положение свободное.\nR / Shift+R — поворот, Esc — отмена.",12,MUTED);bc.add_child(build_info)
	inspector=panel(root);inspector.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT);inspector.offset_left=-302;inspector.offset_right=-16;inspector.offset_top=90;inspector.offset_bottom=540;inspector.hide()
	var detail_scroll:=ScrollContainer.new();detail_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;inspector.add_child(detail_scroll)
	details=column(detail_scroll);details.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var map_panel:=panel(root);map_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT);map_panel.offset_left=16;map_panel.offset_right=306;map_panel.offset_top=-176;map_panel.offset_bottom=-16
	var mc:=column(map_panel);mc.add_child(label("КАРТА · клик для перехода",11,MUTED));var minimap:=Control.new();minimap.set_script(MiniMap);minimap.set("game",game);minimap.custom_minimum_size=Vector2(192,112);minimap.size_flags_horizontal=Control.SIZE_EXPAND_FILL;mc.add_child(minimap)
	var bottom:=panel(root);bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE);bottom.offset_left=322;bottom.offset_right=-16;bottom.offset_top=-70;bottom.offset_bottom=-16
	var bottom_column:=column(bottom);objective=label("Верфь → отряд → корабль → высадка",13,ACCENT);bottom_column.add_child(objective)
	hint=label("ЛКМ — выбрать · Shift+клик — добавить · Delete — удалить · СКМ/WASD — камера · ПКМ — обзор",11,MUTED);bottom_column.add_child(hint)
	toast=label("",15,INK);toast.position=Vector2(324,86);toast.size=Vector2(610,50);root.add_child(toast)
	game.changed.connect(_changed);game.selection_updated.connect(_selection);game.message.connect(func(text):toast.text=text;toast_time=5)
	get_viewport().size_changed.connect(_resize);_cards();_resize()

func _resize() -> void:
	var h:=get_viewport().get_visible_rect().size.y
	build_panel.size.y=maxf(400,h-285)
	# Keep the map below the build palette on the standard 720p viewport.

func toggle_build() -> void:
	build_panel.visible=not build_panel.visible

func _cards() -> void:
	for child in cards.get_children():child.queue_free()
	var ids:Array={"Поселение":["house","farm","forester","sawmill","quarry","mill","market"],"Море":["dock"],"Оборона":["barracks","tower"]}[category]
	for id in ids:
		var spec:Dictionary=game.builder.type_by_id(id)
		var cost:=[]
		for resource in spec["cost"]:cost.append(str(spec["cost"][resource])+" "+{"wood":"дер.","stone":"кам.","gold":"зол.","food":"еды"}[resource])
		var b:=button(spec["title"]+"\n"+" · ".join(cost)+"   |   "+str(int(spec["build_time"]))+" с",func():game.start_build(id))
		b.toggle_mode=true;b.set_meta("building_id",id)
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT;b.custom_minimum_size.y=60;b.add_theme_font_size_override("font_size",12)
		var path="res://assets/icons/"+id+".png"
		if ResourceLoader.exists(path):b.icon=load(path);b.expand_icon=true;b.add_theme_constant_override("icon_max_width",38)
		cards.add_child(b)

func _changed() -> void:
	for card in cards.get_children():
		if card is Button:card.set_pressed_no_signal(card.get_meta("building_id","")==game.build_id)
	angle.set_value_no_signal(fposmod(rad_to_deg(game.rotation_angle),360));shore.set_pressed_no_signal(game.auto_shore)

func _selection() -> void:
	for child in details.get_children():child.queue_free()
	state=null;health=null;job=null
	inspector.visible=not game.selected.is_empty()
	if game.selected.is_empty():return
	if game.selected.size()>1:
		details.add_child(label("ВЫДЕЛЕНО ОБЪЕКТОВ",11,ACCENT));details.add_child(label(str(game.selected.size()),26));details.add_child(label("Shift+клик меняет состав выделения.",13,MUTED));details.add_child(button("Удалить выбранные · Delete",game.delete_selected));return
	var e:Dictionary=game.selected[0]
	details.add_child(label("ВАШ ОБЪЕКТ" if e["team"]==0 else "ПРОТИВНИК",11,ACCENT if e["team"]==0 else Color("ec7965")))
	details.add_child(label(e["title"],23))
	if e.has("mm"):
		details.add_child(label("Можно освободить место для строительства. Лесник выращивает новые деревья рядом со своим домом.",14,MUTED));details.add_child(button("Удалить · Delete",game.delete_selected));return
	health=ProgressBar.new();health.custom_minimum_size.y=8;health.show_percentage=false;details.add_child(health)
	state=label("",13,MUTED);details.add_child(state)
	job=label("",13,ACCENT);details.add_child(job)
	if e["team"]==1:
		details.add_child(label("Отряды атакуют автоматически после высадки. Выберите корабль с бойцами и укажите этот остров как цель.",14,MUTED));return
	if e["kind"]=="barracks":
		for kind in ["infantry","archer"]:
			var spec:Dictionary=game.TROOPS[kind]
			var b:=button("Обучить: "+spec["title"]+" · "+str(int(spec["seconds"]))+" с",func():game.enqueue(e,kind));b.disabled=not game.usable(e);details.add_child(b)
		details.add_child(label("Пехота: 10 еды + 5 золота\nЛучники: 8 дерева + 10 еды + 8 золота\nОтряды защищаются сами. Управление — через приказ кораблю на высадку.",12,MUTED))
	elif e["kind"]=="dock":
		for kind in ["cutter","cog","transport"]:
			var spec:Dictionary=game.SHIPS[kind]
			var b:=button("%s · %d мест · %d с\n%d дерева + %d золота"%[spec["title"],spec["capacity"],spec["seconds"],spec["wood"],spec["gold"]],func():game.enqueue(e,kind,true));b.custom_minimum_size.y=52;b.disabled=not game.usable(e);details.add_child(b)
	elif e["kind"]=="ship":
		details.add_child(button("Погрузить отряд мгновенно",func():game.load_troops(e)))
		details.add_child(button("Указать цель атаки",func():game.attack_mode=true;game.message.emit("Кликните по вражескому объекту на острове");game.rig.focus_on(game.enemy_center)))
		details.add_child(button("Атаковать вражескую крепость",func():game.order_attack(e,game.enemy_center)))
		details.add_child(button("Вернуться к верфи",func():game.return_ship(e)))
	elif e["kind"] in game.TROOPS:
		details.add_child(label("Самостоятельный боец. Защищает союзников; после высадки идёт к цели атаки. Погрузка выполняется через корабль.",14,MUTED))
	else:
		var description:String={"citizen":"Ходит между домом, работой и площадью. Жители перемещаются самостоятельно по свободным проходам.","house":"Здесь живут островитяне.","farm":"Производит 4 еды каждые 10 с.","sawmill":"Производит 4 дерева каждые 10 с.","forester":"Даёт 3 дерева / 10 с. Каждые 30 с высаживает дерево на свободной земле в радиусе 7.","quarry":"Производит 4 камня / 10 с.","market":"Приносит 4 золота / 10 с.","mill":"Мельница поселения.","tower":"Автоматически выпускает стрелы по противнику. Дальность 11, урон 18, перезарядка 1,5 с.","capital":"Защитите ратушу. Её падение завершит игру."}.get(e["kind"],"")
		details.add_child(label(description,14,MUTED))
	if e["kind"]!="capital":details.add_child(button("Удалить / разобрать · Delete",game.delete_selected))

func _process(delta: float) -> void:
	toast_time-=delta;toast.visible=toast_time>0
	time+=delta
	if time<.15:return
	time=0
	settings.visible=game.build_id!="";shore.visible=game.build_id=="dock"
	_changed()
	_resize()
	if game.builder==null:return
	var s:Dictionary=game.builder.stock
	stock.text="Дерево %d    Камень %d    Еда %d    Золото %d"%[s.get("wood",0),s.get("stone",0),s.get("food",0),s.get("gold",0)]
	objective.text=game.result if game.result!="" else "Цель: захватить крепость другого острова · набрано бойцов: %d"%game._troops(0).size()
	if game.build_id!="":
		build_info.text=("Можно строить" if game.placement_reason=="" else game.placement_reason)+"\nУгол %d° · R/Shift+R · Esc отмена"%roundi(fposmod(rad_to_deg(game.rotation_angle),360))
		build_info.add_theme_color_override("font_color",ACCENT if game.placement_reason=="" else Color("f2907c"))
	elif game.attack_mode:build_info.text="Укажите вражеское здание. Высадка будет выбрана на доступном берегу."
	else:build_info.text="Свободное размещение и поворот.\nShift+клик — поставить ещё одно."
	if state==null or not is_instance_valid(state) or game.selected.size()!=1:return
	var e:Dictionary=game.selected[0]
	if not is_instance_valid(e.get("node")):state.text="Объект удалён";return
	var site:Dictionary=e.get("site",{})
	var hp:float=site.get("hp",e["hp"]);health.max_value=site.get("max_hp",e["max_hp"]);health.value=maxf(0,hp)
	var status:String=site.get("state",e["state"])
	state.text="Прочность %d / %d\n"%[maxf(0,hp),health.max_value]+{"done":"Работает","building":"Строится","burning":"Пожар","collapsing":"Разрушение","ruin":"Руины · можно очистить","idle":"Ожидание","sailing":"Идёт к цели","returning":"Возвращается","docked":"У верфи","anchored":"На якоре","embarked":"На борту"}.get(status,status)
	if status=="building":state.text+=" · "+game.builder.Lifecycle.time_label(site["build_seconds"]-site["t"])
	if e["kind"]=="ship":state.text+="\nБойцы на борту: %d / %d"%[e["crew"].size(),e["capacity"]]
	if e.has("site"):state.text+="\nПоворот %d°"%roundi(fposmod(rad_to_deg(e["node"].rotation.y),360))
	var jobs:Array=game.queues.get(e["id"],[])
	job.text="Заказов: %d · до готовности %s"%[jobs.size(),game.builder.Lifecycle.time_label(jobs[0]["remaining"])] if not jobs.is_empty() else ""

