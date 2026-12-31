extends GSNetMessage

const DrEvents := preload("dr_events.gd")

## Anything a client asks the authority for. Reliable, rare, to the server only.
## Not a per-tick intent: those are BUTTONs, ordered against the movement they were made with.

const NAME := &"dr.request"
const KIND_BITS := 4
const MAX_BODY := 256

var _kind_limit: int = DrEvents.Ask.size()
var kind: int = 0
var body: PackedByteArray = PackedByteArray()


## Built with `new(kind, body)` and not a self-preloading factory (leaks at exit on 4.7.2;
## docs/comment-notes.md). The registry decodes with a bare `new()`, so both arguments default.
func _init(p_kind: int = 0, p_body: PackedByteArray = PackedByteArray()) -> void:
	kind = p_kind
	body = p_body


@warning_ignore("native_method_override")
func _type_name() -> StringName:
	return NAME

## Whether every [enum DrEvents.Ask] fits in [constant KIND_BITS]. What a check reads: the writer
## masks a value to its field, so a kind past it goes out as a smaller one and nothing errors.
static func fits() -> bool:
	return int(DrEvents.Ask.values().max()) < (1 << KIND_BITS)

func _to_string() -> String:
	return "DrRequest(%s, %d bytes)" % [DrEvents.ask_name(kind), body.size()]
