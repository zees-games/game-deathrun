extends GSGameRealMatch

## Deathrun's real-match capture on gs-game's shared GSGameRealMatch (docs/real-match.md there): the shipped client offline with bots, one stretch of play.
## The game has no map picker, so it plays the map it boots into.


## The start gate stands through the warmup and the countdown: the runner is penned and faces a wall, which is not play. Film once it drops.
func _ready_to_film() -> bool:
	if not super():
		return false
	var game: Object = client.get("game")
	var stage: Object = game.get("stage") if game != null else null
	return stage == null or not bool(stage.get("gate_closed"))
