@tool
class_name TrenchbroomMap extends FuncGodotMap
## Base FuncGodotMap extension for `solvin-trenchbroom`.
## Rebuilds generated entities, resolves `attach_to` reparenting while preserving global transforms
## and scene ownership, and invokes virtual `_on_unhandled_map_child` / `_on_post_map_build` hooks.

signal on_rebuild_complete

func _ready() -> void:
	if not build_complete.is_connected(on_build_complete):
		build_complete.connect(on_build_complete)

## Compatibility alias used by CLI map compilation tools.
func verify_and_build() -> void:
	build()

func build() -> void:
	if not build_complete.is_connected(on_build_complete):
		build_complete.connect(on_build_complete)
	super.build()

func on_build_complete() -> void:
	var scene_owner: Node = get_tree().edited_scene_root if (is_inside_tree() and get_tree().edited_scene_root != null) else owner
	if scene_owner == null:
		scene_owner = self

	for child in get_children():
		if child.has_method("on_map_build"):
			child.on_map_build()
		elif child.has_method("_func_godot_build_complete"):
			child._func_godot_build_complete()
		elif child.has_method("rebuild"):
			child.rebuild()
		else:
			_on_unhandled_map_child(child, scene_owner)

	var list: Dictionary = _make_attachment_list()
	for child in get_children():
		_run_attachment(list, child, scene_owner)

	_on_post_map_build(scene_owner)
	on_rebuild_complete.emit()

func _on_unhandled_map_child(_child: Node, _scene_owner: Node) -> void:
	pass

func _on_post_map_build(_scene_owner: Node) -> void:
	pass

func _make_attachment_list() -> Dictionary:
	var output: Dictionary = {}
	for child in get_children():
		output[str(child.name)] = child
	return output

func _run_attachment(list: Dictionary, node: Node, scene_owner: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var target_name := _get_attach_to_target(node)
	if target_name.is_empty():
		return
	var target_node: Node = list.get(target_name, null)
	if target_node == null:
		target_node = get_node_or_null(target_name)
	if target_node == null and get_parent() != null:
		target_node = get_parent().get_node_or_null(target_name)
		if target_node == null:
			target_node = get_parent().find_child(target_name, true, false)
	if target_node == null or target_node == node or node.get_parent() == target_node:
		return

	var saved_xform: Transform3D
	var is_3d := node is Node3D
	if is_3d:
		var n3d := node as Node3D
		saved_xform = n3d.global_transform if n3d.is_inside_tree() else n3d.transform

	_clear_owner_recursive(node)
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	target_node.add_child(node)
	node.set_meta("attached_from_map", true)
	node.set_meta("attached_source_map", str(name))

	if is_3d:
		var n3d := node as Node3D
		if n3d.is_inside_tree():
			n3d.global_transform = saved_xform
		elif target_node is Node3D:
			n3d.transform = (target_node as Node3D).transform.affine_inverse() * saved_xform
		else:
			n3d.transform = saved_xform

	if scene_owner != null and (scene_owner == target_node or scene_owner.is_ancestor_of(target_node)):
		_set_owner_recursive(node, scene_owner)

func _get_attach_to_target(n: Node) -> String:
	var prop_val = n.get("attach_to")
	if prop_val is String and not (prop_val as String).strip_edges().is_empty():
		return (prop_val as String).strip_edges()
	if n.has_meta("attach_to"):
		return str(n.get_meta("attach_to")).strip_edges()
	return ""

func _clear_owner_recursive(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.owner = null
	for ch in node.get_children():
		_clear_owner_recursive(ch)

func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	if node != new_owner:
		node.owner = new_owner
	for ch in node.get_children():
		_set_owner_recursive(ch, new_owner)
