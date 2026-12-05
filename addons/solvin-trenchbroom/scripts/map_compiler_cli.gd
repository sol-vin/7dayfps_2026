@tool
extends SceneTree
## Generic headless CLI map & split-level compiler provided by `solvin-trenchbroom`.
##
## Modes:
##   1. `--recompile-all [--force] [--from-map <path>] [--target <slug>] [--config <yml>]`:
##      Runs `SolvinTrenchbroomMapRecompiler.recompile_maps(...)` end-to-end (MESS + Godot).
##   2. `--split-batch <slug|map_res|scene_res|adj_csv|persistent> ...`:
##      Opens or scaffolds each `Level` `.tscn`, runs top-level `Level#rebuild()`, strips
##      transient `MultiMeshInstance3D` children, and saves the compiled `.tscn`.
##   3. `<scene_name> [scene_name_2 ...]`:
##      Opens one or more existing `.tscn` scenes and runs `Level#rebuild()` / `FuncGodotMap#build()`.

const SetupTool := preload("res://addons/solvin-trenchbroom/scripts/trenchbroom_setup.gd")
const MapRecompiler := preload("res://addons/solvin-trenchbroom/scripts/map_recompiler.gd")

var _args: PackedStringArray = PackedStringArray()
var _done: bool = false
var _pending_quit: bool = false
var _quit_wait_frames: int = 0
var _exit_code: int = 0

func _init() -> void:
	_args = OS.get_cmdline_user_args()
	if _args.is_empty():
		print("[compile-map] Usage: godot --headless --script res://addons/solvin-trenchbroom/scripts/map_compiler_cli.gd -- <--recompile-all | --split-batch ... | scene_name>")
		quit(1)
	if root != null:
		root.set_meta("is_map_compiler", true)

func _resolve_scene_path(target: String) -> String:
	var scene_path := target.strip_edges()
	if not scene_path.begins_with("res://"):
		if FileAccess.file_exists("res://scenes/levels/" + scene_path + ".tscn"):
			scene_path = "res://scenes/levels/" + scene_path + ".tscn"
		elif FileAccess.file_exists("res://scenes/" + scene_path + ".tscn"):
			scene_path = "res://scenes/" + scene_path + ".tscn"
		elif FileAccess.file_exists("res://" + scene_path):
			scene_path = "res://" + scene_path
	return scene_path

func _collect_top_level_rebuild_roots(curr: Node, out: Array[Node]) -> void:
	if curr == null or not is_instance_valid(curr):
		return
	var cls := curr.get_class()
	if cls == "Level" or curr.is_class("Level"):
		out.append(curr)
		return
	for ch in curr.get_children():
		_collect_top_level_rebuild_roots(ch, out)

func _collect_func_godot_maps(curr: Node, out: Array[Node]) -> void:
	if curr == null or not is_instance_valid(curr):
		return
	if (curr.has_method("verify") or curr.has_method("verify_and_build")) and curr.has_method("clear_children") and curr.has_method("build"):
		out.append(curr)
		return
	for ch in curr.get_children():
		_collect_func_godot_maps(ch, out)

func _create_default_map_node() -> Node3D:
	var m := Node3D.new()
	m.name = "Map"
	if ResourceLoader.exists("res://scripts/map.gd"):
		m.set_script(load("res://scripts/map.gd"))
	else:
		m.set_script(load("res://addons/solvin-trenchbroom/scripts/trenchbroom_map.gd"))
	var ms_path := str(ProjectSettings.get_setting(
		"func_godot/default_map_settings",
		"res://addons/func_godot/func_godot_default_map_settings.tres"
	))
	if ResourceLoader.exists(ms_path):
		m.set("map_settings", load(ms_path))
	return m

func _strip_transient_scatter_nodes(node: Node) -> void:
	if node == null:
		return
	var is_scatter_host := (
		node.is_in_group("surface_scatters")
		or node.is_in_group("grass_scatters")
		or node.is_in_group("flower_scatters")
		or node.is_in_group("trees_scatters")
	)
	if is_scatter_host:
		var to_strip: Array[Node] = []
		for ch in node.get_children():
			if ch is MultiMeshInstance3D or ch.name.contains("MultiMesh") or ch.name.ends_with("CollisionBody") or ch.name.ends_with("InteractBody"):
				to_strip.append(ch)
		for ch in to_strip:
			ch.owner = null
			node.remove_child(ch)
			ch.free()
	else:
		for ch in node.get_children():
			_strip_transient_scatter_nodes(ch)

func _compile_split_level_spec(spec: String) -> bool:
	var parts := spec.split("|")
	if parts.size() < 3:
		printerr("[compile-map] Malformed --split-batch spec: ", spec)
		return false

	var slug := parts[0].strip_edges()
	var map_res := parts[1].strip_edges()
	var scene_res := parts[2].strip_edges()
	var adj_csv := parts[3].strip_edges() if parts.size() > 3 else ""
	var is_persistent := (parts[4].strip_edges() == "1") if parts.size() > 4 else false

	if not FileAccess.file_exists(map_res):
		printerr("[compile-map] Extracted map file not found: ", map_res)
		return false

	var scene_dir := scene_res.get_base_dir()
	if not DirAccess.dir_exists_absolute(scene_dir):
		DirAccess.make_dir_recursive_absolute(scene_dir)

	var inst: Node = null
	if FileAccess.file_exists(scene_res) and ResourceLoader.exists(scene_res):
		var existing_packed: PackedScene = load(scene_res)
		if existing_packed != null:
			inst = existing_packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)

	if inst == null:
		print("[compile-map] Auto-scaffolding new Level scene: ", scene_res)
		if ResourceLoader.exists("res://scenes/levels/template_level.tscn"):
			var tmpl: PackedScene = load("res://scenes/levels/template_level.tscn")
			inst = tmpl.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		else:
			inst = ClassDB.instantiate("Level") if ClassDB.class_exists("Level") else Node3D.new()
			var m := _create_default_map_node()
			inst.add_child(m)
			m.owner = inst
		inst.name = slug

	edited_scene_root = inst
	root.add_child(inst)

	var top_levels: Array[Node] = []
	_collect_top_level_rebuild_roots(inst, top_levels)
	var level_node: Node = top_levels[0] if not top_levels.is_empty() else inst

	if "scene_path" in level_node:
		level_node.set("scene_path", scene_res)
	if not adj_csv.is_empty() and "adjacent_levels" in level_node:
		var adj_arr := PackedStringArray()
		for item in adj_csv.split(",", false):
			var trimmed := item.strip_edges()
			if not trimmed.is_empty():
				adj_arr.append(trimmed)
		level_node.set("adjacent_levels", adj_arr)
	if is_persistent and "persistent_level" in level_node:
		level_node.set("persistent_level", true)

	var primary_map: Node = level_node.get_node_or_null("Map")
	if primary_map == null and level_node != inst:
		primary_map = inst.get_node_or_null("Map")
	if primary_map == null:
		var m := _create_default_map_node()
		level_node.add_child(m)
		level_node.move_child(m, 0)
		m.owner = inst
		primary_map = m
	primary_map.set("local_map_file", map_res)

	if level_node.has_method("rebuild"):
		print("[compile-map] Reconstructing split Level '", slug, "' (", map_res, " -> ", scene_res, ")...")
		level_node.call("rebuild")
	elif inst.has_method("rebuild"):
		print("[compile-map] Reconstructing root RebuildHandler '", slug, "' (", scene_res, ")...")
		inst.call("rebuild")
	else:
		var maps: Array[Node] = []
		_collect_func_godot_maps(inst, maps)
		for mn in maps:
			mn.call("build")

	_strip_transient_scatter_nodes(inst)
	var out_packed := PackedScene.new()
	out_packed.pack(inst)
	var save_err := ResourceSaver.save(out_packed, scene_res)
	out_packed = null
	edited_scene_root = null
	inst.queue_free()

	if save_err != OK:
		printerr("[compile-map] Failed saving ", scene_res, " (error ", save_err, ")")
		return false

	print("[compile-map] Saved compiled Level scene to ", scene_res)
	return true

func _compile_existing_scene(target: String) -> bool:
	var scene_path := _resolve_scene_path(target)
	if not ResourceLoader.exists(scene_path):
		printerr("[compile-map] Scene not found: ", scene_path)
		return false

	var packed: PackedScene = load(scene_path)
	var inst: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	edited_scene_root = inst
	root.add_child(inst)

	var top_levels: Array[Node] = []
	_collect_top_level_rebuild_roots(inst, top_levels)

	if not top_levels.is_empty():
		for lvl in top_levels:
			print("[compile-map] Running top-level Level#rebuild on '", lvl.name, "' in ", scene_path, "...")
			lvl.call("rebuild")
	elif inst.has_method("rebuild"):
		inst.call("rebuild")
	else:
		var maps: Array[Node] = []
		_collect_func_godot_maps(inst, maps)
		for mn in maps:
			mn.call("build")

	_strip_transient_scatter_nodes(inst)
	var out_packed := PackedScene.new()
	out_packed.pack(inst)
	var save_err := ResourceSaver.save(out_packed, scene_path)
	out_packed = null
	edited_scene_root = null
	inst.queue_free()

	if save_err != OK:
		printerr("[compile-map] Failed saving ", scene_path, " (error ", save_err, ")")
		return false

	print("[compile-map] Saved compiled scene to ", scene_path)
	return true

func _run_recompile_all_cli() -> bool:
	var force := false
	var from_map := ""
	var target := ""
	var config_path := ""
	var i := 1
	while i < _args.size():
		var arg := _args[i]
		match arg:
			"--force", "-f":
				force = true
			"--from-map":
				if i + 1 < _args.size():
					i += 1
					from_map = _args[i]
			"--target":
				if i + 1 < _args.size():
					i += 1
					target = _args[i]
			"--config":
				if i + 1 < _args.size():
					i += 1
					config_path = _args[i]
		i += 1
	var res := MapRecompiler.recompile_maps(force, from_map, target, config_path)
	return bool(res.get("ok", false))

func _process(_delta: float) -> bool:
	if _pending_quit:
		_quit_wait_frames += 1
		if _quit_wait_frames >= 2:
			quit(_exit_code)
			return true
		return false

	if _done:
		return false
	_done = true

	if _args[0] == "--recompile-all":
		_exit_code = 0 if _run_recompile_all_cli() else 1
		_pending_quit = true
		return false

	SetupTool.update_fgd(false)

	var all_ok := true
	if _args[0] == "--split-batch":
		for i in range(1, _args.size()):
			if not _compile_split_level_spec(_args[i]):
				all_ok = false
	else:
		for i in range(0, _args.size()):
			if not _compile_existing_scene(_args[i]):
				all_ok = false

	_exit_code = 0 if all_ok else 1
	_pending_quit = true
	return false
