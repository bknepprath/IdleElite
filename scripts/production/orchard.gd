extends RefCounted

signal harvested(row: int, berries: int, honey: int, automatic: bool, first: int, count: int)
signal improved(upgrade: String)

const ACTION := "prune-orchard-row"
const SKILL := "woodcutting"
const UPGRADE_LIMITS := {"basket":3, "hive":3, "picker":1}
const MATERIAL_SOURCES := {
	"wooden-parts":"carve-spyglass-tube", "empty-bottle":"shape-bottles", "lens":"grind-lens"
}

var host
var rules := {}
var upgrades := {}
var row := 0
# Number of bushes already picked in the current row, in traversal order.
var picked := 0
var elapsed := 0.0
var enabled := false

func _init(game) -> void:
	host = game

func reset() -> void:
	upgrades.clear()
	row = 0
	picked = 0
	elapsed = 0.0
	enabled = false

func for_save() -> Dictionary:
	var data := {"row":row, "picked":picked, "elapsed":elapsed, "upgrades":upgrades.duplicate(), "enabled":enabled}
	# Older clients reject a hive value above 1 as corrupt. Keep their base
	# purchase readable if a save is opened on a device awaiting the update.
	if int(upgrades.get("hive", 0)) > 1:
		data.hive_level = upgrades.hive
		data.upgrades.hive = 1
	return data

static func _level(data: Variant, key: String) -> int:
	if not data is Dictionary or not data.get("upgrades") is Dictionary: return 0
	var n: Variant = data.upgrades.get(key, 0)
	if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(n): return 0
	if n < 0 or n > UPGRADE_LIMITS[key] or int(n) != n: return 0
	if key == "hive" and n == 1:
		var level: Variant = data.get("hive_level")
		if typeof(level) in [TYPE_INT, TYPE_FLOAT] and is_finite(level) and level >= 2 and level <= UPGRADE_LIMITS.hive and int(level) == level:
			return int(level)
	return int(n)

static func regresses(before: Variant, after: Variant) -> bool:
	for key in UPGRADE_LIMITS:
		if _level(before, key) > _level(after, key): return true
	return false

func restore(data: Variant) -> void:
	reset()
	if rules.is_empty() or not data is Dictionary: return
	for key in UPGRADE_LIMITS:
		var n := _level(data, key)
		if n > 0: upgrades[key] = n
	var next_row: Variant = data.get("row", 0)
	if typeof(next_row) in [TYPE_INT, TYPE_FLOAT] and is_finite(next_row) and next_row == int(next_row) and next_row >= 0 and next_row < rules.rows:
		row = int(next_row)
		# Saves from the full-row picker always stopped on a row boundary.
		var partial: Variant = data.get("picked", 0)
		if typeof(partial) in [TYPE_INT, TYPE_FLOAT] and is_finite(partial) and partial == int(partial) and partial >= 0 and partial < rules.bushes_per_row:
			picked = int(partial)
	if not upgrades.has("picker"): return
	var progress: Variant = data.get("elapsed", 0)
	if typeof(progress) in [TYPE_INT, TYPE_FLOAT] and is_finite(progress) and progress >= 0.0 and progress < rules.passive_seconds:
		elapsed = float(progress)
	enabled = data.get("enabled") is bool and data.enabled

func cost(key: String) -> Dictionary:
	var level := int(upgrades.get(key, 0))
	var prices: Array = rules.get("upgrades", {}).get(key, [])
	return prices[level] if level < prices.size() else {}

func accessible() -> bool:
	var action: Dictionary = host._action_data(SKILL, ACTION)
	return not action.is_empty() and host._activity_unlock_runtime()._is_action_unlocked(SKILL, action)

func requires_wheel(key: String) -> bool:
	var powered := key == "picker" or (key == "hive" and upgrades.has("hive"))
	return powered and not host._production_runtime().state.wheel_built

func upgrade(key: String) -> bool:
	if not UPGRADE_LIMITS.has(key) or requires_wheel(key) or not accessible(): return false
	var price := cost(key)
	if price.size() != 1: return false
	var material: String = price.keys()[0]
	if not host.material_runtime.spend_amount(material, price[material]): return false
	upgrades[key] = int(upgrades.get(key, 0)) + 1
	if key == "picker": enabled = true
	host._mark_save_dirty("orchard upgrade")
	improved.emit(key)
	return true

func toggle() -> void:
	if not upgrades.has("picker") or requires_wheel("picker"): return
	enabled = not enabled
	host._mark_save_dirty("orchard picker")
	improved.emit("picker")

func pick_width(next_level := false) -> int:
	var level := int(upgrades.get("basket", 0)) + int(next_level)
	var widths: Array = rules.picks_per_action
	return int(widths[mini(level, widths.size() - 1)])

func next_count() -> int:
	return mini(pick_width(), int(rules.bushes_per_row) - picked)

func bonus() -> int:
	return int(rules.bonus_berries) + int(upgrades.get("basket", 0))

func pruning() -> bool:
	return host.running_action_id == ACTION and host.running_skill_id == SKILL

func _honey_room() -> int:
	var mats = host.material_runtime
	return maxi(0, int(rules.honey_limit) - int(mats.amount("honey") + mats.amount("bottled-honey")))

func full() -> bool:
	if host.material_runtime.amount("berries") < int(rules.berry_limit): return false
	# Each stock has its own cap. The hive can supply a Waterwheel order
	# even when the picker has nowhere to put another berry.
	if not upgrades.has("hive") or not rules.get("hive_at_berry_limit", false): return true
	return _honey_room() == 0 and not host._production_runtime().can_feed_bait_directly()

func next_seconds() -> float:
	if not enabled or pruning() or full() or requires_wheel("picker"): return INF
	return maxf(0.0, float(rules.passive_seconds) - elapsed)

# Base rewards include berry preparation. Each bush pays once. A wider
# basket bought mid-row takes only the fruit remaining in that row.
func harvest(base_berries: int, automatic: bool, feedback: bool) -> Dictionary:
	var current := row
	var first := picked
	var count := next_count()
	picked += count
	var finished_row := picked == int(rules.bushes_per_row)
	var last := finished_row and current + 1 == int(rules.rows)
	if finished_row:
		picked = 0
		row = 0 if last else current + 1
	var berries := base_berries * count + (bonus() if last else 0)
	var honey := int(upgrades.get("hive", 0)) if last else 0
	var mats = host.material_runtime
	if automatic:
		berries = mini(berries, maxi(0, int(rules.berry_limit) - int(mats.amount("berries"))))
		if honey > 0:
			var room := _honey_room()
			if room == 0: host._production_runtime().feed_bait_directly(honey)
			honey = mini(honey, room)
	var action_key: String = host._action_key(SKILL, ACTION) if feedback and not automatic else ""
	var rewards := {}
	if berries > 0:
		mats.collect_amount("berries", berries, action_key, 2 if base_berries > 1 else 1)
		rewards["berries"] = berries
	if honey > 0:
		var production = host._production_runtime()
		var reserved := mini(honey, production.hive_honey_for_bait())
		var loose: int = reserved + int(production.divert_honey(honey - reserved, action_key))
		if loose > 0:
			mats.collect_amount("honey", loose, action_key)
			rewards.honey = loose
		if honey > loose: rewards["bottled-honey"] = honey - loose
	if feedback: harvested.emit(current, berries, honey, automatic, first, count)
	return rewards

func finish_pick(feedback: bool) -> void:
	elapsed = 0.0
	harvest(1, true, feedback)
	host._mark_save_dirty("orchard picked")
