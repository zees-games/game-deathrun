extends RefCounted

## Everybody's movement tick in one pass: gs-sim gathers who moves, gs-player-controller's roster rows walk them, and
## gs-sim answers for the course. A script that changes a step of it is called one player at a time instead
## ([method tick] says no).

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
	game.connect(&"player_added", _on_roster_changed)
	game.connect(&"player_removed", _on_roster_changed)

	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## Somebody joined or left.
func _on_roster_changed(_player_id: StringName) -> void:
	_stale = true


## While the rows are taken the course answers for everybody at once, so no controller tells its player of a tick.
func _on_taken(taken: bool) -> void:
	_taken = taken

	for player: DrPlayer in _seated:
		if is_instance_valid(player) and player.controller != null:
			player.setup_ticks(not taken)


func _setup_seats(players: Dictionary[Variant, Variant]) -> void:
	if _taken:
		_on_taken(false)

	_stale = false
	_seated.clear()
	_ids.clear()
	_usable = _rows != null and DrPlayer.ticker != null and not DrNative.overridden(_game, "dr_game_state.gd", ["step_against_view"], "the players' walk")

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

	if _usable:
		_rows.set_rows(controllers, nodes, _ids)


## One tick for everybody, or one player at a time ([method DrGame._on_walks_asked]) when a script answers for a step.
# native-twin: GSSimDeathrunTick.step_rows
func tick(players: Dictionary[Variant, Variant], number: int, delta: float) -> void:
	if _stale or _seated.size() != players.size():
		_setup_seats(players)

	var able: bool = _usable and DrPlayer.ticker.can_step(_game, _rows)

	if able != _taken:
		_on_taken(able)

	if able:
		DrPlayer.ticker.step_rows(_game, _rows, _ids, number, delta)
	else:
		_game._on_walks_asked(delta)
