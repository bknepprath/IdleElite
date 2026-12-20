extends Node2D

# Each cut follows a seam on the last damage sprite. Coordinates are in the
# authored cell, including its transparent margin. The junctions are shared
# between the upper, lower, left and right pieces so they fit back together.
const CUTS := {
	"timber": [
		[150,0, 156,46, 165,70, 162,99],
		[162,99, 134,127, 128,151, 115,166, 103,230],
		[162,99, 186,110, 204,127, 225,135, 248,143, 286,121, 327,127, 366,105, 385,116, 411,113, 439,99, 464,129, 518,135, 539,114, 563,110, 591,95, 607,68],
		[582,0, 590,43, 607,68],
		[607,68, 626,87, 633,118, 648,137, 660,163, 674,230]],
	"stone": [
		[146,0, 159,36, 172,65],
		[172,65, 156,92, 136,104, 130,117, 117,123, 122,159, 112,181, 127,230],
		[172,65, 198,79, 213,92, 223,93, 246,129, 270,139, 288,156, 326,135, 349,139, 379,110, 404,128, 430,116, 468,144, 487,134, 525,163, 551,139, 580,126, 590,110, 607,94],
		[567,0, 578,59, 594,71, 607,94],
		[607,94, 629,106, 660,105, 686,137, 680,160, 696,176, 708,230]],
	"bronze": [
		[106,0, 111,54, 116,77, 137,93, 149,121],
		[149,121, 128,136, 106,163, 103,220],
		[149,121, 174,122, 212,109, 241,107],
		[301,0, 289,53, 270,66, 241,107],
		[241,107, 251,132, 270,148, 302,220]],
	"iron": [
		[107,0, 117,55, 142,90, 160,115],
		[160,115, 146,131, 138,135, 116,166, 96,220],
		[160,115, 181,113, 194,107, 206,109, 237,97],
		[307,0, 290,45, 260,66, 237,97],
		[237,97, 265,117, 289,122, 310,141, 330,154, 362,220]],
	"silver": [
		[109,0, 120,50, 124,84, 140,96, 152,119],
		[152,119, 127,142, 109,151, 85,175, 65,220],
		[152,119, 170,120, 209,107, 239,102],
		[309,0, 293,44, 264,65, 239,102],
		[239,102, 256,120, 273,130, 307,175, 316,220]],
	"gold": [
		[80,0, 94,42, 111,65, 130,76, 135,102],
		[135,102, 117,116, 98,124, 77,146, 38,220],
		[135,102, 159,110, 181,122, 204,106, 217,87, 235,110, 262,119, 281,115, 300,130, 318,136],
		[368,0, 333,64, 360,96, 352,109, 318,136],
		[318,136, 311,153, 275,220]],
	"platinum": [
		[113,0, 124,43, 139,74, 154,87, 154,104],
		[154,104, 135,110, 103,126, 91,139, 74,148, 41,220],
		[154,104, 188,123, 208,130, 228,117, 243,114, 260,102, 284,112, 302,112],
		[367,0, 337,69, 322,86, 302,112],
		[302,112, 326,137, 345,146, 338,154, 378,220]],
	"titanium": [
		[211,0, 183,60, 164,94],
		[164,94, 148,101, 127,113, 91,139, 103,153, 104,220],
		[164,94, 186,114, 218,131, 243,117, 279,100, 295,102, 320,86, 350,101],
		[310,0, 316,69, 350,101],
		[350,101, 349,119, 316,153, 313,220]],
	"obsidian": [
		[92,0, 115,37, 135,85],
		[135,85, 89,99, 53,140, 78,161, 52,220],
		[135,85, 169,118, 216,127, 237,106, 265,97, 320,95],
		[367,0, 345,52, 320,95],
		[320,95, 334,122, 313,135, 301,160, 259,220]],
}

# Simplified outer edges of the last damage sprites, in the same fixed cells.
# Clip the stroke to these silhouettes without reading pixels back from the GPU.
const SILHOUETTES := {
	"timber": [28,38, 28,65, 39,76, 21,94, 21,138, 36,152, 28,161, 28,187, 52,213, 715,213, 739,187, 739,165, 722,154, 746,119, 746,94, 731,79, 739,64, 739,38, 719,17, 706,18, 708,46, 698,38, 687,18, 639,18, 621,32, 607,59, 593,42, 586,19, 218,19, 205,28, 199,38, 180,19, 160,19, 154,26, 145,18, 94,18, 80,35, 64,46, 63,19, 51,17],
	"stone": [26,93, 28,105, 43,136, 26,151, 32,184, 39,195, 68,209, 113,209, 118,205, 124,209, 544,206, 549,209, 697,209, 722,198, 742,168, 738,145, 719,131, 737,103, 729,66, 720,58, 706,65, 700,73, 698,71, 703,37, 691,22, 632,22, 603,32, 601,39, 593,41, 576,60, 565,54, 555,33, 544,30, 475,30, 466,34, 307,34, 288,27, 229,31, 200,39, 184,30, 158,32, 150,20, 116,21, 88,52, 77,53, 67,41, 39,53],
	"bronze": [15,66, 15,153, 42,181, 78,181, 94,168, 103,168, 117,181, 311,181, 324,172, 333,173, 345,181, 376,181, 403,153, 403,66, 375,38, 331,38, 305,51, 291,51, 276,38, 127,38, 113,49, 107,49, 91,38, 43,38],
	"iron": [15,61, 15,93, 21,100, 21,122, 15,129, 15,159, 40,180, 90,179, 103,169, 115,169, 127,179, 138,180, 382,179, 404,157, 404,130, 397,122, 397,99, 404,92, 404,63, 381,40, 331,40, 319,45, 292,40, 128,40, 115,48, 104,48, 88,40, 37,40],
	"silver": [14,74, 14,147, 21,162, 33,174, 50,182, 58,181, 71,170, 81,170, 94,182, 297,182, 319,170, 336,172, 350,182, 365,182, 385,173, 398,159, 405,142, 402,68, 384,46, 367,38, 338,38, 316,48, 302,47, 290,38, 134,38, 122,48, 115,48, 100,38, 49,38, 37,43, 22,57],
	"gold": [20,66, 20,153, 30,163, 42,163, 48,180, 366,181, 372,176, 374,163, 386,163, 395,154, 395,63, 387,55, 374,54, 373,43, 367,37, 51,37, 44,42, 43,54, 29,55],
	"platinum": [21,68, 21,152, 52,181, 367,181, 397,152, 397,68, 364,37, 51,38],
	"titanium": [27,62, 26,96, 33,103, 33,116, 27,123, 27,156, 53,182, 100,182, 106,177, 313,177, 318,182, 366,182, 392,155, 392,124, 384,115, 384,103, 392,93, 392,63, 366,36, 319,36, 308,40, 113,40, 97,36, 51,37],
	"obsidian": [9,61, 8,157, 42,190, 374,190, 408,157, 408,62, 379,33, 369,34, 351,44, 345,29, 42,29],
}
var silhouette := PackedVector2Array()
var pieces: Array[Dictionary] = []
var elapsed := 0.0
var owner_skill := ""
const GRAVITY := 2830.0
const DURATION := 0.79

class Fragment extends Node2D:
	var texture: Texture2D
	var points := PackedVector2Array()
	var uv := PackedVector2Array()
	var rim := PackedVector2Array()

	func _draw() -> void:
		if not rim.is_empty():
			draw_colored_polygon(rim, Color.BLACK)
			draw_polyline(rim + PackedVector2Array([rim[0]]), Color.BLACK, 1.5, true)
		draw_colored_polygon(points, Color.WHITE, uv, texture)

func setup(frame: Texture2D, rect: Rect2, material_id: String, from_right: bool, chip: Texture2D, skill: String) -> void:
	owner_skill = skill
	z_as_relative = false
	z_index = preload("res://scripts/module_ui/runtime.gd").MODULE_PIN_BADGE_Z_INDEX + 100
	var texture := frame
	var source := Rect2(Vector2.ZERO, frame.get_size())
	if frame is AtlasTexture:
		texture = frame.atlas
		source = frame.region
	var mask: Array = SILHOUETTES[material_id]
	for i in range(0, mask.size(), 2):
		silhouette.append(Vector2(mask[i], mask[i+1]))
	var paths: Array[PackedVector2Array] = []
	for cut in CUTS[material_id]:
		var line := PackedVector2Array()
		for i in range(0, cut.size(), 2):
			line.append(Vector2(cut[i], cut[i + 1]))
		paths.append(line)
	var tl := Vector2.ZERO
	var br := source.size
	var tr := Vector2(br.x, 0)
	var bl := Vector2(0, br.y)
	var left := PackedVector2Array([tl]) + paths[0] + paths[1].slice(1) + PackedVector2Array([bl])
	var right := PackedVector2Array([tr]) + paths[3] + paths[4].slice(1) + PackedVector2Array([br])
	var seam := paths[2]
	var middle := 0
	for i in range(seam.size()):
		if absf(seam[i].x - br.x * 0.5) < absf(seam[middle].x - br.x * 0.5):
			middle = i
	var joint := seam[middle]
	var upper := PackedVector2Array([joint, joint + Vector2(9, -24), joint + Vector2(-5, -50), Vector2(joint.x + 14, 0)])
	var lower := PackedVector2Array([joint, joint + Vector2(-8, 29), joint + Vector2(5, 47), Vector2(joint.x - 26, br.y)])
	var top_left := paths[0] + seam.slice(1, middle + 1) + upper.slice(1)
	var bottom_right := lower + _reversed(paths[4]).slice(0, -1) + _reversed(seam.slice(middle + 1))
	var top_right := _reversed(upper) + seam.slice(middle + 1) + _reversed(paths[3]).slice(1)
	var bottom_left := _reversed(lower) + _reversed(seam.slice(0, middle)) + paths[1].slice(1)

	var impulse := -1.0 if from_right else 1.0
	_piece(left, texture, source, rect, Vector2(-540, -385), -3.7)
	_piece(right, texture, source, rect, Vector2(535, -290), 3.2)
	_piece(bottom_left, texture, source, rect, Vector2(-165, -45), 2.3)
	_piece(bottom_right, texture, source, rect, Vector2(220, 80), -1.8)
	_piece(top_left, texture, source, rect, Vector2(-320, -830 - 105 * impulse), -2.85)
	_piece(top_right, texture, source, rect, Vector2(335, -825 + 105 * impulse), 3.35)
	for i in range(9):
		var sprite := Sprite2D.new()
		sprite.texture = chip
		sprite.scale = Vector2.ONE * (43.0 + 6.0 * (i % 3)) / chip.get_size()
		var x := (float(i) + 1.0) * 0.1
		sprite.position = rect.position + rect.size * Vector2(x, 0.54)
		var vx := (x - 0.5) * 1320.0 + impulse * 115.0
		var vy := -100.0 - (i * 3 % 7) * 160.0
		_launch(sprite, Vector2(vx, vy), (5.8 + i) * (-1 if i % 2 == 0 else 1))

func _reversed(path: PackedVector2Array) -> PackedVector2Array:
	var result := path.duplicate()
	result.reverse()
	return result

func _piece(outline: PackedVector2Array, texture: Texture2D, source: Rect2, rect: Rect2, velocity: Vector2, spin: float) -> void:
	var bounds := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		bounds = bounds.expand(point)
	var piece := Fragment.new()
	piece.texture = texture
	for point in outline:
		piece.points.append((point - bounds.get_center()) * rect.size / source.size)
		piece.uv.append((source.position + point) / texture.get_size())
	# The fragments have one opaque border, including newly exposed edges.
	for shape in Geometry2D.intersect_polygons(outline, silhouette):
		var visible := PackedVector2Array()
		for point in shape:
			visible.append((point - bounds.get_center()) * rect.size / source.size)
		if visible.size() < 3: continue
		var expanded := Geometry2D.offset_polygon(visible, 6.5, Geometry2D.JOIN_ROUND)
		if not expanded.is_empty(): piece.rim = expanded[0]
		break
	piece.position = rect.position + bounds.get_center() * rect.size / source.size
	_launch(piece, velocity, spin)

func _launch(piece: Node2D, velocity: Vector2, spin: float) -> void:
	add_child(piece)
	pieces.append({"node":piece, "start":piece.position, "velocity":velocity, "spin":spin})

func _process(delta: float) -> void:
	elapsed += delta
	var game := get_parent()
	var swipe = game._skill_swipe_activity_surface()
	var leaving: bool = game.desktop_layout.carousel_dragging if game.desktop_layout.enabled() else (game.selected_skill_id != owner_skill or swipe.skill_swipe_horizontal)
	if elapsed >= DURATION or game.current_screen != "skill" or leaving:
		queue_free()
		return
	for piece in pieces:
		var sprite: Node2D = piece.node
		sprite.position = piece.start + piece.velocity * elapsed + Vector2(0, GRAVITY * elapsed * elapsed)
		sprite.rotation = piece.spin * elapsed
	modulate.a = 1.0 - smoothstep(DURATION - 0.19, DURATION, elapsed)
