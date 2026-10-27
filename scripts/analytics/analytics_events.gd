extends RefCounted

static func event(host, name: String, fields: Dictionary = {}) -> void:
	if not is_instance_valid(host) or not host is Node or not host.is_inside_tree():
		return
	var analytics = host.get_node_or_null("/root/Analytics")
	if analytics != null and analytics.has_method("event"):
		analytics.event(name, fields)

static func once(host, name: String, fields: Dictionary = {}) -> void:
	if not is_instance_valid(host) or not host is Node or not host.is_inside_tree():
		return
	var analytics = host.get_node_or_null("/root/Analytics")
	if analytics != null and analytics.has_method("once"):
		analytics.once(name, fields)

static func skill(host, skill_id: String, level: int) -> void:
	if not is_instance_valid(host) or not host is Node or not host.is_inside_tree():
		return
	var analytics = host.get_node_or_null("/root/Analytics")
	if analytics != null and analytics.has_method("skill_level"):
		analytics.skill_level(skill_id, level)

static func action(host, action_id: String) -> void:
	if not is_instance_valid(host) or not host is Node or not host.is_inside_tree():
		return
	var analytics = host.get_node_or_null("/root/Analytics")
	if analytics != null and analytics.has_method("note_action"):
		analytics.note_action(action_id)
