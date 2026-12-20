@tool
extends EditorImportPlugin

const Coverage := preload("res://addons/outlined_sprites/outline_coverage.gd")


func _get_importer_name() -> String: return "idle_elite.outline"
func _get_visible_name() -> String: return "Outlined sprite"
func _get_recognized_extensions() -> PackedStringArray: return ["png"]
func _get_save_extension() -> String: return "res"
func _get_resource_type() -> String: return "Texture2D"
func _get_priority() -> float: return 0.1 # Regular PNGs keep the stock importer.
func _get_preset_count() -> int: return 1
func _get_preset_name(_index: int) -> String: return "Default"
func _get_format_version() -> int: return 3


func _get_import_options(_path: String, _preset: int) -> Array[Dictionary]:
	return [
		{"name": "compress/mode", "default_value": 0, "property_hint": PROPERTY_HINT_ENUM, "hint_string": "Lossless,Lossy,VRAM Compressed"},
		{"name": "compress/lossy_quality", "default_value": 0.7},
		{"name": "mipmaps/generate", "default_value": false},
		{"name": "process/size_limit", "default_value": 0},
		{"name": "process/clear_matte_at", "default_value": PackedVector2Array()},
	]


func _get_option_visibility(_path: String, _option: StringName, _options: Dictionary) -> bool:
	return true


func _import(source_file: String, save_path: String, options: Dictionary, platform_variants: Array[String], _gen_files: Array[String]) -> Error:
	var image := Image.new()
	var error := image.load_png_from_buffer(FileAccess.get_file_as_bytes(source_file))
	if error != OK: return error
	Coverage.recover(image, options["process/clear_matte_at"])
	image.fix_alpha_edges()
	var limit: int = options["process/size_limit"]
	var longest := maxi(image.get_width(), image.get_height())
	if limit > 0 and longest > limit:
		var target := image.get_size() * limit / longest
		image.resize(maxi(1, target.x), maxi(1, target.y), Image.INTERPOLATE_LANCZOS)
		image.fix_alpha_edges()
	var display_size := image.get_size()
	# ASTC/BPTC generate their mip chain in full 4x4 blocks. Keep the
	# authored canvas as an atlas region if those blocks require padding.
	if options["compress/mode"] == 2:
		var padded := (display_size + Vector2i(3, 3)) / 4 * 4
		if padded != display_size: image.crop(padded.x, padded.y)
	if options["mipmaps/generate"]:
		error = image.generate_mipmaps()
		if error != OK: return error
	# Preserve the project's platform selection, including the web build's
	# override to one WebP instead of two VRAM-compressed payloads.
	if options["compress/mode"] == 2:
		for variant in ["bptc", "astc"]:
			var mode := PortableCompressedTexture2D.COMPRESSION_MODE_BPTC if variant == "bptc" else PortableCompressedTexture2D.COMPRESSION_MODE_ASTC
			error = _save(image, display_size, save_path + "." + variant + ".res", mode, 1.0)
			if error != OK: return error
			platform_variants.append(variant)
		return OK
	var compression := PortableCompressedTexture2D.COMPRESSION_MODE_LOSSY if options["compress/mode"] == 1 else PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS
	return _save(image, display_size, save_path + ".res", compression, options["compress/lossy_quality"])


func _save(image: Image, display_size: Vector2i, path: String, mode: PortableCompressedTexture2D.CompressionMode, quality: float) -> Error:
	var result := PortableCompressedTexture2D.new()
	result.set_keep_compressed_buffer(true)
	result.create_from_image(image, mode, false, quality)
	if result.get_size() != Vector2(image.get_size()): return ERR_CANT_CREATE
	if image.get_size() != display_size:
		var region := AtlasTexture.new()
		region.atlas = result
		region.region = Rect2(Vector2.ZERO, display_size)
		region.filter_clip = true
		return ResourceSaver.save(region, path)
	return ResourceSaver.save(result, path)
