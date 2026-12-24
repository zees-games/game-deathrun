extends "dr_course_world.gd"
## The course's traps, kill boxes, carriers, pads, finish and route, written once a build into gs-sim's tables
## (`GSSimTraps`, `GSSimZones`) and asked there. No `class_name`; [code]dr_course.gd[/code] extends this and holds the
## script each answer falls back to: without the library, or when a developer overrides one of a table's hooks.

const DrCourseDoc := preload("dr_course_doc.gd")
const DrNative := preload("dr_native.gd")

const CHANNEL := "dr.course"

const TRAP_HOOKS: PackedStringArray = ["lethal_at", "push_at", "carry", "transform_of", "part_transform", "_part_rest",
	"extension", "duration", "_since", "_running", "trap_extension", "trap_running", "trap_zone", "_compute_trap_zone",
	"_index_pieces", "_capsule_in_box", "_yaw_basis"]
const ZONE_HOOKS: PackedStringArray = ["teleport_at", "in_finish", "_index_pieces", "_inside", "_yaw_basis"]
const ROUTE_HOOKS: PackedStringArray = ["route_progress", "route", "along_route", "zone_progress"]
## What placing the course's nodes and moving a player with them replace, with [constant TRAP_HOOKS].
const POSE_HOOKS: PackedStringArray = ["pose_at_time", "_place", "_draw_trap", "is_telling", "trap_ready"]
const MOVE_HOOKS: PackedStringArray = ["moves", "carried", "wind_at"]

enum Zone { RUNNER_PAD, ACTIVATOR_PAD, FINISH }

const FINISH_ZONE: PackedInt32Array = [Zone.FINISH]
const RUNNER_PADS: PackedInt32Array = [Zone.RUNNER_PAD]
const ACTIVATOR_PADS: PackedInt32Array = [Zone.ACTIVATOR_PAD]
## The finish is asked about a player's middle.
const FINISH_LIFT := Vector3(0.0, 0.9, 0.0)
const NEVER := -2147483648
const UNREAD := -2
## What a pad that is not there sends to.
const NOWHERE: Array[Variant] = []

static var native_course := true
## Whether every native answer is asked of the script too: a difference is an error and the script's answer wins.
static var course_verify := false
static var course_checked := 0
static var course_differ := 0

## Ticks a second, for turning a tick into the time every formula is written in.
var tick_rate: int = 64

## One per still or always-moving piece, in document order.
var pieces: Array[Dictionary] = []

## One per trap, in document order: `{spec, node, parts: [{spec, node, moving, carrier}], button}`.
var traps: Array[Dictionary] = []

## trap index -> the tick its button was last pressed on, or -1. THE state of a course; see
## [code]dr_course.gd[/code]'s class note.
var fired: PackedInt32Array = PackedInt32Array()

## Collider instance id -> `[piece index, -1]` or `[trap index, part index]` with a flag in
## the third slot saying which. For the carry.
var _by_collider: Dictionary = {} # perf-lint: allow untyped_array entries of two shapes

## The tables (null: the script answers) and the pieces and traps they were written from.
var _trap_table: Variant = null
var _zone_table: Variant = null
var _route_table: Variant = null
var _tables_for := Vector2i(-1, -1)
## The course's nodes over the trap table (`GSSimCoursePose`), and which of its two answers no script overrides.
var _pose_table: Variant = null
var _poses := false
var _moves := false
## piece index -> its carrier in the trap table, or -1.
var _movers := PackedInt32Array()
var _has_wind := false
## Where each pad sends whoever is in it, as [method teleport_at] says it: the activators' pads, then the runners'.
var _sent: Array[Array] = [[], []]
var _zone_progress := PackedInt32Array()
## Each trap's walkway point (-1: none), and how far along the walkway each point is. Read once a build.
var _walkway_stops := PackedInt32Array()
var _walkway_lengths := PackedFloat64Array()
## The one player [method sends] asks about, reused.
var _pad_feet := PackedVector3Array([Vector3.ZERO])

## The last [method ask_watch]: who stood where on which tick, and what the course did to them.
var _asked_tick := NEVER
var _asked_feet := PackedVector3Array()
var _asked := PackedInt32Array()
var _asked_finish := PackedInt32Array()


# What dr_course.gd answers in script.
func lethal_at(_feet: Vector3, _crouched: bool, _tick: int) -> int:
	return -1


func push_at(_feet: Vector3, _crouched: bool, _tick: int) -> Vector3:
	return Vector3.ZERO


func carry(_ground_id: int, _at: Vector3, _tick: int) -> Vector3:
	return Vector3.ZERO


func teleport_at(_feet: Vector3, _runner: bool = true) -> Array: # perf-lint: allow untyped_array the script's own answer
	return NOWHERE


func in_finish(_feet: Vector3) -> bool:
	return false


func route_progress(_point: Vector3) -> int:
	return -1


func trap_running(_index: int, _tick: int) -> bool:
	return false


func trap_zone(_index: int) -> AABB:
	return AABB()


## The first running trap whose zone holds somebody at [param feet], or -1.
func trap_around(feet: Vector3, tick: int) -> int:
	for index in range(traps.size()):
		if trap_running(index, tick) and trap_zone(index).has_point(feet + Vector3(0.0, 0.5, 0.0)):
			return index

	return -1


## Whether [method ask_watch] has a table to ask, so a caller need not gather everybody for nothing.
func watches() -> bool:
	_write_tables()
	return _trap_table != null or _zone_table != null


## Asks what the course does to everybody on [param tick], for [method lethal_to], [method reach_of] and
## [method finishes] to read by seat (a player's place in [param feet]).
func ask_watch(feet: PackedVector3Array, crouched: PackedByteArray, tick: int) -> void:
	_write_tables()
	_asked_tick = tick
	_asked_feet = feet
	_asked = PackedInt32Array()
	_asked_finish = PackedInt32Array()

	if feet.is_empty():
		return

	if _trap_table != null:
		_asked = _trap_table.watch(feet, crouched, tick, fired, maxi(tick_rate, 1))

	if _zone_table != null:
		_asked_finish = _zone_table.first_in(feet, FINISH_ZONE)


## [method lethal_at] for the player in [param seat] of the last [method ask_watch].
func lethal_to(seat: int, feet: Vector3, crouched: bool, tick: int) -> int:
	if not _is_asked(seat, feet, tick) or _asked.is_empty():
		return lethal_at(feet, crouched, tick)

	var killer := _asked[seat * 2]
	return _verified(&"lethal_at", [feet, crouched, tick], killer) if course_verify else killer # perf-lint: allow alloc course_verify only


## [method trap_around] for that player.
func reach_of(seat: int, feet: Vector3, tick: int) -> int:
	if not _is_asked(seat, feet, tick) or _asked.is_empty():
		return trap_around(feet, tick)

	var near := _asked[seat * 2 + 1]
	return _verified(&"trap_around", [feet, tick], near) if course_verify else near # perf-lint: allow alloc course_verify only


## [method in_finish] for that player.
func finishes(seat: int, feet: Vector3, tick: int) -> bool:
	if not _is_asked(seat, feet, tick) or _asked_finish.is_empty():
		return in_finish(feet)

	var inside := _asked_finish[seat] >= 0
	return _verified(&"in_finish", [feet], inside) if course_verify else inside # perf-lint: allow alloc course_verify only


## [method push_at] through the table. One player's: it is asked inside their own tick and its replay.
func wind_at(feet: Vector3, crouched: bool, tick: int) -> Vector3:
	_write_tables()

	if _trap_table == null:
		return push_at(feet, crouched, tick)

	var blown := Vector3.ZERO

	if _has_wind:
		blown = _trap_table.push_at(feet, crouched, tick, fired, maxi(tick_rate, 1))

	return _verified(&"push_at", [feet, crouched, tick], blown) if course_verify else blown # perf-lint: allow alloc course_verify only


## [method carry] through the table.
func carried(ground_id: int, at: Vector3, tick: int) -> Vector3:
	_write_tables()

	if _trap_table == null:
		return carry(ground_id, at, tick)

	var found: Variant = _by_collider.get(ground_id)
	var moved := Vector3.ZERO

	if found != null:
		moved = _carried_by(found, at, tick)

	return _verified(&"carry", [ground_id, at, tick], moved) if course_verify else moved # perf-lint: allow alloc course_verify only


func _carried_by(where: Array, at: Vector3, tick: int) -> Vector3: # perf-lint: allow untyped_array _by_collider's entry
	var index := int(where[0])

	if where.size() > 2:
		var part: Dictionary = traps[index]["parts"][int(where[1])] # perf-lint: allow untyped_array a trap's own entry
		return _trap_table.carry_part(index, int(where[1]), at, tick, fired, maxi(tick_rate, 1)) \
			if bool(part["moving"]) else Vector3.ZERO

	return _trap_table.carry_mover(_movers[index], at, tick, maxi(tick_rate, 1)) \
		if _movers[index] >= 0 and bool(pieces[index]["moving"]) else Vector3.ZERO


## Where a player with its feet at [param at] is once the floor it stands on ([param ground_id], 0 for none) and then
## the wind have moved it for [param tick].
func moves(ground_id: int, at: Vector3, crouched: bool, tick: int) -> Vector3:
	_write_tables()

	if _moves and not course_verify:
		return _pose_table.moved(ground_id, at, crouched, tick, fired, maxi(tick_rate, 1))

	if ground_id != 0:
		var ridden := carried(ground_id, at, tick)

		if ridden != Vector3.ZERO:
			at += ridden

	# Wind, in any mode: the same kind of exact displacement as the carry, so it predicts.
	var blown := wind_at(at, crouched, tick)
	return at + blown if blown != Vector3.ZERO else at


## The trap of [param traps_ready] a stand-in activator should press, as [param bots] (`GSSimCourseBots`) chooses it:
## -1 for none, [constant UNREAD] when the script has to answer.
func choose_trap(bots: Variant, traps_ready: PackedInt32Array, arrive: PackedFloat64Array,
		runners: PackedVector3Array, run_speed: float) -> int:
	_write_tables()

	if bots == null or course_verify or _trap_table == null or _route_table == null:
		return UNREAD

	return bots.choose_trap(_trap_table, _route_table, traps_ready, arrive, runners, run_speed)


## [method teleport_at] through the table.
func sends(feet: Vector3, runner: bool) -> Array[Variant]:
	_write_tables()

	if _zone_table == null:
		return teleport_at(feet, runner)

	var pads: Array = _sent[int(runner)] # perf-lint: allow untyped_array one side's pads
	var sent := NOWHERE

	if not pads.is_empty():
		var asked := RUNNER_PADS if runner else ACTIVATOR_PADS
		_pad_feet[0] = feet
		var pad: int = _zone_table.first_in(_pad_feet, asked)[0]
		sent = pads[pad] if pad >= 0 else sent

	return _verified(&"teleport_at", [feet, runner], sent) if course_verify else sent # perf-lint: allow alloc course_verify only


## [method route_progress] through the table.
func along_route(point: Vector3) -> int:
	_write_tables()

	if _route_table == null:
		return route_progress(point)

	var nearest: int = _route_table.progress(point)
	return _verified(&"route_progress", [point], nearest) if course_verify else nearest # perf-lint: allow alloc course_verify only


## How far along the route trap [param index]'s zone is, read once a build while the table answers.
func zone_progress(index: int) -> int:
	_write_tables()

	if _route_table == null or _trap_table == null:
		return along_route(trap_zone(index).get_center())

	if _zone_progress[index] == UNREAD:
		_zone_progress[index] = along_route(trap_zone(index).get_center())

	return _zone_progress[index]


## The flat length of the walkway [param points] between two of its places, in either direction.
func walkway_between(points: Array, from: int, to: int) -> float: # perf-lint: allow untyped_array the course document's own
	if _walkway_lengths.size() != points.size():
		_read_walkway(points)

	return absf(_walkway_lengths[to] - _walkway_lengths[from])


func _read_walkway(points: Array) -> void: # perf-lint: allow untyped_array the course document's own
	var by_button: Dictionary[String, int] = {} # perf-lint: allow alloc once a build
	var total := 0.0
	var last := Vector3.ZERO
	_walkway_lengths.resize(points.size())

	for i in range(points.size()):
		var point: Dictionary = points[i] # perf-lint: allow untyped_array a row of the course document
		var at: Vector3 = point["at"]
		var button := str(point["button"]) # perf-lint: allow string_build once a build
		total += Vector2(at.x - last.x, at.z - last.z).length() if i > 0 else 0.0
		last = at
		_walkway_lengths[i] = total

		if not by_button.has(button):
			by_button[button] = i

	_walkway_stops.resize(traps.size())

	for index in range(traps.size()):
		_walkway_stops[index] = by_button.get(str((traps[index]["spec"] as Dictionary)["id"]), -1) # perf-lint: allow string_build once a build


## Drops the last [method ask_watch]: a press or a reset since then changes its answers.
func _forget_asked() -> void:
	_asked_tick = NEVER


## Drops the tables with the pieces they were written from.
func _forget_tables() -> void:
	_forget_asked()
	_trap_table = null
	_zone_table = null
	_route_table = null
	_pose_table = null
	_poses = false
	_moves = false
	_tables_for = Vector2i(-1, -1)
	_walkway_stops = PackedInt32Array()
	_walkway_lengths = PackedFloat64Array()

	# Whoever poses next starts from nothing: the table and the script each remember only their own last pose.
	for trap in traps:
		trap["settled_on"] = -2
		var _posed := trap.erase("pose_key")


func _is_asked(seat: int, feet: Vector3, tick: int) -> bool:
	return tick == _asked_tick and seat < _asked_feet.size() and _asked_feet[seat] == feet


func _verified(method: StringName, given: Array[Variant], native: Variant) -> Variant:
	var script: Variant = callv(method, given) # perf-lint: allow dynamic_call course_verify only
	course_checked += 1

	if script != native:
		course_differ += 1
		push_error("DrCourse.%s: native %s, script %s for %s" % [method, native, script, given]) # perf-lint: allow string_build a failed check, course_verify only

	return script


## Writes the tables for the course as built, once: again after [method clear] or when the pieces change count.
func _write_tables() -> void:
	var built_from := Vector2i(pieces.size(), traps.size()) if native_course else Vector2i(-2, -2)

	if _tables_for == built_from:
		return

	_forget_tables()
	_tables_for = built_from

	if native_course and not doc.is_empty():
		_build_tables()


func _build_tables() -> void:
	if GSSim.has(&"traps"):
		if not DrNative.overridden(self, "dr_course.gd", TRAP_HOOKS, "course traps"):
			_trap_table = _make_trap_table()
		if not DrNative.overridden(self, "dr_course.gd", ROUTE_HOOKS, "course route"):
			_route_table = _make_route_table()

	if GSSim.has(&"zones") and not DrNative.overridden(self, "dr_course.gd", ZONE_HOOKS, "course zones"):
		_zone_table = _make_zone_table()

	if _trap_table != null and GSSim.has(&"deathrun"):
		_poses = not DrNative.overridden(self, "dr_course.gd", POSE_HOOKS, "course poses")
		_moves = not DrNative.overridden(self, "dr_course.gd", MOVE_HOOKS, "course carry")
		_pose_table = _make_pose_table() if _poses or _moves else null

	GSLog.debug(CHANNEL, "native tables", {
		"poses": _poses, "moves": _moves, "traps": _trap_table != null, "route": _route_table != null, "zones": _zone_table != null})


func _make_trap_table() -> Variant:
	var table: Variant = ClassDB.instantiate(&"GSSimTraps")
	_has_wind = false

	for index in range(traps.size()):
		var timing: Dictionary = (traps[index]["spec"] as Dictionary)["timing"] # perf-lint: allow untyped_array an entry of the course document
		table.add_trap(PackedFloat64Array([
			float(timing["delay"]), float(timing["out"]), float(timing["hold"]), float(timing["back"])]), trap_zone(index))

		for part: Dictionary in traps[index]["parts"]: # perf-lint: allow untyped_array an entry of the course document
			_build_part(table, part["spec"], bool(part["switched"]))

	_movers.resize(pieces.size())
	_movers.fill(-1)

	for index in range(pieces.size()):
		_movers[index] = _build_piece(table, str(pieces[index]["kind"]), pieces[index]["spec"])

	return table


func _build_part(table: Object, spec: Dictionary, switched: bool) -> void: # perf-lint: allow untyped_array an entry of the course document
	var push: Vector3 = spec["push"]
	_has_wind = _has_wind or push != Vector3.ZERO
	table.add_part(_part_rest(spec), PackedVector3Array([spec["size"], spec["move"], push]), float(spec["spin"]),
		bool(spec["lethal"]), switched)

	if spec.has("turn"):
		var turn: Dictionary = spec["turn"] # perf-lint: allow untyped_array an entry of the course document
		var axis := Vector3.RIGHT

		match str(turn["axis"]):
			"y":
				axis = Vector3.UP
			"z":
				axis = Vector3.BACK

		table.turn_part(axis, turn["pivot"], float(turn["degrees"]))


## Writes a kill box or an always-moving carrier into [param table]. Returns the carrier's index there, or -1.
func _build_piece(table: Object, kind: String, spec: Dictionary) -> int: # perf-lint: allow untyped_array an entry of the course document
	var yaw := _yaw_basis(float(spec.get("yaw", 0.0)))

	match kind:
		"kill":
			table.add_kill(Transform3D(yaw, spec["at"]), spec["size"])
		"mover":
			return table.add_slide(yaw, spec["from"], spec["to"], float(spec["period"]), float(spec.get("phase", 0.0)))
		"turntable":
			return table.add_turntable(yaw, spec["at"], float(spec["speed"]), float(spec.get("phase", 0.0)))

	return -1


func _make_pose_table() -> Variant:
	var table: Variant = ClassDB.instantiate(&"GSSimCoursePose")
	table.setup(_trap_table)

	for index in range(traps.size()):
		var trap: Dictionary = traps[index] # perf-lint: allow untyped_array a trap's own entry
		var spec: Dictionary = trap["spec"] # perf-lint: allow untyped_array an entry of the course document
		var timing: Dictionary = spec["timing"] # perf-lint: allow untyped_array an entry of the course document
		table.add_trap(float(trap["settle"]), float(spec["cooldown"]), float(timing.get("tell", 0.0)))

		for item in range((trap["parts"] as Array).size()):
			var part: Dictionary = trap["parts"][item] # perf-lint: allow untyped_array a trap's own entry
			if is_instance_valid(part["node"]):
				table.add_part(index, item, part["node"], bool(part["moving"]), bool(part["switched"]))

	for index in range(pieces.size()):
		if _movers[index] >= 0 and bool(pieces[index]["moving"]) and is_instance_valid(pieces[index]["node"]):
			table.add_mover(_movers[index], pieces[index]["node"])

	for collider: int in _by_collider:
		_add_carrier(table, collider, _by_collider[collider])

	return table


## Whoever stands on [param collider] rides what [param where] names, if that moves.
func _add_carrier(table: Object, collider: int, where: Array) -> void: # perf-lint: allow untyped_array _by_collider's entry
	var index := int(where[0])

	if where.size() > 2:
		if bool(traps[index]["parts"][int(where[1])]["moving"]):
			table.add_carrier(collider, index, int(where[1]))
	elif _movers[index] >= 0 and bool(pieces[index]["moving"]):
		table.add_carrier(collider, -1, _movers[index])


func _make_route_table() -> Variant:
	var table: Variant = ClassDB.instantiate(&"GSSimTraps")
	var points := PackedVector3Array()

	for point: Dictionary in doc.get("route", []): # perf-lint: allow untyped_array an entry of the course document
		points.append(point["at"])

	table.set_route(points)
	_zone_progress.resize(traps.size())
	_zone_progress.fill(UNREAD)
	return table


func _make_zone_table() -> Variant:
	var table: Variant = ClassDB.instantiate(&"GSSimZones")
	_sent = [[], []]

	for piece: Dictionary in pieces: # perf-lint: allow untyped_array an entry of the course document
		if str(piece["kind"]) == "teleport":
			_build_pad(table, piece["spec"])

	var finish: Dictionary = doc["finish"] # perf-lint: allow untyped_array an entry of the course document
	_build_zone(table, Zone.FINISH, finish, -0.5, (finish["size"] as Vector3).y, 0.0)
	table.set_lift(Zone.FINISH, FINISH_LIFT)
	return table


## Writes a teleport pad for each side it takes, as [method DrCourseDoc.pad_contains] measures it.
func _build_pad(table: Object, spec: Dictionary) -> void: # perf-lint: allow untyped_array an entry of the course document
	var side := str(spec.get("for", ""))
	var half := (spec["size"] as Vector3).y * 0.5
	var low := half - 0.3
	var high := half + 1.0
	var grow := 0.0

	if not bool(spec.get("solid", true)):
		low = -half - DrCourseDoc.BODY_HEIGHT
		high = half
		grow = DrCourseDoc.BODY_RADIUS

	var sent: Array[Variant] = [spec["to"], float(spec.get("heading", 0.0)), bool(spec.get("keep", false))]

	if side != "runners":
		_build_zone(table, Zone.ACTIVATOR_PAD, spec, low, high, grow)
		_sent[0].append(sent)

	if side != "activators":
		_build_zone(table, Zone.RUNNER_PAD, spec, low, high, grow)
		_sent[1].append(sent)


## An upright box of [param spec]'s footprint and [param grow], from [param low] to [param high] about its `at`.
func _build_zone(table: Object, group: Zone, spec: Dictionary, low: float, high: float, grow: float) -> void: # perf-lint: allow untyped_array an entry of the course document
	var size: Vector3 = spec["size"]
	var wide := size.x * 0.5 + grow
	var deep := size.z * 0.5 + grow
	table.add_zone(group, _yaw_basis(float(spec["yaw"])).inverse(), spec["at"],
		PackedFloat64Array([-wide, low, -deep, wide, high, deep]))


## A trap part at rest. Here, not in dr_course.gd: a static is not reached from the script it extends.
static func _part_rest(part: Dictionary) -> Transform3D: # perf-lint: allow untyped_array an entry of the course document
	var basis := _yaw_basis(float(part["yaw"])) * Basis(Vector3.RIGHT, deg_to_rad(float(part["pitch"])))
	return Transform3D(basis, part["at"])
