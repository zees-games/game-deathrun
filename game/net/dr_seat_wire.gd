extends RefCounted
## The replicated half of every seated player, through gs-sim's [code]GSSimSeatWire[/code]: everybody in one call a
## tick, one player per snapshot. Movement and the weapon's fields are its own; the tables here are this game's:
## `[target, op, source, a, b]`.

## What the world left a player as, onto the behaviour.
const PULLS: Array[Array] = [
	["net_health", "copy", "health.health"],
	["net_finished", "copy", "finished"],
	["net_points", "clamp", "points", 0, 65535],
	["net_at_end", "copy", "at_end"],
	["net_watching", "copy", "watching"],
	["net_blind", "copy", "blinded"],
	["net_beacon", "copy", "beacon"],
	["net_flashlight", "copy", "flashlight"],
]

## The server's alone: a client's own count of these ticks on replays, so copying it made the prediction disagree with every snapshot.
const SERVER_PULLS: Array[Array] = [
	["net_ping", "clamp", "ping_ms", 0, 1023],
	["net_warp", "mask", "warps", 15],
]

## A snapshot onto a mirrored player: what the server decided about it.
const ADOPTS: Array[Array] = [
	["health.health", "copy", "net_health"],
	["health.alive", "above", "net_health", 0.0],
	["finished", "copy", "net_finished"],
	["points", "copy", "net_points"],
	["ping_ms", "copy", "net_ping"],
	["at_end", "copy", "net_at_end"],
	["watching", "copy", "net_watching"],
	["blinded", "copy", "net_blind"],
	["beacon", "copy", "net_beacon"],
	["flashlight", "copy", "net_flashlight"],
]

## What a peer asked for besides its movement.
const COMMANDS: Array[Array] = [
	["wanted_slot", "copy", "last_slot"],
	["wants_use", "copy", "last_use"],
	["aiming", "copy", "last_aim"],
]

const DrNetCommand := preload("dr_net_command.gd")
const DrToyNet := preload("dr_toy_net.gd")

static var _wire: Object = null
static var _net: Object = null


## The one wire every behaviour shares, or null without the library.
static func wire() -> Object:
	if _wire == null and GSSim.has(&"seat_wire"):
		_wire = ClassDB.instantiate(&"GSSimSeatWire")
		_wire.call(&"setup", PULLS, SERVER_PULLS, ADOPTS, COMMANDS, true)  # perf-lint: allow dynamic_call the library is optional

	return _wire


## The bridge's tick on both ends and a predicted player's step, all in gs-sim, or null without the library.
static func match_net() -> Object:
	if _net == null:
		_net = GSNativeHooks.make(&"GSSimDeathrunNet", "no match ticks: nobody moves and no input is sent or read")

		if _net != null:
			var kit := [
				func() -> GSNetInput: return DrNetCommand.new(),
				GSNetInput, GSNetWriter, GSNetReader, GSResult,
			]
			_net.call(&"setup", wire(), kit, DrToyNet)  # perf-lint: allow dynamic_call the library is optional

	return _net


static var _work: RefCounted = null


## A player's input and tick, one object for every behaviour, or null without the library.
static func work() -> RefCounted:
	var native := match_net()

	if _work == null and native != null:
		_work = GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")

		if _work != null:
			_work.input_by(native, &"apply_input", false)
			_work.step_by(native, &"simulate", GSFpsNetSync)

	return _work


## One player, on registration or after a tick.
static func pull(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"pull", behaviour, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional


## A snapshot, onto the player it is about. A predicted player's node is not moved.
static func applied(behaviour: GSNetBehaviour, tick: int) -> void:
	var native := wire()

	if native != null:
		native.call(&"applied", behaviour, tick, GSFpsNetSync.timer_scale, false)  # perf-lint: allow dynamic_call the library is optional


## A frame between snapshots, onto a remote player.
static func interpolated(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"interpolated", behaviour, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional
