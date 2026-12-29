extends RefCounted

## Everybody's movement tick in one pass: gs-sim gathers who moves, gs-player-controller's roster rows walk them, and
## gs-sim answers for the course. A script that changes a step of it is called one player at a time instead
## ([method ready] says no).

const DrPlayer := preload("dr_player.gd")
const DrController := preload("dr_controller.gd")
const DrNative := preload("dr_native.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

const PLAYER_STEPS: PackedStringArray = ["simulate", "before_tick", "step_controller", "_tick_controller",
	"_before_tick", "_after_tick"]

var _game: Object = null
var _rows: RefCounted = null
var _seated: Array[DrPlayer] = []
var _ids: Array[StringName] = []
var _stale := true
var _usable := false
var _taken := false


func _init(game: Object) -> void:
	_game = game

	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## Somebody joined or left.
func reseat() -> void:
	_stale = true


## Whether the rows can take this tick.
func ready(players: Dictionary) -> bool:
	if _rows == null:
		return false

	if _stale or _seated.size() != players.size():
		_seat(players)

	var able := _usable and bool(_game.config.native_walk) and _set_rules()
	var stage: Object = _game.stage
	able = able and (stage == null or not is_instance_valid(stage) or not stage.asks_moves())
	_take(able)
	return able


func _set_rules() -> bool:
	var rules: GSPlayerBodyRules = _game.body_rules
	var hulls: RefCounted = _game.hull_view
	var view: GSPlayerHullView = hulls.view if hulls != null else null

	if view != null and rules.solid and rules.unlag and not view.is_server:
		return false

	_rows.set(&"rules", rules)
	_rows.set(&"view", view)
	_rows.set(&"bodies", _game.players) # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	return bool(_rows.call(&"ready")) # perf-lint: allow dynamic_call an addon script older pins lack; once a tick


## While the rows are taken the course answers for everybody at once, so no controller tells its player of a tick.
func _take(taken: bool) -> void:
	if taken == _taken:
		return

	_taken = taken

	for player: DrPlayer in _seated:
		if is_instance_valid(player) and player.controller != null:
			player.hear_ticks(not taken)


func _seat(players: Dictionary) -> void:
	_take(false)
	_stale = false
	_seated.clear()
	_ids.clear()
	_usable = not DrNative.overridden(_game, "dr_game_state.gd", ["step_against_view"], "the players' walk")

	var controllers: Array[GSFpsController] = []
	var nodes: Array[Node3D] = []

	for id: StringName in players:
		var player: DrPlayer = players[id]

		if player.controller == null or player.controller.get_script() != DrController \
				or DrNative.overridden(player, "dr_player.gd", PLAYER_STEPS, "the players' walk"):
			_usable = false
			_seated.clear()
			_ids.clear()
			# Counted as seated, or a refused roster would be looked at again every tick.
			for other: StringName in players:
				_seated.append(players[other])
			return

		_seated.append(player)
		_ids.append(id)
		controllers.append(player.controller)
		nodes.append(player)

	_rows.call(&"set_rows", controllers, nodes, _ids)


## One tick for everybody [method ready] said yes to.
func tick(tick_number: int, delta: float) -> void:
	var players: Dictionary = _game.players
	var rules: GSPlayerBodyRules = _game.body_rules
	var hulls: RefCounted = _game.hull_view
	var seen: Variant = hulls.get(&"_behaviours") if hulls != null and rules.solid and rules.unlag else null
	var stage: Object = _game.stage
	var standing := stage != null and is_instance_valid(stage)
	var ticker := DrPlayer.ticker()

	if standing:
		stage.pose_at(tick_number)

	var gathered: Array = ticker.gather(players, _ids, seen, delta) # perf-lint: allow untyped_array one answer a tick
	var on: PackedByteArray = gathered[0]
	_rows.set(&"on", on)
	_rows.set(&"scales", gathered[1])
	if seen != null:
		_rows.set(&"views", gathered[2])
	var _due: PackedInt64Array = _rows.call(&"tick", tick_number, delta) # perf-lint: allow dynamic_call an addon script older pins lack; once a tick

	if standing:
		stage.after_players(ticker, players, _ids, on, tick_number)
