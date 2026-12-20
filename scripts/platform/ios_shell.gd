extends Control
## iPhone shell around the unchanged game scene.
##
## A notch or Dynamic Island and the home indicator leave only part of the screen
## free for controls. The game lays itself out against its own viewport, so this
## scene gives it a viewport the size of the safe area and carries the game's edge
## colors on into the strips above and below. project.godot picks this scene with
## run/main_scene.ios; every other platform still starts scenes/main.tscn directly.

const GAME_SCENE_PATH := "res://scenes/main.tscn"
const SHELL_GROUP := &"ios_shell"
## "top,bottom" in window pixels. Lets a desktop run check the iPhone layout.
const TEST_INSETS_ENV := "IDLE_ELITE_SAFE_AREA_INSETS"
const INSET_CHECK_SECONDS := 0.5
## The game's outermost row of pixels at the seam, blurred more the further out it
## goes. Without the blur, artwork that reaches the edge leaves streaks.
const EDGE_SHADER := "shader_type canvas_item;
uniform float edge_y = 0.0;
uniform float seam = 0.0;
void fragment() {
	float spread = 0.02 * abs(UV.y - seam);
	vec3 sum = vec3(0.0);
	for (int i = -8; i <= 8; i++) {
		sum += texture(TEXTURE, vec2(clamp(UV.x + float(i) * spread, 0.0, 1.0), edge_y)).rgb;
	}
	COLOR = vec4(sum / 17.0, 1.0);
}
"

var game_container: SubViewportContainer
var game_viewport: SubViewport
var top_strip: TextureRect
var bottom_strip: TextureRect
var insets := Vector2i(-1, -1)
var inset_check_elapsed := 0.0

func _ready() -> void:
	# main.gd does this for itself only when it is the running scene.
	get_tree().auto_accept_quit = false
	add_to_group(SHELL_GROUP)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_viewport()
	top_strip = _build_strip("TopStrip", 1.0)
	bottom_strip = _build_strip("BottomStrip", 0.0)
	resized.connect(_layout)
	_layout()
	game_viewport.add_child(load(GAME_SCENE_PATH).instantiate())

func _process(delta: float) -> void:
	inset_check_elapsed += delta
	if inset_check_elapsed >= INSET_CHECK_SECONDS:
		inset_check_elapsed = 0.0
		if _screen_insets() != insets:
			_layout()

## How much of the game's viewport the keyboard covers, in the game's own units.
## raw_height is DisplayServer.virtual_keyboard_get_height(), in window pixels.
func keyboard_overlap(raw_height: float) -> float:
	return maxf(0.0, raw_height * _canvas_units_per_pixel() - bottom_strip.size.y)

func _build_viewport() -> void:
	game_container = SubViewportContainer.new()
	game_container.name = "SafeArea"
	game_container.stretch = true
	add_child(game_container)
	game_viewport = SubViewport.new()
	game_viewport.name = "Game"
	# A SubViewport starts with engine defaults. Match what the game gets on the
	# other platforms, where it draws straight into the root viewport.
	var root := get_tree().root
	game_viewport.disable_3d = true
	game_viewport.gui_embed_subwindows = true
	game_viewport.audio_listener_enable_2d = true
	game_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for property in ["msaa_2d", "canvas_item_default_texture_filter", "canvas_item_default_texture_repeat", "snap_2d_transforms_to_pixel", "snap_2d_vertices_to_pixel", "physics_object_picking"]:
		game_viewport.set(property, root.get(property))
	game_container.add_child(game_viewport)

func _build_strip(strip_name: String, seam: float) -> TextureRect:
	var strip := TextureRect.new()
	strip.name = strip_name
	strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	strip.stretch_mode = TextureRect.STRETCH_SCALE
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.texture = game_viewport.get_texture()
	var shader := Shader.new()
	shader.code = EDGE_SHADER
	strip.material = ShaderMaterial.new()
	strip.material.shader = shader
	strip.material.set_shader_parameter("seam", seam)
	add_child(strip)
	return strip

func _layout() -> void:
	insets = _screen_insets()
	var scale_to_canvas := _canvas_units_per_pixel()
	# Whole units keep the game's pixels lined up with the root viewport's.
	var top := ceilf(float(insets.x) * scale_to_canvas)
	var bottom := ceilf(float(insets.y) * scale_to_canvas)
	var game_height := maxf(1.0, floorf(size.y) - top - bottom)
	top_strip.position = Vector2.ZERO
	top_strip.size = Vector2(size.x, top)
	top_strip.visible = top > 0.0
	game_container.position = Vector2(0.0, top)
	game_container.size = Vector2(size.x, game_height)
	bottom_strip.position = Vector2(0.0, top + game_height)
	bottom_strip.size = Vector2(size.x, maxf(0.0, size.y - top - game_height))
	bottom_strip.visible = bottom > 0.0
	top_strip.material.set_shader_parameter("edge_y", 0.5 / game_height)
	bottom_strip.material.set_shader_parameter("edge_y", 1.0 - 0.5 / game_height)

func _canvas_units_per_pixel() -> float:
	var window_height := DisplayServer.window_get_size().y
	return size.y / float(window_height) if window_height > 0 else 1.0

func _screen_insets() -> Vector2i:
	var test_insets := OS.get_environment(TEST_INSETS_ENV).split_floats(",", false)
	if test_insets.size() == 2:
		return Vector2i(int(test_insets[0]), int(test_insets[1]))
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.y <= 0:
		return Vector2i.ZERO
	return Vector2i(maxi(0, safe.position.y), maxi(0, DisplayServer.screen_get_size().y - safe.end.y))
