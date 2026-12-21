class_name AchievementState

const MasteryState = preload("res://scripts/progression/mastery_state.gd")
const SkillState = preload("res://scripts/progression/skill_state.gd")

const TOTAL_LEVEL_TARGETS := [25, 50, 100, 150, 250, 375, 495]
const CUMULATIVE_TARGETS := [10, 25, 50, 100, 250, 500, 1000]
const TIER_COUNT_STEP := 5
const ACTIVITY_TIER_SIZE := 10
const ACTIVITY_CRIT_ACHIEVEMENT_CHANCE_MULT := 0.01
const _MEDAL_BUFF_STAMINA_SOFT_CAP := 0.72
const _MEDAL_BUFF_TIME_SOFT_CAP := 0.62
static func skill_medal_counts(host: Node, skill_id: String) -> Dictionary:
	var cache_key := "skill_medal_counts:%s:%s" % [host._action_runtime().stat_cache_version, skill_id]
	if host.reward_bonus_cache.has(cache_key): return host.reward_bonus_cache[cache_key]
	var actions: Array = mastery_actions_for_skill(host, skill_id)
	var tiers := []
	for _i in range(host.MASTERY_MAX_LEVEL):
		tiers.append(0)
	var cumulative := 0
	for action in actions:
		var level: int = _mastery_level_for_action(host, skill_id, action as Dictionary)
		cumulative += level
		if level > 0:
			var tier_index := mini(level, host.MASTERY_MAX_LEVEL) - 1
			tiers[tier_index] = int(tiers[tier_index]) + 1
	# A higher medal also counts toward every lower tier. Accumulate once per tier
	# instead of visiting every tier for every activity on each completion.
	for tier_index in range(tiers.size() - 2, -1, -1):
		tiers[tier_index] = int(tiers[tier_index]) + int(tiers[tier_index + 1])
	var counts := {
		"actions": actions.size(),
		"earned": cumulative,
		"possible": actions.size() * host.MASTERY_MAX_LEVEL,
		"tiers": tiers
	}
	host.reward_bonus_cache[cache_key] = counts
	return counts


static func skill_medal_max_stamina_bonus(host: Node, skill_id: String) -> int:
	if skill_id.is_empty(): return 0
	return int(floor(float(skill_medal_counts(host, skill_id).get("earned", 0)) / 3.0))


static func all_medal_counts(host: Node) -> Dictionary:
	var earned := 0
	var possible := 0
	for def in host.skill_defs:
		var counts := skill_medal_counts(host, str((def as Dictionary)["id"]))
		earned += int(counts["earned"])
		possible += int(counts["possible"])
	return {"earned": earned, "possible": possible}


static func skill_level_completion_counts(host: Node) -> Dictionary:
	var earned := 0
	for def in host.skill_defs:
		earned += clampi(SkillState.host_skill_level(host, str(def["id"])) - 1, 0, 98)
	return {"earned": earned, "possible": host.skill_defs.size() * 98}


static func elite_completion_counts(host: Node) -> Dictionary:
	var medal_counts := all_medal_counts(host)
	var skill_counts := skill_level_completion_counts(host)
	return {
		"earned": int(medal_counts["earned"]) + int(skill_counts["earned"]),
		"possible": int(medal_counts["possible"]) + int(skill_counts["possible"])
	}


static func most_impressive_activity(host: Node) -> Dictionary:
	var best := {}
	var best_score := -1.0
	var best_level := 0
	for def in host.skill_defs:
		var skill_id := str(def["id"])
		var actions: Array = mastery_actions_for_skill(host, skill_id)
		for action in actions:
			var action_id := str(action.get("id", ""))
			var level := MasteryState.level(host.mastery, host._action_key(skill_id, action_id))
			if level <= 0: continue
			var seconds_required := float(action.get("seconds", 1.0)) * ceilf(float(MasteryState.xp_for_level(level)) / MasteryState.xp_reward(action))
			if seconds_required > best_score or (is_equal_approx(seconds_required, best_score) and level > best_level):
				best_score = seconds_required
				best_level = level
				best = {
					"skill_id": skill_id,
					"action_id": action_id,
					"name": str(action.get("name", "")),
					"art": str(action.get("art", "")),
					"level": level,
					"medal": MasteryState.medal_name(level),
					"seconds_required": seconds_required
				}
	return best


static func global_medal_buff_lines(host: Node) -> String:
	var lines := active_global_buff_lines(host)
	return "\n".join(lines) if not lines.is_empty() else "Earn your first Bronze medal to unlock the first global buff."


static func active_global_buff_lines(host: Node) -> Array:
	var lines := []
	for buff in active_global_buffs(host):
		lines.append("%s %s" % [buff.amount, buff.name])
	return lines


static func active_global_buffs(host: Node) -> Array:
	var buffs := []
	var stamina_bonus := int(round(global_reward_bonus(host, "max_stamina")))
	var xp_bonus := int(round((global_reward_bonus(host, "xp_mult") + host._ad_bonus_runtime().xp_multiplier()) * 100.0))
	var speed_bonus := int(round((global_reward_bonus(host, "speed_mult") + host._ad_bonus_runtime().speed_multiplier()) * 100.0))
	var success_bonus := int(round(global_reward_bonus(host, "success_bonus")))
	var crit_bonus := global_reward_bonus(host, "crit_chance_mult") * 100.0
	if stamina_bonus > 0:
		buffs.append({"icon": "stamina", "name": "max stamina", "amount": "+%s" % stamina_bonus})
	if xp_bonus > 0:
		buffs.append({"icon": "xp", "name": "XP", "amount": "+%s%%" % xp_bonus})
	if speed_bonus > 0:
		buffs.append({"icon": "time", "name": "speed", "amount": "+%s%%" % speed_bonus})
	if success_bonus > 0:
		buffs.append({"icon": "rate", "name": "success", "amount": "+%s%%" % success_bonus})
	if crit_bonus > 0.0:
		buffs.append({"icon": "crit", "name": "crit chance", "amount": "+%s%%" % GameFormatting.percent_points(crit_bonus)})
	var firepit_regen_bonus: float = host._passive_modules_runtime().firepit_stamina_regen_bonus("woodcutting", host._unix_now())
	if firepit_regen_bonus > 0.0:
		buffs.append({"icon": "firepit", "name": "Woodcutting stamina regen",
			"amount": "+%s%%" % GameFormatting.percent_points(firepit_regen_bonus * 100.0)})
	return buffs


static func all_medal_tier_counts(host: Node) -> Array:
	var totals := []
	for _i in range(host.MASTERY_MAX_LEVEL):
		totals.append(0)
	for def in host.skill_defs:
		var counts := skill_medal_counts(host, str((def as Dictionary)["id"]))
		var tiers: Array = counts["tiers"]
		for i in range(mini(host.MASTERY_MAX_LEVEL, tiers.size())):
			totals[i] = int(totals[i]) + int(tiers[i])
	return totals


static func all_medal_summary(host: Node) -> Dictionary:
	var tiers := []
	for _i in range(host.MASTERY_MAX_LEVEL):
		tiers.append(0)
	var earned := 0
	var possible := 0
	var activity_count := 0
	for def in host.skill_defs:
		var counts := skill_medal_counts(host, str((def as Dictionary)["id"]))
		earned += int(counts.get("earned", 0))
		possible += int(counts.get("possible", 0))
		activity_count += int(counts.get("actions", 0))
		var skill_tiers: Array = counts.get("tiers", [])
		for i in range(mini(host.MASTERY_MAX_LEVEL, skill_tiers.size())):
			tiers[i] = int(tiers[i]) + int(skill_tiers[i])
	return {
		"earned": earned,
		"possible": possible,
		"tiers": tiers,
		"activity_count": activity_count
	}


static func total_activity_count(host: Node) -> int:
	var total := 0
	for def in host.skill_defs:
		total += int(mastery_actions_for_skill(host, str((def as Dictionary)["id"])).size())
	return total


static func mastery_actions_for_skill(host: Node, skill_id: String) -> Array:
	var actions := []
	for action in host.actions_by_skill.get(skill_id, []):
		var action_data := action as Dictionary
		if not MasteryState.action_has_mastery(host, action_data): continue
		actions.append(action_data)
	return actions


static func milestones(host: Node, include_log_only := true) -> Array:
	return _build_all_milestones(milestone_context(host, include_log_only), include_log_only)


static func milestone_context(host: Node, include_action_records := true) -> Dictionary:
	var context := {
		"total_level": SkillState.global_level(host.skills),
		"max_total_level": host.skill_defs.size() * 99,
		"activity_crit_seen": host.activity_crit_seen,
		"activity_mega_crit_seen": host.activity_mega_crit_seen,
		"crit_reward_text": "Reward: +%s%% crit chance" % GameFormatting.percent_points(ACTIVITY_CRIT_ACHIEVEMENT_CHANCE_MULT * 100.0),
		"crit_reward_amount": ACTIVITY_CRIT_ACHIEVEMENT_CHANCE_MULT,
		"max_mastery_level": host.MASTERY_MAX_LEVEL,
		"medal_names": MasteryState.MEDAL_NAMES,
		"medal_accents": medal_accent_hexes()
	}
	if include_action_records:
		context["total_counts"] = all_medal_counts(host)
		context["action_medal_records"] = action_medal_records(host)
		context["tier_counts"] = all_medal_tier_counts(host)
		context["total_activity_count"] = total_activity_count(host)
	else:
		var medal_summary: Dictionary = all_medal_summary(host)
		context["total_counts"] = {
			"earned": int(medal_summary["earned"]),
			"possible": int(medal_summary["possible"])
		}
		context["action_medal_records"] = []
		context["tier_counts"] = medal_summary["tiers"]
		context["total_activity_count"] = int(medal_summary["activity_count"])
	return context


static func action_medal_records(host: Node) -> Array:
	var records := []
	for skill_def in host.skill_defs:
		var skill_id := str((skill_def as Dictionary).get("id", ""))
		if skill_id.is_empty(): continue
		for raw_action in mastery_actions_for_skill(host, skill_id):
			var action := raw_action as Dictionary
			var action_id := str(action.get("id", ""))
			if action_id.is_empty(): continue
			var current_level: int = MasteryState.level(host.mastery, host._action_key(skill_id, action_id))
			if current_level <= 0: continue
			records.append({
				"skill_id": skill_id,
				"action_id": action_id,
				"action_name": str(action.get("name", "Activity")),
				"skill_name": SkillState.skill_name(host.skill_defs, skill_id),
				"current_level": current_level,
				"art": str(action.get("art", ""))
			})
	return records


static func medal_accent_hexes() -> Array:
	var accents := []
	for accent in MasteryState.MEDAL_ACCENTS:
		accents.append("#" + (accent as Color).to_html(false))
	return accents


static func visible_host_milestones(host: Node, hide_completed: bool) -> Array:
	return visible_host_milestones_fast(host) if hide_completed else visible_milestones(milestones(host, false), false)


static func visible_host_milestones_fast(host: Node) -> Array:
	return _build_visible_fast_milestones(milestone_context(host, false))


static func _build_all_milestones(context: Dictionary, include_log_only := true) -> Array:
	var milestone_list := []
	_append_total_level_milestones(milestone_list, context)
	if include_log_only:
		_append_action_medal_log_milestones(milestone_list, context)
	_append_tier_count_milestones(milestone_list, context, false)
	_append_cumulative_medal_milestones(milestone_list, context, false)
	_append_crit_milestones(milestone_list, context, false)
	return milestone_list


static func _build_visible_fast_milestones(context: Dictionary) -> Array:
	var milestone_list := []
	_append_total_level_milestones(milestone_list, context, true)
	_append_tier_count_milestones(milestone_list, context, true)
	_append_cumulative_medal_milestones(milestone_list, context, true)
	_append_crit_milestones(milestone_list, context, true)
	return milestone_list


static func _total_level_milestone_medal(target: int, max_total: int, max_level: int) -> int:
	if max_total <= 0: return 1
	var scaled := int(ceil(float(target) / float(max_total) * float(max_level)))
	return clampi(scaled, 1, max_level)


static func _append_total_level_milestones(milestone_list: Array, context: Dictionary, first_incomplete_only := false) -> void:
	var total_level := int(context.get("total_level", 0))
	var max_total_level := int(context.get("max_total_level", 0))
	var max_mastery_level := int(context.get("max_mastery_level", 1))
	for target in TOTAL_LEVEL_TARGETS:
		var target_int := int(target)
		if max_total_level < target_int and total_level < target_int: continue
		if first_incomplete_only and total_level >= target_int: continue
		milestone_list.append({
			"id": "total-level-%s" % target_int,
			"chain_key": "total-level",
			"kind": "total_level",
			"title": "Total Level %s" % target_int,
			"subtitle": "Total Lv %s of %s" % [mini(total_level, target_int), target_int],
			"reward": _total_level_reward_text(target_int),
			"reward_stat": "max_stamina",
			"reward_amount": _total_level_stamina(target_int),
			"current": total_level,
			"target": target_int,
			"completed": total_level >= target_int,
			"medal_level": _total_level_milestone_medal(target_int, max_total_level, max_mastery_level),
			"accent": "#f4bf35"
		})
		if first_incomplete_only: break


static func _append_action_medal_log_milestones(milestone_list: Array, context: Dictionary) -> void:
	for raw_record in (context.get("action_medal_records", []) as Array):
		if typeof(raw_record) != TYPE_DICTIONARY: continue
		var record := raw_record as Dictionary
		var current_level := int(record.get("current_level", 0))
		for medal_level in range(1, current_level + 1):
			var medal_name := _medal_name(context, medal_level)
			var skill_id := str(record.get("skill_id", ""))
			var action_id := str(record.get("action_id", ""))
			milestone_list.append({
				"id": "action-medal-%s-%s-%s" % [skill_id, action_id, medal_level],
				"chain_key": "action-medal-%s-%s" % [skill_id, action_id],
				"kind": "action_medal",
				"skill_id": skill_id,
				"action_id": action_id,
				"title": "%s %s" % [str(record.get("action_name", "Activity")), medal_name],
				"subtitle": "Earned %s mastery on %s." % [medal_name, str(record.get("skill_name", ""))],
				"reward": "Reward: permanent mastery credit",
				"current": medal_level,
				"target": medal_level,
				"completed": true,
				"log_only": true,
				"medal_level": medal_level,
				"art": str(record.get("art", "")),
				"accent": _medal_accent(context, medal_level)
			})


static func _append_tier_count_milestones(milestone_list: Array, context: Dictionary, first_incomplete_only: bool) -> void:
	var tier_counts: Array = context.get("tier_counts", [])
	var total_activity_count := int(context.get("total_activity_count", 0))
	for tier_index in range(mini(int(context.get("max_mastery_level", 1)), tier_counts.size())):
		var tier := tier_index + 1
		var target := _tier_count_target(tier)
		var current := int(tier_counts[tier_index])
		if total_activity_count < target and current < target: continue
		if first_incomplete_only and current >= target: continue
		var medal_name := _medal_name(context, tier)
		milestone_list.append({
			"id": "tier-count-%s-%s" % [tier, target],
			"chain_key": "tier-count-medals",
			"kind": "tier_count",
			"tier": tier,
			"title": "%s Medals" % medal_name,
			"subtitle": "%s of %s %s medals earned" % [mini(current, target), target, medal_name],
			"reward": _tier_count_reward_text(tier),
			"reward_stat": "max_stamina",
			"reward_amount": _tier_count_stamina(tier),
			"current": current,
			"target": target,
			"completed": current >= target,
			"medal_level": tier,
			"accent": _medal_accent(context, tier)
		})
		if first_incomplete_only: break


static func _append_cumulative_medal_milestones(milestone_list: Array, context: Dictionary, first_incomplete_only: bool) -> void:
	var total_counts := context.get("total_counts", {}) as Dictionary
	var cumulative := int(total_counts.get("earned", 0))
	var cumulative_possible := int(total_counts.get("possible", 0))
	for target in CUMULATIVE_TARGETS:
		var target_int := int(target)
		if cumulative_possible < target_int and cumulative < target_int: continue
		if first_incomplete_only and cumulative >= target_int: continue
		milestone_list.append({
			"id": "cumulative-%s" % target_int,
			"chain_key": "cumulative-medals",
			"kind": "cumulative_medals",
			"title": "Cumulative Medals",
			"subtitle": "%s of %s total medals earned" % [mini(cumulative, target_int), target_int],
			"reward": _cumulative_medal_reward_text(target_int),
			"reward_stat": "max_stamina",
			"reward_amount": _cumulative_medal_stamina(target_int),
			"current": cumulative,
			"target": target_int,
			"completed": cumulative >= target_int,
			"medal_level": 1,
			"accent": "#f4bf35"
		})
		if first_incomplete_only: break


static func _append_crit_milestones(milestone_list: Array, context: Dictionary, first_incomplete_only: bool) -> void:
	var crit_seen := bool(context.get("activity_crit_seen", false))
	var mega_crit_seen := bool(context.get("activity_mega_crit_seen", false))
	var crit_reward_text := str(context.get("crit_reward_text", "Reward: crit chance"))
	var crit_reward_amount := float(context.get("crit_reward_amount", 0.0))
	if not first_incomplete_only or not crit_seen:
		milestone_list.append(_crit_milestone("activity-crit", "Critical Success", "Land your first CRIT!!", crit_reward_text, crit_reward_amount, crit_seen, 1, "#67b8ff", "Your first CRIT!", "Lucky roll: that activity earned 3x XP."))
	if first_incomplete_only and not crit_seen: return
	if not first_incomplete_only or not mega_crit_seen:
		milestone_list.append(_crit_milestone("activity-mega-crit", "Mega Critical Success", "Land your first MEGA CRIT!!!!", crit_reward_text, crit_reward_amount, mega_crit_seen, 2, "#fff052", "Your first MEGA CRIT!", "Super lucky roll: that activity earned 9x XP."))


# toast_title/toast_detail explain surprise events to a player who did not
# trigger them on purpose; the achievements list keeps the shorter goal copy.
static func _crit_milestone(id: String, title: String, subtitle: String, reward: String, reward_amount: float, completed: bool, medal_level: int, accent: String, toast_title := "", toast_detail := "") -> Dictionary:
	return {
		"toast_title": toast_title,
		"toast_detail": toast_detail,
		"id": id,
		"chain_key": "activity-crits",
		"kind": "activity_crit",
		"title": title,
		"subtitle": subtitle,
		"reward": reward,
		"reward_stat": "crit_chance_mult",
		"reward_amount": reward_amount,
		"current": 1 if completed else 0,
		"target": 1,
		"completed": completed,
		"medal_level": medal_level,
		"accent": accent
	}


static func _medal_name(context: Dictionary, tier: int) -> String:
	var names: Array = context.get("medal_names", [])
	var index := clampi(tier - 1, 0, names.size() - 1)
	return str(names[index]) if not names.is_empty() else "Medal"


static func _medal_accent(context: Dictionary, tier: int) -> String:
	var accents: Array = context.get("medal_accents", [])
	var index := clampi(tier - 1, 0, accents.size() - 1)
	return str(accents[index]) if not accents.is_empty() else "#f4bf35"


static func _stamina_reward_text(amount: int) -> String:
	return "+%s max stamina" % maxi(1, amount)


static func _total_level_stamina(target: int) -> int:
	return 4 if target >= 250 else (3 if target >= 100 else (2 if target >= 50 else 1))


static func _cumulative_medal_stamina(target: int) -> int:
	return 5 if target >= 500 else (3 if target >= 100 else (2 if target >= 25 else 1))


static func _tier_count_target(tier: int) -> int:
	return maxi(1, tier) * TIER_COUNT_STEP


static func _tier_count_stamina(tier: int) -> int:
	return 3 if tier >= 9 else (2 if tier >= 5 else 1)


static func _total_level_reward_text(target: int) -> String:
	return "Reward: %s" % _stamina_reward_text(_total_level_stamina(target))


static func _cumulative_medal_reward_text(target: int) -> String:
	return "Reward: %s" % _stamina_reward_text(_cumulative_medal_stamina(target))


static func _tier_count_reward_text(tier: int) -> String:
	return "Reward: %s" % _stamina_reward_text(_tier_count_stamina(tier))


static func normalized_seen_ids(value: Variant) -> Dictionary:
	var seen_ids := {}
	if typeof(value) != TYPE_DICTIONARY: return seen_ids
	var source := value as Dictionary
	for raw_id in source.keys():
		var id := str(raw_id)
		if id.is_empty() or not bool(source.get(raw_id, false)): continue
		seen_ids[id] = true
	return seen_ids


static func completed_public_ids_fast(host: Node) -> Dictionary:
	var completed := {}
	var total_level := SkillState.global_level(host.skills)
	for target in TOTAL_LEVEL_TARGETS:
		var target_int := int(target)
		if total_level >= target_int:
			completed["total-level-%s" % target_int] = true
	var medal_summary: Dictionary = all_medal_summary(host)
	var tier_counts: Array = medal_summary.get("tiers", []) as Array
	for tier_index in range(mini(host.MASTERY_MAX_LEVEL, tier_counts.size())):
		var tier := tier_index + 1
		var target := _tier_count_target(tier)
		if int(tier_counts[tier_index]) >= target:
			completed["tier-count-%s-%s" % [tier, target]] = true
	var cumulative := int(medal_summary.get("earned", 0))
	for target in CUMULATIVE_TARGETS:
		var target_int := int(target)
		if cumulative >= target_int:
			completed["cumulative-%s" % target_int] = true
	if host.activity_crit_seen:
		completed["activity-crit"] = true
	if host.activity_mega_crit_seen:
		completed["activity-mega-crit"] = true
	return completed


static func newly_completed_fast(host: Node, before: Dictionary) -> Array:
	var after := completed_public_ids_fast(host)
	for raw_id in after.keys():
		if not bool(before.get(raw_id, false)):
			return newly_completed(milestones(host, false), before)
	return []


static func newly_completed(milestones: Array, before: Dictionary) -> Array:
	var unlocked := []
	for raw_achievement in milestones:
		if typeof(raw_achievement) != TYPE_DICTIONARY: continue
		var achievement := raw_achievement as Dictionary
		var id := str(achievement.get("id", ""))
		if id.is_empty() or not is_completed_public(achievement): continue
		if not bool(before.get(id, false)):
			unlocked.append(achievement)
	return unlocked


static func mark_completed_seen_ids(milestones: Array, seen_ids: Dictionary, excluded_ids: Array = []) -> void:
	for raw_achievement in milestones:
		if typeof(raw_achievement) != TYPE_DICTIONARY: continue
		var achievement := raw_achievement as Dictionary
		var id := str(achievement.get("id", ""))
		if id.is_empty() or excluded_ids.has(id) or not is_completed_public(achievement):
			continue
		seen_ids[id] = true


static func reward_bonus(milestones: Array, stat: String, skill_id := "") -> float:
	var total := 0.0
	for raw_achievement in milestones:
		if typeof(raw_achievement) != TYPE_DICTIONARY: continue
		var achievement := raw_achievement as Dictionary
		if not bool(achievement.get("completed", false)) or str(achievement.get("reward_stat", "")) != stat:
			continue
		var reward_skill_id := str(achievement.get("reward_skill_id", ""))
		if not skill_id.is_empty() and not reward_skill_id.is_empty() and reward_skill_id != skill_id:
			continue
		if skill_id.is_empty() and not reward_skill_id.is_empty(): continue
		total += float(achievement.get("reward_amount", 0.0))
	return total


static func global_reward_bonus(host: Node, stat: String, skill_id := "") -> float:
	var cache_key := "%s|%s|%s" % [host._action_runtime().stat_cache_version, stat, skill_id]
	if host.reward_bonus_cache.has(cache_key):
		return float(host.reward_bonus_cache[cache_key])
	var value := global_medal_bonus(host, stat) + reward_bonus(_cached_reward_milestones(host), stat, skill_id)
	host.reward_bonus_cache[cache_key] = value
	return value


static func _cached_reward_milestones(host: Node) -> Array:
	# Every stat and skill uses the same achievement snapshot until bonuses change.
	var version: int = host._action_runtime().stat_cache_version
	var snapshot: Dictionary = host.reward_bonus_cache.get("milestone_snapshot", {})
	if int(snapshot.get("version", -1)) != version:
		snapshot = {"version": version, "milestones": milestones(host, false)}
		host.reward_bonus_cache["milestone_snapshot"] = snapshot
	return snapshot["milestones"] as Array


static func global_medal_tier_unlocked(host: Node, level: int) -> bool:
	for raw_key in host.mastery.keys():
		var entry = host.mastery[raw_key]
		# Most saved activities have no medal. Reject those before resolving
		# action definitions and mastery eligibility for every global stat.
		if typeof(entry) != TYPE_DICTIONARY or int(entry.get("level", 0)) < level: continue
		var parts := str(raw_key).split(":", false, 1)
		if parts.size() != 2 or not MasteryState.action_has_mastery(host, host._action_data(parts[0], parts[1])):
			continue
		return true
	return false


static func global_medal_bonus(host: Node, stat: String) -> float:
	var total := 0.0
	for buff in MasteryState.GLOBAL_MEDAL_BUFFS:
		var buff_def := buff as Dictionary
		if str(buff_def.get("stat", "")) == stat and global_medal_tier_unlocked(host, int(buff_def.get("level", 0))):
			total += float(buff_def.get("amount", 0.0))
	return total


static func new_global_medal_buff_messages(host: Node, old_level: int, new_level: int, tiers_unlocked_before: Dictionary) -> Array:
	var messages := []
	for tier in range(old_level + 1, new_level + 1):
		if tier >= 1 and tier <= host.MASTERY_MAX_LEVEL and not bool(tiers_unlocked_before.get(tier, false)):
			messages.append("%s global buff unlocked: %s." % [MasteryState.medal_name(tier), global_medal_tier_bonus_text(host, tier)])
	return messages


static func global_medal_tier_bonus_text(host: Node, level: int) -> String:
	for buff in MasteryState.GLOBAL_MEDAL_BUFFS:
		var buff_def := buff as Dictionary
		if int(buff_def.get("level", 0)) != level: continue
		var stat := str(buff_def.get("stat", ""))
		var amount := float(buff_def.get("amount", 0.0))
		if stat == "max_stamina":
			return "+%s max stamina" % int(round(amount))
		if stat == "xp_mult":
			return "+%s%% XP" % int(round(amount * 100.0))
		if stat == "speed_mult":
			return "+%s%% speed" % int(round(amount * 100.0))
		if stat == "success_bonus":
			return "+%s%% success" % int(round(amount))
	return "global power"


static func activity_medal_stamina_cost_reduction(host: Node, skill_id: String, action: Dictionary) -> float:
	return clampf(activity_medal_buff_total(host, skill_id, action, "stamina"), 0.0, 0.95)


static func activity_medal_time_reduction(host: Node, skill_id: String, action: Dictionary) -> float:
	return clampf(activity_medal_buff_total(host, skill_id, action, "time"), 0.0, 0.9)


static func activity_medal_accuracy_bonus(host: Node, skill_id: String, action: Dictionary) -> float:
	return clampf(activity_medal_buff_total(host, skill_id, action, "accuracy"), 0.0, 95.0)


static func action_tier(host: Node, action: Dictionary) -> int:
	var level := maxi(1, host.activity_data_catalog.activity_action_display_sort_level(action))
	return int(floor(float(level - 1) / float(ACTIVITY_TIER_SIZE))) + 1


# Count earned medals rather than requiring the same rank on every activity.
# The catalog fixes each rank's price. New activities can earn medals without
# moving an existing player's finish line, including repeatable recipes.
static func _tier_summary(host: Node, skill_id: String) -> Dictionary:
	var key := "tier_summary:" + skill_id
	var version: int = host._action_runtime().stat_cache_version
	var cached: Dictionary = host.reward_bonus_cache.get(key, {})
	if cached.get("version", -1) == version:
		return cached
	var rules: Dictionary = host.activity_data_catalog.tier_medals
	var prices: Array = rules.get("medals_per_rank", {}).get(skill_id, [])
	var tiers := {}
	var bonuses := {}
	var former_last := _former_last_tier(host, skill_id)
	for i in prices.size():
		tiers[i + 1] = {"earned": 0, "step": int(prices[i]), "target": i + 1 if i + 1 == former_last else mini(i + 2, prices.size())}
		bonuses[i + 1] = {}
	var seen := {}
	for action: Dictionary in mastery_actions_for_skill(host, skill_id):
		var tier := action_tier(host, action)
		if not tiers.has(tier): continue
		var id := _mastery_action_id_for_action(host, skill_id, action)
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var level := MasteryState.level(host.mastery, host._action_key(skill_id, id))
		tiers[tier].earned += clampi(level, 0, host.MASTERY_MAX_LEVEL)
	var mastery := 0.0
	var support_steps: Array = rules.post_gold_basis_points
	var per_rank := float(rules.mastery_per_rank_above_gold)
	for tier in tiers:
		var row: Dictionary = tiers[tier]
		var step := maxi(1, int(row.step))
		row.possible = step * host.MASTERY_MAX_LEVEL
		row.rank = mini(host.MASTERY_MAX_LEVEL, floori(float(row.earned) / step))
		# One lap per banner rank. Count the full final lap even when extra
		# activities put the player above the original medal price.
		row.lap = step if row.rank == host.MASTERY_MAX_LEVEL else int(row.earned) % step
		var above_gold := maxi(0, int(row.rank) - 3)
		# Platinum returns to perk one. Keep these in integer hundredths so
		# even the last +0.01 advances exactly one stat, without drift.
		var extra_bp := [0, 0, 0]
		for i in above_gold:
			extra_bp[i % 3] += int(support_steps[i])
		row.extra_bp = extra_bp
		row.next_perk = int(row.rank) % 3 if row.rank < host.MASTERY_MAX_LEVEL else -1
		row.next_bp = int(support_steps[above_gold]) if row.rank >= 3 and row.next_perk >= 0 else 0
		# Preserve the existing skill-wide XP at every completed rank, now
		# earned proportionally by individual medals rather than a second perk.
		var excess := clampi(int(row.earned) - 3 * step, 0, int(row.possible) - 3 * step)
		row.mastery = per_rank * float(excess) / step
		var target: Dictionary = bonuses[row.target]
		for raw: Dictionary in host.activity_data_catalog.tier_support_goals:
			if row.rank < int(raw.medal_level): continue
			var last: bool = tier == row.target
			# Some skills continue into arenas without a medal banner. Keep
			# their next-tier benefits when adding rewards to the final banner.
			if last:
				if not bonuses.has(tier + 1): bonuses[tier + 1] = {}
				var overflow := _tier_goal(skill_id, false, raw, extra_bp)
				bonuses[tier + 1][overflow.stat] = float(overflow.amount)
			var goal := _tier_goal(skill_id, last, raw, extra_bp)
			var stat := str(goal.stat)
			target[stat] = float(target.get(stat, 0.0)) + float(goal.amount)
			if stat == "mastery": row.mastery += float(goal.amount)
		mastery += float(row.mastery)
	var summary := {"version": version, "tiers": tiers, "bonuses": bonuses, "mastery": mastery}
	host.reward_bonus_cache[key] = summary
	return summary


static func _tier_goal(skill_id: String, last: bool, raw: Dictionary, extra_bp: Array) -> Dictionary:
	var goal := raw.duplicate()
	if last and raw.has("final_stat"):
		goal.stat = raw.final_stat
		goal.amount = raw.final_amount
	elif skill_id == "fishing":
		goal.stat = raw.get("fishing_stat", raw.stat)
	# Success is expressed in percentage points. Other stats are fractions.
	var index := int(raw.medal_level) - 1
	goal.amount = float(goal.amount) + float(extra_bp[index]) / (100.0 if goal.stat == "accuracy" else 10000.0)
	return goal


# The banner that was the last one before higher tiers were added. Players
# earned its rewards as a last banner, so it stays one.
static func _former_last_tier(host: Node, skill_id: String) -> int:
	return int(host.activity_data_catalog.tier_medals.get("former_last_tier", {}).get(skill_id, 0))


static func tier_medal_counts(host: Node, skill_id: String, tier: int) -> Dictionary:
	return _tier_summary(host, skill_id).tiers.get(tier, {})


static func tier_mastery_bonus(host: Node, skill_id: String) -> float:
	return float(_tier_summary(host, skill_id).mastery)


static func _mastery_level_for_action(host: Node, skill_id: String, action: Dictionary) -> int:
	var action_id := _mastery_action_id_for_action(host, skill_id, action)
	return MasteryState.level(host.mastery, host._action_key(skill_id, action_id))


static func _mastery_action_id_for_action(host: Node, skill_id: String, action: Dictionary) -> String:
	var action_id := str(action.get("id", ""))
	if action_id.is_empty(): return action_id
	if host._fishing_rework_active_for_skill(skill_id) and not host._is_event_action(action):
		return host.fishing_runtime.mastery_action_id(action_id, host.fishing_runtime.FISHING_TOOL_LOCATION_ACTIONS, Callable(host._fishing_ui_surface(), "_fishing_location_thumbnail_path"))
	return action_id


static func tier_support_bonus(host: Node, skill_id: String, target_tier: int, stat: String) -> float:
	var summary := _tier_summary(host, skill_id)
	# The last banner also supports all later arenas with no medal activities.
	var index := mini(target_tier, summary.tiers.size() + 1)
	return float(summary.bonuses.get(index, {}).get(stat, 0.0))


static func tier_support_goals(host: Node, skill_id: String, source_tier: int) -> Array:
	var row := tier_medal_counts(host, skill_id, source_tier)
	var goals := []
	if row.is_empty(): return goals
	for raw: Dictionary in host.activity_data_catalog.tier_support_goals:
		var goal := _tier_goal(skill_id, source_tier == row.target, raw, row.extra_bp)
		goal.up_next = int(goal.medal_level) - 1 == int(row.next_perk)
		goal.possible = int(row.step) * int(goal.medal_level)
		goal.completed = row.earned >= goal.possible
		goals.append(goal)
	return goals


# Arenas and timed events belong to no banner. High ones keep the support they
# always got from the former last banner.
static func _activity_tier_support(host: Node, skill_id: String, action: Dictionary, stat: String) -> float:
	var tier := action_tier(host, action)
	var support := tier_support_bonus(host, skill_id, tier, stat)
	var former_last := _former_last_tier(host, skill_id)
	if former_last > 0 and tier > former_last + 1 and (action.has("combat") or host._is_event_action(action)):
		support = maxf(support, tier_support_bonus(host, skill_id, former_last + 1, stat))
	return support


static func activity_tier_stamina_cost_reduction(host: Node, skill_id: String, action: Dictionary) -> float:
	return clampf(_activity_tier_support(host, skill_id, action, "stamina"), 0.0, 0.30)


static func activity_tier_time_reduction(host: Node, skill_id: String, action: Dictionary) -> float:
	return clampf(_activity_tier_support(host, skill_id, action, "time"), 0.0, 0.25)


static func activity_tier_accuracy_bonus(host: Node, skill_id: String, action: Dictionary) -> float:
	return clampf(_activity_tier_support(host, skill_id, action, "accuracy"), 0.0, 35.0)


static func activity_medal_buff_total(host: Node, skill_id: String, action: Dictionary, effect: String) -> float:
	var action_id := str(action.get("id", ""))
	if skill_id.is_empty() or action_id.is_empty(): return 0.0
	var event_level_key := str(host.activity_data_catalog.activity_action_display_sort_level(action)) if host._is_event_action(action) else "0"
	var cache_key := "%s|%s|%s|%s|%s" % [host._action_runtime().stat_cache_version, skill_id, action_id, effect, event_level_key]
	if host.activity_medal_buff_total_cache.has(cache_key):
		return float(host.activity_medal_buff_total_cache[cache_key])
	var total := _medal_buff_total(activity_medal_buff_contributions(host, skill_id, action, effect), effect)
	host.activity_medal_buff_total_cache[cache_key] = total
	return total


static func activity_medal_buff_contributions(host: Node, skill_id: String, action: Dictionary, effect: String) -> Array:
	var action_id := str(action.get("id", ""))
	if skill_id.is_empty() or action_id.is_empty() or host._passive_modules_runtime().is_passive_action(action):
		return []
	var is_event_target: bool = host._is_event_action(action)
	var playable_actions := playable_actions_for_medal_buffs_including_event(host, skill_id, action) if is_event_target else playable_actions_for_medal_buffs(host, skill_id)
	var target_index := playable_action_index(playable_actions, action_id) if is_event_target else playable_action_index_cached(host, skill_id, playable_actions, action_id)
	return _medal_buff_contributions(
		playable_actions,
		target_index,
		effect,
		func(source_action_id: String) -> int: return MasteryState.level(host.mastery, host._action_key(skill_id, source_action_id)),
		host.MASTERY_MAX_LEVEL
	)


static func _medal_buff_contributions(playable_actions: Array, target_index: int, effect: String, mastery_level: Callable, max_level: int) -> Array:
	var results := []
	if target_index < 0: return results
	for i in range(playable_actions.size()):
		if i == target_index: continue
		var distance := target_index - i
		var per_tier := _medal_buff_per_tier(distance, effect)
		if per_tier <= 0.0: continue
		var source_action := playable_actions[i] as Dictionary
		var source_action_id := str(source_action.get("id", ""))
		if source_action_id.is_empty(): continue
		var medal_tier := clampi(int(mastery_level.call(source_action_id)), 0, max_level)
		if medal_tier <= 0: continue
		results.append({
			"source_id": source_action_id,
			"source_name": str(source_action.get("name", source_action_id.capitalize())),
			"level": medal_tier,
			"distance": distance,
			"per_tier": per_tier,
			"amount": per_tier * float(medal_tier)
		})
	return results


static func _medal_buff_total(contributions: Array, effect: String) -> float:
	var raw_total := 0.0
	for raw_contribution in contributions:
		raw_total += float((raw_contribution as Dictionary).get("amount", 0.0))
	match effect:
		"stamina":
			return _medal_buff_soft_cap(raw_total, _MEDAL_BUFF_STAMINA_SOFT_CAP)
		"time":
			return _medal_buff_soft_cap(raw_total, _MEDAL_BUFF_TIME_SOFT_CAP)
		_:
			return raw_total


static func _medal_buff_soft_cap(amount: float, cap: float) -> float:
	if amount <= 0.0 or cap <= 0.0: return 0.0
	return cap * (1.0 - exp(-amount / cap))


static func _medal_buff_per_tier(distance: int, effect: String) -> float:
	if distance > 0:
		if effect == "accuracy":
			# Earlier practice supports the next three activities without making
			# one starter medal an accuracy bonus for the entire skill.
			return {1: 0.5, 2: 0.3, 3: 0.1}.get(distance, 0.0)
		if effect == "stamina" or effect == "time":
			if distance == 1: return 0.012
			if distance == 2: return 0.006
			if distance == 3: return 0.003
		return 0.0
	if distance < 0:
		if effect != "stamina" and effect != "accuracy": return 0.0
		var prior_distance := -distance
		if prior_distance >= 1 and prior_distance <= 5:
			var prior_percent := float(6 - prior_distance) * 0.1
			return prior_percent if effect == "accuracy" else prior_percent * 0.01
	return 0.0


static func playable_actions_for_medal_buffs(host: Node, skill_id: String) -> Array:
	if host.playable_medal_buff_actions_cache.has(skill_id):
		return host.playable_medal_buff_actions_cache[skill_id] as Array
	var playable_actions := []
	for raw_action in host.actions_by_skill.get(skill_id, []):
		if typeof(raw_action) != TYPE_DICTIONARY: continue
		var action := raw_action as Dictionary
		if bool(action.get("production_tier_perks_exempt",false)): continue
		if not MasteryState.action_has_mastery(host, action): continue
		if str(action.get("id", "")).is_empty(): continue
		playable_actions.append(action)
	host.playable_medal_buff_actions_cache[skill_id] = playable_actions
	return playable_actions


static func playable_actions_for_medal_buffs_including_event(host: Node, skill_id: String, event_action: Dictionary) -> Array:
	var playable_actions := (playable_actions_for_medal_buffs(host, skill_id) as Array).duplicate()
	var event_id := str(event_action.get("id", ""))
	if event_id.is_empty(): return playable_actions
	var index := playable_action_index(playable_actions, event_id)
	if index >= 0:
		playable_actions[index] = event_action
	else:
		playable_actions.append(event_action)
	playable_actions.sort_custom(func(left, right): return host.activity_data_catalog.activity_action_display_sort_less(left, right))
	return playable_actions


static func playable_action_index_cached(host: Node, skill_id: String, playable_actions: Array, action_id: String) -> int:
	var cache_key := "%s|%s" % [skill_id, action_id]
	if host.playable_medal_buff_index_cache.has(cache_key):
		return int(host.playable_medal_buff_index_cache[cache_key])
	var index := playable_action_index(playable_actions, action_id)
	host.playable_medal_buff_index_cache[cache_key] = index
	return index


static func playable_action_index(playable_actions: Array, action_id: String) -> int:
	for i in range(playable_actions.size()):
		var action := playable_actions[i] as Dictionary
		if str(action.get("id", "")) == action_id: return i
	return -1


static func activity_medal_buff_lines(host: Node, skill_id: String, action: Dictionary, effect: String, _label: String) -> Array:
	var lines := []
	var total := activity_medal_buff_total(host, skill_id, action, effect)
	if total <= 0.0: return lines
	var displayed_amount := total if effect == "accuracy" else total * 100.0
	var benefit := str({"time": "%s%% less time", "stamina": "%s%% less stamina", "accuracy": "+%s%% success chance"}.get(effect, "+%s%%"))
	lines.append("Neighboring activities: " + benefit % GameFormatting.percent_points(displayed_amount))
	return lines


static func activity_medal_rate_bonus(host: Node, skill_id: String, action: Dictionary) -> float:
	var action_id := str(action.get("id", ""))
	if skill_id.is_empty() or action_id.is_empty(): return 0.0
	var own_medal_bonus := 0.0 if not MasteryState.action_has_mastery(host, action) else float(clampi(MasteryState.level(host.mastery, host._action_key(skill_id, action_id)), 0, host.MASTERY_MAX_LEVEL))
	return own_medal_bonus + activity_medal_accuracy_bonus(host, skill_id, action) + activity_tier_accuracy_bonus(host, skill_id, action)


static func visible_milestones(milestones: Array, hide_completed: bool) -> Array:
	var chain_order := []
	var chains := {}
	for raw_achievement in milestones:
		if typeof(raw_achievement) != TYPE_DICTIONARY: continue
		var achievement := raw_achievement as Dictionary
		if not should_show_in_bonus_log(achievement): continue
		var chain_key := str(achievement.get("chain_key", achievement.get("id", "")))
		if chain_key.is_empty(): continue
		if not chains.has(chain_key):
			chains[chain_key] = []
			chain_order.append(chain_key)
		(chains[chain_key] as Array).append(achievement)
	var visible_achievements := []
	for chain_key in chain_order:
		var chain: Array = chains[chain_key]
		var next_achievement := {}
		for achievement in chain:
			if bool(achievement.get("completed", false)):
				if not hide_completed:
					visible_achievements.append(achievement)
				continue
			if next_achievement.is_empty():
				next_achievement = achievement
		if not next_achievement.is_empty():
			visible_achievements.append(next_achievement)
	return visible_achievements


static func should_show_in_bonus_log(achievement: Dictionary) -> bool:
	return not bool(achievement.get("log_only", false)) and not str(achievement.get("reward_stat", "")).is_empty()


static func is_completed_public(achievement: Dictionary) -> bool:
	return bool(achievement.get("completed", false)) and not bool(achievement.get("log_only", false))
