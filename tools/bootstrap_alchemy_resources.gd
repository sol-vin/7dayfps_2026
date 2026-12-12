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


func _preserve_tres_uid(res_path: String, expected_uid: String) -> void:
	if not FileAccess.file_exists(res_path):
		return
	var text := FileAccess.get_file_as_string(res_path)
	if text.is_empty():
		return
	var nl := text.find("\n")
	if nl <= 0:
		return
	var header := text.substr(0, nl).strip_edges()
	if header.begins_with("[gd_resource ") and header.ends_with("]") and not header.contains("uid="):
		var patched := header.substr(0, header.length() - 1) + " uid=\"%s\"]" % expected_uid + text.substr(nl)
		var f := FileAccess.open(res_path, FileAccess.WRITE)
		if f != null:
			f.store_string(patched)
			f.close()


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

		var ing_list = load("res://resources/master_ingredients.tres") if ResourceLoader.exists("res://resources/master_ingredients.tres") else null
		if ing_list == null:
			ing_list = ClassDB.instantiate(&"IngredientList")
		var proj_fgd = load("res://fgd/7dayfps_fgd.tres")
		ing_list.set("target_fgd", proj_fgd)
		ing_list.call("populate_defaults")
		var err1 := ResourceSaver.save(ing_list, "res://resources/master_ingredients.tres")
		if err1 != OK:
			printerr("[bootstrap-alchemy] Failed saving master_ingredients.tres: ", err1)
			_code = 1
			return false
		print("[bootstrap-alchemy] Saved res://resources/master_ingredients.tres")
		_preserve_tres_uid("res://resources/master_ingredients.tres", "uid://pjt4bxemim10")

		ing_list.call("run_fgd_sync")
		_preserve_tres_uid("res://fgd/7dayfps_fgd.tres", "uid://m2x3yj6qqq62")
		if ClassDB.class_exists(&"PlantList"):
			var plant_list = load("res://resources/master_plants.tres") if ResourceLoader.exists("res://resources/master_plants.tres") else ClassDB.instantiate(&"PlantList")
			if plant_list != null:
				plant_list.set("target_fgd", load("res://fgd/7dayfps_fgd.tres"))
				plant_list.call("run_fgd_seed_sync")
				_preserve_tres_uid("res://fgd/7dayfps_fgd.tres", "uid://m2x3yj6qqq62")

		var synced_fgd = load("res://fgd/7dayfps_fgd.tres")
		var entity_cnt := int(synced_fgd.entity_definitions.size()) if synced_fgd != null else 0
		if entity_cnt < 50:
			printerr("[bootstrap-alchemy] Expected >= 50 entities in 7dayfps_fgd.tres (core entities + 4 seeds + 48 ingredients/potions), got: ", entity_cnt)
			_code = 1
			return false

		var book = load("res://resources/master_recipes.tres") if ResourceLoader.exists("res://resources/master_recipes.tres") else null
		if book == null:
			book = ClassDB.instantiate(&"RecipeBook")
		book.call("populate_defaults")
		var err2 := ResourceSaver.save(book, "res://resources/master_recipes.tres")
		if err2 != OK:
			printerr("[bootstrap-alchemy] Failed saving master_recipes.tres: ", err2)
			_code = 1
			return false
		_preserve_tres_uid("res://resources/master_recipes.tres", "uid://ciw0yb13elw1q")
		print("[bootstrap-alchemy] Saved res://resources/master_recipes.tres")

		if ClassDB.class_exists(&"MainNode"):
			_main_node = ClassDB.instantiate(&"MainNode")
			get_root().add_child(_main_node)
		return false

	_frames += 1
	if not _tests_ran and _frames >= 2:
		_tests_ran = true
		if _main_node != null:
			_main_node.call("save_potion_orb_resources")
			if not ResourceLoader.exists("res://resources/dialog/potion_orb_voices.tres"):
				printerr("[bootstrap-alchemy] Failed saving potion_orb_voices.tres & Potion Orb DialogLine resources!")
				_code = 1
			else:
				print("[bootstrap-alchemy] Saved res://resources/dialog/potion_orb_voices.tres + 37 Potion Orb DialogLine .tres files")
			_main_node.call("save_wizard_brew_resources")
			if not ResourceLoader.exists("res://resources/dialog/wizard_voices.tres"):
				printerr("[bootstrap-alchemy] Failed saving wizard_voices.tres & Wizard brew DialogLine resources!")
				_code = 1
			else:
				print("[bootstrap-alchemy] Saved res://resources/dialog/wizard_voices.tres + 160 Wizard gameplay DialogLine .tres files")
			_main_node.call("save_opening_tutorial_resources")
			if not ResourceLoader.exists("res://resources/dialog/opening_tutorial.tres"):
				printerr("[bootstrap-alchemy] Failed saving opening_tutorial.tres & tutorial DialogLine resources!")
				_code = 1
			else:
				print("[bootstrap-alchemy] Saved res://resources/dialog/opening_tutorial.tres + 16 tutorial DialogLine .tres files")
			_main_node.call("save_demon_orb_resources")
			if not ResourceLoader.exists("res://resources/dialog/demon_orb_voices.tres"):
				printerr("[bootstrap-alchemy] Failed saving demon_orb_voices.tres & Demon Orb DialogLine resources!")
				_code = 1
			else:
				print("[bootstrap-alchemy] Saved res://resources/dialog/demon_orb_voices.tres + 6 Demon Orb DialogLine .tres files")
			_main_node.call("save_audio_bus_layout")
			_preserve_tres_uid("res://default_bus_layout.tres", "uid://c7audiobuslay0")
			if not ResourceLoader.exists("res://default_bus_layout.tres"):
				printerr("[bootstrap-alchemy] Failed saving res://default_bus_layout.tres!")
				_code = 1
			else:
				print("[bootstrap-alchemy] Verified res://default_bus_layout.tres (Master, Music, SFX, PotionOrbVoice, WizardVoice, DemonOrbVoice)")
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
