@tool
extends EditorPlugin
## Main-screen Godot EditorPlugin mounting `RecipeFlowchartPanel` ("Recipes" tab)
## and opening `RecipeBook` resources when double-clicked in the FileSystem dock.

var _panel: Control = null


func _has_main_screen() -> bool:
	return true


func _get_plugin_name() -> String:
	return "Recipes"


func _get_plugin_icon() -> Texture2D:
	var base := EditorInterface.get_base_control()
	if base != null:
		return base.get_theme_icon(&"GraphEdit", &"EditorIcons")
	return null


func _ensure_panel() -> Control:
	if _panel != null and is_instance_valid(_panel):
		return _panel
	_panel = null
	if ClassDB.class_exists(&"RecipeFlowchartPanel"):
		var inst = ClassDB.instantiate(&"RecipeFlowchartPanel")
		if inst is Control:
			_panel = inst as Control
			_panel.name = "RecipeFlowchartPanel"
			_panel.visible = false
			if _panel.has_signal(&"item_selected_for_inspector"):
				var item_cb := Callable(self, &"_on_item_selected_for_inspector")
				if not _panel.is_connected(&"item_selected_for_inspector", item_cb):
					_panel.connect(&"item_selected_for_inspector", item_cb)
			if _panel.has_signal(&"master_list_selected_for_inspector"):
				var list_cb := Callable(self, &"_on_master_list_selected_for_inspector")
				if not _panel.is_connected(&"master_list_selected_for_inspector", list_cb):
					_panel.connect(&"master_list_selected_for_inspector", list_cb)
			var main_screen := EditorInterface.get_editor_main_screen()
			if main_screen != null:
				main_screen.add_child(_panel)
			return _panel
	return null


func _enter_tree() -> void:
	_connect_inspector_listener()
	_ensure_panel()


func _process(_delta: float) -> void:
	# Retry mounting cleanly once Crystal GDExtension finishes registering classes
	if _panel == null or not is_instance_valid(_panel):
		if ClassDB.class_exists(&"RecipeFlowchartPanel"):
			_connect_inspector_listener()
			_ensure_panel()
			set_process(false)
	else:
		set_process(false)


func _exit_tree() -> void:
	_disconnect_inspector_listener()
	if _panel != null and is_instance_valid(_panel):
		if _panel.get_parent() != null:
			_panel.get_parent().remove_child(_panel)
		_panel.free()
	_panel = null


func _connect_inspector_listener() -> void:
	var inspector := EditorInterface.get_inspector()
	if inspector != null:
		var cb := Callable(self, &"_on_inspector_property_edited")
		if not inspector.property_edited.is_connected(cb):
			inspector.property_edited.connect(cb)


func _disconnect_inspector_listener() -> void:
	var inspector := EditorInterface.get_inspector()
	if inspector != null:
		var cb := Callable(self, &"_on_inspector_property_edited")
		if inspector.property_edited.is_connected(cb):
			inspector.property_edited.disconnect(cb)


func _on_item_selected_for_inspector(_ingredient_id: String, definition: Resource) -> void:
	if definition != null:
		EditorInterface.inspect_object(definition, "", true)


func _on_master_list_selected_for_inspector(master_list: Resource) -> void:
	if master_list != null:
		EditorInterface.inspect_object(master_list, "", true)


func _on_inspector_property_edited(_property: String) -> void:
	var inspector := EditorInterface.get_inspector()
	if inspector == null:
		return
	var edited := inspector.get_edited_object()
	if edited == null:
		return
	var cls := edited.get_class()
	if cls == "PotionDef" or cls == "IngredientDef" or cls == "IngredientList":
		if _panel != null and is_instance_valid(_panel) and _panel.has_method(&"on_inspected_definition_edited"):
			_panel.call(&"on_inspected_definition_edited")


func _make_visible(visible: bool) -> void:
	var p := _ensure_panel()
	if p != null:
		p.visible = visible
		if visible and p.has_method(&"on_panel_shown"):
			p.call(&"on_panel_shown")


func _handles(object: Object) -> bool:
	if object == null:
		return false
	if object.get_class() == "RecipeBook":
		return true
	if object is Resource:
		var rp := (object as Resource).resource_path.to_lower()
		if rp.ends_with("master_recipes.tres"):
			return true
	return false


func _edit(object: Object) -> void:
	var p := _ensure_panel()
	if p != null and object is Resource:
		EditorInterface.set_main_screen_editor("Recipes")
		if p.has_method(&"load_recipe_book_resource"):
			p.call(&"load_recipe_book_resource", object)


func _save_external_data() -> void:
	if _panel != null and is_instance_valid(_panel) and _panel.has_method(&"save_to_resource"):
		_panel.call(&"save_to_resource")
