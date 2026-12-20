extends RefCounted

const ICON_DIR := "res://assets/content/fight/gear"
const ICON_TYPE := &"ArenaGear"
const OUTLINES := "outlines"
const SHINY := "shiny"
const SHINY_PLUS := "shiny-plus"
const PAGES := [OUTLINES, SHINY, SHINY_PLUS]
const PLUS_TINT := Color("#6ff9fc")
const SHEETS := {
	"shield":"res://assets/content/fight/gear/shields.png",
	"cap":"res://assets/content/fight/gear/caps.png",
	"cape":"res://assets/content/fight/gear/capes.png",
	"companion":"res://assets/content/fight/gear/companions.png",
	"boots":"res://assets/content/fight/gear/boots.png",
	"gloves":"res://assets/content/fight/gear/gloves.png",
	"charm":"res://assets/content/fight/gear/charms.png"
}
# The four-item sheets use 180px cells on a 418px imported canvas.
const ACCESSORY_CENTERS := {
	"boots": [Vector2i(115,124), Vector2i(299,124), Vector2i(112,308), Vector2i(298,308)],
	"gloves": [Vector2i(112,118), Vector2i(307,118), Vector2i(111,312), Vector2i(307,307)],
	"charm": [Vector2i(112,112), Vector2i(301,111), Vector2i(115,307), Vector2i(300,307)]
}
# Source cells are 418px, imported as 168px. The last row of hats and
# companions has its own anchor on the source sheet.
const SHINY_HUES := [0.84, 0.0, 0.48, 0.79, 0.12, 0.51, 0.04, 0.54, 0.90]
# Brim centers in each square hat cell. The Star Cap's bill extends right.
const CAP_BRIMS := [
	Vector2(0.48, 0.86), Vector2(0.48, 0.86), Vector2(0.48, 0.86),
	Vector2(0.43, 0.80), Vector2(0.48, 0.80), Vector2(0.48, 0.80),
	Vector2(0.50, 0.79), Vector2(0.48, 0.79), Vector2(0.49, 0.79)
]
enum Pose { GUARD, JAB, UPPERCUT, PREVIEW, KNEEL, STAGGER, REEL, BUCKLE, BRACE, DOWN }

# Authored in the body's unmirrored coordinate system, relative to its floor.
# Each Vector3 gives x, y and local rotation in radians. The first boot and
# the support hand are on the shield side. The last six poses match KO 01-06.
const ATTACHMENTS := {
	Pose.GUARD: {
		"boots": [Vector3(-43,-19,0.58), Vector3(27,-17,0)],
		"glove": Vector3(45,-80,-0.44), "support": Vector3(-5,-69,-0.16),
		"shield": Vector3(-17,-74,-0.10), "pin": Vector3(-24,-92,-0.08),
		"brim": Vector3(6,-142,-0.035), "clasp": Vector3(-23,-94,0.34)
	},
	Pose.JAB: {
		"boots": [Vector3(-67,-17,-0.05), Vector3(11,-17,0)],
		"glove": Vector3(73,-111,-0.09), "support": Vector3(-53,-91,1.94),
		"shield": Vector3(-43,-86,-0.32), "pin": Vector3(-7,-107,0.11),
		"brim": Vector3(-2,-157,0.04), "clasp": Vector3(-24,-109,0.22)
	},
	Pose.UPPERCUT: {
		"boots": [Vector3(8,-21,-1.1), Vector3(-32,-47,-0.56)],
		"glove": Vector3(29,-209,-1.38), "support": Vector3(-43,-102,-2.85),
		"shield": Vector3(-45,-104,-0.43), "pin": Vector3(-10,-110,0.20),
		"brim": Vector3(-16,-158,-0.16), "clasp": Vector3(-14,-126,0.32)
	},
	Pose.PREVIEW: {
		"boots": [Vector3(-44,-16,0), Vector3(24,-16,0)],
		"glove": Vector3(30,-92,-0.33), "support": Vector3(2,-80,-0.06),
		"shield": Vector3(-12,-79,-0.08), "pin": Vector3(-23,-106,-0.08),
		"brim": Vector3(0,-150,-0.025), "clasp": Vector3(-16,-114,-0.14)
	},
	Pose.KNEEL: {
		"boots": [Vector3(-48,-19,0.60), Vector3(32,-17,-0.02)],
		"glove": Vector3(56,-94,-0.53), "support": Vector3(-4,-81,-0.14),
		"shield": Vector3(-14,-81,-0.06), "pin": Vector3(-24,-108,-0.06),
		"brim": Vector3(8,-158,0.04), "clasp": Vector3(-26,-111,0.35)
	},
	Pose.STAGGER: {
		"boots": [Vector3(-62,-17,-0.05), Vector3(29,-17,0)],
		"glove": Vector3(63,-183,-1.44), "support": Vector3(-63,-185,-1.69),
		"shield": Vector3(-70,-180,-0.34), "pin": Vector3(-4,-111,-0.04),
		"brim": Vector3(2,-173,-0.10), "clasp": Vector3(-30,-126,0.30)
	},
	Pose.REEL: {
		"boots": [Vector3(-48,-17,-0.04), Vector3(32,-17,0)],
		"glove": Vector3(48,-239,-1.67), "support": Vector3(-38,-239,-1.48),
		"shield": Vector3(-48,-237,-0.51), "pin": Vector3(0,-133,-0.10),
		"brim": Vector3(5,-199,-0.15), "clasp": Vector3(-22,-149,0.37)
	},
	Pose.BUCKLE: {
		"boots": [Vector3(-48,-19,0.60), Vector3(31,-17,-0.02)],
		"glove": Vector3(45,-73,-0.22), "support": Vector3(1,-69,0.16),
		"shield": Vector3(-12,-68,0.29), "pin": Vector3(-17,-99,0.32),
		"brim": Vector3(35,-140,0.34), "clasp": Vector3(-21,-110,0.40)
	},
	Pose.BRACE: {
		"boots": [Vector3(-64,-19,0.54), Vector3(5,-17,-0.02)],
		"glove": Vector3(74,-18,0.68), "support": Vector3(17,-36,0.56),
		"shield": Vector3(4,-42,0.78), "pin": Vector3(9,-78,0.76),
		"brim": Vector3(53,-103,0.82), "clasp": Vector3(2,-103,0.53)
	},
	Pose.DOWN: {
		"boots": [Vector3(-93,-35,1.78), Vector3(-84,-25,1.38)],
		"glove": Vector3(25,-18,0.18), "support": Vector3(-16,-27,0.30),
		"shield": Vector3(-22,-34,1.35), "pin": Vector3(6,-57,1.30),
		"brim": Vector3(77,-46,1.45), "clasp": Vector3(14,-64,0.81)
	}
}
# Each foot has its own ankle lean, heel rise and toe curl (body coordinates).
# The rear leg rests on a bent toe in guard. In a jab it straightens and
# presses into the ground. The lead foot supports the weight through both.
const BOOT_FLEX := {
	Pose.GUARD:    [Vector3(4, 2, 8), Vector3(5, 0, 1)],
	Pose.JAB:      [Vector3(7, 1, 0), Vector3(4, 0, 1)],
	Pose.UPPERCUT: [Vector3(1, 1, 4), Vector3(4, 0, 4)],
	Pose.PREVIEW:  [Vector3(7, 2, 0), Vector3(1, 0, 1)],
	Pose.KNEEL:    [Vector3(3, 3, 8), Vector3(5, 0, 1)],
	Pose.STAGGER:  [Vector3(9, 3, 0), Vector3(-3, 0, 3)],
	Pose.REEL:     [Vector3(5, 1, 1), Vector3(-5, 0, 6)],
	Pose.BUCKLE:   [Vector3(5, 3, 8), Vector3(6, 0, 2)],
	Pose.BRACE:    [Vector3(5, 5, 7), Vector3(8, 0, 1)],
	Pose.DOWN:     [Vector3(-2, 0, 4), Vector3(2, 0, 5)]
}
# Edges of the bare shins inside the boot cuffs, in the same authored
# coordinates as the joints. The folded knee and the hand on the ground
# need different edges from the extended foot of a punch.
const BENT_ANKLES := [Vector2(-56,-53), Vector2(-54,-34), Vector2(-41,-25), Vector2(-32,-24), Vector2(0,-34), Vector2(17,-24), Vector2(42,-24), Vector2(58,-34)]
const ANKLES := {
	Pose.GUARD:    [Vector2(-53,-46), Vector2(-48,-32), Vector2(-40,-26), Vector2(-29,-24), Vector2(-9,-35), Vector2(15,-24), Vector2(34,-24), Vector2(51,-35)],
	Pose.JAB:      [Vector2(-88,-40), Vector2(-72,-27), Vector2(-57,-27), Vector2(-35,-40), Vector2(4,-24), Vector2(20,-24), Vector2(34,-36)],
	Pose.UPPERCUT: [Vector2(-59,-68), Vector2(-39,-54), Vector2(-19,-49), Vector2(0,-29), Vector2(16,-27), Vector2(30,-43)],
	Pose.PREVIEW:  [Vector2(-64,-36), Vector2(-53,-26), Vector2(-32,-26), Vector2(-13,-39), Vector2(9,-26), Vector2(27,-26), Vector2(38,-39)],
	Pose.KNEEL:    BENT_ANKLES,
	Pose.STAGGER:  [Vector2(-85,-37), Vector2(-69,-26), Vector2(-44,-28), Vector2(-18,-43), Vector2(12,-26), Vector2(36,-26), Vector2(59,-40)],
	Pose.REEL:     [Vector2(-78,-39), Vector2(-58,-26), Vector2(-34,-26), Vector2(0,-40), Vector2(14,-26), Vector2(37,-26), Vector2(57,-39)],
	Pose.BUCKLE:   BENT_ANKLES,
	Pose.BRACE:    [Vector2(-78,-48), Vector2(-69,-29), Vector2(-46,-26), Vector2(-22,-34), Vector2(-6,-24), Vector2(18,-24), Vector2(34,-35), Vector2(40,4)],
	Pose.DOWN:     [Vector2(-84,-52), Vector2(-78,-37), Vector2(-81,-10), Vector2(-86,5)]
}
const BODY_STROKE := [Vector2(-1,0), Vector2(1,0), Vector2(0,-1), Vector2(0,1),
	Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]
const BOOT_SIZE := 54.0
const BOOT_GRID := 8
const FLEX_STEPS := 6
const INK := Color("#100f11")
const OFFSETS := [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN,
	Vector2(0.707,0.707), Vector2(-0.707,0.707), Vector2(0.707,-0.707), Vector2(-0.707,-0.707)]
const FAR_TINT := Color(0.82, 0.84, 0.90)
var icons := {}
var boot_shapes := {}
var boot_bodies := {}

func texture(item: Dictionary, palette := "") -> Texture2D:
	if item.is_empty(): return null
	if not palette.is_empty(): return _variant_icon(item, palette)
	var id := str(item.key)
	if icons.has(id): return icons[id]
	var atlas: Texture2D = load(SHEETS[item.slot])
	var index := int(item.cell)
	var region: Rect2i
	if ACCESSORY_CENTERS.has(item.slot):
		var center: Vector2i = ACCESSORY_CENTERS[item.slot][index]
		region = Rect2i(center - Vector2i(90,90), Vector2i(180,180))
	else:
		var cell := atlas.get_width() / 3
		var x := index % 3 * cell
		if item.slot == "companion" and index % 3 == 1: x -= 4
		region = Rect2i(x, index / 3 * cell, cell, cell)
		# The Fruit Bat's left wing extends into the last column of the Yeti's cell.
		if item.slot == "companion" and index == 6:
			region = Rect2i(0, 338, 164, 164)
	var icon := AtlasTexture.new()
	icon.atlas = atlas
	icon.region = Rect2(region)
	icon.filter_clip = true
	icons[id] = icon
	return icon


func mystery(item: Dictionary) -> Texture2D:
	return _variant_icon(item, OUTLINES)


static func page_path(action: String, variant: String) -> String:
	return ICON_DIR.path_join(variant).path_join(action.trim_prefix("fight-").replace(".", "") + ".res")


static func icon_name(item: Dictionary) -> String:
	return "%s_%d" % [item.slot, item.cell]


# Each arena loads four icons at a time. Looking up an outline should never
# have to read or recolor the source sheets, even on the first tap.
func _variant_icon(item: Dictionary, variant: String) -> Texture2D:
	var prefix := str(item.action) + ":" + variant + "/"
	var key := prefix + icon_name(item)
	if icons.has(key): return icons[key]
	var path := page_path(item.action, variant)
	if item.odds > 0 and ResourceLoader.exists(path):
		var page := load(path) as Theme
		if page != null:
			for part in page.get_icon_list(ICON_TYPE):
				icons[prefix + part] = page.get_icon(part, ICON_TYPE)
	# Support previous gear and preview new cells before the next bake.
	if not icons.has(key): icons[key] = make_variant(item, variant)
	return icons[key]


# Shared by scripts/art/bake_gear_icons.gd and the source-art check.
func make_variant(item: Dictionary, variant: String) -> Texture2D:
	var icon := texture(item) as AtlasTexture
	if variant == SHINY or variant == SHINY_PLUS:
		return _alternate_palette(icon.atlas, Rect2i(icon.region), int(item.index), variant == SHINY_PLUS)
	# Only the alpha channel survives in an outline.
	var sheet := icon.atlas.get_image()
	if sheet.is_compressed(): sheet.decompress()
	var mask := sheet.get_region(Rect2i(icon.region))
	mask.clear_mipmaps()
	mask.convert(Image.FORMAT_RGBA8)
	var size := mask.get_size()
	var stroke := 7
	var pad := Vector2i.ONE * (stroke + 2)
	var outline := Image.create_empty(size.x + 2 * pad.x, size.y + 2 * pad.y, false, Image.FORMAT_RGBA8)
	var region := Rect2i(Vector2i.ZERO, size)
	var data := mask.get_data()
	for gray in [86, 216]:
		for i in range(0, size.x * size.y * 4, 4):
			data[i] = gray
			data[i + 1] = gray
			data[i + 2] = gray
		mask.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, data)
		if gray == 86:
			for i in 16:
				var edge := Vector2i((Vector2.from_angle(TAU * i / 16.0) * stroke).round())
				outline.blend_rect(mask, region, pad + edge)
		else:
			outline.blend_rect(mask, region, pad)
	outline.generate_mipmaps()
	return ImageTexture.create_from_image(outline)


# Keep the original silhouette, ink, shading and alpha, including at the edges.
func _alternate_palette(sheet: Texture2D, rect: Rect2i, index: int, plus: bool) -> Texture2D:
	var source := sheet.get_image()
	if source.is_compressed(): source.decompress()
	var cell := source.get_region(rect)
	cell.convert(Image.FORMAT_RGBA8)
	var hue: float = SHINY_HUES[index]
	for y in range(cell.get_height()):
		for x in range(cell.get_width()):
			var ink := cell.get_pixel(x,y)
			if ink.a < 0.01 or ink.v < 0.09 or (not plus and ink.v > 0.89 and ink.s < 0.15): continue
			# Preserve the value steps between the original shadows and highlights.
			var value := lerpf(ink.v, ink.get_luminance(), 0.5)
			if plus:
				# Blend the enamel and trim across antialiased edges and shaded fabric.
				var neutral := 1.0 - smoothstep(0.24, 0.46, ink.s)
				var gold := smoothstep(0.14, 0.45, minf(ink.r, ink.g) - ink.b)
				var tone := lerpf(0.506, 0.735, maxf(neutral, gold))
				var glint := smoothstep(0.81, 0.99, ink.v) * (1.0 - smoothstep(0.08, 0.29, ink.s))
				var chroma := clampf(1.10 - value * 0.55, 0.40, 0.88) * (1.0 - glint)
				cell.set_pixel(x,y,Color.from_hsv(tone, chroma, minf(1.0, 1.20 * value + 0.08), ink.a))
				continue
			var accent := ink.s < 0.16 or (ink.h < 0.17 and ink.r > ink.b * 1.6 and index in [1, 5, 8])
			var saturation := lerpf(0.24, 0.60 if accent else 0.86, ink.s)
			var shade := Color.from_hsv(fposmod(hue + (0.135 if accent else 0.0), 1.0), saturation, minf(1.0, value * 1.10), ink.a)
			cell.set_pixel(x,y,shade)
	cell.generate_mipmaps()
	return ImageTexture.create_from_image(cell)

func outfit(gear) -> Dictionary:
	var worn := {}
	for slot in gear.equipped:
		var item: Dictionary = gear.equipped_item(slot)
		worn[slot] = gear.picture(item.key)
		if slot == "boots":
			worn.boot_shapes = boot_shapes.get_or_add(worn.boots, {})
			worn.boot_bodies = boot_bodies
		if slot == "cap": worn.brim = CAP_BRIMS[int(item.cell)]
	return worn

# The pet flies under its own power. It follows the arena position without
# inheriting the fighter's roll, lunge or jump.
static func companion(canvas: CanvasItem, worn: Dictionary, origin: Vector2, scale: float, side: float, time: float, burst: float, distance: float) -> void:
	if not worn.has("companion"): return
	var pet := Vector2(-distance * side, -45.0 + 9.0 * sin(time * 4.0))
	pet = pet.lerp(Vector2(108.0 * side,-28.0), sin(burst * PI))
	var facing := -1.0 if side < 0.0 else 1.0
	canvas.draw_set_transform(origin + pet * scale, 0.0, Vector2(facing * scale, scale))
	_outlined(canvas, worn.companion, Rect2(-36,-36,72,72), 1.65)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


static func back(canvas: CanvasItem, worn: Dictionary, body: Transform2D, pose: Pose, time: float, lift := 0.0) -> void:
	if worn.is_empty(): return
	var rig: Dictionary = ATTACHMENTS[pose]
	if worn.has("cape"):
		var clasp: Vector3 = rig.clasp
		var flutter := 0.07 if pose != Pose.DOWN else 0.015
		clasp.z += sin(time * 5.2) * flutter + lift * (0.45 if pose == Pose.DOWN else 0.22)
		canvas.draw_set_transform_matrix(_joint(body, clasp))
		_outlined(canvas, worn.cape, Rect2(-94,-20,112,112), 2.2)
	if pose == Pose.JAB and not worn.has("shield"):
		_support_hand(canvas, worn, body, rig)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


static func front(canvas: CanvasItem, worn: Dictionary, body: Transform2D, pose: Pose, pressure := 0.0) -> void:
	if worn.is_empty(): return
	var rig: Dictionary = ATTACHMENTS[pose]
	if worn.has("boots"):
		var step := roundi(clampf(pressure, 0.0, 1.0) * FLEX_STEPS)
		_boot(canvas, worn, body, pose, 0, step)
		_boot(canvas, worn, body, pose, 1, step)
	if worn.has("cap"):
		canvas.draw_set_transform_matrix(_joint(body, rig.brim))
		var hat := 91.0 if pose == Pose.PREVIEW else 108.0
		_outlined(canvas, worn.cap, Rect2(-worn.brim * hat, Vector2.ONE * hat), 1.3 if pose == Pose.PREVIEW else 2.8)
	if worn.has("charm") and not worn.has("shield"):
		_piece(canvas, worn.charm, _joint(body, rig.pin), 30)
	if pose != Pose.JAB or worn.has("shield"):
		_support_hand(canvas, worn, body, rig)
	if worn.has("gloves"):
		_piece(canvas, worn.gloves, _joint(body, rig.glove), 60 if pose == Pose.UPPERCUT else 50)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


# A single cached textured polygon trims the bare toes without changing
# the sprite's scale or floor. Draw both boots over the ankle afterwards.
static func body_with_boots(canvas: CanvasItem, worn: Dictionary, body: Transform2D, pose: Pose, texture: Texture2D, box: Rect2, region: Rect2, stroke := 0.0) -> void:
	var cache: Dictionary = worn.boot_bodies
	# The cropped fallback KO has a different authored box for the same pose.
	var key := Vector2i(pose, roundi(box.size.x))
	if not cache.has(key): cache[key] = _body_mesh(pose, box, region)
	var mesh: ArrayMesh = cache[key]
	canvas.draw_set_transform_matrix(body)
	if stroke > 0.0:
		for point in BODY_STROKE:
			canvas.draw_mesh(mesh, texture, Transform2D(0.0, point * stroke), Color(0,0,0,0.78))
	canvas.draw_mesh(mesh, texture)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


static func _body_mesh(pose: Pose, box: Rect2, region: Rect2) -> ArrayMesh:
	var rim := PackedVector2Array(ANKLES[pose])
	var points := PackedVector2Array([box.position, Vector2(box.position.x, rim[0].y)])
	points.append_array(rim)
	points.append(Vector2(box.end.x, rim[-1].y))
	points.append(Vector2(box.end.x, box.position.y))
	var uv := PackedVector2Array()
	for p in points:
		uv.append(region.position + (p - box.position) / box.size * region.size)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = Geometry2D.triangulate_polygon(points)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _boot(canvas: CanvasItem, worn: Dictionary, body: Transform2D, pose: Pose, side: int, step: int) -> void:
	var joint := _joint(body, ATTACHMENTS[pose].boots[side])
	if pose == Pose.UPPERCUT: joint = joint.scaled_local(Vector2(-1, 1))
	var texture: Texture2D = worn.boots
	var sheet: Texture2D = texture.atlas if texture is AtlasTexture else texture
	var key := Vector3i(pose, side, step)
	var cache: Dictionary = worn.boot_shapes
	if not cache.has(key):
		cache[key] = _boot_mesh(texture, pose, side, step)
	var mesh: ArrayMesh = cache[key]
	canvas.draw_set_transform_matrix(joint)
	var stroke := 0.9 if pose == Pose.PREVIEW else 1.65
	for offset in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		canvas.draw_mesh(mesh, sheet, Transform2D(0.0, offset * stroke), INK)
	canvas.draw_mesh(mesh, sheet, Transform2D.IDENTITY, FAR_TINT if side == 0 else Color.WHITE)


static func _boot_point(point: Vector2, flex: Vector3) -> Vector2:
	# Bend the upper around the ankle independently of the contact patch.
	# The toe and heel pass smoothly through the ball of the foot.
	var cuff := 1.0 - smoothstep(-14.0, 12.0, point.y)
	var heel := 1.0 - smoothstep(-19.0, 7.0, point.x)
	var toe := smoothstep(5.0, 24.0, point.x)
	return point + Vector2(flex.x * cuff, -flex.y * heel - flex.z * toe)


static func _boot_mesh(texture: Texture2D, pose: Pose, side: int, step: int) -> ArrayMesh:
	var flex: Vector3 = BOOT_FLEX[pose][side]
	var press := float(step) / FLEX_STEPS
	if pose == Pose.JAB:
		flex += (Vector3(6, 7, 0) if side == 0 else Vector3(4, 0, 1)) * press
	elif pose == Pose.UPPERCUT:
		flex += (Vector3(-5, 2, 5) if side == 0 else Vector3(3, 2, 4)) * press
	var region := Rect2(0, 0, 1, 1)
	if texture is AtlasTexture:
		var size: Vector2 = texture.atlas.get_size()
		region = Rect2(texture.region.position / size, texture.region.size / size)
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var triangles := PackedInt32Array()
	var stride := BOOT_GRID + 1
	for y in stride:
		for x in stride:
			var uv := Vector2(x,y) / BOOT_GRID
			var p := (uv - Vector2(0.5,0.5)) * BOOT_SIZE
			points.append(_boot_point(p, flex))
			uvs.append(region.position + region.size * uv)
			if x == 0 or y == 0: continue
			var i := y * stride + x
			triangles.append_array(PackedInt32Array([i-stride-1,i-stride,i, i-stride-1,i,i-1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = triangles
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _support_hand(canvas: CanvasItem, worn: Dictionary, body: Transform2D, rig: Dictionary) -> void:
	if worn.has("shield"):
		var shield := _joint(body, rig.shield)
		_piece(canvas, worn.shield, shield, 68)
		if worn.has("charm"):
			_piece(canvas, worn.charm, shield.translated_local(Vector2(-19,-19)), 29)
	elif worn.has("gloves"):
		_piece(canvas, worn.gloves, _joint(body, rig.support), 50, FAR_TINT)


static func _joint(body: Transform2D, anchor: Vector3) -> Transform2D:
	return body.translated_local(Vector2(anchor.x,anchor.y)).rotated_local(anchor.z)


static func _piece(canvas: CanvasItem, texture: Texture2D, joint: Transform2D, extent: float, tint := Color.WHITE) -> void:
	canvas.draw_set_transform_matrix(joint)
	var stroke := 1.0 if joint.x.length() > 0.95 else (1.2 if extent < 40 else 2.0)
	_outlined(canvas, texture, Rect2(Vector2.ONE * (-0.5 * extent), Vector2.ONE * extent), stroke, tint)


static func _outlined(canvas: CanvasItem, texture: Texture2D, rect: Rect2, stroke: float, tint := Color.WHITE) -> void:
	for offset in OFFSETS:
		canvas.draw_texture_rect(texture, Rect2(rect.position + offset * stroke, rect.size), false, INK)
	canvas.draw_texture_rect(texture, rect, false, tint)
