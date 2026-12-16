extends RefCounted

const SIZES := {"house": Vector2(2.5,2.5), "farm": Vector2(3.7,3.7), "mill": Vector2(2.6,2.6),
	"sawmill": Vector2(3.7,3.7), "quarry": Vector2(3.7,3.7), "market": Vector2(3.7,3.7),
	"barracks": Vector2(3.7,3.7), "tower": Vector2(2.5,2.5), "forester": Vector2(2.7,2.6), "dock": Vector2(3.4,6.4)}

static func size_for(id: String) -> Vector2:
	return SIZES.get(id, Vector2(2.5,2.5))

static func point(center: Vector3, yaw: float, x: float, z: float) -> Vector3:
	return center + Basis(Vector3.UP,yaw) * Vector3(x,0,z)

static func base_height(map, id: String, pos: Vector3, yaw: float) -> float:
	var height:float=map.height_at(pos.x,pos.z)
	if id=="dock":
		height=.12
		for x in [-1.0,0.0,1.0]:
			var rear:=point(pos,yaw,x,-2.0)
			height=maxf(height,map.height_at(rear.x,rear.z)-.36)
	else:
		for corner in corners(pos,yaw,size_for(id)):
			height=maxf(height,map.height_at(corner.x,corner.y))
		height-=.05
	return height

static func corners(center: Vector3, yaw: float, size: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		var p := point(center,yaw,q.x*size.x*.5,q.y*size.y*.5)
		out.append(Vector2(p.x,p.z))
	return out

static func overlap(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	# Separating axis theorem: arbitrary rotation, including 1-degree increments.
	for polygon in [a,b]:
		for i in 2:
			var side: Vector2 = polygon[i+1]-polygon[i]
			var axis := Vector2(-side.y,side.x).normalized()
			var amin := INF
			var amax := -INF
			var bmin := INF
			var bmax := -INF
			for p in a: amin=minf(amin,p.dot(axis)); amax=maxf(amax,p.dot(axis))
			for p in b: bmin=minf(bmin,p.dot(axis)); bmax=maxf(bmax,p.dot(axis))
			if amax < bmin + .03 or bmax < amin + .03: return false
	return true

static func shore_yaw(map, p: Vector3) -> float:
	var dx: float = map.height_at(p.x+.6,p.z)-map.height_at(p.x-.6,p.z)
	var dz: float = map.height_at(p.x,p.z+.6)-map.height_at(p.x,p.z-.6)
	return atan2(-dx,-dz)

static func terrain_reason(map, id: String, center: Vector3, yaw: float) -> String:
	var size := size_for(id)
	var lowest := INF
	var highest := -INF
	for zi in 7:
		for xi in 5:
			var p := point(center,yaw,(xi/4.0-.5)*size.x,(zi/6.0-.5)*size.y)
			if absf(p.x)>100 or absf(p.z)>100: return "За границей карты"
			var h: float = map.height_at(p.x,p.z)
			lowest=minf(lowest,h); highest=maxf(highest,h)
			if id != "dock" and h <= .13: return "Нужна суша под всей постройкой"
	if id == "dock":
		# Rear workshop on land, forward slipway and departure channel in navigable water.
		for x in [-1.0,0.0,1.0]:
			var rear := point(center,yaw,x,-2.0)
			var front := point(center,yaw,x,2.7)
			if map.height_at(rear.x,rear.z)<.12: return "Мастерская должна стоять на суше · поверните верфь"
			if map.height_at(rear.x,rear.z)>1.45: return "Выберите пологий берег"
			if map.height_at(front.x,front.z)>-.18: return "Стапель должен выходить в море · автоповорот по берегу"
		var launch := point(center,yaw,0,4.5)
		if map.height_at(launch.x,launch.z)>-.30: return "Перед стапелем недостаточно глубины"
	elif highest-lowest > minf(size.x,size.y)*.28:
		return "Слишком большой уклон"
	return ""
