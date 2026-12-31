extends GSSimDeathrunHullView

## Where every other player stood on a mover's screen, for `mp_solidplayers_unlag`: this game's wiring of gs-player-controller's [GSPlayerHullView] (the ring, the resolve rule and the client's fill live there; docs/collision.md "Sharing the view").
## A command names how far behind its tick the sender drew the others and the snapshot pair it drew between ([DrNetCommand.view_lag_q], `view_back`, `view_span`, kept per player as `DrPlayerNet.last_view_*`). The server answers from its per-tick ring of feet, the client from the interpolator's samples of the same two ticks, so the hull a bump meets is the same one on both.
## The bodies it moves are `DrGame.players` (each has its `SolidHull` from `GSPlayerBodyRules.apply_hull`). A stand-in or a player with no command sends no view and its step runs against the present.

const DrNetCommand := preload("dr_net_command.gd")
const DrPlayer := preload("../dr_player.gd")
const DrPlayerNet := preload("dr_player_net.gd")

## The shared view: `counts`, `capacity` and `rewind` are read off it.
var view := GSPlayerHullView.new()

var _game: Object = null
var _net: GSNetManager = null
## The bridge's behaviours by session id, shared by reference.
var _behaviours: Dictionary = {}
var _wire_var: GSNetVar = null


func _init(game: Object, net: GSNetManager, behaviours: Dictionary) -> void:
	_game = game
	_net = net
	_behaviours = behaviours
	view.is_server = net.is_server
	view.native_view()
	view.snap_fn = _snap
	view.view_fn = _view_of
	view.client_fn = _drawn_feet


## Hands gs-combat the two callables that make shot lag compensation real (the sibling of the hull rewind below: that one moves hulls for a mover, this one moves entities for a shot).
## Without them gs-combat resolves every shot against the present while the flag still reads on. The shooter is
## not excluded on purpose (`resolve_shot` fixes the origin first). Why: docs/comment-notes.md.
static func wire_combat(game: Object, net: GSNetManager) -> void:
	if game.combat == null or net == null:
		return

	if game.combat.config != null:
		game.combat.config.lag_compensation = true

	game.combat.rewind_fn = func(target_tick: float) -> void:
		var _rewound := net.history.rewind(
			net.registry.all(), int(target_tick), net.clock.tick
		)

	game.combat.restore_fn = func() -> int:
		return net.history.restore()

	GSLog.debug("dr.net", "lag compensation is wired to the netcode's history", {
		"max_rewind_ms": game.combat.config.max_rewind_ms if game.combat.config != null else 0.0,
	})
