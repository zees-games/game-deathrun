extends RefCounted
## Teaches gs-map's GSMapImport this game's course documents (thin glue; the intake, the folder and ZIP walk and the dialog are the addon's).

const DrConfig := preload("dr_config.gd")
const DrCourseDoc := preload("dr_course_doc.gd")
const DrCatalogue := preload("dr_catalogue.gd")


## What the refusal says this game takes.
const DROP_TAKES := "a Deathrun course (.json of kind course, or a .zip or folder of them)"
## `--dr-<key> <value>` is a config option on the command line, never a dropped path.
const DROP_CONFIG_PREFIX := "--dr-"


## Teaches [param importer] (a [GSMapImport]) this game's course documents: a .json of kind course, a folder or a .zip of
## them. Config options on the command line are no drops, and the paths on this process's command line are handled once,
## deferred. [param solo] says whether dropped courses may join (solo only).
static func wire(catalogue: DrCatalogue, importer: GSMapImport, solo: Callable) -> void:
	var intake := importer.intake
	intake.value_flags.append("--config")
	intake.config_prefixes = PackedStringArray([DROP_CONFIG_PREFIX])
	var config := DrConfig.new()
	intake.option_takes_value = func(_prefix: String, stem: String) -> bool: return GSMapDropIntake.config_takes_value(config, stem)
	intake.add_acceptor(DROP_TAKES, func(path: String, into: String) -> Dictionary:
		return GSMapDocDrop.accept(path, into, PackedStringArray([DrCourseDoc.KIND_COURSE]), intake.search_depth,
			func(doc: Dictionary, text: String, name: String, dest: String) -> Dictionary:
				return _take(catalogue, doc, text, name, dest, bool(solo.call()))))
	(func() -> void: var _taken: Dictionary = intake.take_cmdline()).call_deferred()


## One dropped document: checked as the catalogue checks one, written to [param dest] and joined to the catalogue.
static func _take(catalogue: DrCatalogue, _raw: Variant, text: String, name: String, dest: String, solo: bool) -> Dictionary[String, Variant]:
	if not solo or catalogue == null:
		return {"error": "dropped courses play in solo only"}
	var parsed := DrCourseDoc.parse_json(text, name)
	if not parsed.ok:
		return {"error": "%s %s" % [parsed.error.message, parsed.error.detail]}
	var doc: Variant = parsed.value
	var id := str(doc["id"])
	var target := dest.path_join(id + ".json")
	if catalogue.courses.has(StringName(id)) and not _dropped(catalogue).has(StringName(id)) and not FileAccess.file_exists(target):
		return {"error": "%s is already one of this game's courses" % id}
	if GSMapDocDrop.write_doc(dest, id, text) == "":
		return {"error": "cannot write %s" % target}
	add_dropped(catalogue, doc, target)
	return {"added": {"id": id, "name": str(doc.get("name", id)), "title": str(doc.get("name", id)), "path": target}}


## id -> the user://maps file of each course dropped this run, which a later drop may replace (kept on the catalogue's meta).
static func _dropped(catalogue: DrCatalogue) -> Dictionary[StringName, String]:
	if not catalogue.has_meta(&"dropped"):
		var fresh: Dictionary[StringName, String] = {}
		catalogue.set_meta(&"dropped", fresh)
	return catalogue.get_meta(&"dropped")


## A checked course copied to [param path]: listed at once, in place of an earlier drop of the same id.
static func add_dropped(catalogue: DrCatalogue, doc: Variant, path: String) -> void:
	var id := StringName(str(doc["id"]))
	_dropped(catalogue)[id] = path
	catalogue.courses[id] = doc
	catalogue.refused.erase(path.get_file())
	catalogue._rebuild_order()


## One line about a dropped course, in the chat (GSMapImport), else the console.
static func say(line: String, chat: Object) -> void:
	if chat != null:
		chat.notice(line)
	else:
		GSLog.info("deathrun.map_import", line)


## Installs gs-map's GSMapImport on [param owner] (the client): a drop on the window or the executable, `--map-path=`, and an
## "Import a map" row in the settings [param menu]. Solo only; no converted (BSP) maps in this game.
static func build(owner: Node, game: Object, chat: Object, menu: Object) -> GSMapImport:
	var importer := GSMapImport.install(owner, false)
	wire(game.catalogue, importer, func() -> bool: return game.authoritative)
	importer.said.connect(func(line: String) -> void: say(line, chat))
	if menu != null:
		var _row := GSMapImport.add_menu_row(menu, importer)
	return importer
