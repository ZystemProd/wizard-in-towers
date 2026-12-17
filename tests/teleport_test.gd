extends SceneTree
# Runs tests/cases/teleport_case.gd. See that file for what it checks.
# Loaded at runtime because a --script file compiles before autoloads exist.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var case: Node = load("res://tests/cases/teleport_case.gd").new()
	root.add_child(case)
	case.run()
