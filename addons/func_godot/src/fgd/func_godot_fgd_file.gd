@tool
@icon("res://addons/func_godot/icons/icon_godot_ranger.svg")
class_name FuncGodotFGDFile extends Resource
## [Resource] file used to express a set of [FuncGodotFGDEntity] definitions. 
## 
## Can be exported as an FGD file for use with a Quake or Hammer-based map editor. Used in conjunction with [FuncGodotMapSetting] to generate nodes in a [FuncGodotMap] node.
##
## @tutorial(Level Design Book FGD Chapter): https://book.leveldesignbook.com/appendix/resources/formats/fgd
## @tutorial(Valve Developer Wiki FGD Article): https://developer.valvesoftware.com/wiki/FGD

## Supported map editors enum, used in conjunction with [member target_map_editor].
enum FuncGodotTargetMapEditors {
	OTHER,
	TRENCHBROOM,
	JACK,
	NET_RADIANT_CUSTOM,
}

## Builds and exports the FGD file.
@export_tool_button("Export FGD") var export_file := export_button

func export_button() -> void:
	do_export_file(target_map_editor)

static func _resolve_project_game_name() -> String:
	var configured := str(ProjectSettings.get_setting("solvin_trenchbroom/game_name", "")).strip_edges()
	if not configured.is_empty():
		return configured
	var app_name := str(ProjectSettings.get_setting("application/config/name", "FuncGodot")).strip_edges()
	if app_name.is_empty():
		return "FuncGodot"
	var regex := RegEx.new()
	regex.compile("[^A-Za-z0-9_-]+")
	var sanitized := regex.sub(app_name, "_", true).trim_prefix("_").trim_suffix("_")
	return sanitized if not sanitized.is_empty() else "FuncGodot"

func do_export_file(target_editor: FuncGodotTargetMapEditors = FuncGodotTargetMapEditors.TRENCHBROOM, fgd_output_folder: String = "") -> void:
	var target_folders: Array[String] = []
	if not fgd_output_folder.is_empty():
		target_folders.append(fgd_output_folder)
	else:
		var out_dir := FuncGodotLocalConfig.get_setting(FuncGodotLocalConfig.PROPERTY.FGD_OUTPUT_FOLDER) as String
		if not out_dir.is_empty():
			target_folders.append(out_dir)
		var tb_cfg_dir := FuncGodotLocalConfig.get_setting(FuncGodotLocalConfig.PROPERTY.TRENCHBROOM_GAME_CONFIG_FOLDER) as String
		if not tb_cfg_dir.is_empty() and not target_folders.has(tb_cfg_dir):
			target_folders.append(tb_cfg_dir)
		var game_dir_name := _resolve_project_game_name()
		var editor_tb_dir := ProjectSettings.globalize_path("res://editor/games/" + game_dir_name)
		if DirAccess.dir_exists_absolute(editor_tb_dir) and not target_folders.has(editor_tb_dir):
			target_folders.append(editor_tb_dir)
		var bin_tb_dir := ProjectSettings.globalize_path("res://bin/trenchbroom/games/" + game_dir_name)
		if DirAccess.dir_exists_absolute(bin_tb_dir) and not target_folders.has(bin_tb_dir):
			target_folders.append(bin_tb_dir)
		var bin_defaults_tb_dir := ProjectSettings.globalize_path("res://bin/trenchbroom/defaults/games/" + game_dir_name)
		if DirAccess.dir_exists_absolute(bin_defaults_tb_dir) and not target_folders.has(bin_defaults_tb_dir):
			target_folders.append(bin_defaults_tb_dir)
		var appdata_env := OS.get_environment("APPDATA")
		if not appdata_env.is_empty():
			var appdata_tb_dir := appdata_env.path_join("TrenchBroom/games/" + game_dir_name)
			if DirAccess.dir_exists_absolute(appdata_tb_dir) and not target_folders.has(appdata_tb_dir):
				target_folders.append(appdata_tb_dir)

	if target_folders.is_empty():
		printerr("Skipping export: No game config folder")
		return

	if fgd_name == "":
		printerr("Skipping export: Empty FGD name")
		return

	var fgd_text := build_class_text(target_editor)
	for folder in target_folders:
		if not DirAccess.dir_exists_absolute(folder):
			if DirAccess.make_dir_recursive_absolute(folder) != OK:
				printerr("Skipping export: Failed to create directory ", folder)
				continue
		var fgd_file = folder.path_join(fgd_name + ".fgd")
		var file_obj := FileAccess.open(fgd_file, FileAccess.WRITE)
		if not file_obj:
			printerr("Failed to open file for writing: ", fgd_file)
			continue
		print("Exporting FGD to ", fgd_file)
		file_obj.store_string(fgd_text)
		file_obj.close()

@export_group("Map Editor")

## Some map editors do not support the features found in others 
## (ex: TrenchBroom supports the "model" key word while others require "studio", 
## J.A.C.K. uses the "shader" key word while others use "material", etc...). 
## If you get errors in your map editor, try changing this setting and re-exporting. 
## This setting is overridden when the FGD is built via the Game Config resource.
@export var target_map_editor: FuncGodotTargetMapEditors = FuncGodotTargetMapEditors.TRENCHBROOM

# Some map editors do not support the "model" key word and require the "studio" key word instead. 
# If you get errors in your map editor, try changing this setting. 
# This setting is overridden when the FGD is built via the Game Config resource.
#@export var model_key_word_supported: bool = true

@export_group("FGD")

## FGD output filename without the extension.
@export var fgd_name: String = "FuncGodot"

## Array of [FuncGodotFGDFile] resources to include in FGD file output. All of the entities included with these FuncGodotFGDFile resources will be prepended to the outputted FGD file.
@export var base_fgd_files: Array[Resource] = []

## Array of resources that inherit from [FuncGodotFGDEntityClass]. This array defines the entities that will be added to the exported FGD file and the nodes that will be generated in a [FuncGodotMap].
@export var entity_definitions: Array[Resource] = []

## Toggles whether [FuncGodotFGDModelPointClass] resources will generate models from their [PackedScene] files.
@export var generate_model_point_class_models: bool = true

## Optional project script providing `static func patch_raw_entities(raw_entities: Array) -> Array`
## to augment entity definitions at FGD export and map build time without coupling addon `.tres` files.
@export var entity_patch_script: Script = null

func _collect_all_raw_entities(fgd: FuncGodotFGDFile, out: Array, seen_fgds: Dictionary) -> void:
	if fgd == null or seen_fgds.has(fgd):
		return
	seen_fgds[fgd] = true
	for base_fgd in fgd.base_fgd_files:
		if base_fgd is FuncGodotFGDFile:
			_collect_all_raw_entities(base_fgd, out, seen_fgds)
	for ent in fgd.get_fgd_classes():
		out.append(ent)

func build_class_text(target_editor: FuncGodotTargetMapEditors = FuncGodotTargetMapEditors.TRENCHBROOM) -> String:
	if entity_patch_script != null and entity_patch_script.has_method("patch_raw_entities"):
		var raw_entities: Array = []
		_collect_all_raw_entities(self, raw_entities, {})
		var patched: Array = entity_patch_script.call("patch_raw_entities", raw_entities)
		var patched_res: String = ""
		for i in range(patched.size()):
			var ent = patched[i]
			if not (ent is FuncGodotFGDEntityClass) or ent.func_godot_internal:
				continue
			if ent is FuncGodotFGDModelPointClass:
				ent._model_generation_enabled = generate_model_point_class_models
			patched_res += ent.build_def_text(target_editor)
			if i < patched.size() - 1:
				patched_res += "\n"
		return patched_res

	var res : String = ""

	for base_fgd in base_fgd_files:
		if base_fgd is FuncGodotFGDFile:
			res += base_fgd.build_class_text(target_editor)
		else:
			printerr("Base Fgd Files contains incorrect resource type! Should only be type FuncGodotFGDFile.")
	
	var entities = get_fgd_classes()
	for ent in entities:
		if not ent is FuncGodotFGDEntityClass:
			continue
		if ent.func_godot_internal:
			continue
		if ent is FuncGodotFGDModelPointClass:
			ent._model_generation_enabled = generate_model_point_class_models
		
		var ent_text = ent.build_def_text(target_editor)
		res += ent_text
		if ent != entities[-1]:
			res += "\n"
	return res

## This getter does a little bit of validation. Providing only an array of non-null uniquely-named entity definitions
func get_fgd_classes() -> Array:
	var res : Array = []
	for cur_ent_def_ind in range(entity_definitions.size()):
		var cur_ent_def = entity_definitions[cur_ent_def_ind]
		if cur_ent_def == null:
			continue
		elif not (cur_ent_def is FuncGodotFGDEntityClass):
			printerr("Bad value in entity definition set at position %s! Not an entity defintion." % cur_ent_def_ind)
			continue
		res.append(cur_ent_def)
	return res

func get_entity_definitions() -> Dictionary[String, FuncGodotFGDEntityClass]:
	var res: Dictionary[String, FuncGodotFGDEntityClass] = {}

	if entity_patch_script != null and entity_patch_script.has_method("patch_raw_entities"):
		var raw_entities: Array = []
		_collect_all_raw_entities(self, raw_entities, {})
		var patched: Array = entity_patch_script.call("patch_raw_entities", raw_entities)
		for ent in patched:
			if not (ent is FuncGodotFGDPointClass or ent is FuncGodotFGDSolidClass):
				continue
			if ent.classname.replace(" ", "") == "":
				continue
			var entity_def: FuncGodotFGDEntityClass = ent.duplicate()
			var meta_properties: Dictionary[String, Variant] = {}
			var class_properties: Dictionary[String, Variant] = {}
			var class_property_descriptions: Dictionary[String, Variant] = {}
			for base_class in _generate_base_class_list(entity_def):
				for meta_property in base_class.meta_properties:
					meta_properties[meta_property] = base_class.meta_properties[meta_property]
				for class_property in base_class.class_properties:
					class_properties[class_property] = base_class.class_properties[class_property]
				for class_property_desc in base_class.class_property_descriptions:
					class_property_descriptions[class_property_desc] = base_class.class_property_descriptions[class_property_desc]
			for meta_property in entity_def.meta_properties:
				meta_properties[meta_property] = entity_def.meta_properties[meta_property]
			for class_property in entity_def.class_properties:
				class_properties[class_property] = entity_def.class_properties[class_property]
			for class_property_desc in entity_def.class_property_descriptions:
				class_property_descriptions[class_property_desc] = entity_def.class_property_descriptions[class_property_desc]
			entity_def.meta_properties = meta_properties
			entity_def.class_properties = class_properties
			entity_def.class_property_descriptions = class_property_descriptions
			res[ent.classname] = entity_def
		return res

	for base_fgd in base_fgd_files:
		var fgd_res = base_fgd.get_entity_definitions()
		for key in fgd_res:
			res[key] = fgd_res[key]

	for ent in get_fgd_classes():
		# Skip entities without classnames
		if ent.classname.replace(" ","") == "":
			printerr("Skipping " + ent.get_path() + ": Empty classname")
			continue
		
		if ent is FuncGodotFGDPointClass or ent is FuncGodotFGDSolidClass:
			var entity_def = ent.duplicate()
			var meta_properties: Dictionary[String, Variant] = {}
			var class_properties: Dictionary[String, Variant] = {}
			var class_property_descriptions: Dictionary[String, Variant] = {}

			for base_class in _generate_base_class_list(entity_def):
				for meta_property in base_class.meta_properties:
					meta_properties[meta_property] = base_class.meta_properties[meta_property]

				for class_property in base_class.class_properties:
					class_properties[class_property] = base_class.class_properties[class_property]

				for class_property_desc in base_class.class_property_descriptions:
					class_property_descriptions[class_property_desc] = base_class.class_property_descriptions[class_property_desc]

			for meta_property in entity_def.meta_properties:
				meta_properties[meta_property] = entity_def.meta_properties[meta_property]

			for class_property in entity_def.class_properties:
				class_properties[class_property] = entity_def.class_properties[class_property]

			for class_property_desc in entity_def.class_property_descriptions:
				class_property_descriptions[class_property_desc] = entity_def.class_property_descriptions[class_property_desc]

			entity_def.meta_properties = meta_properties
			entity_def.class_properties = class_properties
			entity_def.class_property_descriptions = class_property_descriptions

			res[ent.classname] = entity_def
	return res

func _generate_base_class_list(entity_def : Resource, visited_base_classes = []) -> Array:
	var base_classes : Array = []

	visited_base_classes.append(entity_def.classname)

	# End recursive search if no more base_classes
	if len(entity_def.base_classes) == 0:
		return base_classes

	# Traverse up to the next level of hierarchy, if not already visited
	for base_class in entity_def.base_classes:
		if not base_class.classname in visited_base_classes:
			base_classes.append(base_class)
			base_classes += _generate_base_class_list(base_class, visited_base_classes)
		else:
			printerr(str("Entity '", entity_def.classname,"' contains cycle/duplicate to Entity '", base_class.classname, "'"))

	return base_classes
