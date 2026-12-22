extends RefCounted

## The pack's per-course download groups (`groups.json`): a map's baked light. A client joins with the group of the map being played (the server reports it with the map) and tops up the next
## map's group on a change, so a player never downloads the other maps' files. A server and a native solo host ask for every group. Built in, or on a gs-cloud before API 22, there is nothing to fetch.

const CHANNEL := "deathrun.content"

const DrPaths := preload("dr_paths.gd")
const PREFIX := "map-"

## Each mounted pack's `groups.json`, by its root.
static var _named: Dictionary[String, Dictionary] = {}


## The group holding [param map_id]'s files; a map with none of its own simply has an empty group.
static func group_for(map_id: StringName) -> String:
	return PREFIX + String(map_id)


## The groups a server reports beside [param map_id] (gs-server's `set_current_map`).
static func groups_for(map_id: StringName) -> PackedStringArray:
	return PackedStringArray([group_for(map_id)]) if map_id != &"" else PackedStringArray()  # perf-lint: allow all runs once per map change


## Fetches and mounts [param map_id]'s group into this game's mounted pack.
## Never fatal: a course without its bake is lit by the live sun, so a failure is logged and the change goes on.
static func top_up(map_id: StringName) -> GSResult:
	var root := DrPaths.root()
	var cloud: Object = GSRegistry.get_service(GSMapLoader.CLOUD_SERVICE)  # perf-lint: allow all runs once per map change
	if map_id == &"" or root == "res://" or cloud == null or not cloud.has_method(&"ensure_groups_at"):  # perf-lint: allow all runs once per map change
		return GSResult.success(false)
	var got: GSResult = await cloud.call(&"ensure_groups_at", root, groups_for(map_id))  # perf-lint: allow all runs once per map change
	if not got.ok:
		GSLog.warn(CHANNEL, "could not fetch the map's files", {"map": String(map_id), "why": got.error.message})  # perf-lint: allow all runs once per map change
		return got
	return GSResult.success(true)


## Whether the delivered pack names a group for [param map_id] (its `groups.json` is in every client's copy), so a missing file is one that can still be fetched.
static func has_group(map_id: StringName) -> bool:
	var root := DrPaths.root()
	if root == "res://":
		return false
	# Asked once per piece of a course: the file is read once.
	if not _named.has(root):
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join("groups.json")))
		_named[root] = doc if doc is Dictionary else {}
	return _named[root].has(group_for(map_id))
