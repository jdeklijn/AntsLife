class_name AntData
extends RefCounted

# One row of the ant table: everything the colony knows about a single ant. The ant owns
# the record and the registry mirrors it, so there is one place to read all ants from and
# the 3D ant does not have to grow a dozen separate fields.
#
# A day in this game is 24 minutes at speed 1 (the same clock as the day/night card in the
# sidebar), so Clock runs from 0 to 23 in real minutes and Age counts the days.

enum Type { LARVA = 1, ANT = 2, PRINCESS = 3, QUEEN = 4 }

# One day of game time in real seconds at speed 1, matching LevelSidebar.day_length
const SECONDS_PER_MINUTE := 60.0
const MINUTES_PER_DAY := 24

# How fast the needs move. Hunger empties over one day, thirst is a little faster, and
# the need for sleep fills up over one day.
const HUNGER_PER_MINUTE := 100.0 / 24.0
const THIRST_PER_MINUTE := 100.0 / 18.0
const NEED_SLEEP_PER_MINUTE := 100.0 / 24.0

# Fitness level 1, 2 and 3 need 10%, 20% and 40% less food, water and sleep
const FITNESS_SAVING := {1: 0.10, 2: 0.20, 3: 0.40}

# Primary key, unique in the colony. The registry hands it out.
var number: int = 0
# Minute within the current day, 0..23. Resets when a new day starts.
var clock: int = 0
var name: String = "Ant"
# Percentages: hunger and thirst fall, the need for sleep rises
var hunger: int = 100
var thirst: int = 100
var need_sleep: int = 0
# How tired the ant is, 0..100. Rises while it carries a load to the dump pile.
var fatigue: int = 0
# How long a nap takes, in game minutes
var sleeptime: int = 4
var sleep: bool = false
# The task the ant is doing now; the task name is in Current task. Empty means idle.
var current_task: String = ""
# 1, 2 or 3. Higher levels use less food, water and sleep.
var fitnesslevel: int = 1
# Life points, used in battle
var life: int = 100
# Days old, one day per 24 minutes
var age: int = 0
var type: int = Type.ANT

# The public values are whole percentages, but the needs move by a fraction every frame.
# These carry the exact amount so a slow trickle is not rounded away each frame.
var _hunger_exact: float = 100.0
var _thirst_exact: float = 100.0
var _need_sleep_exact: float = 0.0
var _fatigue_exact: float = 0.0
var _minute_fraction: float = 0.0

static func type_name(kind: int) -> String:
	match kind:
		Type.LARVA:
			return "Larva"
		Type.PRINCESS:
			return "Princess"
		Type.QUEEN:
			return "Queen"
		_:
			return "Ant"

# Share of the normal food, water and sleep the ant uses at its fitness level
func consumption_factor() -> float:
	var saving: float = FITNESS_SAVING.get(clampi(fitnesslevel, 1, 3), 0.10)
	return 1.0 - saving

# Moves the ant forward by `minutes` of game time. One day is 24 minutes.
func tick(minutes: float) -> void:
	if minutes <= 0.0:
		return
	var factor := consumption_factor()

	_hunger_exact = maxf(0.0, _hunger_exact - minutes * HUNGER_PER_MINUTE * factor)
	_thirst_exact = maxf(0.0, _thirst_exact - minutes * THIRST_PER_MINUTE * factor)
	hunger = roundi(_hunger_exact)
	thirst = roundi(_thirst_exact)

	# A sleeping ant sleeps its sleeptime off, otherwise the need keeps rising until the
	# ant drops off by itself
	if sleep:
		var recovery := 100.0 / float(maxi(sleeptime, 1))
		_need_sleep_exact = maxf(0.0, _need_sleep_exact - minutes * recovery)
		if _need_sleep_exact <= 0.0:
			sleep = false
	elif _need_sleep_exact >= 100.0:
		sleep = true
	else:
		_need_sleep_exact = minf(100.0,
			_need_sleep_exact + minutes * NEED_SLEEP_PER_MINUTE * factor)
		if _need_sleep_exact >= 100.0:
			sleep = true
	need_sleep = roundi(_need_sleep_exact)

	# The clock resets every 24 minutes and ages the ant by a day
	_minute_fraction += minutes
	while _minute_fraction >= 1.0:
		_minute_fraction -= 1.0
		clock = (clock + 1) % MINUTES_PER_DAY
		if clock == 0:
			age += 1

# Adds fatigue, or takes it away again with a negative amount. The exact value is kept
# so a slow trickle is not rounded away every frame.
func add_fatigue(amount: float) -> void:
	if is_zero_approx(amount):
		return
	_fatigue_exact = clampf(_fatigue_exact + amount, 0.0, 100.0)
	fatigue = roundi(_fatigue_exact)

# The whole row as plain data, for the save and for the registry snapshot
func to_dict() -> Dictionary:
	return {
		"number": number,
		"clock": clock,
		"name": name,
		"hunger": hunger,
		"thirst": thirst,
		"need_sleep": need_sleep,
		"fatigue": fatigue,
		"sleeptime": sleeptime,
		"sleep": sleep,
		"current_task": current_task,
		"fitnesslevel": fitnesslevel,
		"life": life,
		"age": age,
		"type": type,
	}

# Reads a row back. Missing fields keep their default, so an older save still loads.
func from_dict(row: Dictionary) -> void:
	number = int(row.get("number", number))
	clock = clampi(int(row.get("clock", clock)), 0, MINUTES_PER_DAY - 1)
	name = str(row.get("name", name))
	hunger = clampi(int(row.get("hunger", hunger)), 0, 100)
	thirst = clampi(int(row.get("thirst", thirst)), 0, 100)
	need_sleep = clampi(int(row.get("need_sleep", need_sleep)), 0, 100)
	fatigue = clampi(int(row.get("fatigue", fatigue)), 0, 100)
	sleeptime = maxi(int(row.get("sleeptime", sleeptime)), 1)
	sleep = bool(row.get("sleep", sleep))
	current_task = str(row.get("current_task", current_task))
	fitnesslevel = clampi(int(row.get("fitnesslevel", fitnesslevel)), 1, 3)
	life = maxi(int(row.get("life", life)), 0)
	age = maxi(int(row.get("age", age)), 0)
	type = clampi(int(row.get("type", type)), Type.LARVA, Type.QUEEN)
	_hunger_exact = float(hunger)
	_thirst_exact = float(thirst)
	_need_sleep_exact = float(need_sleep)
	_fatigue_exact = float(fatigue)
	_minute_fraction = 0.0
