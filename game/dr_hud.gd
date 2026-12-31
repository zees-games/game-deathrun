extends GSGameHud

const DrGame := preload("dr_game.gd")
const DrWeaponIcons := preload("dr_weapon_icons.gd")
const DrPlayer := preload("dr_player.gd")

## The clock, which side you are on, how many of each are left, and at the buttons which traps
## you still have and which one you are looking at. Health shows only at the end: docs/comment-notes.md.

# No `const CHANNEL`. This draws numbers from state somebody else owns and has nothing an
# operator would act on; a channel declared and never used is a file that meant to say
# something and does not.

## Whether the watched player is up, asked by the aim dot (gs-sim).
static var _native: Object = GSNativeHooks.make(&"GSSimDeathrunDraw", "the aim dot is not drawn")

var game: DrGame = null
var player: DrPlayer = null

## Bottom right while armed: the weapon in hand and `magazine | reserve`.
var ammo: GSAmmoCounter = null
## The held weapon's sprite over [member ammo]; hidden when it has none.
var weapon_icon: GSWeaponIconPlate = null

## The rig the counter reads: the gun this client draws (`DrClient.weapons`), which
## `DrClient.correct_drawn` brings to the server's count once quiet.
var weapons_fn: Callable = Callable()

## Four ticks round the crosshair for a hit the server confirmed. See [method confirm_hit].
var hit_fx: GSHitFeedback = null
var hit_marker: GSHitMarker = null

## The clock with the phase line under it: gs-ui's [GSScoreStrip], clock alone.
var strip: GSScoreStrip = null
var _role: Label = null
## Health at the end: gs-ui's [GSVitals], bar and number on one plate, red at a quarter.
## Hidden on the course; see the class note.
var vitals: GSVitals = null
var _field: Label = null
var _course: Label = null
var _traps: Label = null
## What the use key would do now, at a button: gs-ui's [GSKeyPrompt], the trap's name
## with the key drawn as a key, or "<trap> — spent" with none.
var prompt: GSKeyPrompt = null

## The key that presses a button. `DrClient.USE_KEY`, handed over by the client so the prompt
## and the phase line name the key the client actually reads.
var use_key: Key = KEY_E

## The use key's action (`DrBindings.USE`): named as the player has it bound, once a table has
## put it on the InputMap; [member use_key] until then.
var use_action: StringName = &""

var _bar_back: ColorRect = null
var _bar_fill: ColorRect = null

const READY_COLOUR := Color(0.55, 0.95, 0.55)
const SPENT_COLOUR := Color(0.70, 0.40, 0.38)

## Seconds left at which the clock turns red.
const LOW_CLOCK_SEC := 10.0

## [method changed] slot for the field count line.
const FIELD_LINE := 0

## The course name's pale blue, which is also the glance pieces' highlight.
const COURSE_COLOUR := Color(0.80, 0.88, 0.98)


## This game's accent over whichever theme the player picked in the menu (its highlight and
## the plates' edge). The plates, the words and their outline are the theme's, dark by default,
## so a light or high-contrast theme can change them. Static so a render tool can use it.
static func piece_theme() -> Theme:
	var t := Theme.new()
	var type := GSHudPiece.THEME_TYPE
	t.set_color(&"plate_edge", type, Color(COURSE_COLOUR, 0.3))
	t.set_color(&"highlight", type, COURSE_COLOUR)
	t.set_color(&"good", type, READY_COLOUR)
	return t


func _hud_theme() -> Theme:
	return piece_theme()


## The prompt's theme while the button in front of the activator is spent: the trap's name
## in the spent colour, so it reads as unavailable before the missing key does.
static func spent_theme() -> Theme:
	var t := piece_theme()
	t.set_color(&"text", GSHudPiece.THEME_TYPE, SPENT_COLOUR.lightened(0.3))
	return t


var _spent_theme: Theme = spent_theme()
var _use_label: String = ""
var _field_count := -1
var _shown_side := -1
var _icons := DrWeaponIcons.shared


## A key's name as the family writes a binding ("E").
## The use key as the player has it bound.
func use_label() -> String:
	if use_action != &"" and InputMap.has_action(use_action):
		var text := GSInputBinding.describe_action(use_action)
		if text != GSInputBinding.UNBOUND:
			return text
	return key_text(use_key)


static func key_text(physical: Key) -> String:
	var event := InputEventKey.new()
	event.physical_keycode = physical
	return GSInputBinding.to_text(event)


func bind(p_game: DrGame, p_player: DrPlayer) -> void:
	_use_label = use_label()
	game = p_game
	player = p_player

	if _root == null:
		_build()


## Through a scoped gun at full aim: zee's circle and reticle (the gun is not drawn then).
var scope: ZeeScopeOverlay = null

## The dot, which gives way as the sights come up (it is hidden behind a scope).
var _aim_dot: Control = null


## The client's hands this frame: the scope follows their progressive fade-in and the dot gives way as the sights rise.
func follow_hands(hands: ZeeViewModel) -> void:
	var scoped := hands != null and hands.scope_fraction() > 0.0
	if scope != null:
		scope.fraction = hands.aim_fraction() if scoped else 0.0
		if hands != null:
			scope.follow(hands)
	if _aim_dot != null:
		_aim_dot.modulate.a = 0.0 if scoped else 1.0


func _build() -> void:
	_build_screen()
	_build_blind()

	# Above the blind, below every widget: through a scoped gun at full aim the scope is the view and the HUD reads over it.
	scope = ZeeScopeOverlay.new()
	scope.name = "Scope"
	_root.add_child(scope)

	var size := 22

	# The glance pieces read their colours from the theme on the type GSHudPiece; set on
	# the root, every piece under it inherits them. See [method piece_theme].
	_root.theme = piece_theme()
	_follow()

	_build_top(size)
	_build_lower(size)

	_build_bar()

	_aim_dot = dot_crosshair(Callable(_native, &"viewer_alive").bind(self))
	_root.add_child(_aim_dot)


## The clock, the course name, the side and the shout.
func _build_top(size: int) -> void:
	# The clock, and the phase line under it. Full width, because the strip centres itself
	# on its own middle; the course name sits under it.
	strip = GSScoreStrip.new()
	strip.name = "Clock"
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_top = 16.0
	strip.offset_bottom = 96.0
	_root.add_child(strip)

	_course = _label(size - 4)
	_course.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_course.offset_top = 94.0
	_course.offset_bottom = 124.0
	_course.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_course.add_theme_color_override("font_color", COURSE_COLOUR)

	# Top left: which side you are, in that side's colour. The one fact about a round that
	# changes every round and that everything else on the screen depends on.
	_role = _label(size + 4)
	_role.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_role.offset_left = 30.0
	# The phone's Menu button sits in this corner: drop below it.
	var role_top := 72.0 if GSPlatform.has_touch() else 22.0
	_role.offset_top = role_top
	_role.offset_right = 420.0
	_role.offset_bottom = role_top + 38.0

	_shout = _label(size + 20)
	_shout.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_shout.offset_top = 190.0
	_shout.offset_bottom = 260.0
	_shout.offset_left = -560.0
	_shout.offset_right = 560.0
	_shout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shout.add_theme_color_override("font_color", Color(0.99, 0.86, 0.40))


## The key prompt, the activator's trap list, the vitals, the gun pieces, the field count and the watching line.
func _build_lower(size: int) -> void:
	# Under the crosshair, small: what E would do now. Close to where the eye already is,
	# because an activator presses while watching the trap, not the corner of the screen.
	prompt = GSKeyPrompt.new()
	prompt.name = "Prompt"
	prompt.font_size = 19
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt.offset_left = -300.0
	prompt.offset_right = 300.0
	prompt.offset_top = 26.0
	prompt.offset_bottom = 62.0
	prompt.visible = false
	_root.add_child(prompt)

	# Down the right: the activator's traps. Above the field count, which is bottom right.
	_traps = _label(size - 4)
	_traps.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_traps.offset_left = -330.0
	_traps.offset_right = -30.0
	_traps.offset_top = 150.0
	_traps.offset_bottom = -110.0
	_traps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# Above the chat box's full eight-row log, which reaches 202 pixels off the bottom: the plate
	# is 56 tall and ends at 206 (checked in headless_run).
	vitals = GSVitals.new()
	vitals.name = "Vitals"
	vitals.bar_end = 220.0
	vitals.fill_colour = READY_COLOUR
	vitals.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	vitals.offset_left = 24.0
	vitals.offset_right = 24.0 + 340.0
	vitals.offset_top = -262.0
	vitals.offset_bottom = -206.0
	vitals.visible = false
	_root.add_child(vitals)

	_build_gun_pieces()

	_field = _label(size)
	_field.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_field.offset_left = -460.0
	_field.offset_right = -30.0
	_field.offset_top = -80.0
	_field.offset_bottom = -26.0
	_field.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if GSPlatform.has_touch():
		# The bottom-right corner is the FIRE/USE cluster: park the line top right.
		_field.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_field.offset_left = -400.0
		_field.offset_right = -30.0
		_field.offset_top = 20.0
		_field.offset_bottom = 60.0

	watching_label = _label(size)
	watching_label.name = "Watching"
	watching_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	watching_label.offset_left = -520.0
	watching_label.offset_right = 520.0
	watching_label.offset_top = -140.0
	watching_label.offset_bottom = -104.0
	watching_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	watching_label.add_theme_color_override("font_color", Color(0.80, 0.90, 1.0))


## Bottom right, above the field line: the ammo counter, the held gun's sprite and the hit marker.
func _build_gun_pieces() -> void:
	ammo = GSAmmoCounter.new()
	ammo.name = "Ammo"
	ammo.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ammo.offset_left = -420.0
	ammo.offset_right = -24.0
	ammo.offset_top = -176.0
	ammo.offset_bottom = -100.0
	ammo.visible = false
	_root.add_child(ammo)

	weapon_icon = GSWeaponIconPlate.new()
	weapon_icon.name = "WeaponIcon"
	weapon_icon.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	weapon_icon.offset_left = -204.0
	weapon_icon.offset_right = -24.0
	weapon_icon.offset_top = -252.0
	weapon_icon.offset_bottom = -180.0
	weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(weapon_icon)

	hit_fx = GSHitFeedback.mount(_root)
	hit_marker = hit_fx.marker


## The bar along the bottom: how much of the course is behind a runner.
func _build_bar() -> void:
	_bar_back = ColorRect.new()
	_bar_back.name = "BarBack"
	_bar_back.color = Color(0.0, 0.0, 0.0, 0.42)
	_bar_back.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_bar_back.offset_left = -150.0
	_bar_back.offset_right = 150.0
	_bar_back.offset_top = -46.0
	_bar_back.offset_bottom = -30.0
	_bar_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bar_back)

	_bar_fill = ColorRect.new()
	_bar_fill.name = "BarFill"
	_bar_fill.color = Color(0.40, 0.72, 0.95, 0.9)
	_bar_fill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_bar_fill.offset_left = -150.0
	_bar_fill.offset_right = -150.0
	_bar_fill.offset_top = -46.0
	_bar_fill.offset_bottom = -30.0
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bar_fill)


func is_blind() -> bool:
	return player != null and is_instance_valid(player) and player.blinded


func _phase_line() -> String:
	if not game.sides_are_playable():
		return "waiting for players"

	var activator := player != null and game.team_of(player.player_id) == DrGame.ACTIVATORS

	match game.phase:
		DrGame.Phase.COUNTDOWN:
			return "find your first button" if activator else "the gate drops soon"
		DrGame.Phase.RUN:
			if player != null and player.watching:
				return "you joined mid-round — watching"
			if activator:
				return "press %s at a button while they are in its trap" % use_label()
			return "%.1f s" % game.run_elapsed
		DrGame.Phase.SHOWDOWN:
			if player != null and player.at_end:
				return "at the end — finish it"
			if activator:
				return "called to the end"
			return "somebody made it — run"
		_:
			return "between rounds"


## A hit the server confirmed for this player's shot: the marker, larger and red on a kill.
func confirm_hit(killed: bool, headshot: bool) -> void:
	if hit_marker != null:
		hit_marker.flash(killed, headshot)


