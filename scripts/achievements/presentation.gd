const METALS := "res://assets/content/ui/mastery-medals/metals.png"
const JEWELS := "res://assets/content/ui/mastery-medals/jewels.png"
const ELITE_METALS := "res://assets/content/ui/mastery-medals/elite-metals.png"
const ELITE_JEWELS := "res://assets/content/ui/mastery-medals/elite-jewels.png"
const WINGED := "res://assets/content/ui/mastery-medals/winged.png"

# Each rank keeps its source and full silhouette together. All medal displays
# share these frames, including the tier goal cards and award animations.
const MASTERY_MEDAL_FRAMES := [
	{"sheet": METALS, "region": Rect2(67, 56, 517, 536)},
	{"sheet": METALS, "region": Rect2(665, 56, 517, 536)},
	{"sheet": METALS, "region": Rect2(66, 658, 517, 536)},
	{"sheet": METALS, "region": Rect2(665, 658, 517, 536)},
	{"sheet": JEWELS, "region": Rect2(94, 96, 484, 492)},
	{"sheet": JEWELS, "region": Rect2(670, 96, 484, 492)},
	{"sheet": JEWELS, "region": Rect2(94, 670, 484, 492)},
	{"sheet": JEWELS, "region": Rect2(670, 670, 484, 492)},
	{"sheet": WINGED, "region": Rect2(88, 92, 620, 357)},
	{"sheet": WINGED, "region": Rect2(839, 92, 585, 357)},
	{"sheet": ELITE_METALS, "region": Rect2(166, 66, 358, 484)},
	{"sheet": ELITE_METALS, "region": Rect2(728, 66, 358, 484)},
	{"sheet": ELITE_METALS, "region": Rect2(166, 668, 358, 484)},
	{"sheet": ELITE_METALS, "region": Rect2(728, 668, 358, 484)},
	{"sheet": ELITE_JEWELS, "region": Rect2(158, 78, 365, 492)},
	{"sheet": ELITE_JEWELS, "region": Rect2(731, 78, 365, 492)},
	{"sheet": ELITE_JEWELS, "region": Rect2(158, 680, 365, 492)},
	{"sheet": ELITE_JEWELS, "region": Rect2(731, 680, 365, 492)},
	{"sheet": WINGED, "region": Rect2(131, 536, 543, 414)},
	{"sheet": WINGED, "region": Rect2(858, 536, 555, 416)},
]

const TOTAL_LEVEL_ART := "res://assets/content/achievements/achievement-total-level.png"
const CRIT_ART := "res://assets/content/achievements/achievement-crit.png"
const CREDIT_ART := CRIT_ART
const CUMULATIVE_MEDALS_ART := "res://assets/content/achievements/achievement-cumulative-medals.png"
const ELITE_MEDAL_FIRST_LEVEL := 11
const ELITE_MEDAL_LAST_PLAIN_LEVEL := 18
const ELITE_MEDAL_DISPLAY_SCALE := 1.22
const WINGED_MEDAL_DISPLAY_SCALES := {
	9: 1.79,
	10: 1.57,
	19: 1.77,
	20: 1.77,
}

const UiLayout = preload("res://scripts/ui/ui_layout.gd")
static var mastery_medal_textures := {}


class MedalSparkleStar:
	extends Control

	var fill_color := Color.WHITE
	var outline_color := Color("#171615", 0.66)
	var ink_inset := 0.0

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			pivot_offset = size * 0.5
			queue_redraw()

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0: return
		var center := size * 0.5
		var outer := minf(size.x, size.y) * 0.48
		var inner := outer * 0.34
		var points := PackedVector2Array()
		var inner_points := PackedVector2Array()
		for i in range(8):
			var angle := -PI * 0.5 + float(i) * PI * 0.25
			var direction := Vector2(cos(angle), sin(angle))
			points.append(center + direction * (outer if i % 2 == 0 else inner))
			var tip := outer - maxf(1.75, outer * ink_inset)
			var notch := maxf(0.5, inner - maxf(1.0, inner * ink_inset))
			inner_points.append(center + direction * (tip if i % 2 == 0 else notch))
		draw_polygon(points, PackedColorArray([outline_color]))
		draw_polygon(inner_points, PackedColorArray([fill_color]))


static func clear_cache() -> void:
	mastery_medal_textures.clear()


static func card(color: Color, radius: int, margin: int, surface_style: Callable) -> StyleBoxFlat:
	return surface_style.call(color, radius, margin, true) as StyleBoxFlat


static func toast_queue_badge() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#2f2a21")
	style.border_color = Color("#fff2c4")
	style.set_border_width_all(4)
	style.set_corner_radius_all(999)
	UiLayout.content_margins(style, 9, 4, 9, 5)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 2.5)
	return style


static func mastery_medal_texture(level: int, max_level: int, texture_loader: Callable, visual_fallback: Callable) -> Texture2D:
	var index := clampi(level - 1, 0, clampi(max_level, 1, MASTERY_MEDAL_FRAMES.size()) - 1)
	if mastery_medal_textures.has(index):
		return mastery_medal_textures[index]
	var frame: Dictionary = MASTERY_MEDAL_FRAMES[index]
	var source := texture_loader.call(frame.sheet) as Texture2D
	if source == null:
		return visual_fallback.call() as Texture2D
	var atlas := AtlasTexture.new()
	atlas.atlas = source
	atlas.region = frame.region
	atlas.filter_clip = true
	mastery_medal_textures[index] = atlas
	return atlas


static func mastery_medal_visual_texture(level: int, max_level: int, texture_loader: Callable, visual_fallback: Callable) -> Texture2D:
	return mastery_medal_texture(level, max_level, texture_loader, visual_fallback)


static func mastery_medal_display_scale(level: int) -> float:
	if WINGED_MEDAL_DISPLAY_SCALES.has(level):
		return float(WINGED_MEDAL_DISPLAY_SCALES.get(level))
	return ELITE_MEDAL_DISPLAY_SCALE if level >= ELITE_MEDAL_FIRST_LEVEL and level <= ELITE_MEDAL_LAST_PLAIN_LEVEL else 1.0


static func progress_pct(achievement: Dictionary) -> float:
	var target := maxi(1, int(achievement.get("target", 1)))
	var current := clampi(int(achievement.get("current", 0)), 0, target)
	return clampf(float(current) / float(target) * 100.0, 0.0, 100.0)
