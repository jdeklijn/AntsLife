class_name AntNavigation
extends RefCounted

# Grid moves for an ant. The level is a block of cells, so the ant walks from cell to cell
# over floors, climbs up and down along walls, and drops into holes. That is also what
# keeps it from standing on a block that was dug away.
#
# The ant only steps into open air from a cell with a floor of its own. It may cling to a
# wall while it climbs up or down, and it may step from a wall onto a floor, but not from
# one wall to another across an opening: otherwise it would cross a dug-out room in the
# air. One cell around the level counts as open, so the side faces of the field are
# reachable, but hidden front layers do not exist for the ant: the player cannot see
# them, so walking there would look like walking on air.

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

# Cells in the peeled front layers are still in the level data, but the player sees no
# ground there. Treat them as outside the world, so the ant cannot walk onto them.
func is_hidden_front(level: LevelData, c: Vector3i) -> bool:
	return c.z < level.hidden_front

func is_solid(level: LevelData, c: Vector3i) -> bool:
	return level.in_bounds(c) and not is_hidden_front(level, c) \
		and level.get_cell(c) != LevelData.Cell.EMPTY

func is_open(level: LevelData, c: Vector3i) -> bool:
	if not in_reach(level, c) or is_hidden_front(level, c):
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

# Walking: the ant needs a floor under its feet. A wall alone keeps it from falling only
# while it climbs, not while it moves sideways.
func can_walk(level: LevelData, c: Vector3i) -> bool:
	return is_open(level, c) and has_floor(level, c)

# Standing: on a floor, or hanging on a wall while it climbs. In the open air above the
# field it has neither, so it cannot stay there.
func can_stand(level: LevelData, c: Vector3i) -> bool:
	return is_open(level, c) and (has_floor(level, c) or has_wall(level, c))

# Like can_stand, but with `removed` treated as open air. This says whether a cell still
# holds the ant after that block has been dug away. Only a floor counts: the ant may cling
# to a wall while it climbs, but a cell with just a wall would drop it as soon as the job
# ends, so it is not a safe place to dig from.
func stands_without(level: LevelData, c: Vector3i, removed: Vector3i) -> bool:
	if not is_open(level, c):
		return false
	var below := c + Vector3i.DOWN
	return below != removed and is_solid(level, below)

# The cells from which an ant can work on `target`: the four sides at the same height, the
# cell above and the cell below. A side cell has to keep its own floor once the block is
# gone, so the ant does not fall into the hole it makes. The cell above counts when the ant
# can get off the block before it goes: a neighbour at that height that keeps a floor, or a
# solid block under the target to drop onto. That last one is how the ant digs a hole
# deeper from inside it: it stays on the block, the block goes, and the ant lands one cell
# lower. The cell below counts when it has a floor of its own, which is how the ant digs a
# block away that hangs over its head.
# Empty when the block cannot be dug from anywhere.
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
		if is_solid(level, target + Vector3i.DOWN):
			cells.append(above)
		else:
			for dir in SIDES:
				var c: Vector3i = above + dir
				if blocked.has(c):
					continue
				if is_open(level, c) and stands_without(level, c, target):
					cells.append(above)
					break
	# Directly under the block: the ant reaches up and digs the ceiling away. The cell
	# below keeps its own floor when the block goes, so the ant stays where it stands.
	var below: Vector3i = target + Vector3i.DOWN
	if not blocked.has(below) and stands_without(level, below, target):
		cells.append(below)
	return cells

# Up or down a wall. There has to be something to hold on to: a wall at one end of the
# step, or a floor at the other end. From a plain grass cell into the open air that is
# false, so the ant cannot climb up into nothing.
func can_climb(level: LevelData, a: Vector3i, b: Vector3i) -> bool:
	return is_open(level, b) and (has_wall(level, a) or has_wall(level, b) \
		or can_stand(level, b))

# Steps off a ledge into the open cell b and drops until a floor catches the ant. A floor
# always wins, so a real pit still reads as a fall. Only when there is no floor at all
# below (the outer face of the field) may a wall catch the ant, so it can cling to the cut
# face and climb into a tunnel mouth. That fallback is off by default: when the block
# under the ant is dug away, it has to drop to a floor.
func fall_landing(level: LevelData, b: Vector3i, catch_walls := false) -> Vector3i:
	var c := b
	while c.y > 0:
		if has_floor(level, c):
			return c
		var below := c + Vector3i.DOWN
		if not is_open(level, below):
			return NO_CELL
		c = below
	if has_floor(level, c):
		return c
	if not catch_walls:
		return NO_CELL
	c = b
	while c.y > 0:
		if has_wall(level, c):
			return c
		c += Vector3i.DOWN
		if not is_open(level, c):
			return NO_CELL
	return NO_CELL

# Cheapest path from start to any of the goal cells, start included. Empty when there is
# no way. Goals have to be cells the ant can stand in. Cells in `blocked` are walked
# around, which is how the ant keeps out of a sand pile.
#
# The path is weighted, not just the fewest cells: a drop costs more the deeper it goes.
# Falling into a pit and climbing out again is therefore only chosen when walking around
# would really be longer, instead of being a cheap shortcut across a hole.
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
	var cost := {start: 0.0}
	var heap: Array = [[0.0, start]]
	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var a: Vector3i = top[1]
		var a_cost := float(top[0])
		if a_cost > float(cost.get(a, INF)):
			continue
		if goal_set.has(a):
			return _path_from(came_from, a)
		for move in _next_moves(level, a, blocked):
			var b: Vector3i = move[0]
			var b_cost := a_cost + float(move[1])
			if b_cost >= float(cost.get(b, INF)):
				continue
			cost[b] = b_cost
			came_from[b] = a
			_heap_push(heap, b_cost, b)
	return []

# The cells the ant can move to from `a`, each with its cost. Walking and climbing cost
# one per cell; a fall costs a little more, plus half the height, so dropping into a pit
# and climbing out again is not a cheap shortcut around a hole.
func _next_moves(level: LevelData, a: Vector3i, blocked: Dictionary = {}) -> Array:
	var moves: Array = []
	for dir in DIRECTIONS:
		var b := a + dir
		if blocked.has(b):
			continue
		if not is_open(level, b):
			continue
		if dir.y != 0:
			if can_climb(level, a, b):
				moves.append([b, 1.0])
		elif can_walk(level, b):
			moves.append([b, 1.0])
		elif has_floor(level, a):
			# Step off the edge and fall until a floor holds the ant. Only a cell with
			# its own floor may start a fall: otherwise the ant would push itself off a
			# wall and cross the opening in the air. On the outer face, where there is
			# no floor below, a wall catches it so it can climb to a tunnel mouth.
			var landing := fall_landing(level, b, true)
			if landing != NO_CELL and not blocked.has(landing):
				moves.append([landing, 2.0 + 0.5 * float(a.y - landing.y)])
	return moves

func _heap_push(heap: Array, priority: float, cell: Vector3i) -> void:
	heap.append([priority, cell])
	var i := heap.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if float(heap[parent][0]) <= float(heap[i][0]):
			break
		var swap = heap[parent]
		heap[parent] = heap[i]
		heap[i] = swap
		i = parent

func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	while true:
		var left := i * 2 + 1
		var right := left + 1
		var smallest := i
		if left < heap.size() and float(heap[left][0]) < float(heap[smallest][0]):
			smallest = left
		if right < heap.size() and float(heap[right][0]) < float(heap[smallest][0]):
			smallest = right
		if smallest == i:
			break
		var swap = heap[smallest]
		heap[smallest] = heap[i]
		heap[i] = swap
		i = smallest
	return top

func _path_from(came_from: Dictionary, end: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = []
	var c := end
	while c != NO_CELL:
		path.append(c)
		c = came_from.get(c, NO_CELL)
	path.reverse()
	return path
