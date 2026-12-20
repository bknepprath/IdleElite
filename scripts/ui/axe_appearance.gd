extends RefCounted

const PART_ORDER := ["handle","head","grip","sharpening","gem"]
const PART_RECTS := {
	"handle":Rect2(200,106,48,356),
	"head":Rect2(196,82,210,160),
	"grip":Rect2(192,318,64,108),
	"sharpening":Rect2(353,95,40,170),
	"gem":Rect2(240,104,48,48)
}
const TEXTURES := {
	"handle":[preload("res://assets/content/woodcutting/groves/axe-parts/handle-0.png"),preload("res://assets/content/woodcutting/groves/axe-parts/handle-1.png"),preload("res://assets/content/woodcutting/groves/axe-parts/handle-2.png"),preload("res://assets/content/woodcutting/groves/axe-parts/handle-3.png")],
	"head":[preload("res://assets/content/woodcutting/groves/axe-parts/head-0.png"),preload("res://assets/content/woodcutting/groves/axe-parts/head-1.png"),preload("res://assets/content/woodcutting/groves/axe-parts/head-2.png"),preload("res://assets/content/woodcutting/groves/axe-parts/head-3.png")],
	"grip":[preload("res://assets/content/woodcutting/groves/axe-parts/grip-0.png"),preload("res://assets/content/woodcutting/groves/axe-parts/grip-1.png"),preload("res://assets/content/woodcutting/groves/axe-parts/grip-2.png"),preload("res://assets/content/woodcutting/groves/axe-parts/grip-3.png")],
	"sharpening":[preload("res://assets/content/woodcutting/groves/axe-parts/sharpening-0.png"),preload("res://assets/content/woodcutting/groves/axe-parts/sharpening-1.png"),preload("res://assets/content/woodcutting/groves/axe-parts/sharpening-2.png"),preload("res://assets/content/woodcutting/groves/axe-parts/sharpening-3.png")],
	"gem":[preload("res://assets/content/woodcutting/groves/axe-parts/gem-0.png"),preload("res://assets/content/woodcutting/groves/axe-parts/gem-1.png"),preload("res://assets/content/woodcutting/groves/axe-parts/gem-2.png"),preload("res://assets/content/woodcutting/groves/axe-parts/gem-3.png")]
}
const FINISH := [1.0,.94,1.06,.93,1.0,1.07,.92,1.0,1.08]
const HEAD_PIVOT := Vector2(224,125)
const HEAD_ANGLE := -PI/9.0
const PRESENTATION_PIVOT := Vector2(280,260)
const PRESENTATION_ANGLE := PI/9.0
const CANONICAL_GRIP := Vector2(224,340)
const CANONICAL_CONTACT := Vector2(395.975,97.472)
const WORKER_TOOL_SCALE := .5
const CHOP_GRIPS := [Vector2(220,190),Vector2(445,438),Vector2(443,445)]
const CHOP_CONTACTS := [Vector2(58,220),Vector2(604,464),Vector2(602,515)]
const WALK_GRIPS := [Vector2(284,433),Vector2(279,439),Vector2(278,437),Vector2(278,418),Vector2(284,433),Vector2(279,439),Vector2(278,437),Vector2(278,418)]
const WALK_CONTACTS := [Vector2(414,460),Vector2(410,465),Vector2(411,466),Vector2(408,441),Vector2(414,460),Vector2(410,465),Vector2(411,466),Vector2(408,441)]
# Generated poses use the same 640px canvas, scale and foot anchor.
const REST_HANDS := [Vector2(450,414),Vector2(451,414),Vector2(448,414),Vector2(450,417),Vector2(450,417),Vector2(448,417)]
const REST_SEQUENCE := [0,0,1,2,3,3,4,5,0,0]
const REST_FLOOR_ANCHOR := Vector2(383,50.5)
# The bevel samples the generated head itself, so it stays continuous with
# every head material instead of adding a second cutting edge outside it.
const BEVEL := [Vector2(.89,.10),Vector2(.97,.10),Vector2(1.0,.31),Vector2(.94,.58),Vector2(.78,.82),Vector2(.60,.99),Vector2(.52,.84),Vector2(.68,.69),Vector2(.80,.48),Vector2(.87,.28)]

static func part_point(kind: String,point: Vector2) -> Vector2:
	return HEAD_PIVOT+(point-HEAD_PIVOT).rotated(HEAD_ANGLE) if kind in ["head","sharpening","gem"] else point

static func part_polygon(kind: String,points: Array) -> PackedVector2Array:
	var result:=PackedVector2Array()
	for point in points: result.append(part_point(kind,point))
	return result

static func presentation_point(point: Vector2) -> Vector2:
	return PRESENTATION_PIVOT+(point-PRESENTATION_PIVOT).rotated(PRESENTATION_ANGLE)

static func unpresent_point(point: Vector2) -> Vector2:
	return PRESENTATION_PIVOT+(point-PRESENTATION_PIVOT).rotated(-PRESENTATION_ANGLE)

static func presentation_transform(box: Rect2) -> Transform2D:
	var x_axis:=Vector2.from_angle(PRESENTATION_ANGLE)*box.size.x/512.0
	var y_axis:=Vector2(-x_axis.y,x_axis.x)
	var pivot:=box.position+PRESENTATION_PIVOT/512.0*box.size
	return Transform2D(x_axis,y_axis,pivot-x_axis*PRESENTATION_PIVOT.x-y_axis*PRESENTATION_PIVOT.y)

static func rank_for_level(level: int) -> int:
	return 0 if level<=0 else (1 if level<=2 else (2 if level<=5 else 3))

static func part_texture(kind: String,levels: Dictionary) -> Texture2D:
	return TEXTURES[kind][rank_for_level(int(levels.get(kind,0)))]

static func part_tint(kind: String,levels: Dictionary,tint: Color=Color.WHITE) -> Color:
	var finish: float=FINISH[clampi(int(levels.get(kind,0)),0,8)]
	return tint*Color(finish,finish,finish,1)

static func draw_part(canvas: CanvasItem,kind: String,levels: Dictionary,box: Rect2,tint: Color=Color.WHITE) -> void:
	if kind=="gem" and int(levels.get(kind,0))==0: return
	if kind=="sharpening":
		var points:=PackedVector2Array()
		var uvs:=PackedVector2Array()
		var head: Rect2=PART_RECTS.head
		for point in BEVEL:
			points.append(box.position+part_point(kind,head.position+point*head.size)/512.0*box.size)
			uvs.append(point)
		var level:=clampi(int(levels.get(kind,0)),0,8)
		var polish:=.75+float(level)*.11
		canvas.draw_polygon(points,PackedColorArray([tint*Color(polish,polish,polish,1)]),uvs,part_texture("head",levels))
		return
	var authored: Rect2=PART_RECTS[kind]
	if kind in ["head","gem"]:
		var points:=PackedVector2Array()
		var uvs:=PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN])
		for uv in uvs: points.append(box.position+part_point(kind,authored.position+uv*authored.size)/512.0*box.size)
		canvas.draw_polygon(points,PackedColorArray([part_tint(kind,levels,tint)]),uvs,part_texture(kind,levels))
		return
	var target:=Rect2(box.position+authored.position/512.0*box.size,authored.size/512.0*box.size)
	if kind=="handle":
		var texture:=part_texture(kind,levels)
		var hidden_top:=36.0/392.0*texture.get_height()
		var source:=Rect2(0,hidden_top,texture.get_width(),texture.get_height()-hidden_top)
		canvas.draw_texture_rect_region(texture,target,source,part_tint(kind,levels,tint))
		return
	canvas.draw_texture_rect(part_texture(kind,levels),target,false,part_tint(kind,levels,tint))

static func draw(canvas: CanvasItem,levels: Dictionary,box: Rect2,tint: Color=Color.WHITE) -> void:
	for kind in PART_ORDER: draw_part(canvas,kind,levels,box,tint)

static func attachment(from_a: Vector2,from_b: Vector2,to_a: Vector2,to_b: Vector2,grounded: bool=false) -> Transform2D:
	var angle: float=(to_b-to_a).angle()-(from_b-from_a).angle()
	var x_axis:=Vector2.from_angle(angle)*WORKER_TOOL_SCALE
	var y_axis:=Vector2(-x_axis.y,x_axis.x)
	var origin:=to_b-x_axis*from_b.x-y_axis*from_b.y if grounded else to_a-x_axis*from_a.x-y_axis*from_a.y
	return Transform2D(x_axis,y_axis,origin)

static func worker_attachment(chopping: bool,frame: int,resting: bool=false) -> Transform2D:
	if resting:
		var hand: Vector2=REST_HANDS[clampi(frame,0,5)]
		var x_axis:=Vector2.from_angle(-.1)*WORKER_TOOL_SCALE
		var y_axis:=Vector2(x_axis.y,-x_axis.x)
		var floor:=Vector2(hand.x+94,600)
		return Transform2D(x_axis,y_axis,floor-x_axis*REST_FLOOR_ANCHOR.x-y_axis*REST_FLOOR_ANCHOR.y)
	return attachment(CANONICAL_GRIP,CANONICAL_CONTACT,CHOP_GRIPS[frame] if chopping else WALK_GRIPS[frame],CHOP_CONTACTS[frame] if chopping else WALK_CONTACTS[frame])

static func rest_frame(age: float) -> int:
	return REST_SEQUENCE[int(maxf(0,age)*3.5)%REST_SEQUENCE.size()]
