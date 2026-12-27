extends GSGameCheckSuite

const DrCatalogue := preload("../game/dr_catalogue.gd")
const DrConfig := preload("../game/dr_config.gd")
const DrCourse := preload("../game/dr_course.gd")
const DrGame := preload("../game/dr_game.gd")
const DrPlayer := preload("../game/dr_player.gd")

## What a course does to a player (traps, kill boxes, wind, carriers, pads, finish, route) is asked of gs-sim's
## `GSSimTraps` and `GSSimZones` when the library is there, and must be the script's own answer: seeded points on every
## course with random presses, a script that overrides a hook, and rounds of stand-ins, all with `course_verify` on.

# With no library the native half is skipped; GS_SIM_REQUIRE_NATIVE=1 (CI) fails instead.

const SECTIONS := 5
const CHECKS := 15
const TICK_RATE := 64
const SEED := 9127
const BODIES := 24
const BATCHES := 12
const LIVE_COURSE := &"dr_temple"
const LIVE_TICKS := 1920

var _entered := 0
var _finished := 0
var _world: DrGame = null
var _presses := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("Deathrun native course")
	print("")
	_entered += 1
	print("the library has the tables")
	var loaded := GSSim.has(&"traps") and GSSim.has(&"zones")

	if not loaded:
		print("  gs-sim's traps module is not loaded: the native half is skipped")
		_check(OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_finished += 1
		_report_sections(_entered, _finished, 1, 1)
		return

	_check(DrCourse.native_course, "the tables are used without the game turning them on")
	_finished += 1

	var catalogue := DrCatalogue.new()
	var _loaded := catalogue.load_from("courses")
	DrCourse.course_verify = true

	_entered += 1
	await _courses_section(catalogue)
	_finished += 1

	_entered += 1
	print("a developer's script that changes a hook")
	_override_section(catalogue.courses[LIVE_COURSE])
	_finished += 1

	_entered += 1
	for bots: int in [2, 16]:
		await _live_section(catalogue.courses[LIVE_COURSE], bots)
	_finished += 1

	_entered += 1
	await _walks_section(catalogue)
	_finished += 1

	DrCourse.course_verify = false
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


func _courses_section(catalogue: DrCatalogue) -> void:
	print("seeded points on all %d courses, native against script" % catalogue.courses.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var hits := {"trap": 0, "kill box": 0, "reach": 0, "finish": 0, "wind": 0, "pad": 0, "carry": 0, "route": 0}
	DrCourse.course_checked = 0
	DrCourse.course_differ = 0

	for id: StringName in catalogue.courses:
		var before := DrCourse.course_differ
		_ask_course(await _fresh(catalogue.courses[id]), rng, hits)
		if DrCourse.course_differ > before:
			print("  %s: %d answers differ" % [id, DrCourse.course_differ - before])

	print("  checked %d, differ %d, hits %s" % [DrCourse.course_checked, DrCourse.course_differ, hits])
	_check(catalogue.courses.size() > 0, "there are courses")
	_check(DrCourse.course_checked > 0 and DrCourse.course_differ == 0, "every answer is the script's",
		"%d of %d differ" % [DrCourse.course_differ, DrCourse.course_checked])

	var missed: Array = hits.keys().filter(func(kind: String) -> bool: return hits[kind] == 0)
	_check(missed.is_empty(), "every kind of answer came up", "never: %s" % [missed])


func _ask_course(game: DrGame, rng: RandomNumberGenerator, hits: Dictionary) -> void:
	var stage := game.stage
	var spots := _spots(stage)

	for _batch in range(BATCHES):
		var tick := rng.randi_range(0, 60000)
		for trap in range(stage.trap_count()):
			stage.set_fired(trap, -1 if rng.randf() < 0.2 else tick - rng.randi_range(0, 400))

		var feet := PackedVector3Array()
		var crouched := PackedByteArray()
		for _body in range(BODIES):
			var spot := spots[rng.randi_range(0, spots.size() - 1)]
			var reach := spot.size * 0.6 + Vector3.ONE
			feet.append(spot.get_center() + Vector3(rng.randf_range(-reach.x, reach.x), rng.randf_range(-reach.y, reach.y),
				rng.randf_range(-reach.z, reach.z)))
			crouched.append(rng.randi_range(0, 1))

		stage.ask_watch(feet, crouched, tick)
		for seat in range(BODIES):
			_ask_body(stage, seat, feet[seat], crouched[seat] == 1, tick, hits)

		for ground: int in stage._by_collider:
			hits["carry"] += int(stage.carried(ground, feet[0], tick) != Vector3.ZERO)

	for trap in range(stage.trap_count()):
		hits["route"] += int(stage.zone_progress(trap) >= 0)


func _ask_body(stage: DrCourse, seat: int, feet: Vector3, crouched: bool, tick: int, hits: Dictionary) -> void:
	var lethal := stage.lethal_to(seat, feet, crouched, tick)
	hits["trap"] += int(lethal >= 0)
	hits["kill box"] += int(lethal == DrCourse.KILLED_BY_COURSE)
	hits["reach"] += int(stage.reach_of(seat, feet, tick) >= 0)
	hits["finish"] += int(stage.finishes(seat, feet, tick))
	hits["wind"] += int(stage.wind_at(feet, crouched, tick) != Vector3.ZERO)
	hits["pad"] += int(not stage.sends(feet, seat % 2 == 0).is_empty())
	hits["route"] += int(stage.along_route(feet) >= 0)


## The boxes worth standing around on a course: its traps' zones, its finish, and its kill boxes and pads.
func _spots(stage: DrCourse) -> Array[AABB]:
	var finish: Dictionary = stage.doc["finish"]
	var spots: Array[AABB] = [AABB((finish["at"] as Vector3) - (finish["size"] as Vector3) * 0.5, finish["size"])]

	for trap in range(stage.trap_count()):
		spots.append(stage.trap_zone(trap))

	for piece: Dictionary in stage.pieces:
		if str(piece["kind"]) in ["kill", "teleport"]:
			var size: Vector3 = piece["spec"]["size"]
			spots.append(AABB((piece["spec"]["at"] as Vector3) - size * 0.5, size))

	return spots


## A script over dr_course.gd that changes one hook: that table is off, its own method answers, the others stay.
func _override_section(doc: Dictionary) -> void:
	var script := GDScript.new()
	script.source_code = "extends \"%s\"\n\nfunc lethal_at(_feet: Vector3, _crouched: bool, _tick: int) -> int:\n\treturn 77\n" \
		% (DrCourse as Script).resource_path
	_check(script.reload() == OK, "the script parses")
	var course: DrCourse = script.new()
	add_child(course)
	var _built: Variant = course.build(doc)
	course.ask_watch(PackedVector3Array([Vector3.ZERO]), PackedByteArray([0]), 5)
	_check(course.lethal_to(0, Vector3.ZERO, false, 5) == 77, "its answer is the one used")
	_check(course._trap_table == null, "the trap table is off")
	_check(course._zone_table != null and course._route_table != null, "the zone and route tables stay on")
	remove_child(course)
	course.free()


## Rounds of [param bots] stand-ins with every native answer asked of the script too, and gs-sim's count of its calls.
func _live_section(doc: Dictionary, bots: int) -> void:
	var game := await _fresh(doc)
	_presses = 0
	game.trap_fired.connect(func(_index: int, _tick: int, _by: StringName) -> void: _presses += 1)

	for index in range(bots):
		game.add_player(StringName("b%d" % index), "Bot %d" % index).is_bot = true

	game.start()
	DrCourse.course_checked = 0
	DrCourse.course_differ = 0
	var _dropped := _count_calls(true)

	for tick in range(LIVE_TICKS):
		game.simulate(1.0 / float(TICK_RATE))
		if tick % 32 == 0:
			await get_tree().physics_frame

	var calls := _count_calls(false)
	var watched := 0
	for call: Variant in calls:
		if str(call) == "GSSimTraps.watch":
			watched = int(calls[call])

	print("  %d stand-ins on %s: gs-sim calls in %d ticks %s; %d answers checked, %d differ; %d rounds, %d presses" % [
		bots, doc["id"], LIVE_TICKS, calls, DrCourse.course_checked, DrCourse.course_differ, game.round_number, _presses])
	_check(watched > LIVE_TICKS / 2, "%d stand-ins: most ticks asked gs-sim" % bots, "%d of %d" % [watched, LIVE_TICKS])
	_check(_presses > 0, "%d stand-ins: a trap was pressed" % bots)
	_check(DrCourse.course_checked > 0 and DrCourse.course_differ == 0, "%d stand-ins: every answer is the script's" % bots,
		"%d of %d differ" % [DrCourse.course_differ, DrCourse.course_checked])


## A stand-in activator's arrival at every trap's button, `GSSimDeathrunWalk`'s against the script's.
func _walks_section(catalogue: DrCatalogue) -> void:
	print("activators' walks on all courses, native against script")

	if not GSSim.has(&"deathrun_walk"):
		print("  these natives have no GSSimDeathrunWalk (LEVEL 144): the script walks")
		_check(true, "the script walks without it")
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var asked := 0
	var differ := 0

	for id: StringName in catalogue.courses:
		var game := await _fresh(catalogue.courses[id])
		var player: DrPlayer = game.add_player(&"walker", "Walker")
		var spots := _spots(game.stage)
		var table := game._bot_native()
		var traps := PackedInt32Array(range(game.stage.trap_count()))
		var points := game.stage.walkway()

		for _batch in range(BATCHES):
			var spot := spots[rng.randi_range(0, spots.size() - 1)]
			var at := spot.get_center()

			if not points.is_empty() and rng.randf() < 0.7:
				at = points[rng.randi_range(0, points.size() - 1)]["at"]

			player.controller.state.position = at + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))
			game._bot_walk[player.player_id] = rng.randi_range(-1, points.size() - 1)
			table.native_bots = true
			var native := game._bot_arrivals(player, traps)
			table.native_bots = false
			var script := game._bot_arrivals(player, traps)
			table.native_bots = true

			for i in range(traps.size()):
				asked += 1
				differ += int(absf(native[i] - script[i]) > 0.001)

	_check(asked > 0 and differ == 0, "every walk is the script's", "%d of %d differ" % [differ, asked])


## Starts or stops gs-sim's count of its own calls, and hands back what it counted since the last time.
func _count_calls(on: bool) -> Dictionary:
	if not ClassDB.class_exists(&"GSSimCalls"):
		return {}
	ClassDB.class_call_static(&"GSSimCalls", &"set_enabled", on)
	return ClassDB.class_call_static(&"GSSimCalls", &"take")


func _fresh(doc: Dictionary) -> DrGame:
	if _world != null:
		remove_child(_world)
		_world.free()
		await get_tree().process_frame

	var config := DrConfig.new()
	config.warmup_seconds = 0.0
	config.intermission_seconds = 0.0
	config.minimum_players = 0
	config.keep_progress = false
	config.course_ids = PackedStringArray([str(doc["id"])])
	_world = DrGame.new()
	_world.name = "World"
	_world.config = config
	_world.tick_rate = TICK_RATE
	_world.register_service = false
	add_child(_world)
	_world.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	return _world
