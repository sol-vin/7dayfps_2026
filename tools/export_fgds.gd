@tool
extends SceneTree
## Runs all TrenchBroom & FuncGodot FGD exporters headlessly after `game.dll` is loaded.

var _ran: bool = false
var _wait_frames: int = 0
var _exit_code: int = 0

func _process(_delta: float) -> bool:
	if not _ran:
		_ran = true
		var setup_script: Script = load("res://addons/solvin-trenchbroom/scripts/trenchbroom_setup.gd")
		var fgd_registry: Script = load("res://addons/solvin-trenchbroom/scripts/fgd_registry.gd")
		if setup_script == null or fgd_registry == null:
			printerr("[export-fgds] Could not load solvin-trenchbroom scripts.")
			_exit_code = 1
			return false

		var master_ings = load("res://resources/master_ingredients.tres")
		if master_ings != null and master_ings.has_method("run_fgd_sync"):
			print("[export-fgds] Syncing master_ingredients.tres -> fgd/7dayfps_fgd.tres...")
			master_ings.call("run_fgd_sync")
			ResourceSaver.save(master_ings, "res://resources/master_ingredients.tres")

		setup_script.call("register_project_settings")
		fgd_registry.call("register_fgd", "res://addons/solvin-trenchbroom/fgd/solvin_trenchbroom_fgd.tres", 0)

		var game_name := str(setup_script.call("resolve_game_name"))
		var editor_game_dir := ProjectSettings.globalize_path("res://editor/games/" + game_name)
		DirAccess.make_dir_recursive_absolute(editor_game_dir)

		print("[export-fgds] Running SolvinTrenchbroomSetup.configure_trenchbroom_environment() for '%s'..." % game_name)
		var env_res: Dictionary = setup_script.call("configure_trenchbroom_environment")
		if not bool(env_res.get("ok", false)):
			printerr("[export-fgds] configure_trenchbroom_environment failed: ", env_res.get("error", "unknown"))
			_exit_code = 1
			return false

		print("[export-fgds] Running SolvinTrenchbroomSetup.update_fgd(true)...")
		var upd_res: Dictionary = setup_script.call("update_fgd", true)
		if not bool(upd_res.get("ok", false)):
			printerr("[export-fgds] update_fgd failed: ", upd_res.get("error", "unknown"))
			_exit_code = 1
			return false

		var master_fgd = fgd_registry.call("get_master_fgd", true)
		if master_fgd != null and master_fgd.has_method("do_export_file"):
			print("[export-fgds] Running SolvinMasterFGDFile.do_export_file -> %s..." % editor_game_dir)
			master_fgd.call("do_export_file", 0, editor_game_dir)

		print("[export-fgds] All FGD exporters completed successfully (%d definitions)!" % int(upd_res.get("entity_count", 0)))
		return false

	_wait_frames += 1
	if _wait_frames >= 2:
		quit(_exit_code)
		return true
	return false
