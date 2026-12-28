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
func look(stage: DrCourse, players: Dictionary, sides: Dictionary, tick: int) -> PackedInt32Array:
	return stage.watch(_native, players, sides, tick) if _native != null else PackedInt32Array()


## Remembers that [param player] was in the reach of [param trap] while it ran.
func note(player: DrPlayer, trap: int, tick: int) -> void:
	if _native != null:
		_native.note(player.entity_id, trap, tick)


## The trap a fall or a pit is credited to, or -1: the last one noted no more than [param window] ticks ago.
func credited(player: DrPlayer, tick: int, window: int) -> int:
	return _native.credited(player.entity_id, tick, window) if _native != null else -1


func forget(player: DrPlayer) -> void:
	if _native != null:
		_native.forget(player.entity_id)


func clear() -> void:
	if _native != null:
		_native.clear()


## The places in [param players] of the activators whose use key went down since the last tick.
func presses(players: Dictionary, sides: Dictionary) -> PackedInt32Array:
	return _native.presses(players, sides) if _native != null else PackedInt32Array()


## Sets the light of everybody whose light is not decided yet, or of everybody with [param again].
func light(players: Dictionary, starts: bool, again: bool) -> void:
	if _native != null:
		_native.light(players, starts, again)


func push_toys(players: Dictionary, box: GSPropBodyBox) -> void:
	if _native != null:
		_native.push_toys(players, box)
