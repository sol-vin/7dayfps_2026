@tool
class_name SolvinTrenchbroomFGDRegistry extends RefCounted
## Central modular FGD & TrenchBroom tag registry managed by `solvin-trenchbroom`.
##
## Companion addons (e.g. `solvin-proc` or custom gameplay addons) and the host project
## register their `FuncGodotFGDFile` bundles or individual `FuncGodotFGDEntityClass` `.tres` files,
## optional entity patch scripts, and TrenchBroom `GameConfig.cfg` smart tags here.
##
## Registrations are stored in both `Engine` runtime metadata and `ProjectSettings`
## (`solvin_trenchbroom/registered_fgds`, `solvin_trenchbroom/project_fgds`,
## `solvin_trenchbroom/entity_patch_scripts`), making FGD assembly load-order-independent and
## available across the Godot Editor, headless CLI map compilation, and runtime map builds.

const CORE_FGD_PATH := "res://addons/solvin-trenchbroom/fgd/solvin_trenchbroom_fgd.tres"
const MASTER_FGD_PATH := "res://addons/solvin-trenchbroom/fgd/solvin_master_fgd.tres"
const VANILLA_FUNC_GODOT_FGD_PATH := "res://addons/func_godot/fgd/func_godot_fgd.tres"

const SETTING_REGISTERED_FGDS := "solvin_trenchbroom/registered_fgds"
const SETTING_PROJECT_FGDS := "solvin_trenchbroom/project_fgds"
const SETTING_PATCH_SCRIPTS := "solvin_trenchbroom/entity_patch_scripts"
const SETTING_FGD_NAME := "solvin_trenchbroom/fgd_name"

const META_SESSION_FGDS := "solvin_trenchbroom_session_fgds"
const META_CRYSTAL_FGDS := "solvin_trenchbroom_crystal_fgds"
const META_SESSION_PATCHES := "solvin_trenchbroom_session_patches"
const META_CRYSTAL_PATCHES := "solvin_trenchbroom_crystal_patches"
const META_BRUSH_TAGS := "solvin_trenchbroom_brush_tags"
const META_FACE_TAGS := "solvin_trenchbroom_face_tags"
const META_DISABLED_FGDS := "solvin_trenchbroom_disabled_fgds"

static func _static_init() -> void:
	install_func_godot_resolver()

static func ensure_project_settings() -> void:
	if not ProjectSettings.has_setting(SETTING_FGD_NAME):
		ProjectSettings.set_setting(SETTING_FGD_NAME, "FuncGodot")
	ProjectSettings.set_initial_value(SETTING_FGD_NAME, "FuncGodot")
	ProjectSettings.add_property_info({
		"name": SETTING_FGD_NAME,
		"type": TYPE_STRING,
	})

	if not ProjectSettings.has_setting(SETTING_REGISTERED_FGDS):
		ProjectSettings.set_setting(SETTING_REGISTERED_FGDS, {CORE_FGD_PATH: 0})
	ProjectSettings.set_initial_value(SETTING_REGISTERED_FGDS, {CORE_FGD_PATH: 0})
	ProjectSettings.add_property_info({
		"name": SETTING_REGISTERED_FGDS,
		"type": TYPE_DICTIONARY,
	})

	if not ProjectSettings.has_setting(SETTING_PROJECT_FGDS):
		ProjectSettings.set_setting(SETTING_PROJECT_FGDS, PackedStringArray())
	ProjectSettings.set_initial_value(SETTING_PROJECT_FGDS, PackedStringArray())
	ProjectSettings.add_property_info({
		"name": SETTING_PROJECT_FGDS,
		"type": TYPE_PACKED_STRING_ARRAY,
		"hint": PROPERTY_HINT_FILE,
		"hint_string": "*.tres,*.res",
	})

	if not ProjectSettings.has_setting(SETTING_PATCH_SCRIPTS):
		ProjectSettings.set_setting(SETTING_PATCH_SCRIPTS, PackedStringArray())
	ProjectSettings.set_initial_value(SETTING_PATCH_SCRIPTS, PackedStringArray())
	ProjectSettings.add_property_info({
		"name": SETTING_PATCH_SCRIPTS,
		"type": TYPE_PACKED_STRING_ARRAY,
		"hint": PROPERTY_HINT_FILE,
		"hint_string": "*.gd",
	})

	install_func_godot_resolver()

static func install_func_godot_resolver() -> void:
	Engine.set_meta(
		"func_godot_resolve_entity_fgd",
		Callable(SolvinTrenchbroomFGDRegistry, "resolve_for_func_godot")
	)

static func resolve_for_func_godot(current_fgd: Resource) -> Resource:
	if current_fgd == null:
		return get_master_fgd()
	if current_fgd.resource_path == VANILLA_FUNC_GODOT_FGD_PATH or current_fgd.resource_path == MASTER_FGD_PATH:
		return get_master_fgd()
	return current_fgd

static func _get_meta_dict(key: String) -> Dictionary:
	if Engine.has_meta(key):
		var v = Engine.get_meta(key)
		if v is Dictionary:
			return v
		if typeof(v) == TYPE_STRING:
			var parsed := {}
			for line in str(v).split("\n", false):
				var sep := line.find("|")
				if sep > 0:
					var prio := int(line.substr(0, sep))
					var p := line.substr(sep + 1).strip_edges()
					if not p.is_empty():
						parsed[p] = prio
			return parsed
	var fresh := {}
	Engine.set_meta(key, fresh)
	return fresh

## Registers an addon or project FGD resource (`FuncGodotFGDFile` or single `FuncGodotFGDEntityClass` `.tres`).
## Lower `priority` values are emitted earlier (`0` = `solvin-trenchbroom`, `10` = `solvin-proc`, `20..90` = addons, `100+` = project).
static func register_fgd(fgd_path_or_res: Variant, priority: int = 100, persist: bool = true) -> void:
	install_func_godot_resolver()
	var path := _normalize_res_path(fgd_path_or_res)
	if path.is_empty():
		return

	var disabled := _get_meta_dict(META_DISABLED_FGDS)
	disabled.erase(path)

	var session := _get_meta_dict(META_SESSION_FGDS)
	session[path] = priority

	if persist:
		var persisted: Dictionary = {}
		if ProjectSettings.has_setting(SETTING_REGISTERED_FGDS):
			var cur = ProjectSettings.get_setting(SETTING_REGISTERED_FGDS)
			if cur is Dictionary:
				persisted = cur.duplicate()
		if not persisted.has(path) or int(persisted[path]) != priority:
			persisted[path] = priority
			ProjectSettings.set_setting(SETTING_REGISTERED_FGDS, persisted)

## Unregisters a previously registered FGD resource path.
static func unregister_fgd(fgd_path_or_res: Variant, persist: bool = true) -> void:
	var path := _normalize_res_path(fgd_path_or_res)
	if path.is_empty():
		return

	var session := _get_meta_dict(META_SESSION_FGDS)
	session.erase(path)

	var disabled := _get_meta_dict(META_DISABLED_FGDS)
	disabled[path] = true

	if persist and ProjectSettings.has_setting(SETTING_REGISTERED_FGDS):
		var cur = ProjectSettings.get_setting(SETTING_REGISTERED_FGDS)
		if cur is Dictionary and cur.has(path):
			var updated: Dictionary = cur.duplicate()
			updated.erase(path)
			ProjectSettings.set_setting(SETTING_REGISTERED_FGDS, updated)

## Registers a script providing `static func patch_raw_entities(raw_entities: Array) -> Array`.
static func register_entity_patch_script(script_path_or_res: Variant, priority: int = 100, persist: bool = true) -> void:
	install_func_godot_resolver()
	var path := _normalize_res_path(script_path_or_res)
	if path.is_empty():
		return

	var session := _get_meta_dict(META_SESSION_PATCHES)
	session[path] = priority

	if persist:
		var arr := PackedStringArray()
		if ProjectSettings.has_setting(SETTING_PATCH_SCRIPTS):
			var cur = ProjectSettings.get_setting(SETTING_PATCH_SCRIPTS)
			if cur is PackedStringArray or cur is Array:
				for item in cur:
					arr.append(str(item))
		if not arr.has(path):
			arr.append(path)
			ProjectSettings.set_setting(SETTING_PATCH_SCRIPTS, arr)

static func unregister_entity_patch_script(script_path_or_res: Variant, persist: bool = true) -> void:
	var path := _normalize_res_path(script_path_or_res)
	if path.is_empty():
		return

	var session := _get_meta_dict(META_SESSION_PATCHES)
	session.erase(path)

	if persist and ProjectSettings.has_setting(SETTING_PATCH_SCRIPTS):
		var cur = ProjectSettings.get_setting(SETTING_PATCH_SCRIPTS)
		if cur is PackedStringArray or cur is Array:
			var arr := PackedStringArray()
			for item in cur:
				if str(item) != path:
					arr.append(str(item))
			ProjectSettings.set_setting(SETTING_PATCH_SCRIPTS, arr)

## Registers a TrenchBroom brush entity smart tag for `GameConfig.cfg` generation.
static func register_brush_tag(tag_name: String, pattern: String, attribs: Array = ["transparent"]) -> void:
	var tags := _get_meta_dict(META_BRUSH_TAGS)
	tags[tag_name] = {
		"name": tag_name,
		"attribs": attribs.duplicate(),
		"match": "classname",
		"pattern": pattern,
	}

## Registers a TrenchBroom brush face smart tag for `GameConfig.cfg` generation.
static func register_face_tag(tag_name: String, pattern: String, attribs: Array = ["transparent"], material_override: String = "") -> void:
	var tags := _get_meta_dict(META_FACE_TAGS)
	var entry := {
		"name": tag_name,
		"attribs": attribs.duplicate(),
		"match": "material",
		"pattern": pattern,
	}
	if not material_override.is_empty():
		entry["material"] = material_override
	tags[tag_name] = entry

static func get_brush_tags() -> Array[Dictionary]:
	var merged: Dictionary = {}
	for base_tag in _default_brush_tags():
		merged[base_tag["name"]] = base_tag
	var extra := _get_meta_dict(META_BRUSH_TAGS)
	for k in extra.keys():
		if extra[k] is Dictionary:
			merged[k] = extra[k]
	var out: Array[Dictionary] = []
	for k in merged.keys():
		out.append(merged[k])
	return out

static func get_face_tags() -> Array[Dictionary]:
	var merged: Dictionary = {}
	for base_tag in _default_face_tags():
		merged[base_tag["name"]] = base_tag
	var extra := _get_meta_dict(META_FACE_TAGS)
	for k in extra.keys():
		if extra[k] is Dictionary:
			merged[k] = extra[k]
	var out: Array[Dictionary] = []
	for k in merged.keys():
		out.append(merged[k])
	return out

static func _normalize_res_path(path_or_res: Variant) -> String:
	if path_or_res is Resource:
		return (path_or_res as Resource).resource_path.strip_edges()
	if typeof(path_or_res) == TYPE_STRING or typeof(path_or_res) == TYPE_STRING_NAME:
		var s := str(path_or_res).strip_edges()
		if s.begins_with("uid://"):
			var uid := ResourceUID.text_to_id(s)
			if ResourceUID.has_id(uid):
				return ResourceUID.get_id_path(uid)
		return s
	return ""

static func _is_addon_path_enabled(res_path: String, explicitly_in_session: bool) -> bool:
	if explicitly_in_session or not Engine.is_editor_hint():
		return true
	if not res_path.begins_with("res://addons/"):
		return true
	var rest := res_path.trim_prefix("res://addons/")
	var slash := rest.find("/")
	if slash <= 0:
		return true
	var addon_name := rest.substr(0, slash)
	var plugin_cfg := "res://addons/%s/plugin.cfg" % addon_name
	if not FileAccess.file_exists(plugin_cfg) and not ResourceLoader.exists(plugin_cfg):
		return true
	if not ProjectSettings.has_setting("editor_plugins/enabled"):
		return true
	var enabled = ProjectSettings.get_setting("editor_plugins/enabled")
	if enabled is PackedStringArray or enabled is Array:
		return plugin_cfg in enabled
	return true

## Returns all active registered FGD resource paths ordered deterministically by `(priority, path)`.
static func get_ordered_fgd_paths() -> Array[String]:
	var priorities: Dictionary = {}
	var session := _get_meta_dict(META_SESSION_FGDS)
	var crystal := _get_meta_dict(META_CRYSTAL_FGDS)
	var disabled := _get_meta_dict(META_DISABLED_FGDS)

	if FileAccess.file_exists(CORE_FGD_PATH) or ResourceLoader.exists(CORE_FGD_PATH):
		priorities[CORE_FGD_PATH] = 0

	if ProjectSettings.has_setting(SETTING_REGISTERED_FGDS):
		var persisted = ProjectSettings.get_setting(SETTING_REGISTERED_FGDS)
		if persisted is Dictionary:
			for raw_k in persisted.keys():
				var p := _normalize_res_path(raw_k)
				if p.is_empty() or p == MASTER_FGD_PATH or disabled.has(p):
					continue
				if _is_addon_path_enabled(p, session.has(p) or crystal.has(p)):
					priorities[p] = int(persisted[raw_k])

	for src_dict in [crystal, session]:
		for raw_k in src_dict.keys():
			var p := _normalize_res_path(raw_k)
			if p.is_empty() or p == MASTER_FGD_PATH or disabled.has(p):
				continue
			priorities[p] = int(src_dict[raw_k])

	if ProjectSettings.has_setting(SETTING_PROJECT_FGDS):
		var proj_fgds = ProjectSettings.get_setting(SETTING_PROJECT_FGDS)
		if proj_fgds is PackedStringArray or proj_fgds is Array:
			var offset := 0
			for item in proj_fgds:
				var p := _normalize_res_path(item)
				if p.is_empty() or p == MASTER_FGD_PATH or disabled.has(p):
					continue
				if not priorities.has(p):
					priorities[p] = 100 + offset
				offset += 1

	var entries: Array = []
	for p in priorities.keys():
		if FileAccess.file_exists(p) or ResourceLoader.exists(p):
			entries.append([int(priorities[p]), str(p)])

	entries.sort_custom(func(a: Array, b: Array) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		return str(a[1]) < str(b[1])
	)

	var out: Array[String] = []
	for entry in entries:
		out.append(str(entry[1]))
	return out

## Returns all active entity patch script paths in priority order.
static func get_ordered_patch_script_paths() -> Array[String]:
	var priorities: Dictionary = {}
	var session := _get_meta_dict(META_SESSION_PATCHES)
	var crystal := _get_meta_dict(META_CRYSTAL_PATCHES)

	if ProjectSettings.has_setting(SETTING_PATCH_SCRIPTS):
		var cfg = ProjectSettings.get_setting(SETTING_PATCH_SCRIPTS)
		if cfg is PackedStringArray or cfg is Array:
			var idx := 0
			for item in cfg:
				var p := _normalize_res_path(item)
				if not p.is_empty():
					priorities[p] = 100 + idx
					idx += 1

	for src_dict in [crystal, session]:
		for raw_k in src_dict.keys():
			var p := _normalize_res_path(raw_k)
			if not p.is_empty():
				priorities[p] = int(src_dict[raw_k])

	var entries: Array = []
	for p in priorities.keys():
		if FileAccess.file_exists(p) or ResourceLoader.exists(p):
			entries.append([int(priorities[p]), str(p)])

	entries.sort_custom(func(a: Array, b: Array) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		return str(a[1]) < str(b[1])
	)

	var out: Array[String] = []
	for entry in entries:
		out.append(str(entry[1]))
	return out

static func _load_fgd_resource(path: String, reload_from_disk: bool) -> Resource:
	if reload_from_disk:
		return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	return load(path)

static func _append_fgd_tree(
	res: Resource,
	out_entities: Array,
	seen_fgd_paths: Dictionary,
	seen_fgd_objects: Dictionary
) -> void:
	if res == null:
		return
	if res is FuncGodotFGDFile:
		var rpath := res.resource_path
		if not rpath.is_empty():
			if seen_fgd_paths.has(rpath):
				return
			seen_fgd_paths[rpath] = true
		if seen_fgd_objects.has(res):
			return
		seen_fgd_objects[res] = true
		var fgd_file := res as FuncGodotFGDFile
		for base_fgd in fgd_file.base_fgd_files:
			if base_fgd is Resource:
				_append_fgd_tree(base_fgd, out_entities, seen_fgd_paths, seen_fgd_objects)
		for ent in fgd_file.get_fgd_classes():
			out_entities.append(ent)
	elif res is FuncGodotFGDEntityClass:
		out_entities.append(res)

## Collects, deduplicates, and patches all `FuncGodotFGDEntityClass` definitions across `solvin-trenchbroom`,
## registered addons, and host project FGDs.
static func collect_all_entities(
	reload_from_disk: bool = false,
	extra_base_fgds: Array = [],
	extra_entities: Array = [],
	extra_patch_script: Script = null
) -> Array:
	var raw_entities: Array = []
	var seen_fgd_paths: Dictionary = {MASTER_FGD_PATH: true}
	var seen_fgd_objects: Dictionary = {}

	for path in get_ordered_fgd_paths():
		var loaded := _load_fgd_resource(path, reload_from_disk)
		_append_fgd_tree(loaded, raw_entities, seen_fgd_paths, seen_fgd_objects)

	for base_fgd in extra_base_fgds:
		if base_fgd is Resource:
			_append_fgd_tree(base_fgd, raw_entities, seen_fgd_paths, seen_fgd_objects)

	for ent in extra_entities:
		if ent is FuncGodotFGDEntityClass:
			raw_entities.append(ent)

	# Deduplicate by classname while preserving first-seen position and letting higher-priority overrides replace in-place.
	var deduped: Array = []
	var index_by_classname: Dictionary = {}
	for ent in raw_entities:
		if not (ent is FuncGodotFGDEntityClass):
			continue
		var cname := (ent as FuncGodotFGDEntityClass).classname.strip_edges()
		if cname.is_empty():
			continue
		if index_by_classname.has(cname):
			deduped[int(index_by_classname[cname])] = ent
		else:
			index_by_classname[cname] = deduped.size()
			deduped.append(ent)

	var patch_scripts: Array[Script] = []
	var seen_patch_paths: Dictionary = {}
	for script_path in get_ordered_patch_script_paths():
		var scr := (_load_fgd_resource(script_path, reload_from_disk) as Script)
		if scr != null:
			patch_scripts.append(scr)
			seen_patch_paths[script_path] = true

	if extra_patch_script != null:
		var ep := extra_patch_script.resource_path
		if ep.is_empty() or not seen_patch_paths.has(ep):
			patch_scripts.append(extra_patch_script)

	var result := deduped
	for scr in patch_scripts:
		if scr != null and scr.has_method("patch_raw_entities"):
			var patched = scr.call("patch_raw_entities", result)
			if patched is Array:
				result = patched

	return result

static func get_master_fgd(reload_from_disk: bool = false) -> FuncGodotFGDFile:
	install_func_godot_resolver()
	if FileAccess.file_exists(MASTER_FGD_PATH) or ResourceLoader.exists(MASTER_FGD_PATH):
		var loaded := _load_fgd_resource(MASTER_FGD_PATH, reload_from_disk)
		if loaded is FuncGodotFGDFile:
			return loaded as FuncGodotFGDFile
	var fallback_script: Script = load("res://addons/solvin-trenchbroom/scripts/solvin_master_fgd_file.gd")
	var inst: FuncGodotFGDFile = fallback_script.new()
	inst.fgd_name = str(ProjectSettings.get_setting(SETTING_FGD_NAME, "FuncGodot"))
	return inst

static func _default_brush_tags() -> Array[Dictionary]:
	return [
		{"name": "Trigger", "attribs": ["transparent"], "match": "classname", "pattern": "trigger*"},
		{"name": "Sightline", "attribs": ["transparent"], "match": "classname", "pattern": "sightline*"},
		{"name": "Seam Gate", "attribs": ["transparent"], "match": "classname", "pattern": "seam_gate*"},
		{"name": "Reference", "attribs": ["transparent"], "match": "classname", "pattern": "reference_*"},
		{"name": "Detail", "attribs": [], "match": "classname", "pattern": "func_detail*"},
		{"name": "Illusion", "attribs": [], "match": "classname", "pattern": "func_illusion*"},
	]

static func _default_face_tags() -> Array[Dictionary]:
	return [
		{"name": "Clip", "attribs": ["transparent"], "match": "material", "pattern": "*clip*"},
		{"name": "Skip", "attribs": ["transparent"], "match": "material", "pattern": "*skip*"},
		{"name": "Origin", "attribs": ["transparent"], "match": "material", "pattern": "*origin*"},
		{"name": "Facing Frame", "attribs": [], "match": "material", "pattern": "special/frame"},
		{"name": "Developer Marking", "attribs": [], "match": "material", "pattern": "special/marking_*"},
		{"name": "Exclude Cutout", "attribs": ["transparent"], "match": "material", "pattern": "special/exclude"},
		{"name": "Trigger Face", "attribs": ["transparent"], "match": "material", "pattern": "special/trigger"},
		{"name": "Camera Face", "attribs": ["transparent"], "match": "material", "pattern": "special/camera"},
		{"name": "Waypoint Face", "attribs": ["transparent"], "match": "material", "pattern": "special/waypoint"},
		{"name": "Seam Face", "attribs": ["transparent"], "match": "material", "pattern": "special/seam"},
		{"name": "Sightline Face", "attribs": ["transparent"], "match": "material", "pattern": "special/sightline"},
		{"name": "Dream Link Face", "attribs": ["transparent"], "match": "material", "pattern": "special/link"},
		{"name": "Scale Ruler", "attribs": ["transparent"], "match": "material", "pattern": "special/ruler"},
		{"name": "Sticky Note TODO", "attribs": ["transparent"], "match": "material", "pattern": "special/todo"},
		{"name": "Sticky Note WIP", "attribs": ["transparent"], "match": "material", "pattern": "special/wip"},
		{"name": "Blockout Grid", "attribs": [], "match": "material", "pattern": "special/blockout_*"},
		{"name": "Glass", "attribs": ["transparent"], "match": "material", "pattern": "glass/*"},
	]
