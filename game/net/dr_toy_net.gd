extends GSNetBehaviour

## One of the map's toys on the wire (gs-props' [GSPropBody]): its moving part's pose, whether
## it is on, and a wrapping use count. Server physics, never predicted; paired by index.
## Reasoning: docs/comment-notes.md.

## `GSSimBodyMirror`, which reads and draws these without a call to this script. A script that extends this one keeps
## its own `pull` and `_draw`.
static var mirror: RefCounted = GSNativeHooks.make(&"GSSimBodyMirror", "the course's toys do not move on a client")

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0

## Whether a state has arrived (the mirror sets it): before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false


func _setup_mirror() -> void:
	if mirror != null:
		mirror.bind(self, "dr_toy_net.gd", "toy")


func _register_net_vars() -> void:
	_setup_mirror()
	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Nine bits an element, under a degree: nobody lines a ball up to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()
	replicate(&"net_on", GSNetVar.Type.BOOL)
	replicate(&"net_count", GSNetVar.Type.UINT).bits(8)


## Authority only: the toy's state into the replicated fields.
# native-twin: GSSimBodyMirror.pull
func pull() -> void:
	if mirror != null:
		mirror.pull(self)


# native-twin: GSSimBodyMirror.draw
func _draw() -> void:
	if mirror != null:
		mirror.draw(self)
