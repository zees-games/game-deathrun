extends RefCounted
## What the course and the round ask of every player each tick, kept by gs-sim (`GSSimDeathrunWatch`), which reads the
## players and acts on it itself: what the course did to them, whose use key went down, whose light
## starts, who walks into a toy.
## Without the library a course does nothing to anybody.

const DrPlayer := preload("dr_player.gd")

var _native: Variant = null


func _init() -> void:
	if GSSim.has(&"deathrun_watch"):
		_native = ClassDB.instantiate(&"GSSimDeathrunWatch")


# native-twin: GSSimDeathrunWatch.forget
func forget(player: DrPlayer) -> void:
	if _native != null:
		_native.forget(player.entity_id)


func clear() -> void:
	if _native != null:
		_native.clear()
