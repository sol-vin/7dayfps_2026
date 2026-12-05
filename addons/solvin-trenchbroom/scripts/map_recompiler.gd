@tool
class_name SolvinTrenchbroomMapRecompiler extends Node
## Cross-platform TrenchBroom + MESS map layer splitter & Godot `Level` scene recompiler.
##
## Powers `Project -> Tools -> Recompile Map Files` inside the Godot Editor (as well as
## TrenchBroom's `Run -> Compile Map...` profiles via `map_compiler_cli.gd`).
##
## Replicates the full TrenchBroom compilation pipeline:
##   1. Exports the latest `FuncGodot.fgd` via `SolvinTrenchbroomSetup.update_fgd(false)`.
##   2. Parses `res://maps/map_layers.yml` (if present) and auto-discovers named `_tb_layer`
##      layers in `master_map` (skipping `Default Layer` and omitted layers).
##   3. Extracts each layer via `MESS` (`-log error -noomittedlayers -onlyvisgroups`) into
##      `output_maps_dir/<slug>.map` when changed, checking composite SHA-256 fingerprints
##      against `.godot/map_compile_state.json`.
##   4. Spawns a clean headless Godot batch worker (`--split-batch`) to scaffold/reconstruct
##      updated `Level` `.tscn` scenes, then triggers `EditorInterface.get_resource_filesystem().scan()`
##      and reloads the active scene if it was recompiled.

const SetupTool := preload("res://addons/solvin-trenchbroom/scripts/trenchbroom_setup.gd")

const BUILTIN_COMPILER_CLI := "res://addons/solvin-trenchbroom/scripts/map_compiler_cli.gd"
const PROJECT_COMPILER_CLI := "res://scripts/compile-map.gd"
const STATE_FILE_REL := ".godot/map_compile_state.json"

var editor_interface_ref: Object = null

var _dialog: Window = null
var _status_label: Label = null
var _progress_bar: ProgressBar = null
var _log_box: RichTextLabel = null
var _force_btn: Button = null
var _close_btn: Button = null

var _worker_thread: Thread = null
var _mutex: Mutex = Mutex.new()
var _pending_logs: Array[String] = []
var _current_status: String = ""
var _is_running: bool = false
var _worker_done: bool = false
var _last_result: Dictionary = {}

static func convert_to_level_slug(raw: String) -> String:
	var s := raw.strip_edges().replace("\\", "/")
	if s.is_empty():
		return ""
	if s.ends_with(".tscn"):
		s = s.substr(0, s.length() - 5)
	elif s.ends_with(".map"):
		s = s.substr(0, s.length() - 4)
	var slash := s.rfind("/")
	if slash >= 0:
		s = s.substr(slash + 1)
	var rx := RegEx.new()
	rx.compile("[^a-z0-9_]+")
	return rx.sub(s.to_lower(), "-", true).trim_prefix("-").trim_suffix("-")

static func to_disk_path(path_str: String) -> String:
	var clean := path_str.strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
	if clean.is_empty():
		return ""
	if clean.begins_with("res://") or clean.begins_with("user://"):
		return ProjectSettings.globalize_path(clean).replace("\\", "/").trim_suffix("/")
	if clean.is_absolute_path():
		return clean.replace("\\", "/").trim_suffix("/")
	return ProjectSettings.globalize_path("res://" + clean.trim_prefix("/")).replace("\\", "/").trim_suffix("/")

static func to_res_path(disk_path: String) -> String:
	var full := to_disk_path(disk_path)
	var root := ProjectSettings.globalize_path("res://").replace("\\", "/").trim_suffix("/")
	if OS.get_name() == "Windows":
		if full.to_lower().begins_with((root + "/").to_lower()):
			return "res://" + full.substr(root.length() + 1)
	else:
		if full.begins_with(root + "/"):
			return "res://" + full.substr(root.length() + 1)
	return full

static func _norm_disk_key(disk_path: String) -> String:
	var full := to_disk_path(disk_path)
	return full.to_lower() if OS.get_name() == "Windows" else full

## Parses `maps/map_layers.yml` without external YAML dependencies.
static func parse_map_layers_config(config_path_or_res: String = "") -> Dictionary:
	var cfg_res := config_path_or_res.strip_edges()
	if cfg_res.is_empty():
		cfg_res = str(ProjectSettings.get_setting(
			SetupTool.SETTING_MAP_LAYERS_CONFIG,
			SetupTool.DEFAULT_MAP_LAYERS_CONFIG
		)).strip_edges()
	var disk_path := to_disk_path(cfg_res)

	var cfg := {
		"exists": FileAccess.file_exists(disk_path),
		"master_map": "",
		"output_maps_dir": "res://maps/layers",
		"levels_scene_dir": "res://scenes/levels",
		"starter_level": "",
		"auto_discover_layers": true,
		"levels": {},
	}
	if not FileAccess.file_exists(disk_path):
		return cfg

	var raw_text := FileAccess.get_file_as_string(disk_path)
	var in_levels := false
	var current_slug := ""
	var comment_rx := RegEx.new()
	comment_rx.compile("#.*$")
	var top_kv_rx := RegEx.new()
	top_kv_rx.compile("^([A-Za-z0-9_]+)\\s*:\\s*(.*)$")
	var slug_rx := RegEx.new()
	slug_rx.compile("^\\s{2}([A-Za-z0-9_\\-]+)\\s*:\\s*$")
	var prop_rx := RegEx.new()
	prop_rx.compile("^\\s{4,}([A-Za-z0-9_]+)\\s*:\\s*(.*)$")

	for raw_line in raw_text.split("\n"):
		var line_cr := raw_line.trim_suffix("\r")
		var stripped := comment_rx.sub(line_cr, "").strip_edges(false, true)
		if stripped.strip_edges().is_empty():
			continue

		if not line_cr.begins_with(" ") and not line_cr.begins_with("\t"):
			in_levels = false
			current_slug = ""
			if stripped.strip_edges() == "levels:":
				in_levels = true
				continue
			var m_top := top_kv_rx.search(stripped)
			if m_top != null:
				var k := m_top.get_string(1).strip_edges()
				var v := m_top.get_string(2).strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
				match k:
					"master_map":
						if not v.is_empty():
							cfg["master_map"] = v
					"output_maps_dir":
						if not v.is_empty():
							cfg["output_maps_dir"] = v
					"levels_scene_dir":
						if not v.is_empty():
							cfg["levels_scene_dir"] = v
					"starter_level":
						if not v.is_empty():
							cfg["starter_level"] = v
					"auto_discover_layers":
						cfg["auto_discover_layers"] = v.to_lower() in ["true", "1", "yes"]
		elif in_levels:
			var m_slug := slug_rx.search(stripped)
			if m_slug != null:
				current_slug = convert_to_level_slug(m_slug.get_string(1))
				var levels_dict := cfg["levels"] as Dictionary
				if not current_slug.is_empty() and not levels_dict.has(current_slug):
					levels_dict[current_slug] = {
						"layers": "",
						"adjacent_levels": "",
						"persistent_level": false,
					}
			elif not current_slug.is_empty():
				var m_prop := prop_rx.search(stripped)
				if m_prop != null:
					var prop := m_prop.get_string(1).strip_edges()
					var val := m_prop.get_string(2).strip_edges()
					if val.begins_with("[") and val.ends_with("]"):
						var inner := val.substr(1, val.length() - 2)
						var clean_items: PackedStringArray = PackedStringArray()
						for part in inner.split(","):
							var item := part.strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
							if not item.is_empty():
								clean_items.append(item)
						val = ",".join(clean_items)
					else:
						val = val.trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
					var entry := (cfg["levels"] as Dictionary)[current_slug] as Dictionary
					match prop:
						"layers":
							entry["layers"] = val
						"adjacent_levels":
							entry["adjacent_levels"] = val
						"persistent_level":
							entry["persistent_level"] = val.to_lower() in ["true", "1", "yes"]

	return cfg

## Auto-discovers named TrenchBroom `_tb_layer` `func_group` entities inside a `.map` file.
static func discover_trenchbroom_layers(map_disk_path: String) -> Array[Dictionary]:
	var discovered: Array[Dictionary] = []
	var seen_slugs: Dictionary = {}
	if not FileAccess.file_exists(map_disk_path):
		return discovered

	var f := FileAccess.open(map_disk_path, FileAccess.READ)
	if f == null:
		return discovered

	var brace_depth := 0
	var in_entity := false
	var classname := ""
	var tb_type := ""
	var tb_name := ""
	var omit := false

	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("//"):
			continue
		if line == "{":
			brace_depth += 1
			if brace_depth == 1:
				in_entity = true
				classname = ""
				tb_type = ""
				tb_name = ""
				omit = false
			continue
		elif line == "}":
			if brace_depth == 1 and in_entity:
				if classname == "func_group" and tb_type == "_tb_layer" and not tb_name.is_empty() and tb_name != "Default Layer" and not omit:
					var slug := convert_to_level_slug(tb_name)
					if not slug.is_empty() and not seen_slugs.has(slug):
						seen_slugs[slug] = true
						discovered.append({"name": tb_name, "slug": slug})
				in_entity = false
			if brace_depth > 0:
				brace_depth -= 1
			continue

		if in_entity and brace_depth == 1 and line.begins_with("\""):
			var sep := line.find("\" \"")
			if sep > 0:
				var key := line.substr(1, sep - 1)
				var val := line.substr(sep + 3).trim_suffix("\"")
				match key:
					"classname":
						classname = val
					"_tb_type":
						tb_type = val
					"_tb_name":
						tb_name = val
					"_tb_layer_omit_from_export":
						omit = (val == "1" or val.to_lower() == "true")

	f.close()
	return discovered

static func get_scene_referenced_map_disk_paths(scene_disk_path: String) -> Array[String]:
	var paths: Array[String] = []
	if not FileAccess.file_exists(scene_disk_path):
		return paths
	var seen: Dictionary = {}
	var f := FileAccess.open(scene_disk_path, FileAccess.READ)
	if f == null:
		return paths
	var rx := RegEx.new()
	rx.compile("^\\s*(local_map_file|global_map_file)\\s*=\\s*\"([^\"]+)\"")
	while not f.eof_reached():
		var line := f.get_line()
		var m := rx.search(line)
		if m != null:
			var raw_map := m.get_string(2).strip_edges()
			if not raw_map.is_empty():
				var disk_map := to_disk_path(raw_map)
				var key := _norm_disk_key(disk_map)
				if not seen.has(key):
					seen[key] = true
					paths.append(disk_map)
	f.close()
	return paths

static func find_scenes_referencing_map(target_map_disk: String) -> Array[String]:
	var matched_res: Array[String] = []
	var target_key := _norm_disk_key(target_map_disk)
	var seen_scenes: Dictionary = {}

	for rel_dir in ["res://scenes/levels", "res://scenes"]:
		var dir_abs := to_disk_path(rel_dir)
		if not DirAccess.dir_exists_absolute(dir_abs):
			continue
		var d := DirAccess.open(dir_abs)
		if d == null:
			continue
		d.list_dir_begin()
		while true:
			var fn := d.get_next()
			if fn.is_empty():
				break
			if d.current_is_dir() or not fn.ends_with(".tscn") or fn.to_lower() == "template_level.tscn":
				continue
			var full := dir_abs.path_join(fn)
			var skey := _norm_disk_key(full)
			if seen_scenes.has(skey):
				continue
			seen_scenes[skey] = true
			for ref_disk in get_scene_referenced_map_disk_paths(full):
				if _norm_disk_key(ref_disk) == target_key:
					matched_res.append(to_res_path(full))
					break
		d.list_dir_end()
	return matched_res

static func find_all_map_backed_scenes() -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for rel_dir in ["res://scenes/levels", "res://scenes"]:
		var dir_abs := to_disk_path(rel_dir)
		if not DirAccess.dir_exists_absolute(dir_abs):
			continue
		var d := DirAccess.open(dir_abs)
		if d == null:
			continue
		d.list_dir_begin()
		while true:
			var fn := d.get_next()
			if fn.is_empty():
				break
			if d.current_is_dir() or not fn.ends_with(".tscn") or fn.to_lower() == "template_level.tscn":
				continue
			var full := dir_abs.path_join(fn)
			var skey := _norm_disk_key(full)
			if seen.has(skey):
				continue
			seen[skey] = true
			if not get_scene_referenced_map_disk_paths(full).is_empty():
				out.append(to_res_path(full))
		d.list_dir_end()
	return out

static func _get_game_dll_fingerprint() -> String:
	for rel in [
		"res://addons/crystal_integration/bin/game.dll",
		"res://addons/crystal_integration/bin/game.so",
		"res://addons/crystal_integration/bin/game.dylib",
		"res://bin/game.dll",
		"res://bin/game.so",
		"res://bin/game.dylib",
	]:
		var abs_p := to_disk_path(rel)
		if FileAccess.file_exists(abs_p):
			return FileAccess.get_sha256(abs_p).to_upper()
	return "NO_DLL"

static func _get_level_composite_fingerprint(layer_map_disk: String, scene_disk: String, dll_hash: String) -> String:
	var layer_hash := FileAccess.get_sha256(layer_map_disk).to_upper() if FileAccess.file_exists(layer_map_disk) else "MISSING_LAYER_MAP"
	var scene_hash := FileAccess.get_sha256(scene_disk).to_upper() if FileAccess.file_exists(scene_disk) else "MISSING_SCENE"
	var layer_key := _norm_disk_key(layer_map_disk)
	var sib_parts: Array[String] = []
	if FileAccess.file_exists(scene_disk):
		for ref_disk in get_scene_referenced_map_disk_paths(scene_disk):
			var ref_key := _norm_disk_key(ref_disk)
			if ref_key == layer_key:
				continue
			var ref_hash := FileAccess.get_sha256(ref_disk).to_upper() if FileAccess.file_exists(ref_disk) else "MISSING"
			sib_parts.append("%s=%s" % [ref_key, ref_hash])
		sib_parts.sort()
	return "%s|%s|%s|%s" % [layer_hash, scene_hash, ";".join(sib_parts), dll_hash]

static func _load_compile_state(state_disk: String) -> Dictionary:
	if not FileAccess.file_exists(state_disk):
		return {}
	var raw := FileAccess.get_file_as_string(state_disk)
	if raw.strip_edges().is_empty():
		return {}
	var parsed = JSON.parse_string(raw)
	return (parsed as Dictionary).duplicate() if parsed is Dictionary else {}

static func _save_compile_state(state_disk: String, state_dict: Dictionary) -> void:
	var parent := state_disk.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var keys := state_dict.keys()
	keys.sort()
	var ordered := {}
	for k in keys:
		ordered[str(k)] = str(state_dict[k])
	var f := FileAccess.open(state_disk, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(ordered, "\t") + "\n")
		f.close()

static func resolve_compiler_cli_script() -> String:
	var explicit := str(ProjectSettings.get_setting(SetupTool.SETTING_MAP_COMPILER_SCRIPT, "")).strip_edges()
	if not explicit.is_empty() and FileAccess.file_exists(explicit):
		return explicit
	if FileAccess.file_exists(PROJECT_COMPILER_CLI):
		return PROJECT_COMPILER_CLI
	return BUILTIN_COMPILER_CLI

static func _invoke_godot_batch_compiler(user_args: Array[String], log_cb: Callable) -> int:
	var godot_exe := OS.get_executable_path()
	var proj_root := ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\")
	var compiler_script := resolve_compiler_cli_script()
	var log_file := OS.get_cache_dir().path_join("solvin_tb_compile_%d_%d.log" % [OS.get_process_id(), Time.get_ticks_msec()])
	if FileAccess.file_exists(log_file):
		DirAccess.remove_absolute(log_file)

	var full_args := PackedStringArray([
		"--headless",
		"--path", proj_root,
		"--log-file", log_file,
		"--script", compiler_script,
		"--",
	])
	for a in user_args:
		full_args.append(a)

	var std_out: Array = []
	var exit_code := OS.execute(godot_exe, full_args, std_out, true)

	if FileAccess.file_exists(log_file):
		var log_content := FileAccess.get_file_as_string(log_file)
		for line in log_content.split("\n", false):
			var trimmed := line.trim_suffix("\r")
			if trimmed.contains("[compile-map]") or trimmed.contains("ERROR:") or trimmed.contains("SCRIPT ERROR:"):
				_emit_log(log_cb, trimmed)
		DirAccess.remove_absolute(log_file)
	else:
		for chunk in std_out:
			for line in str(chunk).split("\n", false):
				var trimmed := line.trim_suffix("\r")
				if not trimmed.is_empty():
					_emit_log(log_cb, trimmed)

	return exit_code

static func _emit_log(log_cb: Callable, message: String) -> void:
	print(message)
	if log_cb.is_valid():
		log_cb.call(message)

## Executes the full TrenchBroom map compilation pipeline (`Update FGD` + `MESS` layer splitting
## + incremental SHA-256 fingerprint check + headless Godot `Level` scene reconstruction).
static func recompile_maps(
	force_rebuild: bool = false,
	from_map: String = "",
	target_name: String = "",
	config_path: String = "",
	log_cb: Callable = Callable()
) -> Dictionary:
	SetupTool.update_fgd(false)

	var cfg := parse_map_layers_config(config_path)
	var state_disk := to_disk_path(STATE_FILE_REL)
	var compiled_scenes: Array[String] = []

	var master_map_res := str(cfg.get("master_map", "")).strip_edges()
	if master_map_res.is_empty() and FileAccess.file_exists("res://maps"):
		# Discover a primary master .map if map_layers.yml wasn't explicitly written
		var maps_dir := DirAccess.open(to_disk_path("res://maps"))
		if maps_dir != null:
			maps_dir.list_dir_begin()
			while true:
				var fn := maps_dir.get_next()
				if fn.is_empty():
					break
				if not maps_dir.current_is_dir() and fn.ends_with(".map"):
					master_map_res = "res://maps/" + fn
					break
			maps_dir.list_dir_end()

	var master_map_disk := to_disk_path(master_map_res) if not master_map_res.is_empty() else ""
	var source_map_disk := to_disk_path(from_map) if not from_map.strip_edges().is_empty() else master_map_disk

	if source_map_disk.is_empty() or not FileAccess.file_exists(source_map_disk):
		var map_scenes := find_all_map_backed_scenes()
		if map_scenes.is_empty():
			var err_msg := "[RecompileMaps] No source .map file or map-backed .tscn scenes found."
			_emit_log(log_cb, err_msg)
			return {"ok": false, "error": err_msg, "compiled_scenes": compiled_scenes}
		_emit_log(log_cb, "[RecompileMaps] Recompiling %d map-backed scene(s)..." % map_scenes.size())
		var ec_all := _invoke_godot_batch_compiler(map_scenes, log_cb)
		return {"ok": ec_all == 0, "compiled_scenes": map_scenes if ec_all == 0 else []}

	var out_maps_dir_disk := to_disk_path(str(cfg.get("output_maps_dir", "res://maps/layers")))
	var levels_dir_disk := to_disk_path(str(cfg.get("levels_scene_dir", "res://scenes/levels")))
	DirAccess.make_dir_recursive_absolute(out_maps_dir_disk)
	DirAccess.make_dir_recursive_absolute(levels_dir_disk)

	var norm_from := _norm_disk_key(source_map_disk)
	var norm_master := _norm_disk_key(master_map_disk) if not master_map_disk.is_empty() else ""
	var norm_out_dir := _norm_disk_key(out_maps_dir_disk).trim_suffix("/") + "/"

	# 1. Single already-split layer map (`maps/layers/<slug>.map`)
	if not from_map.strip_edges().is_empty() and norm_from.begins_with(norm_out_dir):
		var single_slug := convert_to_level_slug(source_map_disk)
		var map_res := to_res_path(source_map_disk)
		var dest_scene_disk := levels_dir_disk.path_join(single_slug + ".tscn")
		var scene_res := to_res_path(dest_scene_disk)
		var levels_cfg := cfg.get("levels", {}) as Dictionary
		var adj := str((levels_cfg[single_slug] as Dictionary).get("adjacent_levels", "")) if levels_cfg.has(single_slug) else ""
		var persist := "1" if (levels_cfg.has(single_slug) and bool((levels_cfg[single_slug] as Dictionary).get("persistent_level", false))) else "0"
		_emit_log(log_cb, "[RecompileMaps] Reconstructing split Level '%s'..." % single_slug)
		var ec_single := _invoke_godot_batch_compiler(["--split-batch", "%s|%s|%s|%s|%s" % [single_slug, map_res, scene_res, adj, persist]], log_cb)
		if ec_single == 0:
			var st := _load_compile_state(state_disk)
			st[single_slug] = _get_level_composite_fingerprint(source_map_disk, dest_scene_disk, _get_game_dll_fingerprint())
			_save_compile_state(state_disk, st)
			compiled_scenes.append(scene_res)
		return {"ok": ec_single == 0, "compiled_scenes": compiled_scenes}

	# 2. Non-master sibling/standalone `.map`
	if not from_map.strip_edges().is_empty() and norm_from != norm_master:
		var ref_scenes := find_scenes_referencing_map(source_map_disk)
		if not ref_scenes.is_empty():
			_emit_log(log_cb, "[RecompileMaps] Reconstructing %d scene(s) referencing '%s'..." % [ref_scenes.size(), to_res_path(source_map_disk)])
			var ec_ref := _invoke_godot_batch_compiler(ref_scenes, log_cb)
			if ec_ref == 0:
				var st := _load_compile_state(state_disk)
				var dll_h := _get_game_dll_fingerprint()
				for sc_res in ref_scenes:
					var sc_disk := to_disk_path(sc_res)
					var sc_slug := convert_to_level_slug(sc_res)
					var lmap := out_maps_dir_disk.path_join(sc_slug + ".map")
					if FileAccess.file_exists(lmap):
						st[sc_slug] = _get_level_composite_fingerprint(lmap, sc_disk, dll_h)
					compiled_scenes.append(sc_res)
				_save_compile_state(state_disk, st)
			return {"ok": ec_ref == 0, "compiled_scenes": compiled_scenes}

		var standalone_slug := convert_to_level_slug(source_map_disk)
		_emit_log(log_cb, "[RecompileMaps] Compiling standalone map scene '%s'..." % standalone_slug)
		var ec_st := _invoke_godot_batch_compiler([standalone_slug], log_cb)
		return {"ok": ec_st == 0, "compiled_scenes": [standalone_slug] if ec_st == 0 else []}

	# 3. Master continuous map mode: merge explicit `levels:` + auto-discovered `_tb_layer` layers
	var target_levels: Dictionary = {}
	var target_slug_filter := convert_to_level_slug(target_name) if not target_name.strip_edges().is_empty() else ""
	var explicit_levels := cfg.get("levels", {}) as Dictionary
	for slug in explicit_levels.keys():
		if not target_slug_filter.is_empty() and target_slug_filter != str(slug):
			continue
		var ent := explicit_levels[slug] as Dictionary
		target_levels[str(slug)] = {
			"slug": str(slug),
			"layers": str(ent.get("layers", "")),
			"adjacent_levels": str(ent.get("adjacent_levels", "")),
			"persistent_level": bool(ent.get("persistent_level", false)),
		}

	if bool(cfg.get("auto_discover_layers", true)):
		for dl in discover_trenchbroom_layers(source_map_disk):
			var slug := str(dl["slug"])
			if not target_slug_filter.is_empty() and target_slug_filter != slug:
				continue
			if not target_levels.has(slug):
				target_levels[slug] = {
					"slug": slug,
					"layers": str(dl["name"]),
					"adjacent_levels": "",
					"persistent_level": false,
				}
			elif str((target_levels[slug] as Dictionary).get("layers", "")).strip_edges().is_empty():
				(target_levels[slug] as Dictionary)["layers"] = str(dl["name"])

	if target_levels.is_empty():
		var fallback_slug := convert_to_level_slug(source_map_disk)
		_emit_log(log_cb, "[RecompileMaps] No named TrenchBroom layers in %s; compiling single scene '%s'..." % [to_res_path(source_map_disk), fallback_slug])
		var ec_fb := _invoke_godot_batch_compiler([fallback_slug], log_cb)
		return {"ok": ec_fb == 0, "compiled_scenes": [fallback_slug] if ec_fb == 0 else []}

	var mess_exe := SetupTool.resolve_mess_executable()
	if not FileAccess.file_exists(mess_exe):
		var miss_msg := "[RecompileMaps] MESS executable not found at '%s'. Run 'Project -> Tools -> Setup Trenchbroom' first." % mess_exe
		_emit_log(log_cb, miss_msg)
		return {"ok": false, "error": miss_msg, "compiled_scenes": compiled_scenes}

	var temp_dir := OS.get_cache_dir().path_join("solvin_mess_split_%d_%d" % [OS.get_process_id(), Time.get_ticks_msec()])
	DirAccess.make_dir_recursive_absolute(temp_dir)

	var compile_state := _load_compile_state(state_disk)
	var dll_hash := _get_game_dll_fingerprint()
	var batch_specs: Array[String] = ["--split-batch"]
	var compiled_slugs: Array[String] = []

	for slug_key in target_levels.keys():
		var slug := str(slug_key)
		var spec := target_levels[slug] as Dictionary
		var layer_filter := str(spec.get("layers", "")).strip_edges()
		if layer_filter.is_empty():
			continue

		var dest_map_disk := out_maps_dir_disk.path_join(slug + ".map")
		var dest_scene_disk := levels_dir_disk.path_join(slug + ".tscn")
		var temp_map_disk := temp_dir.path_join(slug + ".map")

		_emit_log(log_cb, "[MESS] Extracting layer(s) '%s' -> maps/layers/%s.map ..." % [layer_filter, slug])
		var mess_out: Array = []
		var mess_args := PackedStringArray([
			"-log", "error",
			"-noomittedlayers",
			"-onlyvisgroups", layer_filter,
			"-convert", source_map_disk, temp_map_disk,
		])
		var mess_code := OS.execute(mess_exe, mess_args, mess_out, true)
		if mess_code != 0 or not FileAccess.file_exists(temp_map_disk):
			_cleanup_dir(temp_dir)
			var err_mess := "[RecompileMaps] MESS failed extracting layer(s) '%s' (exit code %d)." % [layer_filter, mess_code]
			_emit_log(log_cb, err_mess)
			return {"ok": false, "error": err_mess, "compiled_scenes": compiled_scenes}

		var map_changed := true
		if FileAccess.file_exists(dest_map_disk):
			if FileAccess.get_sha256(dest_map_disk) == FileAccess.get_sha256(temp_map_disk):
				map_changed = false

		if map_changed:
			var bytes := FileAccess.get_file_as_bytes(temp_map_disk)
			var out_f := FileAccess.open(dest_map_disk, FileAccess.WRITE)
			if out_f != null:
				out_f.store_buffer(bytes)
				out_f.close()
			_emit_log(log_cb, "  -> Updated maps/layers/%s.map" % slug)
		else:
			_emit_log(log_cb, "  -> Unchanged maps/layers/%s.map (SHA-256 match)" % slug)

		var scene_exists := FileAccess.file_exists(dest_scene_disk)
		var current_fp := _get_level_composite_fingerprint(dest_map_disk, dest_scene_disk, dll_hash)
		var saved_fp := str(compile_state.get(slug, ""))
		var state_mismatch := saved_fp.is_empty() or saved_fp != current_fp

		if map_changed or (not scene_exists) or state_mismatch or force_rebuild:
			var map_res := to_res_path(dest_map_disk)
			var scene_res := to_res_path(dest_scene_disk)
			var persist_flag := "1" if bool(spec.get("persistent_level", false)) else "0"
			batch_specs.append("%s|%s|%s|%s|%s" % [
				slug,
				map_res,
				scene_res,
				str(spec.get("adjacent_levels", "")),
				persist_flag,
			])
			compiled_slugs.append(slug)
			compiled_scenes.append(scene_res)

	_cleanup_dir(temp_dir)

	if compiled_slugs.is_empty():
		_emit_log(log_cb, "[RecompileMaps] All %d split level scene(s) are already up to date! (Click 'Force Rebuild All' to rebuild anyway.)" % target_levels.size())
		return {
			"ok": true,
			"up_to_date": true,
			"total_levels": target_levels.size(),
			"compiled_scenes": compiled_scenes,
		}

	_emit_log(log_cb, "[Godot] Reconstructing %d level scene(s) via top-level Level#rebuild..." % compiled_slugs.size())
	var batch_exit := _invoke_godot_batch_compiler(batch_specs, log_cb)
	if batch_exit != 0:
		var err_batch := "[RecompileMaps] Headless Godot batch compilation failed with exit code %d." % batch_exit
		_emit_log(log_cb, err_batch)
		return {"ok": false, "error": err_batch, "compiled_scenes": []}

	for slug in compiled_slugs:
		var dmap := out_maps_dir_disk.path_join(slug + ".map")
		var dscn := levels_dir_disk.path_join(slug + ".tscn")
		compile_state[slug] = _get_level_composite_fingerprint(dmap, dscn, dll_hash)
	_save_compile_state(state_disk, compile_state)

	_emit_log(log_cb, "[RecompileMaps] Successfully split and reconstructed %d level scene(s)!" % compiled_slugs.size())
	return {
		"ok": true,
		"up_to_date": false,
		"total_levels": target_levels.size(),
		"compiled_scenes": compiled_scenes,
	}

static func _cleanup_dir(dir_abs: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_abs):
		return
	var d := DirAccess.open(dir_abs)
	if d != null:
		d.list_dir_begin()
		while true:
			var fn := d.get_next()
			if fn.is_empty():
				break
			if fn == "." or fn == "..":
				continue
			var full := dir_abs.path_join(fn)
			if d.current_is_dir():
				_cleanup_dir(full)
			else:
				DirAccess.remove_absolute(full)
		d.list_dir_end()
	DirAccess.remove_absolute(dir_abs)

# ==============================================================================
# Interactive Non-Blocking Editor UI (`Project -> Tools -> Recompile Map Files`)
# ==============================================================================

func start_recompile_maps(force_rebuild: bool = false) -> void:
	_ensure_dialog()
	if _is_running:
		_dialog.popup_centered()
		return

	_log_box.clear()
	_progress_bar.indeterminate = true
	_progress_bar.value = 0.0
	_force_btn.disabled = true
	_close_btn.disabled = true
	_status_label.text = "Splitting TrenchBroom layers & recompiling modified Level scenes..." if not force_rebuild else "Force-rebuilding all TrenchBroom layers & Level scenes..."
	_dialog.popup_centered()

	_is_running = true
	_worker_done = false
	_last_result = {}
	set_process(true)

	_worker_thread = Thread.new()
	_worker_thread.start(_thread_entry.bind(force_rebuild))

func _thread_entry(force_rebuild: bool) -> void:
	var res := recompile_maps(force_rebuild, "", "", "", _on_worker_log)
	_mutex.lock()
	_last_result = res
	_worker_done = true
	_mutex.unlock()

func _on_worker_log(line: String) -> void:
	_mutex.lock()
	_pending_logs.append(line)
	_current_status = line
	_mutex.unlock()

func _process(_delta: float) -> void:
	if not _is_running:
		set_process(false)
		return

	var logs_snapshot: Array[String] = []
	var status_snapshot := ""
	var finished := false
	var res_snapshot: Dictionary = {}

	_mutex.lock()
	if not _pending_logs.is_empty():
		logs_snapshot = _pending_logs.duplicate()
		_pending_logs.clear()
	status_snapshot = _current_status
	finished = _worker_done
	if finished:
		res_snapshot = _last_result.duplicate(true)
	_mutex.unlock()

	for line in logs_snapshot:
		_log_box.append_text(line + "\n")
	if not status_snapshot.is_empty():
		_status_label.text = status_snapshot

	if finished:
		if _worker_thread != null:
			_worker_thread.wait_to_finish()
			_worker_thread = null
		_is_running = false
		set_process(false)
		_progress_bar.indeterminate = false
		_progress_bar.value = 100.0
		_force_btn.disabled = false
		_close_btn.disabled = false

		var ok := bool(res_snapshot.get("ok", false))
		var rebuilt_list: Array = res_snapshot.get("compiled_scenes", [])
		if ok:
			if rebuilt_list.is_empty():
				_status_label.text = "All split level scenes are already up to date!"
			else:
				_status_label.text = "Successfully recompiled %d level scene(s)!" % rebuilt_list.size()
			_refresh_editor_after_compile(rebuilt_list)
		else:
			_status_label.text = "Map compilation reported an error."

func _refresh_editor_after_compile(compiled_scenes: Array) -> void:
	if editor_interface_ref == null or not is_instance_valid(editor_interface_ref):
		return
	if editor_interface_ref.has_method("get_resource_filesystem"):
		var fs = editor_interface_ref.call("get_resource_filesystem")
		if fs != null and fs.has_method("scan"):
			fs.call("scan")
	if not compiled_scenes.is_empty() and editor_interface_ref.has_method("get_edited_scene_root"):
		var edited_root: Node = editor_interface_ref.call("get_edited_scene_root")
		if edited_root != null and not edited_root.scene_file_path.is_empty():
			if edited_root.scene_file_path in compiled_scenes and editor_interface_ref.has_method("reload_scene_from_path"):
				editor_interface_ref.call_deferred("reload_scene_from_path", edited_root.scene_file_path)

func _ensure_dialog() -> void:
	if _dialog != null and is_instance_valid(_dialog):
		return
	_dialog = Window.new()
	_dialog.title = "Recompile Map Files (MESS + Godot)"
	_dialog.size = Vector2i(640, 340)
	_dialog.min_size = Vector2i(500, 260)
	_dialog.transient = true
	_dialog.exclusive = false
	_dialog.close_requested.connect(func() -> void:
		if not _is_running and _dialog != null and is_instance_valid(_dialog):
			_dialog.hide()
	)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_dialog.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	vbox.add_child(_progress_bar)

	_log_box = RichTextLabel.new()
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.scroll_following = true
	_log_box.selection_enabled = true
	vbox.add_child(_log_box)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	_force_btn = Button.new()
	_force_btn.text = "Force Rebuild All"
	_force_btn.pressed.connect(func() -> void:
		if not _is_running:
			start_recompile_maps(true)
	)
	btn_row.add_child(_force_btn)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	_close_btn.pressed.connect(func() -> void:
		if not _is_running and _dialog != null and is_instance_valid(_dialog):
			_dialog.hide()
	)
	btn_row.add_child(_close_btn)

	add_child(_dialog)

func _exit_tree() -> void:
	if _worker_thread != null:
		_worker_thread.wait_to_finish()
		_worker_thread = null
