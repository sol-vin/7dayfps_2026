@tool
class_name SolvinTrenchbroomEditorPlugin extends EditorPlugin
## EditorPlugin for `solvin-trenchbroom`.
##
## Registers the central `SolvinTrenchbroomFGDRegistry`, initializes `solvin_trenchbroom/*`
## ProjectSettings, and adds `Setup Trenchbroom`, `Update FGD`, and `Recompile Map Files`
## to Godot's `Project -> Tools` menu.

const TOOL_SETUP_TRENCHBROOM := "Setup Trenchbroom"
const TOOL_UPDATE_FGD := "Update FGD"
const TOOL_RECOMPILE_MAPS := "Recompile Map Files"

const CORE_FGD_PATH := "res://addons/solvin-trenchbroom/fgd/solvin_trenchbroom_fgd.tres"
const FGDRegistry := preload("res://addons/solvin-trenchbroom/scripts/fgd_registry.gd")
const TrenchbroomSetupScript := preload("res://addons/solvin-trenchbroom/scripts/trenchbroom_setup.gd")
const MapRecompilerScript := preload("res://addons/solvin-trenchbroom/scripts/map_recompiler.gd")

var _setup_helper: Node = null
var _recompile_helper: Node = null


func _enter_tree() -> void:
	TrenchbroomSetupScript.register_project_settings()
	FGDRegistry.register_fgd(CORE_FGD_PATH, 0)
	add_tool_menu_item(TOOL_SETUP_TRENCHBROOM, _on_setup_trenchbroom)
	add_tool_menu_item(TOOL_UPDATE_FGD, _on_update_fgd)
	add_tool_menu_item(TOOL_RECOMPILE_MAPS, _on_recompile_map_files)


func _exit_tree() -> void:
	remove_tool_menu_item(TOOL_SETUP_TRENCHBROOM)
	remove_tool_menu_item(TOOL_UPDATE_FGD)
	remove_tool_menu_item(TOOL_RECOMPILE_MAPS)
	if not get_editor_interface().is_plugin_enabled("solvin-trenchbroom"):
		FGDRegistry.unregister_fgd(CORE_FGD_PATH)
	if _setup_helper != null and is_instance_valid(_setup_helper):
		_setup_helper.queue_free()
		_setup_helper = null
	if _recompile_helper != null and is_instance_valid(_recompile_helper):
		_recompile_helper.queue_free()
		_recompile_helper = null


func _ensure_setup_helper() -> Node:
	if _setup_helper != null and is_instance_valid(_setup_helper):
		return _setup_helper
	_setup_helper = TrenchbroomSetupScript.new()
	_setup_helper.name = "SolvinTrenchbroomSetupHelper"
	var base_ctrl := get_editor_interface().get_base_control()
	if base_ctrl != null:
		base_ctrl.add_child(_setup_helper)
	else:
		add_child(_setup_helper)
	return _setup_helper


func _ensure_recompile_helper() -> Node:
	if _recompile_helper != null and is_instance_valid(_recompile_helper):
		return _recompile_helper
	_recompile_helper = MapRecompilerScript.new()
	_recompile_helper.name = "SolvinTrenchbroomMapRecompilerHelper"
	_recompile_helper.set("editor_interface_ref", get_editor_interface())
	var base_ctrl := get_editor_interface().get_base_control()
	if base_ctrl != null:
		base_ctrl.add_child(_recompile_helper)
	else:
		add_child(_recompile_helper)
	return _recompile_helper


func _on_setup_trenchbroom() -> void:
	var helper := _ensure_setup_helper()
	helper.call("start_setup_trenchbroom", false)


func _on_update_fgd() -> void:
	var res: Dictionary = TrenchbroomSetupScript.update_fgd(true)
	if not bool(res.get("ok", false)):
		push_error("[SolvinTrenchbroom] Update FGD failed: %s" % str(res.get("error", "No target folder written")))


func _on_recompile_map_files() -> void:
	var helper := _ensure_recompile_helper()
	helper.call("start_recompile_maps", false)
