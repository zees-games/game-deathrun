extends GSSpectatorHost

const DrPlayer := preload("dr_player.gd")

## Where somebody who is out looks, and what the server lets them see: [GSSpectatorHost] with this game's numbers.
## No delay: every client already receives every player's live position, so one would hide nothing. No `class_name`; reached by preload from [DrGame], which hands it the world's two dictionaries and no reference back, so there is no cycle.

const CHANNEL := "dr.spectate"

## How far above the floor a faller's death camera hangs, looking straight down the drop.
## A fall is recorded at the kill height, where nothing is worth seeing, so the camera goes back up over the point they left.
const DROP_CAM_RISE := 6.0

## Which of the two overview cameras is the end arena's. See [DrGame._refresh_overviews].
const OVERVIEW_FIELD := 0
const OVERVIEW_SHOWDOWN := 1

## player id -> DrPlayer. The world's own dictionary, shared rather than copied, so a join is visible here the moment the world has it.
var players: Dictionary = {}

## player id -> team id. Also the world's own.
var sides: Dictionary = {}


func _init() -> void:
	chase_distance = 4.6
	chase_height = 1.2
	history_seconds = 0.0
	eye_height = DrPlayer.EYE_HEIGHT
	prefer_own_side = true
	guard_roam = true


func _channel() -> String:
	return CHANNEL


func _tune_rules(r: GSSpectatorRules) -> GSSpectatorRules:
	# Dead players stay dead until the next round, so a list including them would be bodies at the kill height.
	r.cycle_includes_dead = false
	r.delay_ticks = 0
	return r
