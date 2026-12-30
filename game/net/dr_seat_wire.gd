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

## The one wire every behaviour shares, or null without the library.
static var seat: Object = _make_wire()

## The bridge's tick on both ends and a predicted player's step, all in gs-sim, or null without the library.
static var net: Object = _make_net()

## A player's input and tick, one object for every behaviour, or null without the library.
static var player_work: RefCounted = _make_work()


static func _make_wire() -> Object:
	if not GSSim.has(&"seat_wire"):
		return null

	var made: Object = ClassDB.instantiate(&"GSSimSeatWire")
	made.setup(PULLS, SERVER_PULLS, ADOPTS, COMMANDS, true)

	return made


static func _make_net() -> Object:
	var made: Object = GSNativeHooks.make(&"GSSimDeathrunNet", "no match ticks: nobody moves and no input is sent or read")

	if made != null:
		made.setup(seat, _make_kit(), DrToyNet)

	return made


## The scripts [member net] makes its commands and messages of.
static func _make_kit() -> Array[Variant]:
	return [
		func() -> GSNetInput: return DrNetCommand.new(),
		GSNetInput, GSNetWriter, GSNetReader, GSResult,
	]


static func _make_work() -> RefCounted:
	if net == null:
		return null

	var made: RefCounted = GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")

	if made != null:
		made.input_by(net, &"apply_input", false)
		made.step_by(net, &"simulate", GSFpsNetSync)

	return made


## One player, on registration or after a tick.
# native-twin: GSSimSeatWire.pull
static func pull(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.pull(behaviour, GSFpsNetSync.timer_scale)


## A snapshot, onto the player it is about. A predicted player's node is not moved.
# native-twin: GSSimSeatWire.applied
static func applied(behaviour: GSNetBehaviour, tick: int) -> void:
	if seat != null:
		seat.applied(behaviour, tick, GSFpsNetSync.timer_scale, false)


## A frame between snapshots, onto a remote player.
# native-twin: GSSimSeatWire.interpolated
static func interpolated(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.interpolated(behaviour, GSFpsNetSync.timer_scale)
