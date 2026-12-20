extends SceneTree

const Presentation := preload("res://scripts/achievements/presentation.gd")
const Feedback := preload("res://scripts/ui/activity_card_feedback.gd")
var failures: Array[String] = []


func _init() -> void:
	var checked := 0
	var rank := 0
	var sheets := {}
	for frame in Presentation.MASTERY_MEDAL_FRAMES:
		rank += 1
		var path: String = frame.sheet
		var region := Rect2i(frame.region)
		if not sheets.has(path): sheets[path] = {}
		for other: Rect2i in sheets[path]:
			if region.intersects(other): failures.append("Overlapping medals in " + path)
		sheets[path][region] = rank
	if Presentation.MASTERY_MEDAL_FRAMES.size() != 20:
		failures.append("Expected all twenty mastery ranks")
	for path: String in sheets:
		var settings := ConfigFile.new()
		if settings.load(path + ".import") != OK:
			failures.append("Missing import for " + path)
			continue
		var outputs: Array = settings.get_value("deps", "dest_files", [])
		if outputs.is_empty(): failures.append("No imported textures for " + path)
		if settings.get_value("params", "compress/mode", -1) == 2:
			for variant in ["path.bptc", "path.astc"]:
				if not outputs.has(settings.get_value("remap", variant, "")):
					failures.append("Missing %s for %s" % [variant, path])
		for output in outputs:
			var texture := load(output) as Texture2D
			if texture == null:
				failures.append("Missing texture " + output)
				continue
			var image := texture.get_image()
			if image != null:
				if not image.has_mipmaps(): failures.append("Missing medal mipmaps in " + output)
				else: image.clear_mipmaps()
			if image == null or (image.is_compressed() and (image.decompress() != OK or image.is_compressed())):
				failures.append("Cannot decode " + output)
				continue
			image.convert(Image.FORMAT_RGBA8)
			for region: Rect2i in sheets[path]:
				if not Rect2i(Vector2i.ZERO, image.get_size()).encloses(region.grow(1)):
					failures.append("Bad atlas dimensions for " + output)
					continue
				_check_medal(image, region, output)
				_check_shine(image, region, sheets[path][region], output)
				checked += 1
	for message in failures: push_error(message)
	print("medal-edges ", checked, " frames, ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)


func _check_medal(image: Image, region: Rect2i, path: String) -> void:
	# Check the actual pixels the renderer gets, including the Android variant.
	# White ribbons and highlights inside the outline are intentional.
	var data := image.get_data()
	var stride := image.get_width() * 4
	var neighbors := PackedInt32Array([-stride - 4, -stride, -stride + 4, -4, 4, stride - 4, stride, stride + 4])
	var solid := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var p := y * stride + x * 4
			if data[p + 3] > 80 and (x == region.position.x or y == region.position.y or x == region.end.x - 1 or y == region.end.y - 1):
				failures.append("Clipped medal at %s in %s" % [Vector2i(x, y), path])
				return
			if data[p + 3] > 230: solid += 1
			if data[p + 3] < 20 or mini(data[p], mini(data[p + 1], data[p + 2])) < 90: continue
			for delta in neighbors:
				if data[p + delta + 3] < 5:
					failures.append("Light fringe at %s in %s" % [Vector2i(x, y), path])
					return
	if solid < region.get_area() * 0.3:
		failures.append("Incomplete medal silhouette in " + path)


func _check_shine(image: Image, region: Rect2i, rank: int, path: String) -> void:
	# Include the safety margin in both the usual activity slot and the small
	# square used by the factories and Practice Slingshot.
	var art := Vector2(region.size)
	var normal := Feedback.new(null)._action_card_medal_size(rank)
	for slot: Vector2 in [normal, Feedback.ACTION_CARD_MEDAL_COMPACT_SIZE]:
		var face := Feedback._MedalShineSlash.face_rect(slot, art, rank)
		if not face.has_area():
			failures.append("Missing shine for rank %d in %s" % [rank, path])
			continue
		var pixels_per_unit := maxf(art.x / slot.x, art.y / slot.y)
		var center := Rect2(region).get_center() + (face.get_center() - slot * 0.5) * pixels_per_unit
		var radius := (face.size.x * 0.5 + Feedback._MedalShineSlash.EDGE_INSET) * pixels_per_unit
		_check_band_geometry(face, rank)
		for i in 128:
			var point := Vector2i(center + Vector2.from_angle(TAU * i / 128.0) * radius)
			if not region.has_point(point) or image.get_pixelv(point).a < 0.95:
				failures.append("Shine outside rank %d at %s in %s" % [rank, slot, path])
				break

func _check_band_geometry(face: Rect2, rank: int) -> void:
	var radius := face.size.x * 0.5
	var width := minf(10.0 if rank <= 2 else 13.0 + (rank - 1.0) * 7.0 / 19.0, face.size.x / 3.0)
	var reach := radius + width * 1.6
	for step in 41:
		var sweep := lerpf(-reach, reach, step / 40.0)
		for scale in [3.2, 1.85, 0.58]:
			var points := Feedback._MedalShineSlash.band_polygon(face.get_center(), radius, sweep, width * scale)
			if step == 0 or step == 40:
				if not points.is_empty(): failures.append("Shine failed to clear rank %d" % rank)
			elif not points.is_empty() and Geometry2D.triangulate_polygon(points).is_empty():
				failures.append("Degenerate shine at rank %d frame %d" % [rank, step])
				return
			elif step == 20 and points.is_empty():
				failures.append("Empty shine at rank %d" % rank)
				return
			for point in points:
				if point.distance_to(face.get_center()) > radius + 0.01:
					failures.append("Shine escaped the face at rank %d" % rank)
					return
