extends RefCounted
## The stand-ins asked of gs-sim (`GSSimDeathrunDrive`), which steers every runner and activator of a tick and applies
## their commands itself. Left to the script are a fight at the end, and whoever a world's own hook steers. Without the
## library a stand-in stands still.

const DrCourse := preload("dr_course.gd")
const DrNative := preload("dr_native.gd")
const DrPlayer := preload("dr_player.gd")

## Overridden by a world's script, each runner or activator is steered there, one by one.
const RUN_HOOKS: PackedStringArray = ["_bot_run"]
const ACTIVATE_HOOKS: PackedStringArray = ["_bot_activate", "_bot_take_position", "_bot_target_trap", "bot_walk_toward"]
## Parts of an activator's step: with one of them overridden the step is put together in script, so the override is asked.
const PART_HOOKS: PackedStringArray = ["_bot_target_trap", "bot_walk_toward"]

## Steps the library takes whole: an override of one is reported, it is no longer asked.
const MOVED: PackedStringArray = [
	"_note_reach", "_run_bots", "_take_step", "_bot_take_off", "_bot_unstick", "_nearest_trap", "_floor_at", "_bot_land_on",
	"_walkway_shortcut", "_bot_arrivals", "_walkway_floored", "_walkway_clear", "_bot_walk_distance", "_bot_cancel_drift",
	"_bot_settle_step", "_ask_course",
]

## What the round lets a stand-in do. The library's numbers.
enum When { STAND, COUNTDOWN, ROUND }

## Which stand-ins the world's script steers.
enum Own { RUNNERS = 1, ACTIVATORS = 2 }

## A point of the route.
enum Flag { WALK = 1, CROUCH = 2, JUMP = 4 }

var _drive: Variant = null
var _own := 0
## Whether a world's script chooses the trap or walks an activator itself.
var own_parts := false
## The route and the course document the library was told.
var _route: Array = [] # perf-lint: allow untyped_array the course document's route
var _doc: Dictionary = {} # perf-lint: allow untyped_array the course document


## [param fumbles] is asked `(player, route point)` whether a runner misses that jump.
func _init(world: Node3D, fumbles: Callable) -> void:
	if not GSSim.has(&"deathrun_drive"):
		return

	_drive = ClassDB.instantiate(&"GSSimDeathrunDrive")
	_drive.made_by(_commands, fumbles)
	_own = int(DrNative.overridden(world, "dr_game.gd", RUN_HOOKS, "stand-in runners")) * Own.RUNNERS
	_own |= int(DrNative.overridden(world, "dr_game.gd", ACTIVATE_HOOKS, "stand-in activators")) * Own.ACTIVATORS
	own_parts = DrNative.overridden(world, "dr_game.gd", PART_HOOKS, "stand-in activators' steps")
	GSNativeHooks.moved(world, GSNativeHooks.stock(world, "dr_game.gd"), MOVED, "stand-in steps",
		"_bot_run, _bot_activate, _bot_take_position, _bot_target_trap, bot_walk_toward or _bot_fumbles")


## The two commands a stand-in is steered with, made once for each.
static func _commands() -> Array[GSFpsCommand]:
	return [GSFpsCommand.new(), GSFpsCommand.new()]


## Tells the library this tick: once before anything else is asked of it. [param clock] is the tick, the rate and an
## activator's delay in ticks, [param rules] the run speed, gravity, jump height, air acceleration and button reach.
func begin(stage: DrCourse, players: Dictionary, sides: Dictionary, clock: Vector3i, rules: PackedFloat64Array,
		mask: int, space: PhysicsDirectSpaceState3D) -> void:
	if _drive == null:
		return

	_write_route(stage.route())
	_write_course(stage)
	stage.begin_drive(_drive, players, sides, clock, rules, mask, space)


## Steers every stand-in. Returns the places in [param players] of those left to the script.
func drive(players: Dictionary, sides: Dictionary, when: When) -> PackedInt32Array:
	return _drive.drive(players, sides, when, _own) if _drive != null else PackedInt32Array()


func run_one(player: DrPlayer, command: GSFpsCommand) -> void:
	if _drive != null:
		_drive.run_one(player, command)


func activate_one(player: DrPlayer, command: GSFpsCommand, countdown: bool) -> void:
	if _drive != null:
		_drive.activate_one(player, command, countdown)


## Turns [param player], who stands at [param trap]'s button, to it and holds or lets go of its use key.
func press_one(player: DrPlayer, command: GSFpsCommand, trap: int) -> void:
	if _drive != null:
		_drive.press_one(player, command, trap)


## The trap the runners reach first, or -1.
func first_trap() -> int:
	return _drive.first_trap() if _drive != null else -1


func walk_toward(player: DrPlayer, command: GSFpsCommand, trap: int) -> bool:
	return _drive != null and _drive.walk_toward(player, command, trap)


## The trap [param player] goes for, or -1.
func target(player: DrPlayer) -> int:
	return _drive.target(player) if _drive != null else -1


## The route point a runner is heading for.
func goal(player: DrPlayer) -> int:
	return _drive.goal(player.entity_id) if _drive != null else 0


func set_goal(player: DrPlayer, point: int) -> void:
	if _drive != null:
		_drive.set_goal(player.entity_id, point)


## The walkway point an activator last reached, -1 at the spawn.
func here(player: DrPlayer) -> int:
	return _drive.here(player.entity_id) if _drive != null else -1


func set_here(player: DrPlayer, point: int) -> void:
	if _drive != null:
		_drive.set_here(player.entity_id, point)


## Forgets since when each activator has seen somebody in its trap: a new round.
func forget_seen() -> void:
	if _drive != null:
		_drive.forget_seen()


func forget(player: DrPlayer) -> void:
	if _drive != null:
		_drive.forget(player.entity_id)


# hot-script: rules runs once a course document, telling the library its walkway and traps
func _write_course(stage: DrCourse) -> void:
	if is_same(stage.doc, _doc):
		return

	_doc = stage.doc
	var points := PackedVector3Array()
	var reach := PackedFloat64Array()

	for point: Dictionary in stage.walkway(): # perf-lint: allow untyped_array an entry of the course document
		points.append(point["at"])
		reach.append(float(point["reach"]))

	var buttons := PackedVector3Array()
	var stops := PackedInt32Array()
	var zones := PackedVector3Array()
	var progress := PackedInt32Array()
	var touches := PackedByteArray()
	var seconds := PackedFloat64Array()

	for index in range(stage.trap_count()):
		var zone := stage.trap_zone(index)
		var spec: Dictionary = stage.traps[index]["spec"] # perf-lint: allow untyped_array an entry of the course document
		buttons.append(stage.button_point(index))
		stops.append(stage.walkway_stop(index) if not points.is_empty() else -1)
		zones.append(zone.position)
		zones.append(zone.size)
		progress.append(stage.zone_progress(index))
		touches.append(int(stage.route_touches_trap(index)))
		seconds.append(float(spec["cooldown"]))
		seconds.append(DrCourse.duration(spec["timing"]))

	stage.write_drive(_drive, points, reach, buttons, stops, zones, progress, touches, seconds)


func _write_route(route: Array) -> void: # perf-lint: allow untyped_array the course document's route
	if is_same(route, _route):
		return

	_route = route
	_drive.clear_route()

	for point: Dictionary in route: # perf-lint: allow untyped_array an entry of the course document
		var flags := Flag.WALK if bool(point["walk"]) else 0
		flags |= Flag.CROUCH if bool(point["crouch"]) else 0
		flags |= Flag.JUMP if bool(point["jump"]) else 0
		_drive.add_point(point["at"], float(point["reach"]), flags)
