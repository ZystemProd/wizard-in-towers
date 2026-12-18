extends SceneTree
# Runs tests/cases/war_table_summon_case.gd. See that file for what it checks.
#
# The case is loaded here, at runtime, rather than referenced directly: a
# --script file and everything it names are compiled before the autoloads
# exist, so any script that mentions GameEvents (Unit, TowerWard, ...) fails
# to compile if this file names it. By the time the loop runs, they exist.


func _initialize() -> void:
	# The root is not inside the tree yet during _initialize, so nodes added
	# now have no get_tree(). Run once the loop has started.
	_run.call_deferred()


func _run() -> void:
	var case: Node = load("res://tests/cases/war_table_summon_case.gd").new()
	root.add_child(case)
	case.run()
