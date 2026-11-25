extends Node

# Temporary: check the ant table, the needs ticking and the info card.

func _ready() -> void:
	var scene: Node = load("res://scenes/level/playfield.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	await get_tree().process_frame

	var ants = Ants.get_ants()
	print("ants: ", ants.size())
	if ants.is_empty():
		get_tree().quit()
		return

	var ant = ants[0]
	var row: AntData = ant.get_ant_data()
	print("registered row: ", Ants.snapshot()[0])
	# The save writes the rows with store_var, so check that round trip
	var saved: Array = bytes_to_var(var_to_bytes(Ants.to_dict()))
	print("save round trip: ", saved)
	# Six game minutes pass: hunger and thirst fall, sleep need rises
	row.tick(6.0)
	print("after 6 min: ", row.to_dict())
	# A full day rolls the clock over and ages the ant
	row.tick(18.0)
	print("after a day: ", row.to_dict())
	# Sleep takes its sleeptime off again
	row.tick(5.0)
	print("after a nap: ", row.to_dict())
	# The unique number is handed out by the registry
	for other in ants:
		print("number ", other.get_ant_data().number, " name ", other.get_ant_name())

	ant.select()
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("res://tools/shot_ant_card.png")
	get_tree().quit()
