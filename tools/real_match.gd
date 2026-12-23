extends GSGameRealMatch

## Deathrun's real-match capture on gs-game's shared GSGameRealMatch (docs/real-match.md there): the shipped client offline with bots, one stretch of play.
## It boots into a course of its own choosing; --maps changes to another through the server's own course change.


## The start gate stands through the warmup and the countdown: the runner is penned and faces a wall, which is not play. Film once it drops.
func _ready_to_film() -> bool:
	if not super():
		return false
	var game: Object = client.get("game")
	var stage: Object = game.get("stage") if game != null else null
	return stage == null or not bool(stage.get("gate_closed"))


func _change_map(map_id: String, mode: String) -> GSResult:
	if map_id == "boot":
		return await super._change_map(map_id, mode)
	return (client.get("game") as Object).call("change_course_now", StringName(map_id))
