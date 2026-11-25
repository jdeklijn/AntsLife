extends Node

# Central list of every ant in the game and the row of the ant table that belongs to it.
# Other systems can ask for the ants without walking the scene tree, and the info panel can
# rename one.
#
# The live state stays on the ant itself (ant_name, current_action) and in the ant's own
# AntData record (its number, needs, age and so on). This node hands out the unique
# numbers and mirrors the whole row, so there is one place to look every ant up.

signal ant_registered(ant: Node)
signal ant_unregistered(ant: Node)
signal ant_changed(ant: Node)   # the name or the action of this ant changed

var _ants: Array[Node] = []
var _data: Dictionary = {}      # ant -> AntData
# Rows from a save that wait for their ant to appear in the scene
var _pending: Dictionary = {}   # number -> Dictionary
var _next_number: int = 1

func register(ant: Node) -> void:
	if _ants.has(ant):
		return
	_ants.append(ant)
	var data := _ant_data(ant)
	if data.number <= 0:
		data.number = _claim_number()
	if data.name.strip_edges() == "":
		data.name = str(ant.name)
	# An ant that was saved before gets its old row back
	if _pending.has(data.number):
		data.from_dict(_pending[data.number])
		_pending.erase(data.number)
		if ant.has_method("apply_ant_data"):
			ant.call("apply_ant_data", data)
	_sync(ant)
	ant_registered.emit(ant)

func unregister(ant: Node) -> void:
	if not _ants.has(ant):
		return
	_ants.erase(ant)
	_data.erase(ant)
	ant_unregistered.emit(ant)

# Walks the clock for every ant. A day is 24 minutes of real time at speed 1, the same
# clock the day/night card uses, so pausing or speeding up the game moves the ants along.
func _process(delta: float) -> void:
	if _ants.is_empty():
		return
	var minutes := delta / AntData.SECONDS_PER_MINUTE
	for ant in _ants:
		var data: AntData = _data.get(ant)
		if data != null:
			data.tick(minutes)

func get_ants() -> Array[Node]:
	var copy: Array[Node] = []
	copy.append_array(_ants)
	return copy

func count() -> int:
	return _ants.size()

# The row of this ant, or null when it is not part of the colony
func get_data(ant: Node) -> AntData:
	return _data.get(ant)

func get_ant_name(ant: Node) -> String:
	var data: AntData = _data.get(ant)
	return data.name if data != null else ""

func get_action(ant: Node) -> String:
	var data: AntData = _data.get(ant)
	return data.current_task if data != null else ""

func get_actions() -> Dictionary:
	var actions: Dictionary = {}
	for ant in _ants:
		var data: AntData = _data.get(ant)
		actions[ant] = data.current_task if data != null else ""
	return actions

# One entry per ant: the whole table row, plus the scene node under "ant"
func snapshot() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for ant in _ants:
		var data: AntData = _data.get(ant)
		if data == null:
			continue
		var entry := data.to_dict()
		entry["ant"] = ant
		entries.append(entry)
	return entries

func set_ant_name(ant: Node, new_name: String) -> void:
	var data: AntData = _data.get(ant)
	if data == null:
		return
	data.name = new_name
	ant_changed.emit(ant)

func set_action(ant: Node, action: String) -> void:
	var data: AntData = _data.get(ant)
	if data == null:
		return
	data.current_task = action
	ant_changed.emit(ant)

# The whole colony as plain rows, for the save
func to_dict() -> Array:
	var rows := []
	for ant in _ants:
		var data: AntData = _data.get(ant)
		if data != null:
			rows.append(data.to_dict())
	return rows

# Restores rows from a save. A row whose ant is already in the scene is applied right
# away; the rest wait until that ant registers.
func from_dict(rows) -> void:
	_pending.clear()
	if not (rows is Array):
		return
	for row in rows:
		if not (row is Dictionary):
			continue
		var saved: Dictionary = row
		var data := AntData.new()
		data.from_dict(saved)
		if data.number <= 0:
			continue
		_next_number = maxi(_next_number, data.number + 1)
		var applied := false
		for ant in _ants:
			var current: AntData = _data.get(ant)
			if current == null or current.number != data.number:
				continue
			current.from_dict(saved)
			if ant.has_method("apply_ant_data"):
				ant.call("apply_ant_data", current)
			applied = true
			break
		if not applied:
			_pending[data.number] = saved

# The AntData that belongs to an ant, made on the spot when the ant brought none
func _ant_data(ant: Node) -> AntData:
	var existing: AntData = _data.get(ant)
	if existing != null:
		return existing
	var data: AntData = null
	if ant.has_method("get_ant_data"):
		data = ant.call("get_ant_data")
	if data == null:
		data = AntData.new()
		data.name = str(ant.name)
	_data[ant] = data
	return data

# Copies what the ant reports into its row, so the registry and the scene never disagree
func _sync(ant: Node) -> void:
	var data := _ant_data(ant)
	if ant.has_method("get_ant_name"):
		data.name = str(ant.call("get_ant_name"))
	if ant.has_method("get_current_action"):
		data.current_task = str(ant.call("get_current_action"))

func _claim_number() -> int:
	var number := _next_number
	_next_number += 1
	return number
