extends RefCounted

# A catch-up simulates minutes or hours in one frame. Use measured enemy defeats
# and completed runs instead of replaying physics or treating each XP tick as a kill.
var gear
var action_id: String
var pace: Array
var credit: Array
var totals := {"kills":0, "clears":0, "drops":0, "new":0, "repeat_xp":0}
var _level := -1
var _rates := Vector2.ZERO
var _max_score := 0.0


func _init(equipment, id: String) -> void:
	gear = equipment
	action_id = id
	pace = gear.rules.offline_pace[id]
	credit = gear.offline_credit.get(id, [0.0, 0.0])
	var strongest := {}
	for keys in gear.arenas.values():
		for key in keys:
			var item: Dictionary = gear.items[key]
			strongest[item.slot] = maxf(strongest.get(item.slot, 0.0), item.bonus)
	_max_score = float(gear.rules.burst_bonus) / gear.rules.burst_hits
	for slot in strongest:
		_max_score += _weight(slot) * strongest[slot]


# The companion boosts one strike per burst. Only worn pieces affect the pace.
func _weight(slot: String) -> float:
	return 1.0 / gear.rules.burst_hits if gear.rules.stats[slot] == "Burst" else 1.0


func _hourly_rate(level: int) -> Vector2:
	var lower: Array = pace[0]
	var upper: Array = lower
	for row in pace:
		upper = row
		if int(row[0]) >= level: break
		lower = row
	var score := 0.0
	if not gear.equipped.is_empty():
		score = float(gear.rules.burst_bonus) / gear.rules.burst_hits
		for slot in gear.equipped:
			score += _weight(slot) * float(gear.items[gear.equipped[slot]].bonus)
	var gear_ratio := clampf(score / _max_score, 0.0, 1.0)
	var fraction := clampf(float(level - int(lower[0])) / maxi(1, int(upper[0]) - int(lower[0])), 0.0, 1.0)
	return _sample(lower, gear_ratio).lerp(_sample(upper, gear_ratio), fraction)


static func _sample(row: Array, strength: float) -> Vector2:
	return Vector2(row[1], row[2]).lerp(Vector2(row[3], row[4]), strength)


# Seconds arrive at the offline rate. Each die still uses the unmodified live table.
func advance(level: int, seconds: float) -> int:
	if seconds <= 0.0: return 0
	if level != _level:
		_level = level
		_rates = _hourly_rate(level)
	var kills := _earn(0, seconds * _rates.x / 3600.0)
	var clears := _earn(1, seconds * _rates.y / 3600.0)
	totals.kills += kills
	totals.clears += clears
	var repeat_xp := 0
	for i in range(kills + clears * int(gear.rules.clear_bonus_rolls)):
		var drop: Dictionary = gear._roll(action_id)
		if drop.is_empty(): continue
		totals.drops += 1
		if drop.fresh:
			totals.new += 1
			_level = -1
		else:
			repeat_xp += int(drop.xp)
	totals.repeat_xp += repeat_xp
	return repeat_xp


func _earn(index: int, amount: float) -> int:
	var total := float(credit[index]) + amount
	var whole := floori(total + 0.000000001)
	credit[index] = maxf(0.0, total - whole)
	return whole


func finish() -> Dictionary:
	gear.offline_credit[action_id] = credit
	if totals.kills > 0:
		gear.kills[action_id] = int(gear.kills.get(action_id, 0)) + int(totals.kills)
	# Notify the log and active stage once, with no queued popups or sounds.
	if totals.kills > 0 or totals.drops > 0:
		gear._record_drops(totals.new > 0)
	return totals
