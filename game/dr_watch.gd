extends RefCounted
## What the course and the round ask of every player each tick, asked of gs-sim (`GSSimDeathrunWatch`), which reads the
## players itself: what the course did to them, whose use key went down, whose light starts, who walks into a toy.
## Without the library a course does nothing to anybody.

const DrCourse := preload("dr_course.gd")
const DrPlayer := preload("dr_player.gd")

## What one row of [method look] says about a player. The library's numbers.
enum Seen { FELL, SENT, TRAP, PIT, FINISH, ASK }

## Numbers a row: the player's place in the players, what was seen, and the trap for [constant Seen.TRAP].
const STRIDE := 3

var _native: Variant = null


func _init() -> void:
	if GSSim.has(&"deathrun_watch"):
		_native = ClassDB.instantiate(&"GSSimDeathrunWatch")


## Everybody something happened to on [param tick], [constant STRIDE] numbers each, in the players' order.
# native-twin: GSSimDeathrunWatch.look
func look(stage: DrCourse, players: Dictionary[Variant, Variant], sides: Dictionary[Variant, Variant], tick: int) -> PackedInt32Array:
	return stage.look(_native, players, sides, tick) if _native != null else PackedInt32Array()


## Remembers that [param player] was in the reach of [param trap] while it ran.
# native-twin: GSSimDeathrunWatch.note
func note(player: DrPlayer, trap: int, tick: int) -> void:
	if _native != null:
		_native.note(player.entity_id, trap, tick)


## The trap a fall or a pit is credited to, or -1: the last one noted no more than [param window] ticks ago.
# native-twin: GSSimDeathrunWatch.credited
func credited(player: DrPlayer, tick: int, window: int) -> int:
	return _native.credited(player.entity_id, tick, window) if _native != null else -1


# native-twin: GSSimDeathrunWatch.forget
func forget(player: DrPlayer) -> void:
	if _native != null:
		_native.forget(player.entity_id)


func clear() -> void:
	if _native != null:
		_native.clear()


## The places in [param players] of the activators whose use key went down since the last tick.
# native-twin: GSSimDeathrunWatch.presses
func presses(players: Dictionary[Variant, Variant], sides: Dictionary[Variant, Variant]) -> PackedInt32Array:
	return _native.presses(players, sides) if _native != null else PackedInt32Array()


## Sets the light of everybody whose light is not decided yet, or of everybody with [param again].
# native-twin: GSSimDeathrunWatch.light
func light(players: Dictionary[Variant, Variant], starts: bool, again: bool) -> void:
	if _native != null:
		_native.light(players, starts, again)


# native-twin: GSSimDeathrunWatch.push_toys
func push_toys(players: Dictionary[Variant, Variant], box: GSPropBodyBox) -> void:
	if _native != null:
		_native.push_toys(players, box)
