extends GSNetBehaviour

const DrNetCommand := preload("dr_net_command.gd")
const DrPlayer := preload("../dr_player.gd")
const DrSeatWire := preload("dr_seat_wire.gd")

## Hooks whose work moved into gs-sim: declaring one no longer changes anything, so it is said once.
const MOVED: Array[StringName] = [&"_adopt", &"_forget_the_path", &"_apply_weapons"]

## What a networked player replicates: the movement state, their health, and where they are
## in the round.
##
## [b]The movement half is gs-player-controller's own table and is not written here.[/b]
## [GSFpsNetSync.state_specs] is what the controller says its state is, in the
## quantisation it says it wants; a game that listed the fields itself would be a second
## copy to drift — and the type names in that table are STRINGS precisely so the addon can
## describe a gs-net layout without naming gs-net.
##
## [b]The game fields are not derivable from the movement.[/b] Health decides whether a body
## is drawn at all; the finish, the end arena and sitting a round out are the server's
## decisions about a player, and a client that worked them out for itself would be running a
## second copy of the rules.
##
## [b]Which side somebody is on is deliberately NOT here.[/b] It changes once a round at
## most, and a per-tick field for it would send the same three bits sixty-four times a
## second for ever to carry a fact that arrives reliably in a JOIN and a TEAM. The rule this
## game follows: a per-tick property for what changes per tick, an event for what changes on
## a decision.

## Somebody this client is watching used their weapon, [param times] times since the last
## snapshot. What a game draws a muzzle flash from.
signal weapon_used(times: int, kind: int)

var player: DrPlayer = null
var bridge: Node = null

var net_position: Vector3 = Vector3.ZERO
var net_velocity: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var net_crouch: float = 0.0
var net_flags: int = 0
var net_modifiers: int = 0

## The jump timers (coyote, jump buffer, cooldown), owner only, for the owner's rewind. Opt-in on gs-player-controller API 10; see its docs/networking.md.
var net_timers: int = 0

## Hit points, and the one field with a hard cap on the wire.
##
## [b]Sent against 0..1000 rather than against the player's own maximum.[/b] A server that
## raised `player_health` mid-round would otherwise change what every previously sent number
## MEANT, which is the quantisation version of the map-size bug: the value does not get less
## precise, it becomes a different value.
var net_health: float = 100.0

## Whether they are across the line, and whether they are in the end arena.
var net_finished: bool = false

## Points this match and the server's ping for the player, for everybody's Tab board.
var net_points: int = 0
var net_ping: int = 0
var net_at_end: bool = false

## Sitting this round out, having joined after it started.
var net_watching: bool = false

# --- The weapons, which only exist in the second half of a round ------------
#
# [b]Seven fields, and the pack's own `all_specs()` names all of them.[/b] GDScript has no
# dynamic properties, so a spec table that says what to send needs a variable per entry
# declared by hand — and the one call a game should make is `ZeeWeaponNet.all_specs()`,
# because concatenating gs-weapon's three with the pack's four by hand is the same work
# and one more place to forget the second half. Forgetting it presents as weapons that are
# silent for everybody except the person holding them, which is what game-playlot
# shipped.
#
# The magazine and the reserve are `owner_only`: exact ammunition is information an opponent
# should not have, and gs-combat makes the same decision about the same two numbers.

var net_slot: int = 0
var net_magazine: int = 0
var net_reserve: int = 0
var net_fire_seq: int = 0
var net_fire_kind: int = 0
var net_reloading: bool = false
var net_switching: bool = false

# --- An administrator's marks, from the live tools ---------------------------

## `DrPlayer.blinded`. Owner only: see [method _register_net_vars].
var net_blind: bool = false

## `DrPlayer.beacon`. Everybody's.
var net_beacon: bool = false

## `DrPlayer.flashlight`. Everybody's: the beam is drawn for the others.
var net_flashlight: bool = false

## `DrPlayer.warps`, four bits of it: how many times the server has put this player
## somewhere rather than moved them there. A change makes the interpolator forget the path it was on.
var net_warp: int = 0

## The last [member net_warp] this mirror acted on.
var _seen_warp: int = -1

## What this watcher last saw of that counter, so a wrap is read as uses rather than as a
## negative. One integer per watched player, which is what lets `ZeeWeaponNet` keep none.
var _seen_fire_seq: int = 0

## Retained, not cleared: a player whose packet was lost keeps moving in a straight line
## rather than stopping dead. The controller says the same of its own command.
var last_move: GSFpsCommand = GSFpsCommand.new()

## And the slot they last asked for, which is simulation state in the end arena: the arsenal
## is edge-triggered against it.
var last_slot: int = 0

var last_use: bool = false

## The aim button of the last command a peer sent (the sights up), which the body's rig and motor read.
var last_aim: bool = false

## The view the last command named ([DrNetCommand.view_lag_q], `view_back`, `view_span`) and the tick it was for: what the hull rewind moves the other players' hulls by. Retained across a lost packet like the movement; -1 is no view.
var last_view_q: int = -1
var last_view_back: int = -1
var last_view_span: int = 0
var last_view_tick: int = -1

var last_state_tick: int = -1


func _register_net_vars() -> void:
	GSNativeHooks.moved(self, GSNativeHooks.stock(self, "dr_player_net.gd"), MOVED, "player snapshots", "pull, _net_state_applied or _net_interpolated")

	for spec in GSFpsNetSync.state_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if spec["property"] == &"net_crouch":
			declaration.range_of(0.0, 1.0)

	# Owner-only jump timers, appended after the movement specs (declaration order is wire order).
	# Guarded: a shell without API 10 has no GSFpsNetSync.rewind_specs().
	if GSAddonApi.build_level("gs_player_controller") >= 10:
		for spec in GSFpsNetSync.rewind_specs():
			var _timers := replicate(spec["property"], GSNetVar.Type[spec["type"]]).bits(int(spec["bits"])).to_owner_only()

	# Only the game (DrGame, DrServices) writes these, never the owner's prediction: server-driven, so a bump is not a misprediction.
	replicate(&"net_health", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 1000.0).bits(12).server_driven()
	replicate(&"net_finished", GSNetVar.Type.BOOL).server_driven()
	replicate(&"net_points", GSNetVar.Type.UINT).bits(16).server_driven()
	replicate(&"net_ping", GSNetVar.Type.UINT).bits(10).server_driven()
	replicate(&"net_at_end", GSNetVar.Type.BOOL).server_driven()
	replicate(&"net_watching", GSNetVar.Type.BOOL).server_driven()

	for spec in ZeeWeaponNet.all_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if bool(spec["owner_only"]):
			var _owner := declaration.to_owner_only()

	# [b]Per-player state rather than an event, and that is what makes both of these survive
	# what an event does not.[/b] A client that joins after the admin typed `beacon`, a
	# snapshot lost on the way, a field re-laid at the top of a round: each is a baseline the
	# next snapshot corrects, where an event sent once is simply missed. Two bits, and nothing
	# at all on a tick where neither changed.
	#
	# The blind goes to its owner alone. Nobody else's screen changes, and an opponent who
	# received it would know the moment somebody could not see — the same reason the magazine
	# and the reserve above are the owner's.
	#
	# [b]No relevance change for a beacon, where game-fatal-contact makes one.[/b] Every player here
	# is already always relevant (`DrNetBridge`: the map is open air), so a beacon reaches
	# every client however far away they are without asking — and a beacon turned OFF that
	# set `always_relevant` back to false would take the player out of everybody's snapshot.
	var _blind := replicate(&"net_blind", GSNetVar.Type.BOOL).to_owner_only().server_driven()
	replicate(&"net_beacon", GSNetVar.Type.BOOL).server_driven()
	replicate(&"net_flashlight", GSNetVar.Type.BOOL)
	replicate(&"net_warp", GSNetVar.Type.UINT).bits(4).server_driven()


func _net_apply_input(input: GSNetInput, _tick: int) -> void:
	var command := input as DrNetCommand

	if command != null:
		last_move = command.move
		last_slot = command.slot
		last_use = command.use
		last_aim = command.aim
		last_view_q = command.view_lag_q
		last_view_back = command.view_back
		last_view_span = command.view_span
		last_view_tick = command.tick

		if player != null:
			player.wanted_slot = command.slot
			player.wants_use = command.use
			player.aiming = command.aim


## On the authority the whole game ticks as one — the course is posed, every player moves,
## then the buttons, the traps and the finish are decided — so the first behaviour through
## drives the whole world and the rest find it done. On a predicting client there is one
## predicted player, and simulating it is the whole of what a client may compute.
func _net_simulate(tick: int, delta: float) -> void:
	if player == null:
		return

	if identity != null and identity.is_authoritative:
		if bridge != null:
			bridge.ensure_game_ticked(tick)
	elif player.is_alive() and not player.watching:
		# The prediction: the controller's own tick, which poses the course at this tick
		# first and carries the player after (see [DrController]) — the same steps the server
		# takes, so a trapdoor rolling over carries a predicted runner exactly as the server
		# carries the real one.
		player.controller.apply_command(last_move.duplicate_command())
		bridge.game.step_against_view(player.player_id, tick, player.step_controller.bind(tick, delta))
	# else: nobody out is simulated on the server (DrGame._step), so a dead body predicted falling only drifts from it.

	pull()


## What the simulation left this player as, onto the wire's columns, all in gs-sim. Ping, warps and whatever else only the server
## decides stay as the snapshot said on a predicting client: its own copy differs (a predicted pad, a replay), and copying it
## made the prediction disagree with every snapshot, a replay storm.
func pull() -> void:
	if player != null:
		DrSeatWire.pull(self)


## The server's answer, adopted wholesale. On the owner it is the rewind half of reconciliation and the predictor replays
## every unacknowledged command on top. A predicted entity's node is not moved: the predictor reads the node as what the
## client is showing. A teleport is a warp the interpolator must forget.
func _net_state_applied(tick: int) -> void:
	if player != null:
		DrSeatWire.applied(self, tick)


## Every frame on a remote player. Without this the interpolator's work sits in a property nothing reads.
func _net_interpolated(_tick: int) -> void:
	if player != null:
		DrSeatWire.interpolated(self)
