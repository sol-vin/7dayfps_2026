@tool
class_name QuakeMapResourceFormatSaver extends ResourceFormatSaver
## ResourceFormatSaver that allows creating and saving [QuakeMapFile] resources directly as `.map` or `.vmf` files in Godot's FileSystem.

const DEFAULT_QUAKE_MAP_TEMPLATE: String = """// Game: %s
// Format: Valve
// entity 0
{
"classname" "worldspawn"
"mapversion" "220"
"_vertex_merge_distance" "0.01"
}
"""

static func _default_map_text() -> String:
	return DEFAULT_QUAKE_MAP_TEMPLATE % FuncGodotFGDFile._resolve_project_game_name()

func _recognize(resource: Resource) -> bool:
	return resource is QuakeMapFile

func _get_recognized_extensions(resource: Resource) -> PackedStringArray:
	if resource is QuakeMapFile:
		return PackedStringArray(["map", "vmf"])
	return PackedStringArray()

func _recognize_path(resource: Resource, path: String) -> bool:
	if not (resource is QuakeMapFile):
		return false
	var ext := path.get_extension().to_lower()
	return ext == "map" or ext == "vmf"

func _save(resource: Resource, path: String, _flags: int = 0) -> Error:
	if not (resource is QuakeMapFile):
		return ERR_INVALID_PARAMETER

	var map_res := resource as QuakeMapFile
	var content := map_res.map_data
	if content.strip_edges().is_empty():
		content = _default_map_text()
		map_res.map_data = content

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()

	file.store_string(content)
	file.close()
	return OK
