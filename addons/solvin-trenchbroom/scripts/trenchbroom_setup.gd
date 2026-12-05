@tool
class_name SolvinTrenchbroomSetup extends Node
## Editor setup and FGD export automation for `solvin-trenchbroom`.
##
## Powers `Setup Trenchbroom` and `Update FGD` in Godot's `Project -> Tools` menu:
##   1. `Setup Trenchbroom`: Queries the latest official TrenchBroom and MESS GitHub releases,
##      downloads and extracts the matching platform `.zip` archives into `res://bin/trenchbroom`
##      and `res://bin/mess` (each with `.gdignore`), sets up `res://textures`, `GameConfig.cfg` (v9),
##      `CompilationProfiles.cfg`, `icon.png`, and `initial_valve.map`, compiles the composite FGD
##      from `SolvinTrenchbroomFGDRegistry`, and links TrenchBroom + MESS + Godot in `Preferences.json`
##      and `FuncGodotLocalConfig`.
##   2. `Update FGD`: Compiles `SolvinTrenchbroomFGDRegistry` (`SolvinMasterFGDFile`) on demand and
##      writes `<FgdName>.fgd` into `bin/trenchbroom`'s `games/<GameName>` folder (plus any existing
##      user-data or project override folders so TrenchBroom never loads a stale FGD).

const FGDRegistry := preload("res://addons/solvin-trenchbroom/scripts/fgd_registry.gd")

const GITHUB_LATEST_RELEASE_URL := "https://api.github.com/repos/TrenchBroom/TrenchBroom/releases/latest"
const MESS_LATEST_RELEASE_URL := "https://api.github.com/repos/pwitvoet/mess/releases/latest"

const SETTING_GAME_NAME := "solvin_trenchbroom/game_name"
const SETTING_TRENCHBROOM_DIR := "solvin_trenchbroom/trenchbroom_dir"
const SETTING_MESS_DIR := "solvin_trenchbroom/mess_dir"
const SETTING_TEXTURES_FOLDER := "solvin_trenchbroom/textures_folder"
const SETTING_FGD_FILE := "solvin_trenchbroom/fgd_file"
const SETTING_GAME_CONFIG_FILE := "solvin_trenchbroom/game_config_file"
const SETTING_MAP_LAYERS_CONFIG := "solvin_trenchbroom/map_layers_config"
const SETTING_MAP_COMPILER_SCRIPT := "solvin_trenchbroom/map_compiler_script"

const DEFAULT_TRENCHBROOM_DIR := "res://bin/trenchbroom"
const DEFAULT_MESS_DIR := "res://bin/mess"
const DEFAULT_TEXTURES_FOLDER := "textures"
const DEFAULT_MAP_LAYERS_CONFIG := "res://maps/map_layers.yml"
const DEFAULT_TEXTURE_EXCLUSIONS := [
	"*_albedo", "*_ao", "*_emission", "*_height", "*_metallic",
	"*_normal", "*_orm", "*_roughness", "*_sss",
]

enum _Stage {
	IDLE,
	QUERYING_TB_RELEASE,
	DOWNLOADING_TB_ARCHIVE,
	QUERYING_MESS_RELEASE,
	DOWNLOADING_MESS_ARCHIVE,
}

var _stage: _Stage = _Stage.IDLE
var _dialog: Window = null
var _status_label: Label = null
var _progress_bar: ProgressBar = null
var _log_box: RichTextLabel = null
var _close_button: Button = null
var _http: HTTPRequest = null
var _download_zip_path: String = ""
var _target_tag_name: String = ""
var _force_redownload: bool = false

static func register_project_settings() -> void:
	FGDRegistry.ensure_project_settings()
	_add_setting(SETTING_GAME_NAME, "", TYPE_STRING)
	_add_setting(SETTING_TRENCHBROOM_DIR, DEFAULT_TRENCHBROOM_DIR, TYPE_STRING, PROPERTY_HINT_DIR)
	_add_setting(SETTING_MESS_DIR, DEFAULT_MESS_DIR, TYPE_STRING, PROPERTY_HINT_DIR)
	_add_setting(SETTING_TEXTURES_FOLDER, DEFAULT_TEXTURES_FOLDER, TYPE_STRING)
	_add_setting(SETTING_FGD_FILE, "", TYPE_STRING, PROPERTY_HINT_FILE, "*.tres,*.res")
	_add_setting(SETTING_GAME_CONFIG_FILE, "", TYPE_STRING, PROPERTY_HINT_FILE, "*.cfg,*.tres")
	_add_setting(SETTING_MAP_LAYERS_CONFIG, DEFAULT_MAP_LAYERS_CONFIG, TYPE_STRING, PROPERTY_HINT_FILE, "*.yml,*.yaml")
	_add_setting(SETTING_MAP_COMPILER_SCRIPT, "", TYPE_STRING, PROPERTY_HINT_FILE, "*.gd")

static func _add_setting(
	key: String,
	default_val: Variant,
	vtype: int,
	hint: int = PROPERTY_HINT_NONE,
	hint_string: String = ""
) -> void:
	if not ProjectSettings.has_setting(key):
		ProjectSettings.set_setting(key, default_val)
	ProjectSettings.set_initial_value(key, default_val)
	var info := {
		"name": key,
		"type": vtype,
	}
	if hint != PROPERTY_HINT_NONE:
		info["hint"] = hint
	if not hint_string.is_empty():
		info["hint_string"] = hint_string
	ProjectSettings.add_property_info(info)

static func resolve_game_name() -> String:
	var explicit := str(ProjectSettings.get_setting(SETTING_GAME_NAME, "")).strip_edges()
	if not explicit.is_empty():
		return explicit
	var app_name := str(ProjectSettings.get_setting("application/config/name", "FuncGodot")).strip_edges()
	if app_name.is_empty():
		return "FuncGodot"
	var regex := RegEx.new()
	regex.compile("[^A-Za-z0-9_-]+")
	var sanitized := regex.sub(app_name, "_", true).trim_prefix("_").trim_suffix("_")
	return sanitized if not sanitized.is_empty() else "FuncGodot"

static func resolve_trenchbroom_res_dir() -> String:
	var dir := str(ProjectSettings.get_setting(SETTING_TRENCHBROOM_DIR, DEFAULT_TRENCHBROOM_DIR)).strip_edges()
	return dir if not dir.is_empty() else DEFAULT_TRENCHBROOM_DIR

static func resolve_trenchbroom_abs_dir() -> String:
	var dir := resolve_trenchbroom_res_dir()
	if dir.begins_with("res://") or dir.begins_with("user://"):
		return ProjectSettings.globalize_path(dir).trim_suffix("/").trim_suffix("\\")
	return dir.trim_suffix("/").trim_suffix("\\")

static func resolve_mess_res_dir() -> String:
	var dir := str(ProjectSettings.get_setting(SETTING_MESS_DIR, DEFAULT_MESS_DIR)).strip_edges()
	return dir if not dir.is_empty() else DEFAULT_MESS_DIR

static func resolve_mess_abs_dir() -> String:
	var dir := resolve_mess_res_dir()
	if dir.begins_with("res://") or dir.begins_with("user://"):
		return ProjectSettings.globalize_path(dir).trim_suffix("/").trim_suffix("\\")
	return dir.trim_suffix("/").trim_suffix("\\")

static func resolve_textures_folder() -> String:
	var configured := str(ProjectSettings.get_setting(SETTING_TEXTURES_FOLDER, "")).strip_edges()
	if not configured.is_empty():
		return configured.trim_prefix("res://").trim_prefix("/").trim_suffix("/")
	var map_settings_path := str(ProjectSettings.get_setting(
		"func_godot/default_map_settings",
		"res://addons/func_godot/func_godot_default_map_settings.tres"
	))
	if ResourceLoader.exists(map_settings_path):
		var ms = load(map_settings_path)
		if ms != null and "base_texture_dir" in ms:
			var btd := str(ms.base_texture_dir).strip_edges().trim_prefix("res://").trim_prefix("/").trim_suffix("/")
			if not btd.is_empty():
				return btd
	return DEFAULT_TEXTURES_FOLDER

static func resolve_inverse_scale() -> int:
	var map_settings_path := str(ProjectSettings.get_setting(
		"func_godot/default_map_settings",
		"res://addons/func_godot/func_godot_default_map_settings.tres"
	))
	if ResourceLoader.exists(map_settings_path):
		var ms = load(map_settings_path)
		if ms != null and "inverse_scale_factor" in ms:
			var isf := int(round(float(ms.inverse_scale_factor)))
			if isf > 0:
				return isf
	return 32

static func resolve_fgd_resource(reload_from_disk: bool = true) -> FuncGodotFGDFile:
	var explicit := str(ProjectSettings.get_setting(SETTING_FGD_FILE, "")).strip_edges()
	if not explicit.is_empty() and (FileAccess.file_exists(explicit) or ResourceLoader.exists(explicit)):
		var res := ResourceLoader.load(explicit, "", ResourceLoader.CACHE_MODE_REPLACE) if reload_from_disk else load(explicit)
		if res is FuncGodotFGDFile:
			return res as FuncGodotFGDFile

	var cfg_res_path := str(ProjectSettings.get_setting(SETTING_GAME_CONFIG_FILE, "")).strip_edges()
	if cfg_res_path.ends_with(".tres") and (FileAccess.file_exists(cfg_res_path) or ResourceLoader.exists(cfg_res_path)):
		var cfg_res := load(cfg_res_path)
		if cfg_res is TrenchBroomGameConfig and (cfg_res as TrenchBroomGameConfig).fgd_file != null:
			return (cfg_res as TrenchBroomGameConfig).fgd_file

	var master := FGDRegistry.get_master_fgd(reload_from_disk)
	if master != null and "reload_subresources_on_export" in master:
		master.set("reload_subresources_on_export", reload_from_disk)
	return master

static func resolve_trenchbroom_executable(tb_abs_dir: String = "", os_name: String = "") -> String:
	var base := tb_abs_dir if not tb_abs_dir.is_empty() else resolve_trenchbroom_abs_dir()
	var active_os := os_name if not os_name.is_empty() else OS.get_name()
	var candidates: Array[String] = []
	match active_os:
		"Windows":
			candidates = [
				base.path_join("TrenchBroom.exe"),
				base.path_join("bin/TrenchBroom.exe"),
			]
		"macOS":
			candidates = [
				base.path_join("TrenchBroom.app/Contents/MacOS/TrenchBroom"),
				base.path_join("TrenchBroom"),
			]
		_:
			candidates = [
				base.path_join("trenchbroom"),
				base.path_join("bin/trenchbroom"),
				base.path_join("TrenchBroom"),
			]
	for cand in candidates:
		if FileAccess.file_exists(cand):
			return cand
	return candidates[0]

static func resolve_mess_executable(mess_abs_dir: String = "", os_name: String = "") -> String:
	var env_mess := OS.get_environment("MESS_EXE").strip_edges()
	if mess_abs_dir.is_empty() and not env_mess.is_empty() and FileAccess.file_exists(env_mess):
		return env_mess
	var base := mess_abs_dir if not mess_abs_dir.is_empty() else resolve_mess_abs_dir()
	var active_os := os_name if not os_name.is_empty() else OS.get_name()
	var candidates: Array[String] = []
	if active_os == "Windows":
		candidates = [
			base.path_join("MESS.exe"),
			base.path_join("mess.exe"),
		]
	else:
		candidates = [
			base.path_join("MESS"),
			base.path_join("mess"),
			base.path_join("MESS.exe"),
		]
	for cand in candidates:
		if FileAccess.file_exists(cand):
			return cand
	return candidates[0]

static func resolve_bundled_games_root(tb_abs_dir: String = "", os_name: String = "") -> String:
	var base := tb_abs_dir if not tb_abs_dir.is_empty() else resolve_trenchbroom_abs_dir()
	var active_os := os_name if not os_name.is_empty() else OS.get_name()
	if active_os == "macOS":
		var app_res := base.path_join("TrenchBroom.app/Contents/Resources")
		if DirAccess.dir_exists_absolute(app_res):
			return app_res.path_join("games")
	elif active_os != "Windows":
		var share_dir := base.path_join("share/trenchbroom")
		if DirAccess.dir_exists_absolute(share_dir):
			return share_dir.path_join("games")
	return base.path_join("games")

static func resolve_trenchbroom_user_data_dir(os_name: String = "") -> String:
	var active_os := os_name if not os_name.is_empty() else OS.get_name()
	match active_os:
		"Windows":
			var appdata := OS.get_environment("APPDATA").strip_edges()
			if not appdata.is_empty():
				return appdata.path_join("TrenchBroom")
			return OS.get_user_data_dir().get_base_dir().get_base_dir().path_join("TrenchBroom")
		"macOS":
			var home := OS.get_environment("HOME").strip_edges()
			if not home.is_empty():
				return home.path_join("Library/Application Support/TrenchBroom")
			return OS.get_data_dir().path_join("TrenchBroom")
		_:
			var home := OS.get_environment("HOME").strip_edges()
			if not home.is_empty():
				return home.path_join(".TrenchBroom")
			return OS.get_data_dir().path_join(".TrenchBroom")

## Collects all target `games/<GameName>` directories:
##   1. Primary: `bin/trenchbroom/.../games/<GameName>` (always included)
##   2. Secondary syncs: `bin/trenchbroom/defaults/games/<GameName>`, `<UserDataPath>/games/<GameName>`,
##      and `res://editor/games/<GameName>` IF those directories already exist on disk.
static func resolve_target_game_dirs(
	tb_abs_dir: String = "",
	game_name: String = "",
	user_data_dir_override: String = ""
) -> Array[String]:
	var base := tb_abs_dir if not tb_abs_dir.is_empty() else resolve_trenchbroom_abs_dir()
	var gname := game_name if not game_name.is_empty() else resolve_game_name()
	var out: Array[String] = []

	var primary := resolve_bundled_games_root(base).path_join(gname)
	out.append(primary)

	var defaults_games_parent := base.path_join("defaults/games")
	if DirAccess.dir_exists_absolute(defaults_games_parent):
		var defaults_game_dir := defaults_games_parent.path_join(gname)
		if not out.has(defaults_game_dir):
			out.append(defaults_game_dir)

	var editor_game_dir := ProjectSettings.globalize_path("res://editor/games/" + gname).trim_suffix("/").trim_suffix("\\")
	if DirAccess.dir_exists_absolute(editor_game_dir) and not out.has(editor_game_dir):
		out.append(editor_game_dir)

	var udata := user_data_dir_override if not user_data_dir_override.is_empty() else resolve_trenchbroom_user_data_dir()
	if not udata.is_empty():
		var udata_game_dir := udata.path_join("games").path_join(gname)
		if DirAccess.dir_exists_absolute(udata_game_dir) and not out.has(udata_game_dir):
			out.append(udata_game_dir)

	return out

## Selects the matching TrenchBroom `.zip` release asset from GitHub's `/releases/latest` JSON payload.
static func select_release_asset(
	release_payload: Dictionary,
	os_name: String = "",
	arch_name: String = ""
) -> Dictionary:
	var active_os := (os_name if not os_name.is_empty() else OS.get_name()).to_lower()
	var active_arch := (arch_name if not arch_name.is_empty() else Engine.get_architecture_name()).to_lower()
	var is_arm := active_arch.contains("arm") or active_arch.contains("aarch64")
	var tag := str(release_payload.get("tag_name", "")).strip_edges()

	var assets = release_payload.get("assets", [])
	if not (assets is Array):
		return {}

	var zip_assets: Array[Dictionary] = []
	for raw_asset in assets:
		if not (raw_asset is Dictionary):
			continue
		var aname := str(raw_asset.get("name", "")).strip_edges()
		var lower := aname.to_lower()
		if not lower.ends_with(".zip") or lower.ends_with(".zip.md5") or lower.ends_with(".md5"):
			continue
		zip_assets.append(raw_asset)

	var preferred_tokens: Array[String] = []
	var fallback_tokens: Array[String] = []
	if active_os.contains("windows"):
		if is_arm:
			preferred_tokens = ["win64-arm64", "windows-arm64", "win-arm64"]
		else:
			preferred_tokens = ["win64-amd64", "win64-x86_64", "windows-x86_64"]
		fallback_tokens = ["win64", "win"]
	elif active_os.contains("macos") or active_os.contains("osx") or active_os.contains("darwin"):
		if is_arm:
			preferred_tokens = ["macos-arm64", "macos-universal"]
		else:
			preferred_tokens = ["macos-x86_64", "macos-amd64", "macos-universal"]
		fallback_tokens = ["macos", "darwin"]
	else:
		if is_arm:
			preferred_tokens = ["linux-arm64", "linux-aarch64"]
		else:
			preferred_tokens = ["linux-x86_64", "linux-amd64"]
		fallback_tokens = ["linux"]

	for token_list in [preferred_tokens, fallback_tokens]:
		for tok in token_list:
			for asset in zip_assets:
				var lower_name := str(asset.get("name", "")).to_lower()
				if lower_name.contains(tok):
					return {
						"name": str(asset.get("name", "")),
						"browser_download_url": str(asset.get("browser_download_url", "")),
						"size": int(asset.get("size", 0)),
						"tag_name": tag,
					}
	return {}

## Selects the matching MESS `.zip` release asset from `pwitvoet/mess`'s `/releases/latest` JSON payload.
static func select_mess_release_asset(
	release_payload: Dictionary,
	os_name: String = "",
	arch_name: String = ""
) -> Dictionary:
	var active_os := (os_name if not os_name.is_empty() else OS.get_name()).to_lower()
	var active_arch := (arch_name if not arch_name.is_empty() else Engine.get_architecture_name()).to_lower()
	var is_32bit := active_arch == "x86" or active_arch == "x86_32" or active_arch == "i386"
	var tag := str(release_payload.get("tag_name", "")).strip_edges()

	var assets = release_payload.get("assets", [])
	if not (assets is Array):
		return {}

	var zip_assets: Array[Dictionary] = []
	for raw_asset in assets:
		if not (raw_asset is Dictionary):
			continue
		var aname := str(raw_asset.get("name", "")).strip_edges()
		var lower := aname.to_lower()
		if not lower.ends_with(".zip") or lower.ends_with(".md5"):
			continue
		zip_assets.append(raw_asset)

	var preferred_tokens: Array[String] = []
	if active_os.contains("windows"):
		if is_32bit:
			preferred_tokens = ["win32", "win64"]
		else:
			preferred_tokens = ["win64", "win32"]
	elif active_os.contains("macos") or active_os.contains("osx") or active_os.contains("darwin"):
		preferred_tokens = ["macos", "osx", "darwin"]
	else:
		preferred_tokens = ["linux64", "linux"]

	for tok in preferred_tokens:
		for asset in zip_assets:
			var lower_name := str(asset.get("name", "")).to_lower()
			if lower_name.contains(tok):
				return {
					"name": str(asset.get("name", "")),
					"browser_download_url": str(asset.get("browser_download_url", "")),
					"size": int(asset.get("size", 0)),
					"tag_name": tag,
				}
	return {}

static func detect_installed_trenchbroom_version(tb_abs_dir: String = "") -> String:
	var base := tb_abs_dir if not tb_abs_dir.is_empty() else resolve_trenchbroom_abs_dir()
	var exe := resolve_trenchbroom_executable(base)
	if not FileAccess.file_exists(exe):
		return ""
	var marker := base.path_join(".tb_version")
	if FileAccess.file_exists(marker):
		var v := FileAccess.get_file_as_string(marker).strip_edges()
		if not v.is_empty():
			return v
	var manual_candidates := [
		base.path_join("manual/index.html"),
		base.path_join("TrenchBroom.app/Contents/Resources/manual/index.html"),
		base.path_join("share/trenchbroom/manual/index.html"),
	]
	for manual_path in manual_candidates:
		if FileAccess.file_exists(manual_path):
			var head := FileAccess.open(manual_path, FileAccess.READ)
			if head != null:
				var chunk := head.get_buffer(min(4096, head.get_length())).get_string_from_utf8()
				head.close()
				var rx := RegEx.new()
				rx.compile("v20\\d\\d\\.\\d+(?:\\.\\d+)?")
				var m := rx.search(chunk)
				if m != null:
					return m.get_string()
	return ""

static func detect_installed_mess_version(mess_abs_dir: String = "") -> String:
	var base := mess_abs_dir if not mess_abs_dir.is_empty() else resolve_mess_abs_dir()
	var exe := resolve_mess_executable(base)
	if not FileAccess.file_exists(exe):
		return ""
	var marker := base.path_join(".mess_version")
	if FileAccess.file_exists(marker):
		var v := FileAccess.get_file_as_string(marker).strip_edges()
		if not v.is_empty():
			return v
	if FileAccess.file_exists(base.path_join("mess.config")) and DirAccess.dir_exists_absolute(base.path_join("template_entities")):
		return "installed"
	return ""

static func extract_zip_to_trenchbroom_dir(
	zip_path: String,
	tb_abs_dir: String,
	version_tag: String = ""
) -> Error:
	return _extract_zip_archive(zip_path, tb_abs_dir, ".tb_version", version_tag)

static func extract_zip_to_mess_dir(
	zip_path: String,
	mess_abs_dir: String,
	version_tag: String = ""
) -> Error:
	return _extract_zip_archive(zip_path, mess_abs_dir, ".mess_version", version_tag)

static func _extract_zip_archive(
	zip_path: String,
	dest_abs_dir: String,
	version_marker_file: String = "",
	version_tag: String = ""
) -> Error:
	var reader := ZIPReader.new()
	var err := reader.open(zip_path)
	if err != OK:
		return err

	var files := reader.get_files()
	if files.is_empty():
		reader.close()
		return ERR_FILE_CORRUPT

	# Detect if every archive entry lives inside a single wrapper directory (excluding `.app`).
	var strip_prefix := ""
	var first_segments: Dictionary = {}
	for raw_entry in files:
		var norm := str(raw_entry).replace("\\", "/").trim_prefix("/")
		if norm.is_empty():
			continue
		var slash := norm.find("/")
		if slash <= 0:
			first_segments.clear()
			break
		first_segments[norm.substr(0, slash)] = true
	if first_segments.size() == 1:
		var only_seg := str(first_segments.keys()[0])
		if not only_seg.to_lower().ends_with(".app"):
			strip_prefix = only_seg + "/"

	var mk_err := DirAccess.make_dir_recursive_absolute(dest_abs_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(dest_abs_dir):
		reader.close()
		return mk_err

	for raw_entry in files:
		var entry := str(raw_entry)
		var norm := entry.replace("\\", "/").trim_prefix("/")
		if not strip_prefix.is_empty() and norm.begins_with(strip_prefix):
			norm = norm.substr(strip_prefix.length())
		if norm.is_empty() or norm.contains(".."):
			continue

		var dest_path := dest_abs_dir.path_join(norm)
		if norm.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(dest_path.trim_suffix("/"))
			continue

		var parent_dir := dest_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(parent_dir):
			DirAccess.make_dir_recursive_absolute(parent_dir)

		var bytes := reader.read_file(entry)
		var out_file := FileAccess.open(dest_path, FileAccess.WRITE)
		if out_file == null:
			var write_err := FileAccess.get_open_error()
			reader.close()
			return write_err
		out_file.store_buffer(bytes)
		out_file.close()

		if OS.get_name() != "Windows":
			var lower_norm := norm.to_lower()
			if lower_norm == "trenchbroom" or lower_norm.ends_with("/trenchbroom") or lower_norm == "mess" or lower_norm.ends_with("/mess") or lower_norm.contains("/macos/") or lower_norm.contains(".so"):
				FileAccess.set_unix_permissions(dest_path, 0x1ED) # 0755 (rwxr-xr-x)

	reader.close()

	ensure_gdignore(dest_abs_dir)
	if not version_marker_file.is_empty() and not version_tag.is_empty():
		var vf := FileAccess.open(dest_abs_dir.path_join(version_marker_file), FileAccess.WRITE)
		if vf != null:
			vf.store_string(version_tag + "\n")
			vf.close()

	return OK

static func ensure_gdignore(dir_abs: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_abs):
		DirAccess.make_dir_recursive_absolute(dir_abs)
	var gdignore_path := dir_abs.path_join(".gdignore")
	if not FileAccess.file_exists(gdignore_path):
		var f := FileAccess.open(gdignore_path, FileAccess.WRITE)
		if f != null:
			f.store_string("")
			f.close()

static func build_game_config_text(
	game_name: String,
	textures_folder: String,
	fgd_filename: String,
	entity_scale: int = 32
) -> String:
	var cfg_override := str(ProjectSettings.get_setting(SETTING_GAME_CONFIG_FILE, "")).strip_edges()
	if cfg_override.ends_with(".tres") and (FileAccess.file_exists(cfg_override) or ResourceLoader.exists(cfg_override)):
		var cfg_res := load(cfg_override)
		if cfg_res is TrenchBroomGameConfig:
			var dup_cfg := (cfg_res as TrenchBroomGameConfig).duplicate() as TrenchBroomGameConfig
			dup_cfg.game_name = game_name
			dup_cfg.textures_root_folder = textures_folder
			return dup_cfg._build_class_text()

	var template_candidates: Array[String] = []
	if cfg_override.ends_with(".cfg") and FileAccess.file_exists(cfg_override):
		template_candidates.append(cfg_override)
	var editor_cfg := "res://editor/games/%s/GameConfig.cfg" % game_name
	if FileAccess.file_exists(editor_cfg) and not template_candidates.has(editor_cfg):
		template_candidates.append(editor_cfg)

	for cand in template_candidates:
		var raw_text := FileAccess.get_file_as_string(cand)
		var parsed = JSON.parse_string(raw_text)
		if parsed is Dictionary:
			var dict := (parsed as Dictionary).duplicate(true)
			dict["version"] = 9
			dict["name"] = game_name
			if not (dict.get("materials") is Dictionary):
				dict["materials"] = {}
			(dict["materials"] as Dictionary)["root"] = textures_folder
			if not (dict.get("entities") is Dictionary):
				dict["entities"] = {}
			(dict["entities"] as Dictionary)["definitions"] = [fgd_filename]
			if not dict.has("compilationTools"):
				dict["compilationTools"] = _default_compilation_tools()
			return JSON.stringify(dict, "\t") + "\n"

	var cfg_dict := {
		"version": 9,
		"name": game_name,
		"icon": "icon.png",
		"fileformats": [
			{"format": "Valve", "initialmap": "initial_valve.map"},
			{"format": "Standard"},
			{"format": "Quake2"},
			{"format": "Quake3"},
		],
		"filesystem": {
			"searchpath": ".",
			"packageformat": {"extension": ".zip", "format": "zip"},
		},
		"materials": {
			"root": textures_folder,
			"extensions": [".bmp", ".exr", ".hdr", ".jpeg", ".jpg", ".png", ".tga", ".webp", ".D", ".C"],
			"excludes": DEFAULT_TEXTURE_EXCLUSIONS,
			"palette": "",
			"attribute": "wad",
		},
		"entities": {
			"definitions": [fgd_filename],
			"defaultcolor": "0.6 0.6 0.6 1.0",
			"scale": entity_scale,
		},
		"tags": {
			"brush": FGDRegistry.get_brush_tags(),
			"brushface": FGDRegistry.get_face_tags(),
		},
		"faceattribs": {
			"defaults": {"scale": [1.0, 1.0]},
			"contentflags": [],
			"surfaceflags": [],
		},
		"compilationTools": _default_compilation_tools(),
	}
	return JSON.stringify(cfg_dict, "\t") + "\n"

static func _default_compilation_tools() -> Array[Dictionary]:
	return [
		{
			"name": "mess",
			"description": "Path to MESS executable (Macro Entity Substitution System) used to split TrenchBroom layers into per-level .map files",
		},
		{
			"name": "godot",
			"description": "Path to Godot Engine executable used to compile FuncGodot Level .tscn scenes",
		},
	]

static func build_default_compilation_profiles_text() -> String:
	var profiles_dict := {
		"version": 1,
		"profiles": [
			{
				"name": "Split Layers & Compile Levels (MESS + Godot)",
				"workdir": "${GAME_DIR_PATH}",
				"tasks": [
					{
						"type": "tool",
						"enabled": true,
						"tool": "${TOOL_DIR_PATH}/godot",
						"parameters": "--headless --path \"${GAME_DIR_PATH}\" --script res://addons/solvin-trenchbroom/scripts/map_compiler_cli.gd -- --recompile-all --from-map \"${MAP_DIR_PATH}/${MAP_FULL_NAME}\"",
						"treatNonZeroResultCodeAsError": true,
					},
				],
			},
			{
				"name": "Force Rebuild All Split Levels (MESS + Godot)",
				"workdir": "${GAME_DIR_PATH}",
				"tasks": [
					{
						"type": "tool",
						"enabled": true,
						"tool": "${TOOL_DIR_PATH}/godot",
						"parameters": "--headless --path \"${GAME_DIR_PATH}\" --script res://addons/solvin-trenchbroom/scripts/map_compiler_cli.gd -- --recompile-all --force --from-map \"${MAP_DIR_PATH}/${MAP_FULL_NAME}\"",
						"treatNonZeroResultCodeAsError": true,
					},
				],
			},
		],
	}
	return JSON.stringify(profiles_dict, "\t") + "\n"

static func _write_game_support_files(
	target_game_dir: String,
	game_name: String,
	cfg_text: String,
	overwrite_cfg: bool
) -> void:
	if not DirAccess.dir_exists_absolute(target_game_dir):
		DirAccess.make_dir_recursive_absolute(target_game_dir)

	var cfg_path := target_game_dir.path_join("GameConfig.cfg")
	if overwrite_cfg or not FileAccess.file_exists(cfg_path):
		var cf := FileAccess.open(cfg_path, FileAccess.WRITE)
		if cf != null:
			cf.store_string(cfg_text)
			cf.close()

	# Copy CompilationProfiles.cfg from res://editor/games/<GameName>/ if present, otherwise generate default profiles
	var comp_src := ProjectSettings.globalize_path("res://editor/games/%s/CompilationProfiles.cfg" % game_name)
	var comp_dst := target_game_dir.path_join("CompilationProfiles.cfg")
	if FileAccess.file_exists(comp_src):
		if comp_src.replace("\\", "/") != comp_dst.replace("\\", "/"):
			var comp_bytes := FileAccess.get_file_as_bytes(comp_src)
			var comp_out := FileAccess.open(comp_dst, FileAccess.WRITE)
			if comp_out != null:
				comp_out.store_buffer(comp_bytes)
				comp_out.close()
	elif overwrite_cfg or not FileAccess.file_exists(comp_dst):
		var default_comp := FileAccess.open(comp_dst, FileAccess.WRITE)
		if default_comp != null:
			default_comp.store_string(build_default_compilation_profiles_text())
			default_comp.close()

	# Ensure 32x32 icon.png
	var icon_dst := target_game_dir.path_join("icon.png")
	if overwrite_cfg or not FileAccess.file_exists(icon_dst):
		var editor_icon := ProjectSettings.globalize_path("res://editor/games/%s/icon.png" % game_name)
		if FileAccess.file_exists(editor_icon) and editor_icon.replace("\\", "/") != icon_dst.replace("\\", "/"):
			var ib := FileAccess.get_file_as_bytes(editor_icon)
			var io := FileAccess.open(icon_dst, FileAccess.WRITE)
			if io != null:
				io.store_buffer(ib)
				io.close()
		else:
			var icon_res_path := str(ProjectSettings.get_setting("application/config/icon", "res://addons/func_godot/icon32.png"))
			if not ResourceLoader.exists(icon_res_path):
				icon_res_path = "res://addons/func_godot/icon32.png"
			if ResourceLoader.exists(icon_res_path):
				var tex := load(icon_res_path) as Texture2D
				if tex != null:
					var img := tex.get_image()
					if img != null:
						img.resize(32, 32, Image.INTERPOLATE_LANCZOS)
						img.save_png(icon_dst)

	# Ensure initial_valve.map exists so File -> New in TrenchBroom works out of the box
	var init_map_dst := target_game_dir.path_join("initial_valve.map")
	if not FileAccess.file_exists(init_map_dst):
		var editor_init := ProjectSettings.globalize_path("res://editor/games/%s/initial_valve.map" % game_name)
		if FileAccess.file_exists(editor_init) and editor_init.replace("\\", "/") != init_map_dst.replace("\\", "/"):
			var mb := FileAccess.get_file_as_bytes(editor_init)
			var mo := FileAccess.open(init_map_dst, FileAccess.WRITE)
			if mo != null:
				mo.store_buffer(mb)
				mo.close()
		else:
			var starter_map := "// Game: %s\n// Format: Valve\n// entity 0\n{\n\"classname\" \"worldspawn\"\n\"mapversion\" \"220\"\n\"_vertex_merge_distance\" \"0.01\"\n}\n" % game_name
			var mf := FileAccess.open(init_map_dst, FileAccess.WRITE)
			if mf != null:
				mf.store_string(starter_map)
				mf.close()

	# Sync .gltf / .glb entity preview models from res://models/ if present
	var models_src_dir := ProjectSettings.globalize_path("res://models")
	if DirAccess.dir_exists_absolute(models_src_dir):
		var dir := DirAccess.open(models_src_dir)
		if dir != null:
			var model_files: Array[String] = []
			dir.list_dir_begin()
			while true:
				var fn := dir.get_next()
				if fn.is_empty():
					break
				if not dir.current_is_dir() and (fn.ends_with(".gltf") or fn.ends_with(".glb")):
					model_files.append(fn)
			dir.list_dir_end()
			if not model_files.is_empty():
				var models_dst_dir := target_game_dir.path_join("models")
				DirAccess.make_dir_recursive_absolute(models_dst_dir)
				for fn in model_files:
					var s := models_src_dir.path_join(fn)
					var d := models_dst_dir.path_join(fn)
					if s.replace("\\", "/") != d.replace("\\", "/"):
						var fb := FileAccess.get_file_as_bytes(s)
						var fo := FileAccess.open(d, FileAccess.WRITE)
						if fo != null:
							fo.store_buffer(fb)
							fo.close()

static func _clean_windows_shard_symlinks() -> void:
	if OS.get_name() != "Windows":
		return
	var lib_root := ProjectSettings.globalize_path("res://lib")
	if not DirAccess.dir_exists_absolute(lib_root):
		return
	var d := DirAccess.open(lib_root)
	if d == null:
		return
	d.list_dir_begin()
	while true:
		var sub := d.get_next()
		if sub.is_empty():
			break
		if d.current_is_dir() and sub != "." and sub != "..":
			var sub_dir_path := lib_root.path_join(sub)
			var sub_d := DirAccess.open(sub_dir_path)
			if sub_d != null and sub_d.is_link("lib"):
				OS.execute("cmd", ["/c", "rmdir", sub_dir_path.path_join("lib")])
	d.list_dir_end()

static func update_trenchbroom_preferences(
	game_name: String = "",
	project_root_override: String = "",
	user_data_dir_override: String = "",
	mess_abs_dir_override: String = ""
) -> String:
	var gname := game_name if not game_name.is_empty() else resolve_game_name()
	var proj_root := (project_root_override if not project_root_override.is_empty() else ProjectSettings.globalize_path("res://")).replace("\\", "/").trim_suffix("/")
	var udata := user_data_dir_override if not user_data_dir_override.is_empty() else resolve_trenchbroom_user_data_dir()
	if udata.is_empty():
		return ""
	if not DirAccess.dir_exists_absolute(udata):
		DirAccess.make_dir_recursive_absolute(udata)

	var prefs_path := udata.path_join("Preferences.json")
	var prefs: Dictionary = {}
	if FileAccess.file_exists(prefs_path):
		var raw := FileAccess.get_file_as_string(prefs_path)
		if not raw.strip_edges().is_empty():
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				prefs = (parsed as Dictionary).duplicate(true)

	prefs["Games/%s/Path" % gname] = proj_root
	var godot_exe := OS.get_executable_path().replace("\\", "/")
	if not godot_exe.is_empty():
		prefs["Games/%s/Tool Path/godot" % gname] = godot_exe
	var mess_exe := resolve_mess_executable(mess_abs_dir_override).replace("\\", "/")
	if FileAccess.file_exists(mess_exe):
		prefs["Games/%s/Tool Path/mess" % gname] = mess_exe

	var out := FileAccess.open(prefs_path, FileAccess.WRITE)
	if out != null:
		out.store_string(JSON.stringify(prefs, "\t") + "\n")
		out.close()
	return prefs_path

static func update_func_godot_local_config(tb_abs_dir: String = "", game_name: String = "") -> void:
	var base := tb_abs_dir if not tb_abs_dir.is_empty() else resolve_trenchbroom_abs_dir()
	var gname := game_name if not game_name.is_empty() else resolve_game_name()
	var primary_game_dir := resolve_bundled_games_root(base).path_join(gname).replace("\\", "/")
	var tb_exe := resolve_trenchbroom_executable(base).replace("\\", "/")
	var proj_root := ProjectSettings.globalize_path("res://").replace("\\", "/").trim_suffix("/")

	var cfg := {
		"FGD_OUTPUT_FOLDER": primary_game_dir,
		"TRENCHBROOM_GAME_CONFIG_FOLDER": primary_game_dir,
		"TRENCHBROOM_EXECUTABLE_PATH": tb_exe,
		"NETRADIANT_CUSTOM_GAMEPACKS_FOLDER": "",
		"MAP_EDITOR_GAME_PATH": proj_root,
	}
	var json_str := JSON.stringify(cfg, "\t") + "\n"
	for path in ["user://func_godot_config.json"]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(json_str)
			f.close()

## Compiles the active `FuncGodotFGDFile` (`SolvinTrenchbroomFGDRegistry`) and writes `<FgdName>.fgd`
## into `bin/trenchbroom`'s `games/<GameName>` directory (plus any existing override folders).
static func update_fgd(
	reload_from_disk: bool = true,
	tb_abs_dir_override: String = "",
	user_data_dir_override: String = "",
	overwrite_game_config: bool = false
) -> Dictionary:
	var gname := resolve_game_name()
	var tex_folder := resolve_textures_folder()
	var fgd_res := resolve_fgd_resource(reload_from_disk)
	if fgd_res == null:
		push_error("[SolvinTrenchbroom] Update FGD failed: could not resolve a FuncGodotFGDFile resource.")
		return {"ok": false, "error": "Could not resolve FuncGodotFGDFile"}

	var fgd_base_name := fgd_res.fgd_name.strip_edges()
	if fgd_base_name.is_empty():
		fgd_base_name = str(ProjectSettings.get_setting(FGDRegistry.SETTING_FGD_NAME, "FuncGodot")).strip_edges()
	if fgd_base_name.is_empty():
		fgd_base_name = "FuncGodot"
	var fgd_filename := fgd_base_name + ".fgd"

	var fgd_text := fgd_res.build_class_text(FuncGodotFGDFile.FuncGodotTargetMapEditors.TRENCHBROOM)
	var entity_count := 0
	for line in fgd_text.split("\n"):
		if line.begins_with("@SolidClass") or line.begins_with("@PointClass") or line.begins_with("@BaseClass"):
			entity_count += 1

	var tb_abs := tb_abs_dir_override if not tb_abs_dir_override.is_empty() else resolve_trenchbroom_abs_dir()
	var cfg_text := build_game_config_text(gname, tex_folder, fgd_filename, resolve_inverse_scale())
	var target_dirs := resolve_target_game_dirs(tb_abs, gname, user_data_dir_override)
	var written_paths: Array[String] = []

	for dir_path in target_dirs:
		_write_game_support_files(dir_path, gname, cfg_text, overwrite_game_config)
		var fgd_out_path := dir_path.path_join(fgd_filename)
		var f := FileAccess.open(fgd_out_path, FileAccess.WRITE)
		if f == null:
			push_error("[SolvinTrenchbroom] Failed writing FGD to: " + fgd_out_path)
			continue
		f.store_string(fgd_text)
		f.close()
		written_paths.append(fgd_out_path)
		print("[SolvinTrenchbroom] Exported %s (%d definitions) -> %s" % [fgd_filename, entity_count, fgd_out_path])

	return {
		"ok": not written_paths.is_empty(),
		"game_name": gname,
		"fgd_filename": fgd_filename,
		"entity_count": entity_count,
		"written_paths": written_paths,
	}

## Configures textures directory, `.gdignore` markers, `GameConfig.cfg`, `CompilationProfiles.cfg`,
## FGD export, `Preferences.json` (with `Tool Path/mess` & `Tool Path/godot`), and `FuncGodotLocalConfig`.
static func configure_trenchbroom_environment(
	tb_abs_dir_override: String = "",
	user_data_dir_override: String = "",
	mess_abs_dir_override: String = ""
) -> Dictionary:
	var tb_abs := tb_abs_dir_override if not tb_abs_dir_override.is_empty() else resolve_trenchbroom_abs_dir()
	var mess_abs := mess_abs_dir_override if not mess_abs_dir_override.is_empty() else resolve_mess_abs_dir()
	var gname := resolve_game_name()
	var tex_folder := resolve_textures_folder()

	ensure_gdignore(tb_abs)
	if DirAccess.dir_exists_absolute(mess_abs):
		ensure_gdignore(mess_abs)
	_clean_windows_shard_symlinks()

	# Ensure project textures folder exists on disk and matches FuncGodotMapSettings
	var tex_abs := ProjectSettings.globalize_path("res://" + tex_folder)
	if not DirAccess.dir_exists_absolute(tex_abs):
		DirAccess.make_dir_recursive_absolute(tex_abs)

	var map_settings_path := str(ProjectSettings.get_setting(
		"func_godot/default_map_settings",
		"res://addons/func_godot/func_godot_default_map_settings.tres"
	))
	if ResourceLoader.exists(map_settings_path):
		var ms = load(map_settings_path)
		if ms != null and "base_texture_dir" in ms and str(ms.base_texture_dir).strip_edges().is_empty():
			ms.base_texture_dir = "res://" + tex_folder
			ResourceSaver.save(ms, map_settings_path)

	var fgd_result := update_fgd(true, tb_abs, user_data_dir_override, true)
	var prefs_path := update_trenchbroom_preferences(gname, "", user_data_dir_override, mess_abs)
	update_func_godot_local_config(tb_abs, gname)

	fgd_result["preferences_path"] = prefs_path
	fgd_result["textures_dir"] = tex_abs
	fgd_result["trenchbroom_exe"] = resolve_trenchbroom_executable(tb_abs)
	fgd_result["mess_exe"] = resolve_mess_executable(mess_abs)
	return fgd_result

# ==============================================================================
# Interactive Editor `Setup Trenchbroom` Dialog + Async Download State Machine
# ==============================================================================

func start_setup_trenchbroom(force_redownload: bool = false) -> void:
	if _stage != _Stage.IDLE:
		if _dialog != null and is_instance_valid(_dialog):
			_dialog.popup_centered()
		return

	_force_redownload = force_redownload
	_ensure_dialog()
	_log_box.clear()
	_progress_bar.indeterminate = true
	_progress_bar.value = 0.0
	_close_button.text = "Cancel"
	_set_status("Checking latest official TrenchBroom release on GitHub...")
	_append_log("TrenchBroom directory: %s" % resolve_trenchbroom_abs_dir())
	_append_log("MESS directory: %s" % resolve_mess_abs_dir())
	_dialog.popup_centered()

	_ensure_http()
	_stage = _Stage.QUERYING_TB_RELEASE
	set_process(true)
	var headers := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: Godot-SolvinTrenchbroom/1.0",
	])
	var err := _http.request(GITHUB_LATEST_RELEASE_URL, headers)
	if err != OK:
		_finish_with_error("Failed starting GitHub release request (Error %d)." % err)

func _start_mess_query() -> void:
	_stage = _Stage.QUERYING_MESS_RELEASE
	_progress_bar.indeterminate = true
	_set_status("Checking latest official MESS release on GitHub...")
	var headers := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: Godot-SolvinTrenchbroom/1.0",
	])
	var err := _http.request(MESS_LATEST_RELEASE_URL, headers)
	if err != OK:
		_append_log("Warning: Could not start MESS release query (Error %d); continuing configuration." % err)
		_finalize_configuration()

func _process(_delta: float) -> void:
	if (_stage == _Stage.DOWNLOADING_TB_ARCHIVE or _stage == _Stage.DOWNLOADING_MESS_ARCHIVE) and _http != null and is_instance_valid(_http):
		var label := "TrenchBroom" if _stage == _Stage.DOWNLOADING_TB_ARCHIVE else "MESS"
		var dl := _http.get_downloaded_bytes()
		var total := _http.get_body_size()
		if total > 0:
			_progress_bar.indeterminate = false
			var pct := clampf(float(dl) * 100.0 / float(total), 0.0, 100.0)
			_progress_bar.value = pct
			_set_status("Downloading %s %s... %.1f / %.1f MB (%.0f%%)" % [
				label,
				_target_tag_name,
				float(dl) / 1048576.0,
				float(total) / 1048576.0,
				pct,
			])
		else:
			_progress_bar.indeterminate = true
			_set_status("Downloading %s %s... %.1f MB" % [
				label,
				_target_tag_name,
				float(dl) / 1048576.0,
			])

func _on_http_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	match _stage:
		_Stage.QUERYING_TB_RELEASE:
			_handle_tb_release_response(result, response_code, body)
		_Stage.DOWNLOADING_TB_ARCHIVE:
			_handle_tb_download_completed(result, response_code)
		_Stage.QUERYING_MESS_RELEASE:
			_handle_mess_release_response(result, response_code, body)
		_Stage.DOWNLOADING_MESS_ARCHIVE:
			_handle_mess_download_completed(result, response_code)

func _handle_tb_release_response(result: int, response_code: int, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		var existing_exe := resolve_trenchbroom_executable()
		if FileAccess.file_exists(existing_exe):
			_append_log("Warning: Could not reach GitHub API for TrenchBroom (HTTP %d); using existing binary." % response_code)
			_start_mess_query()
			return
		_finish_with_error("GitHub TrenchBroom release query failed (result=%d, HTTP=%d)." % [result, response_code])
		return

	var payload = JSON.parse_string(body.get_string_from_utf8())
	if not (payload is Dictionary):
		_finish_with_error("Unexpected JSON response from TrenchBroom releases API.")
		return

	var asset := select_release_asset(payload as Dictionary)
	if asset.is_empty() or str(asset.get("browser_download_url", "")).is_empty():
		_finish_with_error("No compatible TrenchBroom .zip asset found for %s (%s)." % [
			OS.get_name(),
			Engine.get_architecture_name(),
		])
		return

	_target_tag_name = str(asset.get("tag_name", ""))
	var asset_name := str(asset.get("name", "TrenchBroom.zip"))
	var download_url := str(asset.get("browser_download_url", ""))
	var tb_abs := resolve_trenchbroom_abs_dir()
	var installed_ver := detect_installed_trenchbroom_version(tb_abs)

	if not _force_redownload and not _target_tag_name.is_empty() and installed_ver == _target_tag_name:
		_append_log("TrenchBroom %s is already installed at %s." % [_target_tag_name, tb_abs])
		var vf := FileAccess.open(tb_abs.path_join(".tb_version"), FileAccess.WRITE)
		if vf != null:
			vf.store_string(_target_tag_name + "\n")
			vf.close()
		_start_mess_query()
		return

	_download_zip_path = OS.get_cache_dir().path_join(asset_name)
	if FileAccess.file_exists(_download_zip_path):
		DirAccess.remove_absolute(_download_zip_path)

	_append_log("Downloading %s (%s)..." % [asset_name, _target_tag_name])
	_http.download_file = _download_zip_path
	_stage = _Stage.DOWNLOADING_TB_ARCHIVE
	var dl_err := _http.request(download_url, PackedStringArray(["User-Agent: Godot-SolvinTrenchbroom/1.0"]))
	if dl_err != OK:
		_http.download_file = ""
		_finish_with_error("Failed starting TrenchBroom archive download (Error %d)." % dl_err)

func _handle_tb_download_completed(result: int, response_code: int) -> void:
	_http.download_file = ""
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_finish_with_error("TrenchBroom archive download failed (result=%d, HTTP=%d)." % [result, response_code])
		return

	_progress_bar.indeterminate = false
	_progress_bar.value = 50.0
	_set_status("Extracting TrenchBroom %s into bin/trenchbroom..." % _target_tag_name)
	var tb_abs := resolve_trenchbroom_abs_dir()
	var ex_err := extract_zip_to_trenchbroom_dir(_download_zip_path, tb_abs, _target_tag_name)
	if FileAccess.file_exists(_download_zip_path):
		DirAccess.remove_absolute(_download_zip_path)
	if ex_err != OK:
		_finish_with_error("Failed extracting TrenchBroom archive (Error %d)." % ex_err)
		return

	_append_log("Extracted TrenchBroom %s -> %s" % [_target_tag_name, tb_abs])
	_start_mess_query()

func _handle_mess_release_response(result: int, response_code: int, body: PackedByteArray) -> void:
	var mess_abs := resolve_mess_abs_dir()
	var existing_mess := resolve_mess_executable(mess_abs)
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		if FileAccess.file_exists(existing_mess):
			_append_log("Warning: Could not reach GitHub API for MESS (HTTP %d); using existing MESS binary." % response_code)
			_finalize_configuration()
			return
		_finish_with_error("GitHub MESS release query failed (result=%d, HTTP=%d)." % [result, response_code])
		return

	var payload = JSON.parse_string(body.get_string_from_utf8())
	if not (payload is Dictionary):
		_finish_with_error("Unexpected JSON response from MESS releases API.")
		return

	var asset := select_mess_release_asset(payload as Dictionary)
	if asset.is_empty() or str(asset.get("browser_download_url", "")).is_empty():
		_append_log("Note: No prebuilt MESS .zip asset published for %s; skipping MESS download." % OS.get_name())
		_finalize_configuration()
		return

	_target_tag_name = str(asset.get("tag_name", ""))
	var asset_name := str(asset.get("name", "mess.zip"))
	var download_url := str(asset.get("browser_download_url", ""))
	var installed_mess_ver := detect_installed_mess_version(mess_abs)

	if not _force_redownload and (installed_mess_ver == _target_tag_name or installed_mess_ver == "installed"):
		_append_log("MESS %s is already installed at %s." % [_target_tag_name, mess_abs])
		ensure_gdignore(mess_abs)
		var vf := FileAccess.open(mess_abs.path_join(".mess_version"), FileAccess.WRITE)
		if vf != null:
			vf.store_string(_target_tag_name + "\n")
			vf.close()
		_finalize_configuration()
		return

	_download_zip_path = OS.get_cache_dir().path_join(asset_name)
	if FileAccess.file_exists(_download_zip_path):
		DirAccess.remove_absolute(_download_zip_path)

	_append_log("Downloading MESS %s (%s)..." % [_target_tag_name, asset_name])
	_http.download_file = _download_zip_path
	_stage = _Stage.DOWNLOADING_MESS_ARCHIVE
	var dl_err := _http.request(download_url, PackedStringArray(["User-Agent: Godot-SolvinTrenchbroom/1.0"]))
	if dl_err != OK:
		_http.download_file = ""
		_finish_with_error("Failed starting MESS archive download (Error %d)." % dl_err)

func _handle_mess_download_completed(result: int, response_code: int) -> void:
	_http.download_file = ""
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_finish_with_error("MESS archive download failed (result=%d, HTTP=%d)." % [result, response_code])
		return

	_progress_bar.indeterminate = false
	_progress_bar.value = 90.0
	_set_status("Extracting MESS %s into bin/mess..." % _target_tag_name)
	var mess_abs := resolve_mess_abs_dir()
	var ex_err := extract_zip_to_mess_dir(_download_zip_path, mess_abs, _target_tag_name)
	if FileAccess.file_exists(_download_zip_path):
		DirAccess.remove_absolute(_download_zip_path)
	if ex_err != OK:
		_finish_with_error("Failed extracting MESS archive (Error %d)." % ex_err)
		return

	_append_log("Extracted MESS %s -> %s" % [_target_tag_name, mess_abs])
	_finalize_configuration()

func _finalize_configuration() -> void:
	_stage = _Stage.IDLE
	set_process(false)
	_progress_bar.indeterminate = false
	_progress_bar.value = 95.0
	_set_status("Configuring game mode, textures folder, MESS, Preferences.json, and FGD...")

	var summary := configure_trenchbroom_environment()
	_progress_bar.value = 100.0
	_close_button.text = "Close"

	if bool(summary.get("ok", false)):
		var gname := str(summary.get("game_name", resolve_game_name()))
		var cnt := int(summary.get("entity_count", 0))
		_set_status("TrenchBroom + MESS setup complete! Ready to open '%s'." % gname)
		_append_log("Configured game mode: %s (%d FGD definitions)" % [gname, cnt])
		_append_log("Textures root: %s" % str(summary.get("textures_dir", "")))
		var mess_exe := str(summary.get("mess_exe", ""))
		if FileAccess.file_exists(mess_exe):
			_append_log("MESS executable: %s" % mess_exe)
		for p in summary.get("written_paths", []):
			_append_log("Exported FGD: %s" % str(p))
		if not str(summary.get("preferences_path", "")).is_empty():
			_append_log("Linked project & tools in: %s" % str(summary.get("preferences_path", "")))
		print("[SolvinTrenchbroom] Setup Trenchbroom + MESS completed successfully for game '%s'." % gname)
	else:
		_set_status("TrenchBroom extracted, but FGD export reported an error.")
		_append_log("Error: %s" % str(summary.get("error", "Unknown error")))

func _finish_with_error(msg: String) -> void:
	_stage = _Stage.IDLE
	set_process(false)
	if _http != null and is_instance_valid(_http):
		_http.cancel_request()
		_http.download_file = ""
	if _progress_bar != null:
		_progress_bar.indeterminate = false
	if _close_button != null:
		_close_button.text = "Close"
	_set_status("Setup failed.")
	_append_log("ERROR: " + msg)
	push_error("[SolvinTrenchbroom] " + msg)

func _ensure_http() -> void:
	if _http != null and is_instance_valid(_http):
		_http.cancel_request()
		_http.download_file = ""
		return
	_http = HTTPRequest.new()
	_http.use_threads = true
	add_child(_http)
	_http.request_completed.connect(_on_http_request_completed)

func _ensure_dialog() -> void:
	if _dialog != null and is_instance_valid(_dialog):
		return
	_dialog = Window.new()
	_dialog.title = "Setup TrenchBroom & MESS"
	_dialog.size = Vector2i(600, 300)
	_dialog.min_size = Vector2i(480, 250)
	_dialog.transient = true
	_dialog.exclusive = false
	_dialog.close_requested.connect(_on_dialog_close_requested)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_dialog.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	vbox.add_child(_progress_bar)

	_log_box = RichTextLabel.new()
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.scroll_following = true
	_log_box.selection_enabled = true
	vbox.add_child(_log_box)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var redownload_btn := Button.new()
	redownload_btn.text = "Re-download Latest"
	redownload_btn.pressed.connect(func() -> void:
		if _stage == _Stage.IDLE:
			start_setup_trenchbroom(true)
	)
	btn_row.add_child(redownload_btn)

	var open_tb_btn := Button.new()
	open_tb_btn.text = "Launch TrenchBroom"
	open_tb_btn.pressed.connect(func() -> void:
		var exe := resolve_trenchbroom_executable()
		if FileAccess.file_exists(exe):
			OS.create_process(exe, PackedStringArray())
		else:
			_append_log("TrenchBroom executable not found yet at: " + exe)
	)
	btn_row.add_child(open_tb_btn)

	_close_button = Button.new()
	_close_button.text = "Close"
	_close_button.pressed.connect(_on_dialog_close_requested)
	btn_row.add_child(_close_button)

	add_child(_dialog)

func _on_dialog_close_requested() -> void:
	if _stage != _Stage.IDLE:
		_stage = _Stage.IDLE
		set_process(false)
		if _http != null and is_instance_valid(_http):
			_http.cancel_request()
			_http.download_file = ""
		if not _download_zip_path.is_empty() and FileAccess.file_exists(_download_zip_path):
			DirAccess.remove_absolute(_download_zip_path)
	if _dialog != null and is_instance_valid(_dialog):
		_dialog.hide()

func _set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text

func _append_log(line: String) -> void:
	if _log_box != null:
		_log_box.append_text(line + "\n")
