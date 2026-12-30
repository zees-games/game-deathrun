extends RefCounted
## The stand-ins asked of gs-sim (`GSSimDeathrunDrive`), which steers every runner and activator of a tick and applies
## their commands itself, the fight at the end included. Left to the script is whoever a world's own hook steers. Without
## the library a stand-in stands still.

const DrCourse := preload("dr_course.gd")
const DrNative := preload("dr_native.gd")
const DrPlayer := preload("dr_player.gd")

## Overridden by a world's script, each runner or activator is steered there, one by one.
const RUN_HOOKS: PackedStringArray = ["_bot_run"]
const ACTIVATE_HOOKS: PackedStringArray = ["_bot_activate", "_bot_take_position", "_bot_target_trap", "bot_walk_toward"]
## Parts of an activator's step: with one of them overridden the step is put together in script, so the override is asked.
const PART_HOOKS: PackedStringArray = ["_bot_target_trap", "bot_walk_toward"]
## Overridden, whoever is at the end fights in script, one by one.
const FIGHT_HOOKS: PackedStringArray = ["_bot_fight", "_aim_bot", "_nearest_enemy"]

## Steps the library takes whole: an override of one is reported, it is no longer asked.
const MOVED: PackedStringArray = [
	"_note_reach", "_run_bots", "_take_step", "_bot_take_off", "_bot_unstick", "_nearest_trap", "_floor_at", "_bot_land_on",
	"_walkway_shortcut", "_bot_arrivals", "_walkway_floored", "_walkway_clear", "_bot_walk_distance", "_bot_cancel_drift",
	"_bot_settle_step", "_ask_course",
]

## What the round lets a stand-in do. The library's numbers.
enum When { STAND, COUNTDOWN, ROUND }

## Which stand-ins the world's script steers.
enum Own { RUNNERS = 1, ACTIVATORS = 2, FIGHTS = 4 }

## A point of the route.
enum Flag { WALK = 1, CROUCH = 2, JUMP = 4 }

var _drive: Variant = null
var _world: Node3D = null
var _own := 0
## The tick the library was last told.
var _begun := -1
## The world's collision layers.
var _mask := 1
## Whether a world's script chooses the trap or walks an activator itself.
var own_parts := false
## The route and the course document the library was told.
var _route: Array = [] # perf-lint: allow untyped_array the course document's route
var _doc: Dictionary = {} # perf-lint: allow untyped_array the course document


## [param world]'s `_bot_fumbles` is asked `(player, route point)` whether a runner misses that jump.
func _init(world: Node3D) -> void:
	if not GSSim.has(&"deathrun_drive"):
		return

	_drive = ClassDB.instantiate(&"GSSimDeathrunDrive")
	_world = world
	_mask = world.physics.layer_mask(&"world") if world.physics != null else 1
	_drive.made_by(_make_commands, world._bot_fumbles)
	_drive.aim_keys(_make_aim_key)
	_own = int(DrNative.overridden(world, "dr_game.gd", RUN_HOOKS, "stand-in runners")) * Own.RUNNERS
	_own |= int(DrNative.overridden(world, "dr_game.gd", ACTIVATE_HOOKS, "stand-in activators")) * Own.ACTIVATORS
	_own |= int(DrNative.overridden(world, "dr_game.gd", FIGHT_HOOKS, "stand-in fights")) * Own.FIGHTS
	own_parts = DrNative.overridden(world, "dr_game.gd", PART_HOOKS, "stand-in activators' steps")
	GSNativeHooks.moved(world, GSNativeHooks.stock(world, "dr_game.gd"), MOVED, "stand-in steps",
		"_bot_run, _bot_activate, _bot_take_position, _bot_target_trap, bot_walk_toward or _bot_fumbles")


## The two commands a stand-in is steered with, made once for each.
static func _make_commands() -> Array[GSFpsCommand]:
	return [GSFpsCommand.new(), GSFpsCommand.new()]


## The key of the random stream an aim seeded [param of_seed] draws from, [GSBotAim]'s own.
static func _make_aim_key(of_seed: int) -> int:
	return GSRandomStream.new(of_seed).stream(&"gs_bot_aim").state()["key"]


## Tells the library the world's [param tick], once: before anything else is asked of it. [param usual] is the reaction an
## activator's delay was written for; the difficulty played scales it.
# native-twin: GSSimDeathrunDrive.begin_for
func begin(stage: DrCourse, usual: float, tick: int) -> void:
	if _drive != null and _begun != tick:
		_begun = tick
		_build_route(stage.route())
		_build_course(stage)
		stage.begin_for(_drive, _world, GSBotSettings.of(_world).profile, usual, DrPlayer.EYE_HEIGHT, _mask)


## Steers every stand-in. Returns the places in [param players] of those left to the script.
# native-twin: GSSimDeathrunDrive.drive
func drive(players: Dictionary[Variant, Variant], sides: Dictionary[Variant, Variant], when: When) -> PackedInt32Array:
	return _drive.drive(players, sides, when, _own) if _drive != null else PackedInt32Array()


# native-twin: GSSimDeathrunDrive.run_one
func run_one(player: DrPlayer, command: GSFpsCommand) -> void:
	if _drive != null:
		_drive.run_one(player, command)


# native-twin: GSSimDeathrunDrive.activate_one
func activate_one(player: DrPlayer, command: GSFpsCommand, countdown: bool) -> void:
	if _drive != null:
		_drive.activate_one(player, command, countdown)


## Turns [param player] on [param enemy] on tick [param tick] and writes whether it fires.
# native-twin: GSSimDeathrunDrive.aim_one
func aim_one(player: DrPlayer, command: GSFpsCommand, enemy: DrPlayer, tick: int, rate: int) -> void:
	if _drive != null:
		_drive.aim_one(player, command, enemy, tick, rate)


## How [param player] closes with [param enemy] on second [param second] of the round.
# native-twin: GSSimDeathrunDrive.close_one
func close_one(player: DrPlayer, command: GSFpsCommand, enemy: DrPlayer, second: int) -> void:
	if _drive != null:
		_drive.close_one(player, command, enemy, second)


## Drops [param player]'s aim, so the next one starts fresh.
# native-twin: GSSimDeathrunDrive.forget_aim
func forget_aim(player: DrPlayer) -> void:
	if _drive != null:
		_drive.forget_aim(player.entity_id)


## Turns [param player], who stands at [param trap]'s button, to it and holds or lets go of its use key.
# native-twin: GSSimDeathrunDrive.press_one
func press_one(player: DrPlayer, command: GSFpsCommand, trap: int) -> void:
	if _drive != null:
		_drive.press_one(player, command, trap)


## The trap the runners reach first, or -1.
# native-twin: GSSimDeathrunDrive.first_trap
func first_trap() -> int:
	return _drive.first_trap() if _drive != null else -1


# native-twin: GSSimDeathrunDrive.walk_toward
func walk_toward(player: DrPlayer, command: GSFpsCommand, trap: int) -> bool:
	return _drive != null and _drive.walk_toward(player, command, trap)


## The trap [param player] goes for, or -1.
# native-twin: GSSimDeathrunDrive.target
func target(player: DrPlayer) -> int:
	return _drive.target(player) if _drive != null else -1


## The route point a runner is heading for.
# native-twin: GSSimDeathrunDrive.goal
func goal(player: DrPlayer) -> int:
	return _drive.goal(player.entity_id) if _drive != null else 0


# native-twin: GSSimDeathrunDrive.set_goal
func set_goal(player: DrPlayer, point: int) -> void:
	if _drive != null:
		_drive.set_goal(player.entity_id, point)


## The walkway point an activator last reached, -1 at the spawn.
# native-twin: GSSimDeathrunDrive.here
func here(player: DrPlayer) -> int:
	return _drive.here(player.entity_id) if _drive != null else -1


# native-twin: GSSimDeathrunDrive.set_here
func set_here(player: DrPlayer, point: int) -> void:
	if _drive != null:
		_drive.set_here(player.entity_id, point)


## Forgets since when each activator has seen somebody in its trap: a new round.
# native-twin: GSSimDeathrunDrive.forget_seen
func forget_seen() -> void:
	if _drive != null:
		_drive.forget_seen()


func forget(player: DrPlayer) -> void:
	if _drive != null:
		_drive.forget(player.entity_id)


func _build_course(stage: DrCourse) -> void:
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

	stage.build_drive(_drive, points, reach, buttons, stops, zones, progress, touches, seconds)


func _build_route(route: Array) -> void: # perf-lint: allow untyped_array the course document's route
	if is_same(route, _route):
		return

	_route = route
	_drive.clear_route()

	for point: Dictionary[Variant, Variant] in route:
		var flags := Flag.WALK if bool(point["walk"]) else 0
		flags |= Flag.CROUCH if bool(point["crouch"]) else 0
		flags |= Flag.JUMP if bool(point["jump"]) else 0
		_drive.add_point(point["at"], float(point["reach"]), flags)
