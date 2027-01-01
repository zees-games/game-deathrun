extends Node

const DrWeaponIcons := preload("dr_weapon_icons.gd")

## The client's killcam: frames go into [GSKillcamBuffer], decisive moments are noted, and a round ending on one is replayed by [GSKillcam]. Length is `mp_killcam_time`; 0 skips to [signal over].


const CHANNEL := "deathrun.killcam"

## Skip keys: jump, the use key and Escape.
const SKIP_ACTIONS: PackedStringArray = ["gs_fps_jump", "ui_cancel"]

## The killcam is over (or never began); the end-of-round flow goes on from here.
signal over(skipped: bool)

## The `DrClient` this belongs to. gs-sim reads its players, its own player, its netcode and `_killcam_camera` from it
## each drawn frame (`deathrun_port/replay.rs`), records them and poses a replayed frame.
var client: Object = null

## `func(key: StringName) -> DrPlayer` or null.
var player_for_fn: Callable = Callable()

## `func(p: DrPlayer) -> Color`: the colour of the player's side.
var colour_fn: Callable = func(_p: Node) -> Color: return Color.WHITE  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

## Weapon id -> Texture2D or null: the picture beside the weapon's name in the banner.
var weapon_icon_fn: Callable = func(id: String) -> Texture2D: return DrWeaponIcons.shared.menu_texture(StringName(id))

## The killcam's length in seconds; 0 disables.
var seconds_fn: Callable = func() -> float: return 7.0

## Nodes hidden while the replay runs (the HUD): anything with `visible`.
var hide_while_playing: Array = []

## (view: Dictionary) -> void, each frame of the replay with {camera, aux, fov, behind} and once with {} at its end:
## redraws the killer's screen.
var present_fn: Callable = Callable()

var buffer := GSKillcamBuffer.new()
var killcam: GSKillcam = null
var camera: Camera3D = null

## Layers the camera boom stops against (the course's).
var world_mask: int = 1

var _previous_camera: Camera3D = null
var _framing: GSKillcamFraming = null
var _base_fov: float = 75.0
var _touched: Dictionary = {}
var _hidden: Dictionary = {}
var _replay: Object = GSNativeHooks.make(&"GSSimRoundReplay", "the round's killcam")
var _draw: Object = GSNativeHooks.make(&"GSSimDeathrunDraw", "the round's killcam is not drawn")


func _ready() -> void:
	killcam = GSKillcam.new()
	killcam.name = "Killcam"
	killcam.skip_actions = SKIP_ACTIONS
	killcam.icon_provider = func(id: String) -> Texture2D:
		return weapon_icon_fn.call(id) if weapon_icon_fn.is_valid() else null
	add_child(killcam)
	killcam.started.connect(_on_started)
	if _draw != null:
		killcam.frame_drawn.connect(Callable(_draw, &"apply_replay").bind(self))
	killcam.finished.connect(_on_finished)
	camera = Camera3D.new()
	camera.name = "KillcamCamera"
	add_child(camera)


func is_playing() -> bool:
	return killcam != null and killcam.is_active()


## A moment worth replaying: [param subject] is whose eyes the replay is behind, [param what]
## the banner's words ("reached the end", "caught by a trap"), [param victim] the one a shot
## put down or "".
func note_moment(subject: StringName, what: String, victim: String = "", weapon_id: StringName = &"") -> void:
	buffer.note_event(Time.get_ticks_usec() / 1000000.0, &"moment", {"subject": String(subject), "what": what, "victim": victim, "weapon_id": String(weapon_id)})


## The round ended: replay its last moment if there is one to show. False means [signal over]
## has already been emitted and nothing will play.
func round_ended() -> bool:
	if killcam == null or is_playing():
		return is_playing()
	killcam.max_seconds = maxf(float(seconds_fn.call()), 0.0)
	var moment := buffer.last_event(&"moment")
	var subject: Node = _player(StringName(String(moment["data"].get("subject", "")))) if not moment.is_empty() else null
	if not killcam.enabled() or subject == null:
		over.emit(false)
		return false
	var played := killcam.play(buffer, moment, {
		"title": "THE LAST MOMENT",
		"killer": String(subject.get(&"display_name")),
		"victim": String(moment["data"].get("victim", "")),
		"weapon": String(moment["data"].get("what", "")),
		"weapon_id": String(moment["data"].get("weapon_id", "")),
		"hint": "Jump to skip",
	})
	if not played.ok:
		GSLog.debug(CHANNEL, "no killcam", {"why": played.error.message})
		over.emit(false)
		return false
	return true


func skip() -> void:
	if killcam != null:
		killcam.skip()


func _player(key: StringName) -> Node:
	if key == &"" or not player_for_fn.is_valid():
		return null
	var p: Variant = player_for_fn.call(key)
	return p as Node if p is Node and is_instance_valid(p) else null


func _on_started(_kill: Dictionary) -> void:
	_previous_camera = get_viewport().get_camera_3d() if is_inside_tree() else null
	if _previous_camera != null and _previous_camera != camera:
		camera.fov = _previous_camera.fov
		camera.cull_mask = _previous_camera.cull_mask
	_base_fov = camera.fov
	if _framing == null:
		_framing = GSKillcamFraming.new(camera.get_world_3d() if is_inside_tree() else null, world_mask)
	_framing.reset()
	camera.make_current()
	for n: Variant in hide_while_playing:
		if n is Object and is_instance_valid(n) and (n as Object).get(&"visible") != null:
			_hidden[n] = bool((n as Object).get(&"visible"))
			(n as Object).set(&"visible", false)
	GSLog.info(CHANNEL, "round killcam", killcam.describe())


# A replayed player without a figure yet: built once, the way a normal frame would. The replayed pose goes over it.
func _build_body(p: Node, feet: Vector3) -> void:
	var _built: Variant = p.call(&"present_body", false, feet, colour_fn.call(p))


func _on_finished(skipped: bool) -> void:
	if present_fn.is_valid():
		present_fn.call({})
	for p: Variant in _touched:
		if is_instance_valid(p):
			var figure: Node3D = (p as Node).get(&"figure")
			if figure != null:
				figure.transform = _touched[p][0]
				figure.visible = _touched[p][1]
	_touched.clear()
	for n: Variant in _hidden:
		if is_instance_valid(n):
			(n as Object).set(&"visible", _hidden[n])
	_hidden.clear()
	if _previous_camera != null and is_instance_valid(_previous_camera):
		_previous_camera.make_current()
	_previous_camera = null
	over.emit(skipped)


func describe_lines() -> PackedStringArray:
	var out := buffer.describe_lines()
	if killcam != null:
		out.append_array(killcam.describe_lines())
	return out
