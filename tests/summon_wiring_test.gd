extends SceneTree
# Runs tests/cases/summon_wiring_case.gd. See that file for what it checks.
#
# The case is loaded here, at runtime, rather than referenced directly: a
# --script file and everything it names are compiled before the autoloads
# exist, so any script that mentions GameEvents (Unit, Summoner, ...) fails
# to compile if this file names it. See tests/shield_test.gd.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var case: Node = load("res://tests/cases/summon_wiring_case.gd").new()
	root.add_child(case)
	case.run()
