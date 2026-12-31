extends GSNetBehaviour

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


## Both halves of a tick, a peer's command and the step, in gs-sim. The server and the predictor call it directly; the two
## methods below are for a script that calls or extends them.
var _work: RefCounted = DrSeatWire.player_work
