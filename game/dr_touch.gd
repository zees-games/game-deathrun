extends RefCounted

## The phone's controls: gs-mobile's stick, drag-look and buttons over the HUD, driving the client's [GSFpsTouchSampler].
## Following the live sampler and pausing under a menu is gs-sim's, once a frame (`GSSimDeathrunDraw.follow_touch`).
## No crosshair, aim assist or auto-fire (a run has nothing to aim); the buttons are the platformer preset of
## [method DrClient.touch_layout]: use, jump and duck, held on the sampler.

const USE := &"use"
## The command bit the overlay holds on the sampler for a button.
const HOLDS := {&"jump": GSFpsCommand.BUTTON_JUMP, &"crouch": GSFpsCommand.BUTTON_CROUCH}

var controls: GSMobileControls = null
## (down: bool): the client's use key, held.
var use_fn: Callable = Callable()
## () -> GSFpsSampler: the sampler the keys drive now (the player's own offline, the client's online).
var sampler_fn: Callable = Callable()
## () -> bool: this player is in the run (alive, not watching, not under the cover).
var live_fn: Callable = Callable()
## () -> Button: gs-menu's Menu button, whose touches are the GUI's, or null before the menu exists.
var menu_button_fn: Callable = Callable()

var _layout: Array[Dictionary] = []
var _use_down := false


## Builds the overlay under [param host] (the HUD), following [param rules] (the server's). [param rows] are the layout's
## buttons; the holds are added here. Set the callables first.
func build(host: Node, rules: GSMobileRules, rows: Array[Dictionary], platform: Object = null) -> void:
	controls = GSMobileControls.new()
	controls.name = "TouchControls"
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if rules != null:
		controls.rules = rules
	controls.ignore_fn = _on_menu_button
	# Asked every frame, so it is the client's own (gs-sim's) with nothing in between. Nobody to ask: never live.
	controls.live_fn = live_fn
	controls.live = live_fn.is_valid()
	controls.button_pressed.connect(_pressed.bind(true))
	controls.button_released.connect(_pressed.bind(false))
	for row: Dictionary in rows:
		var made := row.duplicate()
		if HOLDS.has(row["id"]):
			made["hold"] = HOLDS[row["id"]]
		_layout.append(made)
	host.add_child(controls)
	var sampler: GSFpsSampler = sampler_fn.call() if sampler_fn.is_valid() else null
	if sampler != null:
		controls.setup(sampler, _layout)
	if platform != null and platform.has_method(&"fit_touch_buttons") and controls.buttons != null:
		platform.call(&"fit_touch_buttons", controls.buttons, _layout)


## True when [param event] is the overlay's: a touch it forwards, or the mouse Godot emulates from that touch, which
## would otherwise turn the view a second time.
func takes(event: InputEvent) -> bool:
	if controls == null or not controls.touch:
		return false
	return controls.takes(event) or (event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION)


## Whether the overlay is up: a touch device and the server allows it.
func active() -> bool:
	return controls != null and controls.touch


func is_held(id: StringName) -> bool:
	return controls != null and controls.is_held(id)


func describe() -> Dictionary:
	return controls.describe() if controls != null else {"built": false}


func _pressed(id: StringName, down: bool) -> void:
	if id == USE:
		_use_down = down
		if use_fn.is_valid():
			use_fn.call(down)


# hot-script: rules runs on a player, entity or button event. Per-tick work here: WRITE IT IN RUST.
func _on_menu_button(at: Vector2) -> bool:
	var button: Button = menu_button_fn.call() if menu_button_fn.is_valid() else null
	return button != null and is_instance_valid(button) and button.visible and button.get_global_rect().has_point(at)
