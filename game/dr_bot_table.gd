extends RefCounted
## The stand-ins asked of gs-sim (`GSSimCourseBots`): every runner of a tick steered in one call, and the trap an
## activator goes for. [code]dr_game.gd[/code]'s script answers without the library, and for a world whose script
## overrides one of the hooks below.

const DrCourse := preload("dr_course.gd")
const DrNative := preload("dr_native.gd")
const DrPlayer := preload("dr_player.gd")

const RUN_HOOKS: PackedStringArray = ["_bot_run", "_bot_cancel_drift", "_bot_settle_step", "_bot_take_off",
	"_bot_land_on", "_bot_unstick", "_floor_at"]

## A point of the route, and a runner's step.
enum Flag { WALK = 1, CROUCH = 2, JUMP = 4, TAKE_OFF = 8 }

## Numbers a runner in the answer: yaw, forward, flags, the point it heads for next.
const STRIDE := 4

static var native_bots := true

var _bots: Variant = null
var _runs := false
## The route the table was written from.
var _route: Array = [] # perf-lint: allow untyped_array the course document's route


func _init(world: Node3D) -> void:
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
