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
