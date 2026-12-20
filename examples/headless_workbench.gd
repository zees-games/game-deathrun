extends GSGameWorkbenchSuite

## mg-deathrun: the workbench over the config binder, one edit per profile set, the export and its cfg round trip.
## Run: godot --headless --path . res://examples/headless_workbench.tscn

const DrSpawnEdit := preload("../game/dr_spawn_edit.gd")
const DrConfig := preload("../game/dr_config.gd")


func _make_config() -> GSConfig:
	return DrConfig.new()


func _make_binder(config: GSConfig) -> GSGameConfigBinder:
	return DrConfig.make_binder(config)


## One runners' start and one activators' corridor, so F9 has spawns to move.
func _make_spawn_model() -> GSGameMapEditSpawns:
	var doc := {"start": {"at": Vector3.ZERO, "yaw": 0.0}, "activators": {"at": Vector3(4, 0, 0), "yaw": 0.0}}
	return GSGameMapEditSpawns.make("deathrun", func() -> String: return "check", func(_m: String) -> Array: return DrSpawnEdit.make_points(doc))
