extends SceneTree
# Runs tests/cases/enemy_commander_case.gd. The case is loaded at runtime: see
# tests/capture_test.gd for why.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var case: Node = load("res://tests/cases/enemy_commander_case.gd").new()
	root.add_child(case)
	case.run()
