extends Node3D

## The stand-in runners' and activators' perception and path helpers, split out of `dr_game.gd` to keep it under the size budget. No `class_name`; the world extends this.

const DrConfig := preload("dr_config.gd")
const DrCourse := preload("dr_course.gd")
const DrPlayer := preload("dr_player.gd")
const DrBotTable := preload("dr_bot_table.gd")

## The preset the bots' numbers are taken relative to, so medium plays as before presets.
## Fewest walkway points a round's first step may skip, counting from the spawn (point -1).
const WALKWAY_SKIP_MIN := 8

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

## Bots: player id -> the middle of what a bot just landed on, while it stops and steps back to it before the next jump.
var _bot_settle: Dictionary = {}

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


## The trap of [param ready] a stand-in is [param arrives] seconds from that suits [param running] best, or -1.
func _nearest_trap(ready: PackedInt32Array, arrives: PackedFloat64Array, running: PackedVector3Array) -> int:
	var best := -1
	var best_score := INF
	var along := PackedInt32Array()

	# A search of the whole route each: once a runner, not once a runner for every trap.
	for at in running:
		along.append(stage.along_route(at))

	for place in range(ready.size()):
		var index := ready[place]
		var arrive := arrives[place]
		var zone := stage.trap_zone(index)
		var ahead := stage.zone_progress(index)

		for runner in range(running.size()):
			var at := running[runner]

			# Ahead of a runner or around them, never wholly behind: a trap the runners have
			# passed is not one to walk back to. A course with a route is measured along it (it
			# may bend); one without runs along -Z.
			if ahead >= 0:
				if ahead < along[runner]:
					continue
			elif zone.position.z > at.z + 0.5:
				continue

			var distance := at.distance_to(zone.get_center())
			# Seconds late, with a second's grace for the zone's width; ties go to the nearer zone.
			var late := maxf(arrive - distance / maxf(config.run_speed, 0.1) - 1.0, 0.0)
			var score := late * 100.0 + distance * 0.001

			if score < best_score:
				best_score = score
				best = index

	return best


## Whether there is something to stand on under [param point], within a metre and a half down.
## A ray through the world layer, so a trapdoor that has opened is not a floor.
func _floor_at(point: Vector3) -> bool:
	var world := get_world_3d()

	if world == null:
		return true

	var query := PhysicsRayQueryParameters3D.create(point + Vector3(0.0, 0.5, 0.0), point + Vector3(0.0, -1.5, 0.0))
	query.collision_mask = physics.layer_mask(&"world") if physics != null else 1
	return not world.direct_space_state.intersect_ray(query).is_empty()


## Steers a bot in the air so it lands on [param target] rather than past it. The overshoot is
## measured along the velocity, not toward the target (which reads zero when nearly above it); the brake
## is the constant deceleration `2·over / t²` that removes it in the time left.
func _bot_land_on(player: DrPlayer, command: GSFpsCommand, target: Vector3) -> void:
	var state := player.controller.state
	var flat := Vector3(state.velocity.x, 0.0, state.velocity.z)

	var to_target := Vector2(target.x - state.position.x, target.z - state.position.z)

	if flat.length() < 0.3 or to_target.length() > 7.0:
		return

	# Not going at the target: a drift, not a jump that can carry past it, and braking along
	# the drift zeroed the wish toward it. A standing jump up a 0.94 m riser drifted sideways
	# at 0.4 m/s, had its forward push taken away every time, and bounced off the face forever.
	if Vector2(flat.x, flat.z).normalized().dot(to_target.normalized()) < 0.5:
		return

	var g := config.gravity
	var rise := target.y - state.position.y
	var root := state.velocity.y * state.velocity.y - 2.0 * g * rise

	if root < 0.0:
		return

	var falls_in := (state.velocity.y + sqrt(root)) / g

	if falls_in <= 0.02:
		command.move = Vector2.ZERO
		return

	var heading := flat.normalized()
	var landing := state.position + flat * falls_in
	var over := Vector3(landing.x - target.x, 0.0, landing.z - target.z).dot(heading)

	command.yaw = rad_to_deg(atan2(-heading.x, -heading.z))

	if over <= 0.2:
		# Nothing in: no wish adds nothing to a jump already at speed.
		command.move = Vector2.ZERO
		return

	# The motor takes `air_accelerate · wish · run_speed` off per second with the wish fully
	# against it; the brake wanted is `2·over / t²`.
	var wanted := 2.0 * over / (falls_in * falls_in)
	var full := config.air_accelerate * config.run_speed
	command.move = Vector2(0.0, -clampf(wanted / maxf(full, 0.01), 0.05, 1.0))


## The walkway point already reached at round start: the nearest to [param stop] that is close and in
## the open. A tour revisits its own corridors, so without it a late activator walks from the start.
# native-twin: GSSimDeathrunWalk.shortcut
func _walkway_shortcut(player: DrPlayer, points: Array, here: int, stop: int) -> int:
	var at := player.controller.state.position

	if _bot_native().walks():
		return _bot_native().shortcut(stage, at, here, stop, _world_mask(), _world_space())

	# From the stop back, so the first open point is the best one and the rest cost no rays. Forward only: a walk
	# back along the tour meets drops and corners the rays do not. And only a long skip is worth the risk of a
	# corner the ray cannot see; a few points are walked.
	for i in range(mini(stop, points.size() - 1), maxi(stop - absi(stop - here) + WALKWAY_SKIP_MIN, 0) - 1, -1):
		if i == here:
			continue

		var point: Vector3 = (points[i] as Dictionary)["at"]

		if Vector2(point.x - at.x, point.z - at.z).length() > 8.0 or absf(point.y - at.y) > 1.0:
			continue

		# And the way on from there must be open too, or the activator is counted past a corner
		# it still has to turn.
		var onward: Vector3 = (points[clampi(i + signi(stop - i), 0, points.size() - 1)] as Dictionary)["at"]

		if _walkway_clear(at, point) and _walkway_clear(at, onward) and _walkway_floored(at, onward):
			return i

	return here


## The seconds in which [param player] would be at the button of each of [param traps], walking at run speed; all
## zero for nobody.
# native-twin: GSSimDeathrunWalk.arrivals
func _bot_arrivals(player: DrPlayer, traps: PackedInt32Array) -> PackedFloat64Array:
	var speed := maxf(config.run_speed, 0.1)

	if player != null and _bot_native().walks():
		return _bot_native().arrivals(stage, player.controller.state.position,
				int(_bot_walk.get(player.player_id, -1)), traps, speed, _world_mask(), _world_space())

	var arrives := PackedFloat64Array()

	for index in traps:
		arrives.append(_bot_walk_distance(player, index) / speed if player != null else 0.0)

	return arrives


# native-twin: GSSimDeathrunWalk.arrivals
func _world_mask() -> int:
	return physics.layer_mask(&"world") if physics != null else 1


# native-twin: GSSimDeathrunWalk.arrivals
func _world_space() -> PhysicsDirectSpaceState3D:
	var world := get_world_3d() # perf-lint: allow singleton_lookup once a trap re-pick, for the native rays
	return world.direct_space_state if world != null else null # perf-lint: allow singleton_lookup as above


## Whether there is floor under the whole of the straight line between two points.
func _walkway_floored(from: Vector3, to: Vector3) -> bool:
	for step in range(1, 9):
		var sample := from.lerp(to, float(step) / 8.0)
		sample.y = lerpf(from.y, to.y, float(step) / 8.0)

		if not _floor_at(sample):
			return false

	return true


## Whether nothing solid stands between two points of the walkway at waist height.
func _walkway_clear(from: Vector3, to: Vector3) -> bool:
	var world := get_world_3d()

	if world == null:
		return true

	var query := PhysicsRayQueryParameters3D.create(from + Vector3(0.0, 0.7, 0.0), to + Vector3(0.0, 0.7, 0.0))
	query.collision_mask = physics.layer_mask(&"world") if physics != null else 1
	return world.direct_space_state.intersect_ray(query).is_empty()


## How far [param player] has to walk to be at trap [param index]'s button: along the walkway
## when the course has one, else in a straight line.
func _bot_walk_distance(player: DrPlayer, index: int) -> float:
	var at := player.controller.state.position
	var button := stage.button_point(index)
	var points := stage.walkway()
	var stop := stage.walkway_stop(index) if not points.is_empty() else -1

	if stop < 0:
		return Vector2(button.x - at.x, button.z - at.z).length()

	var here: int = int(_bot_walk.get(player.player_id, -1))

	if here < 0:
		here = _walkway_shortcut(player, points, here, stop)

	if here == stop:
		return Vector2(button.x - at.x, button.z - at.z).length()

	var step := 1 if here < stop else -1
	var first: Vector3 = (points[here + step] as Dictionary)["at"]
	return Vector2(first.x - at.x, first.z - at.z).length() + stage.walkway_between(points, here + step, stop)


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


## Cancels sideways momentum carried down a staircase, which sails past a small stone at the bottom.
func _bot_cancel_drift(player: DrPlayer, command: GSFpsCommand, route: Array, index: int, point: Dictionary, toward: Vector3) -> void:
	if not bool(point["jump"]) and index + 1 < route.size() and bool((route[index + 1] as Dictionary)["jump"]) \
			and toward.length() > 1.0 and toward.length() < 6.0:
		var drift: Vector3 = player.controller.state.velocity
		drift.y = 0.0
		var heading_now := toward.normalized()
		drift -= heading_now * drift.dot(heading_now)

		if drift.length() > 0.5:
			var steer := heading_now * config.run_speed - drift * 1.5
			command.yaw = rad_to_deg(atan2(-steer.x, -steer.z))


## Just landed: stops (a jump keeps the last landing's momentum), then goes back to the middle for a run-up. True while it is doing so.
func _bot_settle_step(player: DrPlayer, command: GSFpsCommand, at: Vector3) -> bool:
	if not _bot_settle.has(player.player_id):
		return false

	var flat_speed := Vector2(player.controller.state.velocity.x, player.controller.state.velocity.z).length()

	if flat_speed > 1.2:
		# Brake rather than coast: friction alone costs most of a second per jump.
		var v := player.controller.state.velocity
		command.yaw = rad_to_deg(atan2(-v.x, -v.z))
		command.move = Vector2(0.0, -1.0)
		return true

	var middle: Vector3 = _bot_settle[player.player_id]
	var back := Vector3(middle.x - at.x, 0.0, middle.z - at.z)

	if back.length() > 0.35:
		command.yaw = rad_to_deg(atan2(-back.x, -back.z))
		command.set_button(GSFpsCommand.BUTTON_WALK, true)
		return true

	_bot_settle.erase(player.player_id)
	return false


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
	if not stage.watches():
		return

	var feet := PackedVector3Array()
	var crouched := PackedByteArray()

	for id: StringName in players:
		var state: GSFpsState = (players[id] as DrPlayer).controller.state
		feet.append(state.position)
		crouched.append(int(state.is_crouched()))

	stage.ask_watch(feet, crouched, _tick)
