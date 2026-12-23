extends GSGameCheckSuite

const DrConfig := preload("../game/dr_config.gd")
const DrGame := preload("../game/dr_game.gd")
const DrAvatars := preload("../game/dr_avatars.gd")

## Store items on a drawn player. Run: [code]./game.sh --no-parse test headless_avatars[/code].

const SECTIONS := 1
const CHECKS := 6

var _entered := 0
var _finished := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("deathrun avatars")
	await _store_items()
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


## What a member bought on the site reaches the drawn player: an emote, a wearable (again after the person is
## rebuilt) and every site skin.
func _store_items() -> void:
	_entered += 1
	print("store items")
	var config := DrConfig.new()
	config.warmup_seconds = 0.0
	config.minimum_players = 0
	config.course_ids = PackedStringArray(["dr_practice"])
	var game := DrGame.new()
	game.name = "Game"
	game.config = config
	game.tick_rate = 30
	game.authoritative = true
	game.register_service = false
	add_child(game)
	game.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var who := game.add_player(&"u900", "Buyer")
	who.present_body(false, Vector3.ZERO, Color.BLUE)
	var client: Node = (load("res://game/dr_client.gd") as GDScript).new()
	client.set("game", game)
	client.set("player", who)
	var actions := GSGameAvatarActionClient.new()
	add_child(actions)
	actions.figure_fn = Callable(client, "_avatar_figure")
	var person := who.figure.person
	actions._play(0, "thumbs_up", false, 0.0)
	_check(person != null and person.action == &"thumbs_up", "a bought emote plays on the drawn person", str(person.action))

	var wearer := GSAvatarWearables.new()
	wearer.scene_fn = func(_row: Dictionary) -> GSResult: return GSResult.success(Node3D.new())
	actions._wearers[0] = wearer
	actions.worn[0] = PackedStringArray(["w1"])
	var hat := _kept_hat()
	actions.wearable_row_fn = func(_id: String) -> Dictionary: return hat
	var hung := actions.wear(0)
	_check(hung and _hat_on(person), "a bought hat hangs on the drawn person")
	who.present_body(false, Vector3.ZERO, Color.ORANGE)
	await get_tree().process_frame
	_check(who.figure.person != person and actions.wear(0) and _hat_on(who.figure.person), "and again on the person rebuilt with a new shirt")

	for letter: String in ["d", "r"]:
		var site := GSAvatar.make(&"builtin")
		site.set_part(&"top", StringName("top.skin-" + letter))
		who.avatar = DrAvatars.from_site(site)
		_check(who.avatar != null and DrAvatars.schema().part(who.avatar.part_in(DrAvatars.SLOT_SKIN)) != null, "site skin %s is one the server accepts" % letter)
		who.present_body(false, Vector3.ZERO, Color.BLUE)
		if letter == "r":
			_check(who.figure.atlas.ends_with("texture-r.png"), "and is the person drawn", who.figure.atlas)
	client.free()
	actions.queue_free()
	game.queue_free()
	_finished += 1


## A hat whose file is already kept: GameSpice Game hangs only those.
func _kept_hat() -> Dictionary:
	var bytes := "hat".to_utf8_buffer()
	var path := GSAvatarContentCache.new().path_for("wearable/999999999/1")
	var _made := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	var _stored := file.store_buffer(bytes)
	file.close()
	return {"id": "w1", "slot": "hat", "contentId": "wearable/999999999/1", "size": bytes.size(), "sha256": GSHash.sha256_bytes(bytes)}


func _hat_on(person: GSHumanoidFigure) -> bool:
	var found := person.skeleton().find_children("*", "BoneAttachment3D", true, false)
	return found.any(func(n: Node) -> bool: return n.get_child_count() > 0 and not n.is_queued_for_deletion())
