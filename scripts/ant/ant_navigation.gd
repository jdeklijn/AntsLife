class_name AntNavigation
extends RefCounted

# Grid moves for an ant. The level is a block of cells, so the ant walks from cell to cell
# over floors, climbs up and down along walls, and drops into holes. That is also what
# keeps it from standing on a block that was dug away.
#
# The ant stands in an open (empty) cell. It is held up by the solid block below it or by
# a solid wall beside it, which is how it can cling to the side of the field and climb a
# shaft. One cell around the level counts as open, so the visible front face is reachable.

const NO_CELL := Vector3i(-999, -999, -999)

const SIDES: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]
const DIRECTIONS: Array[Vector3i] = [
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

func _init() -> void:
	pass

func in_reach(level: LevelData, c: Vector3i) -> bool:
	return c.y >= 0 and c.y < level.size.y \
		and c.x >= -1 and c.x <= level.size.x \
		and c.z >= -1 and c.z <= level.size.z

func is_solid(level: LevelData, c: Vector3i) -> bool:
	return level.in_bounds(c) and level.get_cell(c) != LevelData.Cell.EMPTY

func is_open(level: LevelData, c: Vector3i) -> bool:
	if not in_reach(level, c):
		return false
	if not level.in_bounds(c):
		return true
	return level.get_cell(c) == LevelData.Cell.EMPTY

func has_floor(level: LevelData, c: Vector3i) -> bool:
	return is_solid(level, c + Vector3i.DOWN)

func has_wall(level: LevelData, c: Vector3i) -> bool:
	for dir in SIDES:
		if is_solid(level, c + dir):
			return true
	return false

# The ant can stand on a floor or cling to a wall. In the open air above the field it has
# neither, so it cannot walk there.
func can_stand(level: LevelData, c: Vector3i) -> bool:
	return is_open(level, c) and (has_floor(level, c) or has_wall(level, c))

# Like can_stand, but with `removed` treated as open air. This says whether a cell still
# holds the ant after that block has been dug away, so it never keeps hanging on a wall
# that is about to disappear.
func stands_without(level: LevelData, c: Vector3i, removed: Vector3i) -> bool:
	if not is_open(level, c):
		return false
	var below := c + Vector3i.DOWN
	if below != removed and is_solid(level, below):
		return true
	for dir in SIDES:
		var side := c + dir
		if side != removed and is_solid(level, side):
			return true
	return false

# The cells from which an ant can work on `target`: the four sides at the same height and
# the cell above. A side cell has to keep its own floor or wall once the block is gone, so
# the ant does not fall into the hole it makes. The cell above only counts when there is a
# neighbour at that height to step to before the block goes. Empty when the block cannot
# be dug from anywhere.
func work_cells(level: LevelData, target: Vector3i, blocked: Dictionary = {}) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for dir in SIDES:
		var c: Vector3i = target + dir
		if blocked.has(c):
			continue
		if is_open(level, c) and can_stand(level, c) and stands_without(level, c, target):
			cells.append(c)
	var above: Vector3i = target + Vector3i.UP
	if not blocked.has(above) and is_open(level, above) and can_stand(level, above):
		for dir in SIDES:
			var c: Vector3i = above + dir
			if blocked.has(c):
				continue
			if is_open(level, c) and stands_without(level, c, target):
				cells.append(above)
				break
	return cells

# Up or down a wall. There has to be something to hold on to: a wall at one end of the
# step, or a floor at the other end. From a plain grass cell into the open air that is
# false, so the ant cannot climb up into nothing.
func can_climb(level: LevelData, a: Vector3i, b: Vector3i) -> bool:
	return is_open(level, b) and (has_wall(level, a) or has_wall(level, b) \
		or can_stand(level, b))

# Steps off a ledge into the open cell b and drops until something catches the ant.
# With catch_walls on, a wall beside the ant counts as a hold, which is how it can step
# from the grass onto the front face of the field. With it off, only a floor stops the
# fall: that is the real sinking when the block under the ant is dug away, even when the
# shaft has walls all around.
func fall_landing(level: LevelData, b: Vector3i, catch_walls: bool = true) -> Vector3i:
	var c := b
	while c.y > 0:
		if catch_walls and has_wall(level, c):
			return c
		if has_floor(level, c):
			return c
		var below := c + Vector3i.DOWN
		if not is_open(level, below):
			return NO_CELL
		c = below
	return c if has_floor(level, c) else NO_CELL

# Shortest path from start to any of the goal cells, start included. Empty when there is
# no way. Goals have to be cells the ant can stand in. Cells in `blocked` are walked
# around, which is how the ant keeps out of a sand pile.
func find_path(level: LevelData, start: Vector3i, goals: Array,
		blocked: Dictionary = {}) -> Array[Vector3i]:
	if goals.is_empty():
		return []
	var goal_set := {}
	for goal in goals:
		if blocked.has(goal):
			continue
		goal_set[goal] = true
	if goal_set.is_empty():
		return []
	if goal_set.has(start):
		return [start]
	var came_from := {}
	var queue: Array[Vector3i] = [start]
	came_from[start] = NO_CELL
	var head := 0
	while head < queue.size():
		var a: Vector3i = queue[head]
		head += 1
		for b in _next_cells(level, a, blocked):
			if came_from.has(b):
				continue
			came_from[b] = a
			if goal_set.has(b):
				return _path_from(came_from, b)
			queue.append(b)
	return []

func _next_cells(level: LevelData, a: Vector3i, blocked: Dictionary = {}) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for dir in DIRECTIONS:
		var b := a + dir
		if blocked.has(b):
			continue
		if not is_open(level, b):
			continue
		if dir.y != 0:
			if can_climb(level, a, b):
				cells.append(b)
		elif can_stand(level, b):
			cells.append(b)
		else:
			# Stepping off the edge: fall until something holds the ant
			var landing := fall_landing(level, b)
			if landing != NO_CELL and not blocked.has(landing):
				cells.append(landing)
	return cells

func _path_from(came_from: Dictionary, end: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = []
	var c := end
	while c != NO_CELL:
		path.append(c)
		c = came_from.get(c, NO_CELL)
	path.reverse()
	return path
