@tool
extends SceneTree
## Headless CLI map & batch split-level compiler and in-engine test runner for 7dayfps_2026.
##
## Modes:
##   1. `--test`: Instantiates `MainNode` and runs `MainNode.run_all_editor_tests()`.
##   2. `--split-batch <slug|map_res|scene_res|adj_csv|persistent> ...`:
##      Opens or scaffolds `scenes/levels/<slug>.tscn`, runs `Level.rebuild()`, and saves each `.tscn`.
##   3. `<scene_name> [scene_name_2 ...]`: Opens existing `.tscn` scene(s) and runs `Level.rebuild()`.

var _args: PackedStringArray = PackedStringArray()
var _done: bool = false
var _pending_quit: bool = false
var _quit_wait_frames: int = 0
var _test_node: Node = null
var _exit_code: int = 0

func _init() -> void:
	_args = OS.get_cmdline_user_args()
	if _args.is_empty():
		print("[compile-map] Usage: godot --headless --script scripts/compile-map.gd -- <scene_name | --split-batch ... | --test>")
		quit(1)
	if _args[0] != "--test" and root != null:
		root.set_meta("is_map_compiler", true)

func _export_fgd_once() -> void:
	var setup_script_path := "res://addons/solvin-trenchbroom/scripts/trenchbroom_setup.gd"
	if ResourceLoader.exists(setup_script_path):
		var setup_script = load(setup_script_path)
		if setup_script != null and setup_script.has_method("update_fgd"):
			setup_script.call("update_fgd", false)
			return
	var fgd_res = load("res://addons/solvin-trenchbroom/fgd/solvin_master_fgd.tres")
	if fgd_res != null and fgd_res.has_method("export_button"):
		fgd_res.call("export_button")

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
			inst = ClassDB.instantiate("Level")
			var m := Node3D.new()
			m.name = "Map"
			m.set_script(load("res://scripts/map.gd"))
			m.set("map_settings", load("res://addons/func_godot/func_godot_default_map_settings.tres"))
			inst.add_child(m)
			m.owner = inst
		inst.name = slug

	edited_scene_root = inst
	root.add_child(inst)

	var top_levels: Array[Node] = []
	_collect_top_level_rebuild_roots(inst, top_levels)
	var level_node: Node = top_levels[0] if not top_levels.is_empty() else inst

	level_node.set("scene_path", scene_res)
	if not adj_csv.is_empty():
		var adj_arr := PackedStringArray()
		for item in adj_csv.split(",", false):
			var trimmed := item.strip_edges()
			if not trimmed.is_empty():
				adj_arr.append(trimmed)
		level_node.set("adjacent_levels", adj_arr)
	if is_persistent:
		level_node.set("persistent_level", true)

	var primary_map: Node = level_node.get_node_or_null("Map")
	if primary_map == null and level_node != inst:
		primary_map = inst.get_node_or_null("Map")
	if primary_map == null:
		var m := Node3D.new()
		m.name = "Map"
		m.set_script(load("res://scripts/map.gd"))
		m.set("map_settings", load("res://addons/func_godot/func_godot_default_map_settings.tres"))
		level_node.add_child(m)
		level_node.move_child(m, 0)
		m.owner = inst
		primary_map = m
	primary_map.set("local_map_file", map_res)

	if level_node.has_method("rebuild"):
		level_node.call("rebuild")
	elif inst.has_method("rebuild"):
		inst.call("rebuild")
	else:
		var maps: Array[Node] = []
		_collect_func_godot_maps(inst, maps)
		for mn in maps:
			mn.call("build")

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
			lvl.call("rebuild")
	elif inst.has_method("rebuild"):
		inst.call("rebuild")
	else:
		var maps: Array[Node] = []
		_collect_func_godot_maps(inst, maps)
		for mn in maps:
			mn.call("build")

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

func _process(_delta: float) -> bool:
	if _pending_quit:
		_quit_wait_frames += 1
		if _quit_wait_frames >= 2:
			quit(_exit_code)
			return true
		return false

	if _args[0] == "--test" and _test_node == null and not _done:
		if root != null:
			root.size = Vector2i(1152, 648)
		if not ClassDB.class_exists("MainNode"):
			printerr("[compile-map] FATAL: MainNode Crystal class not registered in ClassDB.")
			_exit_code = 1
			_pending_quit = true
			return false
		_test_node = ClassDB.instantiate("MainNode")
		root.add_child(_test_node)
		return false

	if _done:
		return false
	_done = true

	if _args[0] == "--test":
		_test_node.call("run_all_editor_tests")
		var failed: int = int(_test_node.get_meta("test_failed_count", 0))
		root.remove_child(_test_node)
		_test_node.free()
		_test_node = null
		_exit_code = 1 if failed > 0 else 0
		_pending_quit = true
		return false

	if root != null:
		root.set_meta("is_map_compiler", true)

	if not ClassDB.class_exists("Level") or not ClassDB.class_exists("WorldSpawn"):
		printerr("[compile-map] FATAL: Native Crystal GDExtension classes (Level/WorldSpawn) failed to load; aborting.")
		_exit_code = 1
		_pending_quit = true
		return false

	_export_fgd_once()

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
