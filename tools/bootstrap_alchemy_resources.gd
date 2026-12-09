@tool
extends SceneTree
## Headless bootstrap generator saving `res://resources/master_ingredients.tres`,
## `res://resources/master_recipes.tres`, syncing `res://fgd/7dayfps_fgd.tres`
## via `IngredientList.run_fgd_sync`, exporting `FuncGodot.fgd`, and running
## `MainNode.run_all_editor_tests()` to verify all ClassDB & FGD metadata tests.

var _ran: bool = false
var _tests_ran: bool = false
var _frames: int = 0
var _code: int = 0
var _main_node: Node = null


func _process(_delta: float) -> bool:
	if not _ran:
		_ran = true
		get_root().size = Vector2i(1152, 648)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://resources"))
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://fgd"))

		if not ClassDB.class_exists(&"IngredientList") or not ClassDB.class_exists(&"RecipeBook"):
			printerr("[bootstrap-alchemy] Crystal classes IngredientList / RecipeBook not registered in ClassDB!")
			_code = 1
			return false

		var ing_list = ClassDB.instantiate(&"IngredientList")
		var proj_fgd = load("res://fgd/7dayfps_fgd.tres")
		ing_list.set("target_fgd", proj_fgd)
		ing_list.call("populate_defaults")
		var err1 := ResourceSaver.save(ing_list, "res://resources/master_ingredients.tres")
		if err1 != OK:
			printerr("[bootstrap-alchemy] Failed saving master_ingredients.tres: ", err1)
			_code = 1
			return false
		print("[bootstrap-alchemy] Saved res://resources/master_ingredients.tres")

		ing_list.call("run_fgd_sync")
		var synced_fgd = load("res://fgd/7dayfps_fgd.tres")
		var entity_cnt := int(synced_fgd.entity_definitions.size()) if synced_fgd != null else 0
		if entity_cnt < 12:
			printerr("[bootstrap-alchemy] Expected >= 12 entities in 7dayfps_fgd.tres (potion_orb + potionomicon + 10+ ingredients/byproducts), got: ", entity_cnt)
			_code = 1
			return false

		var book = ClassDB.instantiate(&"RecipeBook")
		book.call("populate_defaults")
		var err2 := ResourceSaver.save(book, "res://resources/master_recipes.tres")
		if err2 != OK:
			printerr("[bootstrap-alchemy] Failed saving master_recipes.tres: ", err2)
			_code = 1
			return false
		print("[bootstrap-alchemy] Saved res://resources/master_recipes.tres")

		if ClassDB.class_exists(&"MainNode"):
			_main_node = ClassDB.instantiate(&"MainNode")
			get_root().add_child(_main_node)
		return false

	_frames += 1
	if not _tests_ran and _frames >= 2:
		_tests_ran = true
		if _main_node != null:
			_main_node.call("run_all_editor_tests")
			var failed_cnt := int(_main_node.get_meta(&"test_failed_count", -1))
			get_root().remove_child(_main_node)
			_main_node.free()
			_main_node = null
			if failed_cnt != 0:
				printerr("[bootstrap-alchemy] MainNode.run_all_editor_tests reported failures: ", failed_cnt)
				_code = 1
		return false

	if _frames >= 4:
		quit(_code)
		return true
	return false
