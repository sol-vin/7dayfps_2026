@tool
extends EditorPlugin

var _impl: Node = null


func _enter_tree() -> void:
	if ClassDB.class_exists(&"SuccCrPlugin"):
		_impl = ClassDB.instantiate(&"SuccCrPlugin")
		if _impl != null:
			add_child(_impl)
	else:
		print("[SuccCrPlugin] SUCC (Crystal) plugin loaded.")


func _exit_tree() -> void:
	if _impl != null and is_instance_valid(_impl):
		if _impl.get_parent() == self:
			remove_child(_impl)
		_impl.free()
	_impl = null

