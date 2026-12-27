extends RefCounted
## The stand-ins asked of gs-sim (`GSSimCourseBots`): every runner of a tick steered in one call, and the trap an
## activator goes for. [code]dr_game.gd[/code]'s script answers without the library, and for a world whose script
## overrides one of the hooks below.

const DrCourse := preload("dr_course.gd")
const DrNative := preload("dr_native.gd")
const DrPlayer := preload("dr_player.gd")

const RUN_HOOKS: PackedStringArray = ["_bot_run", "_bot_cancel_drift", "_bot_settle_step", "_bot_take_off",
	"_bot_land_on", "_bot_unstick", "_floor_at"]
const WALK_HOOKS: PackedStringArray = ["_bot_walk_distance", "_walkway_shortcut", "_walkway_clear",
	"_walkway_floored", "_floor_at"]

## A point of the route, and a runner's step.
enum Flag { WALK = 1, CROUCH = 2, JUMP = 4, TAKE_OFF = 8 }

## Numbers a runner in the answer: yaw, forward, flags, the point it heads for next.
const STRIDE := 4

static var native_bots := true

var _bots: Variant = null
var _runs := false
## The route the table was written from.
var _route: Array = [] # perf-lint: allow untyped_array the course document's route
## `GSSimDeathrunWalk`, and the course document it was written from. Null: the world's script walks.
var _walk: Variant = null
var _walk_doc: Dictionary = {} # perf-lint: allow untyped_array the course document


func _init(world: Node3D) -> void:
	if GSSim.has(&"deathrun_walk") and not DrNative.overridden(world, "dr_game.gd", WALK_HOOKS, "stand-in activators"):
		_walk = ClassDB.instantiate(&"GSSimDeathrunWalk")

	if not GSSim.has(&"deathrun"):
		return

	_bots = ClassDB.instantiate(&"GSSimCourseBots")
	_runs = not DrNative.overridden(world, "dr_game.gd", RUN_HOOKS, "stand-in runners")


## Whether runners are steered here, rather than by the world's own [code]_bot_run[/code].
func runs() -> bool:
	return _runs and native_bots


func forget(player: DrPlayer) -> void:
	if _bots != null:
		_bots.forget(player.entity_id)


## A step for each of [param runners], heading for [param goals]: [constant STRIDE] numbers each. Empty when the script
## has to answer. [param clock] is the tick and the rate, [param rules] what `GSSimCourseBots.steer` takes.
func steer(stage: DrCourse, runners: Array[DrPlayer], goals: PackedInt32Array, clock: Vector2i,
		rules: PackedFloat64Array, mask: int, space: PhysicsDirectSpaceState3D) -> PackedFloat64Array:
	_write_route(stage.route())

	var ids := PackedInt64Array()
	var at := PackedVector3Array()
	var velocity := PackedVector3Array()
	var grounded := PackedByteArray()

	for player in runners:
		var state: GSFpsState = player.controller.state
		ids.append(player.entity_id)
		at.append(state.position)
		velocity.append(state.velocity)
		grounded.append(int(state.mode == GSFpsState.Mode.GROUND))

	return _bots.steer(ids, at, velocity, grounded, goals, clock, rules, mask, space)


## Whether activators' walks are worked out here, rather than by the world's own [code]_bot_walk_distance[/code] and
## [code]_walkway_shortcut[/code].
# native-twin: GSSimDeathrunWalk.arrivals
func walks() -> bool:
	return _walk != null and native_bots


## The seconds in which a player at [param at], having reached walkway point [param here], walks to the button of
## each of [param traps] at [param speed]. Only when [method walks].
# native-twin: GSSimDeathrunWalk.arrivals
func arrivals(stage: DrCourse, at: Vector3, here: int, traps: PackedInt32Array, speed: float, mask: int,
		space: PhysicsDirectSpaceState3D) -> PackedFloat64Array:
	_write_walk(stage)
	return _walk.arrivals(at, here, traps, speed, mask, space)


## The walkway point already reached on the way to [param stop]. Only when [method walks].
# native-twin: GSSimDeathrunWalk.shortcut
func shortcut(stage: DrCourse, at: Vector3, here: int, stop: int, mask: int, space: PhysicsDirectSpaceState3D) -> int:
	_write_walk(stage)
	return _walk.shortcut(at, here, stop, mask, space)


## Writes the step at [param from] in [param steps] into [param command]. Returns whether the runner takes off here,
## the one jump it may fumble, which is left to the caller.
static func press(command: GSFpsCommand, steps: PackedFloat64Array, from: int) -> bool:
	var flags := int(steps[from + 2])
	command.yaw = steps[from]
	command.move = Vector2(0.0, steps[from + 1])

	if flags & Flag.WALK:
		command.set_button(GSFpsCommand.BUTTON_WALK, true)

	if flags & Flag.CROUCH:
		command.set_button(GSFpsCommand.BUTTON_CROUCH, true)

	if flags & Flag.JUMP:
		command.set_button(GSFpsCommand.BUTTON_JUMP, true)

	return flags & Flag.TAKE_OFF != 0


## [method DrCourse.choose_trap] with this table: the trap to press, -1 for none, or [constant DrCourse.UNREAD] when
## the script has to answer.
func choose_trap(stage: DrCourse, traps: PackedInt32Array, arrive: PackedFloat64Array, runners: PackedVector3Array,
		run_speed: float) -> int:
	return stage.choose_trap(_bots if native_bots else null, traps, arrive, runners, run_speed)


# hot-script: runs once a course document, writing the native walkway
func _write_walk(stage: DrCourse) -> void:
	if is_same(stage.doc, _walk_doc):
		return

	_walk_doc = stage.doc
	var points := PackedVector3Array()

	for point: Dictionary in stage.walkway(): # perf-lint: allow untyped_array an entry of the course document
		points.append(point["at"])

	var buttons := PackedVector3Array()
	var stops := PackedInt32Array()

	for index in range(stage.trap_count()):
		buttons.append(stage.button_point(index))
		stops.append(stage.walkway_stop(index) if not points.is_empty() else -1)

	_walk.set_course(points, buttons, stops)


func _write_route(route: Array) -> void: # perf-lint: allow untyped_array the course document's route
	if is_same(route, _route):
		return

	_route = route
	_bots.clear()

	for point: Dictionary in route: # perf-lint: allow untyped_array an entry of the course document
		var flags := Flag.WALK if bool(point["walk"]) else 0
		flags |= Flag.CROUCH if bool(point["crouch"]) else 0
		flags |= Flag.JUMP if bool(point["jump"]) else 0
		_bots.add_point(point["at"], float(point["reach"]), flags)
