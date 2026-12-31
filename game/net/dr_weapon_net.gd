extends GSSimDeathrunWeapons

## Carries the weapon layer over the link: drop events out, a joiner's snapshot, and a client's events
## into the mirror. Lives beside the bridge to keep it under its size gate; it reaches the bridge's
## send calls by name.

const DrEvents := preload("dr_events.gd")
const EXTENT := DrEvents.WORLD_EXTENT
const POS_BITS := 20

## Client: a player's gun left their hands: the session and the weapon id.
signal lost_received(session_id: int, weapon_id: StringName)

var _bridge: Object = null
var _watched: GSWeaponDrops = null


func attach(bridge: Object) -> void:
	_bridge = bridge


static func write_settled(id: int, at: Transform3D) -> PackedByteArray:
	var w := GSNetWriter.new()
	w.write_varint(id)
	_write_pose(w, at)
	return w.to_bytes()


static func read_drop(reader: GSNetReader) -> Dictionary:
	var out := {"id": reader.read_varint(), "weapon": reader.read_string(DrEvents.ID_BYTES),
		"magazine": reader.read_varint(), "reserve": reader.read_varint()}
	out["at"] = _read_pose(reader)
	out["velocity"] = reader.read_vector3_range(-64.0, 64.0, 12)
	out["seconds"] = reader.read_varint()
	out["rest"] = reader.read_bool()
	out["ok"] = reader.ok()
	return out


static func read_settled(reader: GSNetReader) -> Dictionary:
	var out := {"id": reader.read_varint(), "at": _read_pose(reader)}
	out["ok"] = reader.ok()
	return out


static func read_gone(reader: GSNetReader) -> Dictionary:
	var out := {"id": reader.read_varint()}
	out["ok"] = reader.ok()
	return out


static func _write_pose(w: GSNetWriter, at: Transform3D) -> void:
	w.write_vector3_range(at.origin, -EXTENT, EXTENT, POS_BITS)
	w.write_quaternion(at.basis.get_rotation_quaternion(), 9)


static func _read_pose(reader: GSNetReader) -> Transform3D:
	var origin := reader.read_vector3_range(-EXTENT, EXTENT, POS_BITS)
	return Transform3D(Basis(reader.read_quaternion(9)), origin)
