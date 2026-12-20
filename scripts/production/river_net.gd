extends RefCounted

signal hauled(outputs: Dictionary)
signal changed

const MAX_LEVEL := 3

var host: Node
var rules := {}
var level := 0
var enabled := false
var elapsed := 0.0


func _init(owner: Node) -> void:
	host = owner


func reset() -> void:
	level = 0
	enabled = false
	elapsed = 0.0


func for_save() -> Dictionary:
	return {"level": level, "enabled": enabled, "elapsed": elapsed}


# Use the same normalization for loading and rollback protection. A malformed
# level or an orphaned net cannot make the next valid save look like a loss.
static func saved_level(production: Dictionary) -> int:
	if not production.get("wheel_built") is bool or not production.wheel_built: return 0
	var net: Variant = production.get("river_net")
	if not net is Dictionary: return 0
	var n: Variant = net.get("level")
	if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(n): return 0
	return int(n) if n >= 1 and n <= MAX_LEVEL and n == int(n) else 0


func restore(production: Dictionary) -> void:
	reset()
	var n := saved_level(production)
	if n == 0 or n > rules.get("levels", []).size(): return
	level = n
	var net: Dictionary = production.river_net
	enabled = net.get("enabled") is bool and net.enabled
	var seconds: Variant = net.get("elapsed")
	if typeof(seconds) in [TYPE_INT, TYPE_FLOAT] and is_finite(seconds) and seconds >= 0.0 and seconds < duration():
		elapsed = float(seconds)


func next_upgrade() -> Dictionary:
	return rules.levels[level] if level < rules.get("levels", []).size() else {}


func upgrade() -> bool:
	var production = host._production_runtime()
	var price: Dictionary = next_upgrade().get("cost", {})
	if price.is_empty() or not production.state.wheel_built: return false
	if not production.available_inputs(price): return false
	var fraction := progress()
	for id in price:
		host.material_runtime.spend_amount(id, price[id])
	level += 1
	# Faster gear keeps the fraction paid in time, never a second catch.
	elapsed = fraction * duration()
	host._mark_save_dirty("river net built")
	changed.emit()
	return true


func toggle() -> void:
	if level <= 0 or not host._production_runtime().state.wheel_built: return
	enabled = not enabled
	host._mark_save_dirty("river net switch")
	changed.emit()


func spec() -> Dictionary:
	return rules.levels[maxi(0, level - 1)]


func duration() -> float:
	return float(spec().seconds)


func progress() -> float:
	return clampf(elapsed / duration(), 0.0, 1.0) if level > 0 else 0.0


func full() -> bool:
	var data := spec()
	for id in data.catch:
		if host.material_runtime.amount(id) < data.limit: return false
	return true


func has_bait() -> bool:
	var available: float = host.material_runtime.amount("bait")
	if available < rules.input.bait: return false
	if host.running_skill_id == "fishing" and host._production_runtime().bait_active(host.running_action_id):
		return available >= rules.input.bait + rules.active_fishing_reserve
	return true


func next_seconds() -> float:
	if level <= 0 or not enabled or not has_bait() or full(): return INF
	return maxf(0.0, duration() - elapsed)


# Fishing can take the last bait, so no money or items are reserved on start.
# Check again at landing. Existing hand-gathered stock is never clamped down.
func finish_haul(feedback: bool) -> void:
	if next_seconds() > 0.000001: return
	var data := spec()
	var outputs := {}
	for id in data.catch:
		var count := mini(int(data.catch[id]), int(data.limit) - int(host.material_runtime.amount(id)))
		if count > 0: outputs[id] = count
	if outputs.is_empty() or not host.material_runtime.spend_amount("bait", rules.input.bait): return
	elapsed = 0.0
	for id in outputs:
		host.material_runtime.add_amount(id, outputs[id])
	if not has_bait(): host._action_runtime().invalidate_stat_cache()
	host._mark_save_dirty("river net haul")
	if feedback: hauled.emit(outputs)
