extends Node3D

## The stand-in runners' and activators' perception and path helpers, split out of `dr_game.gd` to keep it under the size budget. No `class_name`; the world extends this.

const DrConfig := preload("dr_config.gd")
const DrCourse := preload("dr_course.gd")
const DrPlayer := preload("dr_player.gd")
const DrBotTable := preload("dr_bot_table.gd")
const DrWatch := preload("dr_watch.gd")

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

## player id -> the [GSBotAim] a stand-in fights with.
var _bot_hands: Dictionary = {}


## The stand-ins' native side, made with the first one that moves. See [method _bot_native].
var _bot_table: DrBotTable = null


func _bot_native() -> DrBotTable:
	if _bot_table == null:
		_bot_table = DrBotTable.new(self, _bot_fumbles)

	return _bot_table


## Whether a runner misses the jump at route point [param _index]. The world's own rule.
func _bot_fumbles(_player: DrPlayer, _index: int) -> bool:
	return false


func _world_mask() -> int:
	return physics.layer_mask(&"world") if physics != null else 1


func _world_space() -> PhysicsDirectSpaceState3D:
	var world := get_world_3d() # perf-lint: allow singleton_lookup once a tick, for the native rays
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
