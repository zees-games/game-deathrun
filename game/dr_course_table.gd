extends "dr_course_world.gd"
## The course's traps, kill boxes, carriers, pads, finish and route, written once a build into gs-sim's tables
## (`GSSimTraps`, `GSSimZones`) and asked there. No `class_name`; [code]dr_course.gd[/code] extends this. A developer's script may
## override a public answer (`lethal_at`, `carry`, `push_at`, `teleport_at`...) and call `super`; it is then asked instead.

const DrCourseDoc := preload("dr_course_doc.gd")
const DrNative := preload("dr_native.gd")

const CHANNEL := "dr.course"

## The answers a developer's script may give instead. One that overrides one of a row is asked per player; the others
## stay with gs-sim. `trap_zone`, `route` and `_part_rest` are read when the tables are written, whoever answers them.
const WATCH_HOOKS: PackedStringArray = ["lethal_at", "trap_around", "in_finish"]
const MOVE_HOOKS: PackedStringArray = ["moves", "carry", "push_at"]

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

## The tables (null without a course) and the pieces and traps they were written from.
var _trap_table: Variant = null
var _zone_table: Variant = null
var _route_table: Variant = null
var _tables_for := Vector2i(-1, -1)
## The course's nodes over the trap table (`GSSimCoursePose`).
var _pose_table: Variant = null
## Whether a developer's script answers what happens to a player, or how the course moves one.
var _own_watch := false
var _own_moves := false
## piece index -> its carrier in the trap table, or -1.
var _movers := PackedInt32Array()
var _has_wind := false
## Where each pad sends whoever is in it, as [method teleport_at] says it: the activators' pads, then the runners'.
var _sent: Array[Array] = [[], []]
var _zone_progress := PackedInt32Array()
## Each trap's walkway point (-1: none), and how far along the walkway each point is. Read once a build.
var _walkway_stops := PackedInt32Array()
var _walkway_lengths := PackedFloat64Array()
## The one player [method teleport_at] asks about, reused.
var _pad_feet := PackedVector3Array([Vector3.ZERO])

## The last [method ask_watch]: who stood where on which tick, and what the course did to them.
var _asked_tick := NEVER
var _asked_feet := PackedVector3Array()
var _asked := PackedInt32Array()
var _asked_finish := PackedInt32Array()


## What kills somebody standing at [param feet] on [param tick]: a trap's index, `KILLED_BY_COURSE` for a pit, a pool or
## a drop, or `KILLED_BY_NOTHING`.
##
## [b]A measurement, not a contact.[/b] Nothing that kills is solid: five samples up the capsule's own axis are asked
## against each box (`GSSimTraps`), the same arithmetic on both ends.
func lethal_at(feet: Vector3, crouched: bool, tick: int) -> int:
	_write_tables()
	return _trap_table.watch(PackedVector3Array([feet]), PackedByteArray([int(crouched)]), tick, fired,
		maxi(tick_rate, 1))[0] if _trap_table != null else -1


## The first running trap whose zone holds somebody at [param feet], or -1.
func trap_around(feet: Vector3, tick: int) -> int:
	_write_tables()
	return _trap_table.watch(PackedVector3Array([feet]), PackedByteArray([0]), tick, fired,
		maxi(tick_rate, 1))[1] if _trap_table != null else -1


## Whether somebody standing at [param feet] is across the finish.
func in_finish(feet: Vector3) -> bool:
	_write_tables()
	return _zone_table != null and _zone_table.first_in(PackedVector3Array([feet]), FINISH_ZONE)[0] >= 0


## How far the wind moves somebody whose feet are at [param feet] during [param tick]: the sum of every running push
## zone their capsule's middle is in, times one tick. A displacement, like [method carry], so it predicts.
func push_at(feet: Vector3, crouched: bool, tick: int) -> Vector3:
	_write_tables()
	return _trap_table.push_at(feet, crouched, tick, fired, maxi(tick_rate, 1)) if _has_wind else Vector3.ZERO


## How far whatever [param ground_id] is moves a point at [param at] between [param tick] and the next one. Zero for
## anything that does not move.
##
## [b]The exact displacement, not a velocity times a step.[/b] A point on a turning thing moves along an arc, and a
## velocity taken at the start of the tick moves it along the tangent, off the turntable.
func carry(ground_id: int, at: Vector3, tick: int) -> Vector3:
	_write_tables()
	var where: Array = _by_collider.get(ground_id, NOWHERE) # perf-lint: allow untyped_array _by_collider's entry

	if where.is_empty() or _trap_table == null:
		return Vector3.ZERO

	var index := int(where[0])

	if where.size() > 2:
		var part: Dictionary = traps[index]["parts"][int(where[1])] # perf-lint: allow untyped_array a trap's own entry
		return _trap_table.carry_part(index, int(where[1]), at, tick, fired, maxi(tick_rate, 1)) \
			if bool(part["moving"]) else Vector3.ZERO

	return _trap_table.carry_mover(_movers[index], at, tick, maxi(tick_rate, 1)) \
		if _movers[index] >= 0 and bool(pieces[index]["moving"]) else Vector3.ZERO


## Where a teleport under [param feet] sends whoever is in it, as `[position, heading, keep]`, or an empty array when
## they are in none. A solid pad takes feet within its footprint and between a little under its top and a metre over it;
## a trigger volume (`solid` false) takes feet inside its box. `keep` says whether their velocity goes with them.
## [param runner] picks the pads meant for that side.
func teleport_at(feet: Vector3, runner: bool = true) -> Array: # perf-lint: allow untyped_array one pad's answer
	_write_tables()
	var pads: Array = _sent[int(runner)] # perf-lint: allow untyped_array one side's pads

	if pads.is_empty():
		return NOWHERE

	_pad_feet[0] = feet
	var pad: int = _zone_table.first_in(_pad_feet, RUNNER_PADS if runner else ACTIVATOR_PADS)[0]
	return pads[pad] if pad >= 0 else NOWHERE


## How far along the route [param point] is: the index of the nearest route point, or -1 for a course without a route.
## Nearest by flat distance with height counted double, so a ledge above a point is not mistaken for the floor beside it.
func route_progress(point: Vector3) -> int:
	_write_tables()
	return _route_table.progress(point) if _route_table != null else -1


func trap_zone(_index: int) -> AABB:
	return AABB()


func route() -> Array: # perf-lint: allow untyped_array the course document's own
	return NOWHERE


## Asks what the course does to everybody on [param tick], for [method lethal_to], [method reach_of] and
## [method finishes] to read by seat (a player's place in [param feet]).
func ask_watch(feet: PackedVector3Array, crouched: PackedByteArray, tick: int) -> void:
	_write_tables()
	_asked_tick = tick
	_asked_feet = feet
	_asked = PackedInt32Array()
	_asked_finish = PackedInt32Array()

	if feet.is_empty() or _own_watch or _trap_table == null:
		return

	_asked = _trap_table.watch(feet, crouched, tick, fired, maxi(tick_rate, 1))
	_asked_finish = _zone_table.first_in(feet, FINISH_ZONE)


## [method lethal_at] for the player in [param seat] of the last [method ask_watch].
func lethal_to(seat: int, feet: Vector3, crouched: bool, tick: int) -> int:
	return _asked[seat * 2] if _is_asked(seat, feet, tick) else lethal_at(feet, crouched, tick)


## [method trap_around] for that player.
func reach_of(seat: int, feet: Vector3, tick: int) -> int:
	return _asked[seat * 2 + 1] if _is_asked(seat, feet, tick) else trap_around(feet, tick)


## [method in_finish] for that player.
func finishes(seat: int, feet: Vector3, tick: int) -> bool:
	return _asked_finish[seat] >= 0 if _is_asked(seat, feet, tick) else in_finish(feet)


## Where a player with its feet at [param at] is once the floor it stands on ([param ground_id], 0 for none) and then
## the wind have moved it for [param tick].
func moves(ground_id: int, at: Vector3, crouched: bool, tick: int) -> Vector3:
	_write_tables()

	if not _own_moves:
		return _pose_table.moved(ground_id, at, crouched, tick, fired, maxi(tick_rate, 1)) if _pose_table != null else at

	at += carry(ground_id, at, tick) if ground_id != 0 else Vector3.ZERO
	return at + push_at(at, crouched, tick)


## The trap of [param traps_ready] a stand-in activator should press, as [param bots] (`GSSimCourseBots`) chooses it, or -1.
func choose_trap(bots: Object, traps_ready: PackedInt32Array, arrive: PackedFloat64Array,
		runners: PackedVector3Array, run_speed: float) -> int:
	_write_tables()
	return bots.choose_trap(_trap_table, _route_table, traps_ready, arrive, runners, run_speed) if _trap_table != null else -1


## How far along the route trap [param index]'s zone is, read once a build.
func zone_progress(index: int) -> int:
	_write_tables()

	if _zone_progress[index] == UNREAD:
		_zone_progress[index] = route_progress(trap_zone(index).get_center())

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
	_has_wind = false
	_sent = [[], []]
	_tables_for = Vector2i(-1, -1)
	_walkway_stops = PackedInt32Array()
	_walkway_lengths = PackedFloat64Array()


func _is_asked(seat: int, feet: Vector3, tick: int) -> bool:
	return not _asked.is_empty() and tick == _asked_tick and seat < _asked_feet.size() and _asked_feet[seat] == feet


## Writes the tables for the course as built, once: again after [method clear] or when the pieces change count.
func _write_tables() -> void:
	var built_from := Vector2i(pieces.size(), traps.size())

	if _tables_for == built_from:
		return

	_forget_tables()
	_tables_for = built_from

	if not doc.is_empty():
		_build_tables()


func _build_tables() -> void:
	_own_watch = DrNative.overridden(self, "dr_course.gd", WATCH_HOOKS, "course traps")
	_own_moves = DrNative.overridden(self, "dr_course.gd", MOVE_HOOKS, "course carry")
	_trap_table = _make_trap_table()
	_route_table = _make_route_table()
	_zone_table = _make_zone_table()
	_pose_table = _make_pose_table()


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

	for point: Dictionary in route(): # perf-lint: allow untyped_array an entry of the course document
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
