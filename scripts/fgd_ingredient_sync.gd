@tool
class_name FGDIngredientSync extends RefCounted
## Synchronizes `FuncGodotFGDPointClass` entries tagged with `metadata/ingredient = true`
## inside a target `FuncGodotFGDFile` from the master `IngredientList` resource.

const ENTITY_BASE_PATH := "res://addons/solvin-trenchbroom/fgd/entity_base.tres"
const TRENCHBROOM_SETUP_PATH := "res://addons/solvin-trenchbroom/scripts/trenchbroom_setup.gd"


static func create_test_fgd_fixture() -> FuncGodotFGDFile:
	var fgd := FuncGodotFGDFile.new()
	var orb_ent := FuncGodotFGDPointClass.new()
	orb_ent.classname = "potion_orb"

	var stale_a := FuncGodotFGDPointClass.new()
	stale_a.classname = "ingredient_old_herb_a"
	stale_a.set_meta("ingredient", true)

	var stale_b := FuncGodotFGDPointClass.new()
	stale_b.classname = "ingredient_old_herb_b"
	stale_b.set_meta("ingredient", true)

	var defs: Array[Resource] = [orb_ent, stale_a, stale_b]
	fgd.entity_definitions = defs
	return fgd


static func inspect_fgd_fixture(target_fgd: Resource) -> Dictionary:
	if target_fgd == null or not (target_fgd is FuncGodotFGDFile):
		return {"classnames": [], "ingredient_tagged": [], "seed_tagged": []}
	var fgd := target_fgd as FuncGodotFGDFile
	var cnames: Array = []
	var tagged: Array = []
	var seed_tagged: Array = []
	for ent in fgd.entity_definitions:
		if ent is FuncGodotFGDEntityClass:
			var cn := (ent as FuncGodotFGDEntityClass).classname
			cnames.append(cn)
			if ent.has_meta("ingredient") and bool(ent.get_meta("ingredient")) == true:
				tagged.append(cn)
			if ent.has_meta("plant_seed") and bool(ent.get_meta("plant_seed")) == true:
				seed_tagged.append(cn)
	return {"classnames": cnames, "ingredient_tagged": tagged, "seed_tagged": seed_tagged}


static func sync_fgd(
	target_fgd: Resource,
	specs: Array,
	save_to_disk: bool = true,
	export_trenchbroom_fgd: bool = true
) -> Dictionary:
	if target_fgd == null or not (target_fgd is FuncGodotFGDFile):
		return {"ok": false, "error": "target_fgd is null or not a FuncGodotFGDFile"}

	var fgd := target_fgd as FuncGodotFGDFile
	var kept: Array[Resource] = []
	var removed_count: int = 0

	for ent in fgd.entity_definitions:
		if ent != null and ent.has_meta("ingredient") and bool(ent.get_meta("ingredient")) == true:
			removed_count += 1
			continue
		if ent != null:
			kept.append(ent)

	var entity_base: Resource = null
	if ResourceLoader.exists(ENTITY_BASE_PATH):
		entity_base = load(ENTITY_BASE_PATH)

	var added_count: int = 0
	for raw_spec in specs:
		if not (raw_spec is Dictionary):
			continue
		var spec := raw_spec as Dictionary
		var ing_id := str(spec.get("id", "")).strip_edges()
		if ing_id.is_empty():
			continue
		var display_name := str(spec.get("display_name", ing_id)).strip_edges()
		var desc := str(spec.get("description", "")).strip_edges()
		var col: Color = spec.get("color", Color(0.2, 0.8, 0.4, 1.0))
		var half_ext: float = clampf(float(spec.get("world_size", 0.28)) * 19.685, 3.0, 24.0)

		var pt := FuncGodotFGDPointClass.new()
		pt.resource_name = "ingredient_" + ing_id
		pt.classname = "ingredient_" + ing_id
		pt.description = "%s (%s)" % [display_name, ing_id] if desc.is_empty() else "%s — %s" % [display_name, desc]
		pt.node_class = "WorldIngredient"

		var bases: Array[Resource] = []
		if entity_base != null:
			bases.append(entity_base)
		pt.base_classes = bases

		var cprops: Dictionary[String, Variant] = {
			"angles": "0 0 0",
			"attach_to": "",
			"ingredient_id": ing_id,
			"name": "",
		}
		var cdescs: Dictionary[String, Variant] = {
			"angles": "Pitch Yaw Roll orientation in degrees.",
			"attach_to": "Optional parent entity name to reparent under at runtime.",
			"ingredient_id": "Ingredient identifier from the Master Ingredient List.",
			"name": "Optional unique entity name.",
		}
		var mprops: Dictionary[String, Variant] = {
			"color": col,
			"size": AABB(Vector3(-half_ext, -half_ext, 0.0), Vector3(half_ext, half_ext, half_ext * 2.0)),
		}
		pt.class_properties = cprops
		pt.class_property_descriptions = cdescs
		pt.meta_properties = mprops
		pt.set_meta("ingredient", true)

		kept.append(pt)
		added_count += 1

	fgd.entity_definitions = kept
	fgd.emit_changed()

	var saved_path := fgd.resource_path.strip_edges()
	if save_to_disk and not saved_path.is_empty():
		var save_err := ResourceSaver.save(fgd, saved_path)
		if save_err != OK:
			return {
				"ok": false,
				"error": "ResourceSaver.save failed (%d) for %s" % [save_err, saved_path],
				"removed": removed_count,
				"added": added_count,
			}

	if export_trenchbroom_fgd and ResourceLoader.exists(TRENCHBROOM_SETUP_PATH):
		var setup_scr: Script = load(TRENCHBROOM_SETUP_PATH)
		if setup_scr != null and setup_scr.has_method("update_fgd"):
			setup_scr.call("update_fgd", true)

	return {
		"ok": true,
		"removed": removed_count,
		"added": added_count,
		"total": fgd.entity_definitions.size(),
	}


static func sync_plant_seeds_fgd(
	target_fgd: Resource,
	specs: Array,
	save_to_disk: bool = true,
	export_trenchbroom_fgd: bool = true
) -> Dictionary:
	if target_fgd == null or not (target_fgd is FuncGodotFGDFile):
		return {"ok": false, "error": "target_fgd is null or not a FuncGodotFGDFile"}

	var fgd := target_fgd as FuncGodotFGDFile
	var kept: Array[Resource] = []
	var removed_count: int = 0

	for ent in fgd.entity_definitions:
		if ent != null and ent.has_meta("plant_seed") and bool(ent.get_meta("plant_seed")) == true:
			removed_count += 1
			continue
		if ent != null:
			kept.append(ent)

	var entity_base: Resource = null
	if ResourceLoader.exists(ENTITY_BASE_PATH):
		entity_base = load(ENTITY_BASE_PATH)

	var added_count: int = 0
	for raw_spec in specs:
		if not (raw_spec is Dictionary):
			continue
		var spec := raw_spec as Dictionary
		var seed_id := str(spec.get("seed_id", "")).strip_edges()
		if seed_id.is_empty():
			continue
		var display_name := str(spec.get("display_name", seed_id)).strip_edges()
		var desc := str(spec.get("description", "")).strip_edges()
		var col: Color = spec.get("color", Color(0.55, 0.85, 0.25, 1.0))
		var half_ext: float = clampf(float(spec.get("world_size", 0.30)) * 19.685, 3.0, 24.0)

		var pt := FuncGodotFGDPointClass.new()
		pt.resource_name = "seed_" + seed_id
		pt.classname = "seed_" + seed_id
		pt.description = "%s (%s)" % [display_name, seed_id] if desc.is_empty() else "%s — %s" % [display_name, desc]
		pt.node_class = "WorldSeed"

		var bases: Array[Resource] = []
		if entity_base != null:
			bases.append(entity_base)
		pt.base_classes = bases

		var cprops: Dictionary[String, Variant] = {
			"angles": "0 0 0",
			"attach_to": "",
			"name": "",
			"seed_id": seed_id,
		}
		var cdescs: Dictionary[String, Variant] = {
			"angles": "Pitch Yaw Roll orientation in degrees.",
			"attach_to": "Optional parent entity name to reparent under at runtime.",
			"name": "Optional unique entity name.",
			"seed_id": "Seed identifier from the Master Plant List (res://resources/master_plants.tres).",
		}
		var mprops: Dictionary[String, Variant] = {
			"color": col,
			"size": AABB(Vector3(-half_ext, -half_ext, 0.0), Vector3(half_ext, half_ext, half_ext * 2.0)),
		}
		pt.class_properties = cprops
		pt.class_property_descriptions = cdescs
		pt.meta_properties = mprops
		pt.set_meta("plant_seed", true)

		kept.append(pt)
		added_count += 1

	fgd.entity_definitions = kept
	fgd.emit_changed()

	var saved_path := fgd.resource_path.strip_edges()
	if save_to_disk and not saved_path.is_empty():
		var save_err := ResourceSaver.save(fgd, saved_path)
		if save_err != OK:
			return {
				"ok": false,
				"error": "ResourceSaver.save failed (%d) for %s" % [save_err, saved_path],
				"removed": removed_count,
				"added": added_count,
			}

	if export_trenchbroom_fgd and ResourceLoader.exists(TRENCHBROOM_SETUP_PATH):
		var setup_scr: Script = load(TRENCHBROOM_SETUP_PATH)
		if setup_scr != null and setup_scr.has_method("update_fgd"):
			setup_scr.call("update_fgd", true)

	return {
		"ok": true,
		"removed": removed_count,
		"added": added_count,
		"total": fgd.entity_definitions.size(),
	}
