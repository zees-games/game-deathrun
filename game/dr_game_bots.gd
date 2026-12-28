extends Node3D

## The stand-in runners' and activators' perception and path helpers, split out of `dr_game.gd` to keep it under the size budget. No `class_name`; the world extends this.

const DrConfig := preload("dr_config.gd")
const DrCourse := preload("dr_course.gd")
const DrPlayer := preload("dr_player.gd")
const DrBotTable := preload("dr_bot_table.gd")

## The preset the bots' numbers are taken relative to, so medium plays as before presets.
## Fewest walkway points a round's first step may skip, counting from the spawn (point -1).

@export var config: DrConfig = null

@export_range(1, 240, 1) var tick_rate: int = 64

var stage: DrCourse = null

var physics: GSPhysicsLayout = null

## player id -> DrPlayer.
var players: Dictionary = {}

## player id -> side: [constant RUNNERS] or [constant ACTIVATORS].
var sides: Dictionary = {}

var round_number: int = 0

var _tick: int = 0

## Stand-in activators: player id -> the walkway point they last reached (-1: still at the spawn).
var _bot_walk: Dictionary = {}

var _bot_hands: Dictionary = {}


## The stand-ins' native side, made with the first one that moves. See [method _bot_native].
var _bot_table: DrBotTable = null

## This tick's runners, for [member _bot_table] to steer together.
var _bot_runners: Array[DrPlayer] = []

## Whose turn it is in the course's look at everybody: their place in [member players]. See [method _ask_course].
var _watch_seat := -1


func _bot_native() -> DrBotTable:
	if _bot_table == null:
		_bot_table = DrBotTable.new(self)

	return _bot_table


## The walkway point already reached at round start: the nearest to [param stop] that is close and in
## the open. A tour revisits its own corridors, so without it a late activator walks from the start.
# native-twin: GSSimDeathrunWalk.shortcut
func _walkway_shortcut(player: DrPlayer, here: int, stop: int) -> int:
	return _bot_native().shortcut(stage, player.controller.state.position, here, stop, _world_mask(), _world_space())


## The seconds in which [param player] would be at the button of each of [param traps], walking at run speed; all
## zero for nobody.
# native-twin: GSSimDeathrunWalk.arrivals
func _bot_arrivals(player: DrPlayer, traps: PackedInt32Array) -> PackedFloat64Array:
	if player == null:
		var nobody := PackedFloat64Array()
		nobody.resize(traps.size())
		return nobody

	return _bot_native().arrivals(stage, player.controller.state.position, int(_bot_walk.get(player.player_id, -1)),
			traps, maxf(config.run_speed, 0.1), _world_mask(), _world_space())


# native-twin: GSSimDeathrunWalk.arrivals
func _world_mask() -> int:
	return physics.layer_mask(&"world") if physics != null else 1


# native-twin: GSSimDeathrunWalk.arrivals
func _world_space() -> PhysicsDirectSpaceState3D:
	var world := get_world_3d() # perf-lint: allow singleton_lookup once a trap re-pick, for the native rays
	return world.direct_space_state if world != null else null # perf-lint: allow singleton_lookup as above


func _nearest_enemy(player: DrPlayer) -> DrPlayer:
	var best: DrPlayer = null
	var closest := INF

	for id: StringName in players:
		var other: DrPlayer = players[id]

		if other == player or not other.is_alive() or other.watching or not other.at_end:
			continue

		if int(sides.get(id, 0)) == player.team:
			continue

		var distance := other.controller.state.position.distance_to(player.controller.state.position)

		if distance < closest:
			closest = distance
			best = other

	return best


## Aims a stand-in at [param target] with gs-bot's [GSBotAim] on `bot_difficulty` and says whether
## it fires this tick. Seeded per bot and per round so an empty server does not replay one fight.
func _aim_bot(player: DrPlayer, command: GSFpsCommand, target: DrPlayer) -> void:
	var aim: GSBotAim = _bot_hands.get(player.player_id)

	if aim == null:
		aim = GSBotAim.new(round_number * 8192 + int(player.entity_id % 8192), GSBotSettings.of(self))
		aim.view_from(command.yaw, command.pitch)
		_bot_hands[player.player_id] = aim

	var eye := player.eye_position()
	var at := target.controller.state.position + Vector3(0.0, 1.25, 0.0)
	var now := float(_tick) / float(maxi(tick_rate, 1))
	var _new := aim.engage(target.entity_id, eye, at, now)
	var view := aim.track(eye, at, target.controller.state.velocity, now, 1.0 / float(maxi(tick_rate, 1)))
	command.yaw = view.x
	command.pitch = clampf(view.y, -89.0, 89.0)
	var fire := aim.trigger(now, eye.distance_to(at))
	if fire:
		aim.note_shot(eye, at, now)
	command.set_button(GSFpsCommand.BUTTON_USER_0, fire)


# Reacting


## The route point a stand-in sent to [param landed] carries on to: the nearest one at or after
## [param from_index], so it never turns back for a point it has already passed.
func _route_after(landed: Vector3, from_index: int) -> int:
	var route := stage.route()
	var best := from_index
	var best_distance := INF

	for i in range(from_index, route.size()):
		var distance := ((route[i] as Dictionary)["at"] as Vector3).distance_to(landed)

		if distance < best_distance:
			best_distance = distance
			best = i

	return best


## The walkway point a stand-in activator sent to [param landed] carries on from: the nearest one
## at or after [param from_index], as it has already walked everything before.
func _walk_after(landed: Vector3, from_index: int) -> int:
	var points := stage.walkway()
	var best := from_index
	var best_distance := INF

	for i in range(maxi(from_index, 0), points.size()):
		var distance := ((points[i] as Dictionary)["at"] as Vector3).distance_to(landed)

		if distance < best_distance:
			best_distance = distance
			best = i

	return best


## Asks the course about everybody at once, for [method DrGame._watch_course] to read by seat (their place in
## [member players]). Nobody is left out, so a seat is only a count.
func _ask_course() -> void:
	var feet := PackedVector3Array()
	var crouched := PackedByteArray()

	for id: StringName in players:
		var state: GSFpsState = (players[id] as DrPlayer).controller.state
		feet.append(state.position)
		crouched.append(int(state.is_crouched()))

	stage.ask_watch(feet, crouched, _tick)
