extends GSSimArenaWeaponLayer

## Guns lying in the world: gs-weapon's drop layer under the `sv_weapon_drop*` rules, built on the
## server (simulates; hands a gun to a player with a free slot) and on a client (draws what it is told).
## A player throws the gun in hand with the drop key, and a dead player leaves it where they fell.

const DrPlayer := preload("dr_player.gd")

## A gun left a player's hands (a throw or a death); the net layer tells the clients.
signal lost(player_id: StringName, weapon_id: StringName)
## A player took [param weapon_id] off the floor, ammunition as it lay; the net layer arms the clients.
signal picked(player_id: StringName, weapon_id: StringName)

## How far in front of the eye a thrown gun starts, so it clears the thrower's own body.
const REACH := 0.6

var drops: GSWeaponDrops = null
var game: Node = null


## Names itself and joins [param owner_game], on either side.
func setup(owner_game: Node) -> void:
	game = owner_game
	name = "WeaponLayer"
	game.add_child(self)
	drops = GSWeaponDrops.new()
	drops.name = "WeaponDrops"
	drops.rules = game.drop_rules
	drops.is_authority = game.authoritative
	drops.draws = DisplayServer.get_name() != "headless"
	drops.collision_mask = game.ragdoll_rules.collision_mask
	add_child(drops)
	game.world_clearing.connect(clear)
	game.round_began.connect(func(_number: int, _map: StringName) -> void: clear())


func describe() -> Dictionary:
	return {"drops": drops.count() if drops != null else 0, "authority": drops != null and drops.is_authority}


