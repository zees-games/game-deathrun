extends "dr_net_state.gd"

## Joins an [DrGame] to a [GSNetManager]. The netcode seam, and the only file in this
## project that names both.
##
## [codeblock]
## # server
## bridge.attach(game, net)          # gs-game's GSGameNetcode does this
## bridge.open_link(server)          # and this
## bridge.add_player(peer_id, userid, "Ada")
## bridge.server_tick(tick)          # instead of the game's own loop
##
## # client
## bridge.attach(game, net)
## bridge.open_link(client_link)
## bridge.ask_ready()
## bridge.client_tick(tick, command, slot)
## [/codeblock]
##
## [b]What crosses.[/b] A player's own movement is predicted, like every first-person game in
## this family. The course arrives ONCE, as a document in `STAGE`, and after that the only
## thing about it that is ever sent is a press: `TRAP`, a trap and the tick it went on. Every
## part of every trap is a function of that tick and the current one (see [DrCourse]), so a
## client predicting tick N poses the course at tick N itself and gets the server's answer
## without being told it.
##
## [b]The ordering is the other half of the file.[/b] gs-net drives simulation per entity;
## this game's tick is a whole-world property — the course is posed, every player moves, then
## the buttons, the traps and the finish are decided. [method ensure_game_ticked] reconciles the
## two: the first behaviour through on a tick runs the whole world and the rest find it done.


# --- Wiring ----------------------------------------------------------------

func _exit_tree() -> void:
	# The link and the runtime hold each other through broadcast.
	if profile_link != null:
		profile_link.release()
		profile_link = null


## [param p_game] and [param p_net], in the shape [GSGameNetcode] calls it.
func attach(p_game: Object, p_net: GSNetManager) -> GSResult:
	var world := p_game as DrGame

	if world == null or p_net == null:
		return GSResult.fail(GSError.CODE_INVALID, "A bridge needs a world and a manager.")

	if world.authoritative != p_net.is_server:
		return GSResult.fail(
			GSError.CODE_STATE,
			"The world and the manager disagree about who is authoritative.",
			"world=%s net.is_server=%s" % [world.authoritative, p_net.is_server]
		)

	game = world
	weapon_net.attach(self)
	net = p_net

	_entities = Node.new()
	_entities.name = "Entities"
	add_child(_entities)

	net.send_fn = _send
	profile_link = GSNetProfileLink.attach(net, world.ensure_runtime())

	var event := net.messages.register(
		DrEvent.NAME, DrEvent,
		GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.TO_CLIENT
	)

	if not event.ok:
		return event

	var request := net.messages.register(
		DrRequest.NAME, DrRequest,
		GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.TO_SERVER
	)

	if not request.ok:
		return request

	net.messages.on(DrEvent.NAME, _on_event)
	net.messages.on(DrRequest.NAME, _on_request)

	# Both ends. The server's tick is `server_tick` and the client's is `client_tick`, which
	# simulates what it predicts and leaves the rest to interpolation. A world still running
	# its own `_physics_process` would move every player twice.
	game.external_tick = true

	# Where the other hulls stood on a mover's screen (mp_solidplayers_unlag): the game and the predicted step both ask it.
	game.hull_view = DrHullView.new(game, net, _behaviours)

	# The course's toys: the server's leave the registry before their nodes go and the new ones
	# are named after STAGE; a client's mirrors stay registered and are handed this end's toys
	# when its course is built.
	if net.is_server:
		game.world_clearing.connect(clear_toys)
	else:
		game.world_clearing.connect(_unpair_toys)
		game.world_rebuilt.connect(_pair_pending_toys)

	if net.is_server:
		_wire_server_events()

	return GSResult.success(true)


## The server-only half of [method attach]: the world's signals become events and notices.
func _wire_server_events() -> void:
	game.player_added.connect(_on_player_added)
	game.player_removed.connect(_on_player_removed)
	game.world_rebuilt.connect(_on_world_rebuilt)
	game.round_began.connect(Callable(_dr_net, "began").bind(self))
	game.round_over.connect(Callable(_dr_net, "over").bind(self))
	game.phase_changed.connect(Callable(_dr_net, "phase").bind(self))
	game.player_died.connect(Callable(_dr_net, "died").bind(self))
	game.side_changed.connect(Callable(_dr_net, "side").bind(self))
	game.player_finished.connect(Callable(_dr_net, "finished").bind(self))
	game.trap_fired.connect(Callable(_dr_net, "trap").bind(self))
	game.player_armed.connect(Callable(_dr_net, "armed").bind(self))
	game.hit_landed.connect(Callable(_dr_net, "hit").bind(self))
	game.button_refused.connect(Callable(_dr_net, "refused").bind(self))
	if game.spectate != null:
		game.spectate.view_changed.connect(Callable(_dr_net, "spectate").bind(self))

	DrHullView.wire_combat(game, net)
	weapon_net.watch(game.weapon_layer)


## Opens the link under [param parent], whose NAME is half the RPC routing.
##
## A [GSServer] on one end and a [GSClientLink] on the other, both called `Server`, with
## this node under each: Godot routes an RPC by the receiver's node path, so a link opened
## anywhere else is addressed by a path the other end does not have and every message lands
## nowhere, with no error on either side.
func open_link(parent: Node) -> void:
	if parent == null or link != null:
		return

	link = DrNetLink.attached_to(parent, self, net != null and net.is_server)
	# Not parent.add_child: the link sits under the server (RPCs route by path) but must die
	# with this bridge. A bare add_child left a second link after a module reload and Godot
	# renamed the live one `@Node@n`, so RPCs to clients were lost. GSGameLink frees it with
	# the bridge without remove_child, which errors on a busy parent.
	GSGameLink.attach(link, parent, self, DrNetLink.NODE_NAME)


# --- Identity --------------------------------------------------------------

static func player_key(session_id: int) -> StringName:
	return StringName("u%d" % session_id)


static func session_of(id: StringName) -> int:
	return String(id).trim_prefix("u").to_int()


# --- Server: players -------------------------------------------------------


# --- Server: the world -----------------------------------------------------


# --- Both ends: the course's toys ---------------------------------------------------

## The course's toys on the wire, one behaviour per toy in toy order, and the TOYS event that names
## their net ids (kept for a joiner).
var _toy_nets: Array[Variant] = []

## The server's: the toys [method DrToyNet.mirror] reads into their nets in one call a tick.
var _toy_pull: Array[Variant] = []
var _toys_body: PackedByteArray = PackedByteArray()

## Client: which map the last TOYS was for. Its mirrors are registered at once and handed their
## toys when this end's toys for that course exist ([method _pair_pending_toys]).
var _toys_map: StringName = &""

## Client: where the mirrors live, which is not under the toys: a client registers them the
## moment TOYS arrives, before its own map may be built, and keeps them through a map change.
var _toy_holder: Node3D = null


# --- Reporting -------------------------------------------------------------

func describe() -> Dictionary:
	var out := {
		"server": net != null and net.is_server,
		"players": _behaviours.size(),
		"ready_peers": _ready_peers.size(),
		"tick": _tick,
	}

	if not (net != null and net.is_server):
		out["local_player"] = local_player_id

	if link != null:
		out["link"] = link.describe()

	return out


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray([
		"bridge     %s" % ("server" if net != null and net.is_server else "client"),
		"players    %d" % _behaviours.size(),
		"peers      %d ready" % _ready_peers.size(),
		"tick       %d" % _tick,
	])

	if link != null:
		lines.append_array(link.describe_lines())

	return lines
