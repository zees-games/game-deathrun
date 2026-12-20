extends RefCounted

## F9 spawn editing for deathrun: gs-game's [GSGameMapEditSpawns] over the two places a round puts people, the runners' start (team 1) and the activators' corridor (team 2). Each is an area, so an edit moves the area's centre and yaw and the seats keep their rows round it ([method DrCourse.spot_in]).

const GAME_ID := "deathrun"
const AREAS := ["start", "activators"]
const TEAMS := ["1", "2"]


## The model over [param game]'s current course, whatever it is when asked.
static func make_model(game: Node) -> GSGameMapEditSpawns:
	var id_fn := func() -> String: return String(game.stage.id()) if game.stage != null else ""
	var base_fn := func(_map_id: String) -> Array: return make_points(game.stage.doc) if game.stage != null else []
	return GSGameMapEditSpawns.make(GAME_ID, id_fn, base_fn)


## One point per area of [param doc]: id `runners` or `activators`.
static func make_points(doc: Variant) -> Array[Variant]:
	var out: Array[Variant] = []
	for i in AREAS.size():
		var area: Variant = (doc as Dictionary).get(AREAS[i])
		if area is Dictionary and (area as Dictionary).has("at"):
			var id := "runners" if i == 0 else "activators"
			out.append({"id": id, "pos": (area as Dictionary)["at"], "yaw": float((area as Dictionary).get("yaw", 0.0)), "team": TEAMS[i]})
	return out


## Seat [param seat] of [param of] in the course's area [param key] (`[position, yaw]`), carried to where an F9 edit put the area; the course's own with no edit.
static func make_spot(course: Node, key: String, team: String, seat: int, of: int) -> Array[Variant]:
	if course.doc.is_empty():
		return [Vector3.ZERO, 0.0]
	var area: Variant = course.doc[key]
	var own: Array[Variant] = course.spot_in(area, seat, of)
	var model: GSGameMapEditSpawns = course.spawn_model
	if model == null:
		return own
	var list: Array[Dictionary] = model.spawn_list(team, String(course.id()))
	if list.is_empty():
		return own
	var at: Vector3 = area["at"]
	var yaw := float(area["yaw"])
	var to_yaw := float(list[0].get("yaw", yaw))
	var local := Basis(Vector3.UP, yaw).inverse() * ((own[0] as Vector3) - at)
	return [Basis(Vector3.UP, to_yaw) * local + (list[0]["pos"] as Vector3), float(own[1]) - yaw + to_yaw]


## Makes the model over [param game]'s course, registers its profile set on [param wb], adds [param wb] to [param host] and attaches F9 once its api exists (with_editor).
static func wire(game: Node, wb: GSGameWorkbench, host: Node, with_editor: bool) -> void:
	var model := make_model(game)
	game.stage.spawn_model = model
	model.register(wb)
	host.add_child(wb)
	if with_editor:
		model.attach_when_ready(host, wb, func() -> Camera3D: return host.get_viewport().get_camera_3d(), func() -> Node: return game.stage)
