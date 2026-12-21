extends "res://scripts/scenes/scene_stage.gd"

# Piece by piece from one side to the other. As soon as it is finished,
# somebody comes along and proves that it was needed.

const SKINS := {
	"patch-fence": {"look": "fence", "time": 2.5, "help": "Every success nails down one board. Finish the fence for a big bonus. The ram has opinions about fences."},
	"build-bridge-over-tiny-puddle": {"look": "bridge", "time": 3.4, "help": "Every success lays one plank. Once the bridge is finished, the neighbors cross it and pay. The puddle keeps growing, so every bridge gets a little longer."},
	"construct-fishing-pier": {"look": "pier", "time": 3.6, "help": "Every success adds a piece of pier. A finished pier brings a boat and a big bonus. Somebody should tell the captain about untying ropes."},
}

var look := {}
var finish_age := 99.0
var built := 0.0
var count := 1
var trip := 0


static func pictures(_id: String) -> Array:
	return ["scenes/build", "barriers/workers/hammer", "scenes/friends", "scenes/poses"]


func setup_world() -> void:
	look = SKINS[scene.id]
	sheet = "build"
	add_target("work", Rect2(20, 250, 860, 340), tap_scene, "Build")


func help_text() -> String:
	return look.help


func target_enabled(_id: String) -> bool:
	return not running() or scene.has_tap()


func finale() -> bool:
	return finish_age < look.time


func sync_world() -> void:
	built = scene.step
	count = int(scene.need())
	trip = scene.rounds
	finish_age = 99.0


func on_event(event: Dictionary) -> void:
	if not event.has("success"): return
	if event.done:
		built = count
		finish_age = 0.0
		pop_rewards(event.rewards, Vector2(450, 372))
	else: built = scene.step


func move_world(delta: float, _active: bool) -> bool:
	var was := finish_age
	finish_age += delta
	if was < look.time and finish_age >= look.time: sync_world()
	return finish_age < look.time + 0.1


func draw_world(active: bool) -> void:
	call("_draw_" + str(look.look), active)
	var names: Array = scene.rules.names
	goal(216, str(names[mini(trip, names.size() - 1)]) if not names.is_empty() else "%d finished" % scene.rounds)


# ---- The fence ----

const GAP := 158.0
const FENCE := 566.0

func _draw_fence(active: bool) -> void:
	var gaps := maxi(1, ceili(count / 2.0))
	var start := 450.0 - gaps * GAP * 0.5
	var run := east() - west() + 356.0
	var ram := east() + 163.0 - run * clampf(finish_age / 1.5, 0.0, 1.0)
	for index in gaps + 1:
		var x := start + index * GAP
		var tilt := 0.0
		if finish_age < look.time and ram < x: tilt = minf(1.0, (x - ram) / 160.0) * (0.35 if index % 2 else -0.28)
		shadow(Vector2(x, FENCE), 26)
		put("post", Vector2(x, FENCE), 1.0, tilt)
	for index in count:
		if index + 1.0 > built + 0.01: continue
		var home := Vector2(start + (floori(index / 2.0) + 0.5) * GAP, FENCE - (54.0 if index % 2 == 0 else 108.0))
		var angle := 0.03 * (1 if index % 3 else -1)
		if finish_age < look.time and ram < home.x:
			# Knocked off by the ram, one after the other.
			var t := (home.x - ram) / run * 1.5
			home += Vector2(-150.0 + (index * 67) % 210, -560.0 + (index * 41) % 130) * t + Vector2(0, 900.0 * t * t)
			angle += t * (7.0 if index % 2 else -6.0)
		elif index == ceili(built) - 1 and hit and hit_age < 0.2: home.y += sin(hit_age * 60.0) * 4.0
		put("rail", home, 1.0, angle)
	if finish_age < 1.6:
		var hop := absf(sin(finish_age * 16.0)) * 20.0
		shadow(Vector2(ram, FENCE + 14), 80)
		put("friends/ram", Vector2(ram, FENCE + 16 - hop), 1.05, sin(finish_age * 16.0) * 0.07, Color.WHITE, true)
	var current := clampi(floori(built), 0, count - 1)
	var x := start + (floori(current / 2.0) + 0.5) * GAP
	if finish_age < look.time:
		pose("fall" if finish_age > 0.55 and finish_age < 1.7 else "stand", Vector2(minf(x, 700.0) - 130.0, 588.0), 0.92, false, 0.0)
		return
	worker("hammer", Vector2(x - 92.0, 592), 226.0)


# ---- The bridge ----

const DECK := 476.0

func _plank_x(index: float, from: float, to: float) -> float:
	return from + (to - from) * (index + 0.5) / count


func _draw_bridge(active: bool) -> void:
	var from := 184.0
	var to := 716.0
	var wide := (to - from) / count
	var drop := clampf((finish_age - 2.6) / 0.8, 0.0, 1.0) if finish_age < look.time else 0.0
	put("duck", Vector2(450 + sin(clock * 0.35) * 170.0, 588 + sin(clock * 1.9) * 4.0), 0.8, sin(clock * 1.9) * 0.05, Color.WHITE, cos(clock * 0.35) < 0.0)
	if trip >= 3: put("fin", Vector2(450 - sin(clock * 0.28) * 200.0, 572 + sin(clock * 1.3) * 5.0), 0.8, 0.0, Color.WHITE, cos(clock * 0.28) > 0.0)
	if built > 0.0 and drop <= 0.0: rope(Vector2(from - 6, DECK + 14), Vector2(minf(to, from + wide * built) + 4, DECK + 14), 9.0, Color("#c9a66b"), 5.0)
	for index in ceili(built):
		var at := Vector2(_plank_x(index, from, to), DECK)
		var share := clampf(built - index, 0.0, 1.0)
		if drop > 0.0: at += Vector2(sin(index * 2.1) * 30.0 * drop, 150.0 * drop * drop + index % 3 * 12.0 * drop)
		elif finish_age < look.time: at.y += sin(finish_age * 15.0 + index) * 3.0
		put("plank", at, 1.0, drop * (index % 2 * 2 - 1) * 0.8, Color(1, 1, 1, share * (1.0 - drop)), false, Vector2(wide * 1.04 / 56.0, 1.0))
	if finish_age < look.time:
		pose("cheer", Vector2(96, DECK - 2 - absf(sin(finish_age * 7.0)) * 14.0), 0.78)
		var guests := ["thieving/crew0", "friends/hound", "thieving/crew4"]
		for index in guests.size():
			var t := clampf((finish_age - 0.25 - index * 0.32) / 1.9, 0.0, 1.0)
			if t <= 0.0 or t >= 1.0: continue
			var place := Vector2(lerpf(west() - 93.0, east() + 93.0, t), DECK - 6.0 - absf(sin(t * 34.0)) * 12.0)
			put(guests[index], place, 0.86, sin(t * 34.0) * 0.05)
		return
	var x := _plank_x(maxf(0.0, floorf(built)) - 1.0, from, to) - 26.0
	worker("hammer", Vector2(maxf(108.0, x), DECK - 6), 206.0)


# ---- The pier ----

const PIER := 492.0

func _draw_pier(active: bool) -> void:
	var from := 72.0
	var to := 640.0
	var wide := (to - from) / count
	var leaving := clampf((finish_age - 2.35) / 1.2, 0.0, 1.0) if finish_age < look.time else 0.0
	var pull := leaving * leaving * (east() + 63.0)
	var bob := sin(clock * 1.7) * 5.0
	# The boat waits far out until the pier reaches it.
	var kind := "boat%d" % (trip % 3)
	var far := Vector2(812, 440 + bob)
	var docked := Vector2(766, 556 + bob)
	if finish_age < look.time:
		var come := out(finish_age / 0.9)
		put(kind, far.lerp(docked, come) + Vector2(pull, 0), lerpf(0.5, 1.0, come), sin(clock * 1.7) * 0.03)
	else: put(kind, far, 0.5, sin(clock * 1.7) * 0.03)
	for index in ceili(built):
		var x := _plank_x(index, from, to) + pull
		if index % 2 == 0: put("pile", Vector2(x, PIER + 2), 0.9)
	for index in ceili(built):
		var at := Vector2(_plank_x(index, from, to) + pull, PIER + (sin(finish_age * 30.0 + index) * 4.0 if leaving > 0.0 else 0.0))
		put("plank", at, 1.0, 0.0, Color(1, 1, 1, clampf(built - index, 0.0, 1.0)), false, Vector2(wide * 1.04 / 56.0, 1.0))
	if finish_age < look.time:
		rope(Vector2(626 + pull, PIER - 6), Vector2(700 + pull, 534 + bob), 16.0)
		if leaving > 0.0:
			pose("fall", Vector2(330, PIER + 34 + leaving * 60.0), 0.9, false, -0.2)
			burst(Vector2(330, PIER + 60), leaving, 1.3)
		else: pose("cheer", Vector2(480, PIER - 12 - absf(sin(finish_age * 7.0)) * 14.0), 0.8)
		return
	var x := _plank_x(maxf(0.0, floorf(built)) - 1.0, from, to) - 30.0
	worker("hammer", Vector2(maxf(44.0, x), PIER - 12), 206.0)
