extends Node

# Temporary: follow an ant while it moves one surface block and check the stance rules.

func _ready() -> void:
	var scene: Node = load("res://scenes/level/playfield.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	var ant: Node3D = scene.get_node("Ant")
	var view: Node = scene.get_node("MeshInstance3D")
	var level: LevelData = view.get("level")
	ant.set("trips_per_block", 1)
	ant.set("dig_time", 0.05)
	ant.set("load_drop_time", 0.05)
	var source := Vector3i(10, level.surface_y, 0)
	var destination := Vector3i(5, level.surface_y + 1, 0)
	print("surface_y ", level.surface_y, " source kind ", level.get_cell(source), " dest ok ", level.can_dump(destination))
	print("ant start cell ", ant.call("_cell_now"))
	print("assign surface ", ant.call("assign_move", source, destination))
	# A block in the middle of the front face has no safe stance: refused
	var deep := Vector3i(10, 10, 0)
	print("deep block work cells ", AntNavigation.new().work_cells(level, deep, {}))
	print("assign deep ", ant.call("assign_move", deep, destination))
	var inside_before := false
	var min_y := 999.0
	for i in range(150):
		await get_tree().create_timer(0.1).timeout
		var c: Vector3i = ant.call("_cell_now")
		if level.get_cell(source) != LevelData.Cell.EMPTY and c == source:
			inside_before = true
		if ant.global_position.y < min_y:
			min_y = ant.global_position.y
		if i % 5 == 0:
			print("%4.1fs cell %s pos %.2f,%.2f source %d action %s" % [
				i * 0.1, c, ant.global_position.x, ant.global_position.y,
				level.get_cell(source), ant.get("current_action")])
	print("RESULT inside_before ", inside_before, " min_y ", min_y)
	print("RESULT source ", level.get_cell(source), " dumps ", level.get_dump_count(destination))
	print("RESULT ant cell ", ant.call("_cell_now"), " last stand ", ant.get("_last_dug_stand"))
	print("RESULT job_running ", ant.get("_job_running"), " orders ", ant.get("_orders").size())
	get_tree().quit()
