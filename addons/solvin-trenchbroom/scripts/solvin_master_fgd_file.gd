@tool
class_name SolvinMasterFGDFile extends FuncGodotFGDFile
## Composite `FuncGodotFGDFile` managed by `solvin-trenchbroom`.
##
## Dynamically aggregates `solvin-trenchbroom`'s core FGD, all addon FGDs registered with
## `SolvinTrenchbroomFGDRegistry`, host project FGDs (`solvin_trenchbroom/project_fgds`),
## and any registered `entity_patch_scripts` for both TrenchBroom `.fgd` export and
## `FuncGodotMap` build-time entity assembly.

const FGDRegistry := preload("res://addons/solvin-trenchbroom/scripts/fgd_registry.gd")

var reload_subresources_on_export: bool = false

func _resolve_effective_fgd_name() -> String:
	var configured := str(ProjectSettings.get_setting(FGDRegistry.SETTING_FGD_NAME, "")).strip_edges()
	if not configured.is_empty():
		return configured
	return fgd_name if not fgd_name.strip_edges().is_empty() else "FuncGodot"

func do_export_file(
	target_editor: FuncGodotTargetMapEditors = FuncGodotTargetMapEditors.TRENCHBROOM,
	fgd_output_folder: String = ""
) -> void:
	fgd_name = _resolve_effective_fgd_name()
	super.do_export_file(target_editor, fgd_output_folder)

func build_class_text(target_editor: FuncGodotTargetMapEditors = FuncGodotTargetMapEditors.TRENCHBROOM) -> String:
	var all_entities: Array = FGDRegistry.collect_all_entities(
		reload_subresources_on_export,
		base_fgd_files,
		entity_definitions,
		entity_patch_script
	)
	var emit_list: Array[FuncGodotFGDEntityClass] = []
	for ent in all_entities:
		if ent is FuncGodotFGDEntityClass and not (ent as FuncGodotFGDEntityClass).func_godot_internal:
			emit_list.append(ent)

	var out := ""
	for i in range(emit_list.size()):
		var ent := emit_list[i]
		if ent is FuncGodotFGDModelPointClass:
			(ent as FuncGodotFGDModelPointClass)._model_generation_enabled = generate_model_point_class_models
		out += ent.build_def_text(target_editor)
		if i < emit_list.size() - 1:
			out += "\n"
	return out

func get_entity_definitions() -> Dictionary[String, FuncGodotFGDEntityClass]:
	var res: Dictionary[String, FuncGodotFGDEntityClass] = {}
	var all_entities: Array = FGDRegistry.collect_all_entities(
		false,
		base_fgd_files,
		entity_definitions,
		entity_patch_script
	)
	for ent in all_entities:
		if not (ent is FuncGodotFGDPointClass or ent is FuncGodotFGDSolidClass):
			continue
		if ent.classname.replace(" ", "").is_empty():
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
