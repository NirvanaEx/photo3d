extends RefCounted

# Fine land cells preserve alleys between freely rotated buildings. Ships use a
# coarser grid with shoreline clearance; neither pathfinder crosses dry/wet terrain.
const LAND_CELLS:=320
const LAND_STEP:=.64
var land:=AStarGrid2D.new()
var sea:=AStarGrid2D.new()
var map
var beaches:Array=[]
var regions:Dictionary={}
var region_sizes:Dictionary={}
var terrain_regions:Dictionary={}
var land_base:=PackedByteArray()

func setup(world_map) -> void:
 map=world_map
 land.region=Rect2i(0,0,LAND_CELLS,LAND_CELLS)
 sea.region=Rect2i(0,0,160,160)
 for grid in [land,sea]:
  grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES;grid.update()
 land_base.resize(LAND_CELLS*LAND_CELLS)
 for y in LAND_CELLS:
  for x in LAND_CELLS:
   var p:=land_world(Vector2i(x,y))
   var blocked:bool=p.y<.15 or map.cell_slope(x/2,y/2)>1.25
   land_base[y*LAND_CELLS+x]=1 if blocked else 0
   land.set_point_solid(Vector2i(x,y),blocked)
 for y in 160:
  for x in 160:
   var p:=world(Vector2i(x,y))
   var blocked:=p.y>-.18
   for offset in [Vector2(.8,0),Vector2(-.8,0),Vector2(0,.8),Vector2(0,-.8)]:
    if map.height_at(p.x+offset.x,p.z+offset.y)>-.02:blocked=true
   sea.set_point_solid(Vector2i(x,y),blocked)
 beaches.clear()
 for y in range(2,158):
  for x in range(2,158):
   var cell:=Vector2i(x,y)
   if sea.is_point_solid(cell):continue
   for offset in [Vector2i(2,0),Vector2i(-2,0),Vector2i(0,2),Vector2i(0,-2)]:
    var shore:=world(cell+offset)
    if not land.is_point_solid(land_cell(shore)):
     beaches.append({"sea":world(cell),"land":shore});break
 rebuild_regions();terrain_regions=regions.duplicate()

func world(cell:Vector2i) -> Vector3:
 var p:Vector3=map.cell_center(cell.x,cell.y);p.y=map.height_at(p.x,p.z);return p

func land_cell(p:Vector3) -> Vector2i:
 return Vector2i(floori((p.x+102.4)/LAND_STEP),floori((p.z+102.4)/LAND_STEP))

func land_world(cell:Vector2i) -> Vector3:
 var p:=Vector3((cell.x+.5)*LAND_STEP-102.4,0,(cell.y+.5)*LAND_STEP-102.4)
 p.y=map.height_at(p.x,p.z);return p

func reset_obstacles() -> void:
 for y in LAND_CELLS:
  for x in LAND_CELLS:land.set_point_solid(Vector2i(x,y),land_base[y*LAND_CELLS+x]!=0)

func block_footprint(pos:Vector3,size:Vector2,yaw:float) -> void:
 var center:=land_cell(pos)
 var reach:=ceili(size.length()*.5/LAND_STEP)+1
 var inverse:=Basis(Vector3.UP,-yaw)
 for y in range(-reach,reach+1):
  for x in range(-reach,reach+1):
   var cell:=center+Vector2i(x,y)
   if not land.is_in_boundsv(cell):continue
   var local:=inverse*(land_world(cell)-pos)
   if absf(local.x)<size.x*.5+.10 and absf(local.z)<size.y*.5+.10:land.set_point_solid(cell)

func rebuild_regions() -> void:
 regions.clear();region_sizes.clear()
 var id:=0
 for y in LAND_CELLS:
  for x in LAND_CELLS:
   var start:=Vector2i(x,y)
   if regions.has(start) or land.is_point_solid(start):continue
   id+=1
   var queue:Array[Vector2i]=[start]
   regions[start]=id
   var index:=0
   while index<queue.size():
    var cell:=queue[index];index+=1
    for offset in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
     var next:Vector2i=cell+offset
     if not land.is_in_boundsv(next) or land.is_point_solid(next) or regions.has(next):continue
     regions[next]=id;queue.append(next)
   region_sizes[id]=queue.size()

func nearest(p:Vector3,grid:AStarGrid2D,reach:=12,required_region:=-1) -> Vector2i:
 var center:Vector2i=land_cell(p) if grid==land else map.cell_at(p.x,p.z)
 var best:=Vector2i(-1,-1);var distance:=INF
 for y in range(-reach,reach+1):
  for x in range(-reach,reach+1):
   var cell:=center+Vector2i(x,y)
   if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):continue
   if grid==land:
    var region:int=regions.get(cell,-1)
    if region_sizes.get(region,0)<12 or (required_region!=-1 and region!=required_region):continue
   var point:=land_world(cell) if grid==land else world(cell)
   var d:=Vector2(point.x-p.x,point.z-p.z).length_squared()
   if d<distance:distance=d;best=cell
 return best

func route(a:Vector3,b:Vector3,water:=false) -> Array:
 var grid:=sea if water else land
 var start:=nearest(a,grid)
 if start.x<0:return []
 var end:=nearest(b,grid,12,-1 if water else regions.get(start,-1))
 if end.x<0:return []
 var ids:=grid.get_id_path(start,end)
 var out:Array=[]
 for cell in ids:
  var p:=world(cell) if water else land_world(cell)
  if water:p.y=.08
  out.append(p)
 return out

func landing(target:Vector3,from:Vector3) -> Dictionary:
 var candidates:=beaches.duplicate()
 candidates.sort_custom(func(a,b):return a["land"].distance_squared_to(target)<b["land"].distance_squared_to(target))
 for i in mini(100,candidates.size()):
  var beach:Dictionary=candidates[i]
  if beach["land"].distance_to(target)>45:break
  var walking:=route(beach["land"],target)
  if walking.is_empty() or walking[-1].distance_to(target)>6:continue
  var sailing:=route(from,beach["sea"],true)
  if not sailing.is_empty():
   var result:=beach.duplicate();result["route"]=sailing;return result
 return {}
