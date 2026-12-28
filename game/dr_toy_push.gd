extends RefCounted
## An override's way to push the toys. The stock push is gs-sim's ([code]DrWatch.push_toys[/code]); a game that wants its own
## assigns [code]_toy_push[/code] a script extending this one.

const DrPlayer := preload("dr_player.gd")

var _feet := PackedVector3Array()
var _velocities := PackedVector3Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()


## One player's row for this tick; nobody dead or watching pushes a toy.
func add(player: DrPlayer) -> void:
	if not player.is_alive() or player.watching:
		return
	var state := player.controller.state
	var tunables := player.controller.tunables
	var _f := _feet.push_back(state.position)
	var _v := _velocities.push_back(state.velocity)
	var _r := _radii.push_back(tunables.radius if tunables != null else 0.35)
	var _h := _heights.push_back(lerpf(tunables.stand_height, tunables.crouch_height, state.crouch_fraction) if tunables != null else 1.8)


## Everybody added since the last push, against [param box]. Server side.
func push(box: GSPropBodyBox) -> void:
	var _pushed: int = box.call(&"push_all", _feet, _velocities, _radii, _heights) # perf-lint: allow dynamic_call one a tick
	_feet.clear()
	_velocities.clear()
	_radii.clear()
	_heights.clear()
