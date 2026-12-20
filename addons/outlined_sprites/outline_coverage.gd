@tool
extends RefCounted

# The old cutouts were antialiased against white, then keyed. Even an
# opaque texel at the silhouette can contain mostly white background.
# Recover the coverage of the ink before filtering or GPU compression.
const OUTSIDE := 0
const LINE := 1
const MATTE := 2
const FILL := 3
const DEPTH := 5


static func recover(image: Image, clear_at := PackedVector2Array()) -> void:
	if image.get_format() != Image.FORMAT_RGBA8: image.convert(Image.FORMAT_RGBA8)
	var w := image.get_width()
	var h := image.get_height()
	var pixels := image.get_data()
	# Guard rows let the same eight directions work at canvas boundaries.
	# Read the original mask throughout so the result is scan-order independent.
	var stride := w + DEPTH * 2
	var mask := PackedByteArray()
	mask.resize(stride * (h + DEPTH * 2))
	var directions := PackedInt32Array([1, -1, stride, -stride, stride + 1, stride - 1, 1 - stride, -stride - 1])
	var candidates := PackedInt32Array()
	for y in h:
		var offset := (y + DEPTH) * stride + DEPTH
		for x in w:
			var i := (y * w + x) * 4
			if pixels[i + 3] < 8:
				# Far transparent texels are outside fix_alpha_edges' radius,
				# but can still affect mipmaps and block compression.
				pixels.encode_u32(i, 0)
				continue
			var high := maxi(pixels[i], maxi(pixels[i + 1], pixels[i + 2]))
			var low := mini(pixels[i], mini(pixels[i + 1], pixels[i + 2]))
			if high <= 40:
				mask[offset + x] = LINE
			elif high - low <= 40 or low > 48 or pixels[i + 3] < 96:
				mask[offset + x] = MATTE
				candidates.append(offset + x)
			else:
				mask[offset + x] = FILL

	# White backgrounds trapped inside closed outlines have no exterior
	# edge. Pick those gaps explicitly so white eyes, teeth and claws stay.
	if not clear_at.is_empty():
		_clear_enclosed_matte(pixels, mask, w, h, stride, clear_at)

	# Follow the boundary around tight corners. Stop at the solid
	# outline so the highlights and colored interior stay intact.
	var fringe := PackedInt32Array()
	for pos in candidates:
		if mask[pos] == OUTSIDE: continue
		for direction in directions:
			if mask[pos + direction] != OUTSIDE: continue
			fringe.append(pos)
			break

	var visited := PackedByteArray()
	visited.resize(mask.size())
	for pos in fringe: visited[pos] = 1
	var start := 0
	for step in DEPTH - 1:
		var end := fringe.size()
		for index in range(start, end):
			for direction in directions:
				var next := fringe[index] + direction
				if mask[next] != MATTE or visited[next]: continue
				visited[next] = 1
				fringe.append(next)
		start = end

	for pos in fringe:
		@warning_ignore("integer_division")
		var i := ((pos / stride - DEPTH) * w + pos % stride - DEPTH) * 4
		var matte := (pixels[i] + 2 * pixels[i + 1] + pixels[i + 2]) * 0.25
		var coverage := roundi(pixels[i + 3] * (255.0 - matte) / 255.0)
		pixels.encode_u32(i, 0)
		if coverage <= 4: continue
		var attached := false
		for direction in directions:
			var inside := pos + direction
			for step in DEPTH - 1:
				if mask[inside] != MATTE: break
				inside += direction
			if mask[inside] == LINE:
				attached = true
				break
		if not attached: continue
		pixels[i + 3] = coverage
	image.set_data(w, h, false, Image.FORMAT_RGBA8, pixels)


static func _clear_enclosed_matte(pixels: PackedByteArray, mask: PackedByteArray, w: int, h: int, stride: int, points: PackedVector2Array) -> void:
	var pending := PackedInt32Array()
	var directions := PackedInt32Array([1, -1, stride, -stride])
	for point in points:
		var pixel := Vector2i(point)
		if Rect2i(0, 0, w, h).has_point(pixel):
			pending.append((pixel.y + DEPTH) * stride + pixel.x + DEPTH)
	var cursor := 0
	while cursor < pending.size():
		var pos := pending[cursor]
		cursor += 1
		if mask[pos] != MATTE: continue
		@warning_ignore("integer_division")
		var i := ((pos / stride - DEPTH) * w + pos % stride - DEPTH) * 4
		var high := maxi(pixels[i], maxi(pixels[i + 1], pixels[i + 2]))
		var low := mini(pixels[i], mini(pixels[i + 1], pixels[i + 2]))
		if low < 196 or high - low > 16: continue
		mask[pos] = OUTSIDE
		pixels.encode_u32(i, 0)
		for direction in directions:
			if mask[pos + direction] == MATTE:
				pending.append(pos + direction)
