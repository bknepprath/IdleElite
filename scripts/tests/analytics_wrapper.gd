extends SceneTree

class FakeSdk extends RefCounted:
	var events: Array = []
	func addDesignEvent(name: String, options: Dictionary) -> void:
		events.append([name, options])

func _initialize() -> void:
	var analytics = load("res://scripts/analytics/analytics.gd").new()
	var fake := FakeSdk.new()
	analytics.sdk = fake
	analytics.event("disabled")
	assert(analytics.pending.is_empty())
	analytics.enabled = true
	for i in range(20):
		analytics.event("test", {"value": i})
	analytics._flush()
	assert(fake.events.size() == 16 and analytics.pending.size() == 4)
	analytics._flush()
	assert(fake.events.size() == 20 and analytics.pending.is_empty())
	assert(JSON.parse_string(fake.events[0][1]["fields"])["value"] == 0)
	analytics.enabled = false
	analytics.event("disabled_again")
	assert(analytics.pending.is_empty())
	analytics.free()
	print("analytics-wrapper-ok")
	quit()
