extends "dr_module_base.gd"
## The module's course vote and the cvar helpers it shares with the rest of the module. No
## `class_name`: a module in a pack cannot have one; [code]dr_module.gd[/code] extends this.

## The drawn ballot's notice topic. The client shell draws one menu per topic.
const COURSE_BALLOT_TOPIC := &"map_ballot"
const DrSimHost := preload("dr_sim_host.gd")


## A number as an operator would type it: `34`, not `34.000000`.
static func _number(value: float) -> String:
	# Not `%g`, which GDScript's format strings lack: it parses, then fails at runtime inside
	# `_game_load`, which unwinds the whole module (buses-from-hell's netcode came up, then the
	# game would not load).
	return "%d" % int(round(value)) if is_equal_approx(value, round(value)) else "%.3f" % value


## One cvar, its default the value the world was built with, not a literal: a second copy would
## undo `defaults < JSON < environment < argv` (`DR_ROUND_SECONDS=240` reported as 300, then reset).
## [param at_least] refuses a lower value or a non-number with the reason; it never clamps.
# hot-script: rules runs when a vote is started or cast. Per-tick work here: WRITE IT IN RUST.
func _tunable(
	cvar_name: String, current: float, description: String, apply: Callable, at_least: float = NAN,
	at_most: float = NAN
) -> void:
	var cvar := add_cvar(cvar_name, _number(current), description)

	if cvar == null:
		return

	if not is_nan(at_least):
		var _v := cvar.with_validator(_between.bind(cvar_name, at_least, INF if is_nan(at_most) else at_most))
	elif not is_nan(at_most):
		var _v := cvar.with_validator(_between.bind(cvar_name, -INF, at_most))

	# The handler must not capture `cvar`: it would be a reference cycle the engine never frees.
	cvar.changed.connect(func(_old: String, new_value: String) -> void:
		apply.call(new_value.to_float())
		log_info("a tunable changed", {"cvar": cvar_name, "now": new_value})
	)


## Refuses (with the reason) a value outside [param least]..[param most]; either may be infinite. Never clamps.
static func _between(value: String, cvar_name: String, least: float, most: float) -> GSResult:
	if not value.is_valid_float() or value.to_float() < least or value.to_float() > most:
		var want := "a number of %s or more" % _number(least) if is_inf(most) \
			else "a number from %s to %s" % [_number(least), _number(most)]
		return GSResult.fail(GSError.CODE_INVALID, "%s is %s; it takes %s." % [cvar_name, value, want])
	return GSResult.success(value)


## The players' vote for the next course, over gs-vote (`!vote`, `!rtv`, `!nominate`): opened
## [member DrVote.open_after_sec] into every course and applied when the round ends, because a
## round here is a course; see [code]game/dr_vote.gd[/code].
func _build_vote(world: DrGame) -> void:
	# A server owner turns it off or reshapes it in `user://cfg/deathrun_vote.json` or `game.yml`'s
	# `metadata: course_vote:`, keyed as gs-vote's [GSVoteRules]. One that cannot be built is a
	# WARN and the rotation alone, never a server that will not start.
	if world.catalogue == null:
		return

	vote = DrVote.new()
	vote.name = "CourseVote"
	vote.commands_spec_fn = world.rotation_commands
	vote.in_rotation_fn = func(id: StringName) -> bool: return world.catalogue.in_rotation(id)
	vote.maps_fn = func() -> Array:  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		var out: Array = []

		# The game's own courses only: the Workshop's come from the source's own follow, which
		# reads the index on every ballot and so shows none of them online.
		for id in world.catalogue.rotating(world.config.course_ids):
			if not world.catalogue.is_workshop(id):
				out.append([id, str((world.catalogue.courses.get(id, {}) as Dictionary).get("name", id))])

		return out
	vote.apply_fn = func(id: StringName) -> GSResult:
		world.next_course_id = id
		return GSResult.success(id)
	# People only: a stand-in is not a voter, and a ballot it could swing is not the players'.
	vote.voters_fn = GSSimStatic.of(&"GSSimVoteTick", &"humans_of").bind(world.get_instance_id())
	_wire_vote_server()

	# Whether a round is live, for `time_up: finish_round`: warmup and the gap between rounds
	# have nothing to play out, so a limit that runs out there changes at once. No match is
	# "cannot tell", which holds as before.
	vote.round_in_progress_fn = GSSimStatic.of(&"GSSimVoteTick", &"round_live").bind(world.get_instance_id())

	add_child(vote)
	var ready := vote.setup()

	if not ready.ok:
		GSLog.result(CHANNEL, "the course vote; the rotation alone chooses", ready)
		vote.queue_free()
		vote = null
		return

	var commanded := vote.install_commands(self)
	GSLog.result(CHANNEL, "the course vote's commands", commanded)

	_wire_vote_world(world)


## The vote's hooks into the server: announcing, admins, the drawn ballot and who a voter is.
func _wire_vote_server() -> void:
	vote.announce_fn = func(line: String) -> void:
		var chat: Object = services.get("chat") if services != null else null

		if chat != null:
			var _said: Variant = chat.call("announce", line, DrServices.CH_ALL)
		elif server != null:
			server.broadcast_message(line)
	vote.is_admin_fn = func(voter: StringName) -> bool:  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		var session: GSClientSession = server.session_by_userid(String(voter).to_int()) if server != null else null
		return session != null and session.has_permission(GSAdminFlags.CHANGEMAP)
	vote.ballot_fn = func(state: Dictionary) -> void:
		if server == null:
			return

		for session in server.playing_sessions():
			var data := state.duplicate()
			data["you"] = str(session.userid)
			server.send_notice(session, GSNotice.make(
				&"", "", float(state.get("seconds", -1.0)), COURSE_BALLOT_TOPIC, data
			))
	vote.people_fn = func(voter: StringName) -> Dictionary:  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		var session: GSClientSession = server.session_by_userid(String(voter).to_int()) if server != null else null

		if session == null:
			return {}

		var avatar: Variant = session.identity.get("avatar_url") if session.identity != null else ""
		return {"name": session.display_name, "avatar": avatar if avatar is String else ""}


## The vote's hooks into the world: the map menu, its cvar, and the plays, rounds and leavers it counts.
func _wire_vote_world(world: DrGame) -> void:
	# The map menu (M), gs-vote's: a player holding the owner's `sv_map_menu_flag` changes the
	# course now, not next round, and sees the same rows a solo player does. Read by name,
	# because a server on a gs-vote older than the menu has no `map_menu` and runs without it.
	var menu_half: Variant = vote.commands.get(&"map_menu") if vote.commands != null else null
	if menu_half is Object:
		(menu_half as Object).set(&"change_fn", world.change_course_now)
		(menu_half as Object).set(&"rows_fn", func(_rows: Array) -> Array: return world.course_rows())

	_tunable("dr_vote_after", vote.open_after_sec,
		"Seconds into a course before the vote for the next one opens",
		func(value: float) -> void:
			if vote != null:
				vote.open_after_sec = maxf(value, 0.0))

	# No note_map for the course already built: start() builds it again, which is a
	# world_rebuilt, and two begin()s for one play is one play counted twice in the cooldowns.
	world.world_rebuilt.connect(func() -> void:
		if vote != null and world.stage != null:
			vote.note_map(world.stage.id())
	)
	world.match_node.round_ended.connect(func(_number: int, _winner: int, _outcome: int) -> void:
		if vote != null:
			vote.note_round_end()
	)

	if server != null:
		server.client_disconnected.connect(func(session: GSClientSession, _reason: String) -> void:
			if vote != null:
				vote.forget_voter(StringName(str(session.userid)))
		)
