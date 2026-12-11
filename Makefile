# =============================================================================
# 7dayfps_2026 — Lapis + TrenchBroom Makefile
# =============================================================================

ifeq ($(OS),Windows_NT)
	PLATFORM        = windows
	SO_EXT          = dll
	EXE_EXT         = .exe
	GODOT           ?= $(if $(wildcard ./godot.exe),./godot.exe,$(if $(wildcard ../godot.exe),../godot.exe,godot.exe))
	LINK_FLAGS      ?= /DLL /ENTRY:_DllMainCRTStartup /EXPORT:crystal_godot_init
else
	UNAME_S := $(shell uname -s 2>/dev/null)
	ifeq ($(UNAME_S),Darwin)
		PLATFORM        = macos
		SO_EXT          = dylib
		EXE_EXT         =
		GODOT           ?= $(if $(wildcard ./godot),./godot,$(if $(wildcard ../godot),../godot,godot))
		LINK_FLAGS      ?= -dynamiclib
	else
		PLATFORM        = linux
		SO_EXT          = so
		EXE_EXT         =
		GODOT           ?= $(if $(wildcard ./godot),./godot,$(if $(wildcard ../godot),../godot,godot))
		LINK_FLAGS      ?= -shared
	endif
endif

ENTRY        ?= src/main.cr
LAPIS        ?= $(if $(wildcard ./bin/lapis$(EXE_EXT)),./bin/lapis$(EXE_EXT),lapis$(EXE_EXT))

BIN_DIR       = bin
GAME_LIB      = $(BIN_DIR)/game.$(SO_EXT)
GAME_EXE      = $(BIN_DIR)/game$(EXE_EXT)
SOURCE_DIR    = $(if $(wildcard lib/lapis/src),lib/lapis/src,lib)

ifeq ($(OS),Windows_NT)
	RM_PLUGIN       = @powershell -NoProfile -Command "foreach ($$p in @('bin/plugin.*', 'addons/crystal_integration/bin/plugin.*', 'bin/addons/crystal_integration/bin/plugin.*')) { if (Test-Path $$p) { Remove-Item -Force -ErrorAction SilentlyContinue $$p } }; exit 0"
	RM_EXPORT_CACHE = @powershell -NoProfile -Command "if (Test-Path '.godot/exported') { Remove-Item -Recurse -Force -ErrorAction SilentlyContinue '.godot/exported' }; exit 0"
else
	RM_PLUGIN       = @rm -f bin/plugin.* addons/crystal_integration/bin/plugin.*
	RM_EXPORT_CACHE = @rm -rf .godot/exported
endif

.PHONY: all build game_dll game-dll game_exe game-exe package_game package-game deps bridge extension_list addons project_bindings project-bindings bindings rebuild export export_release export-release run editor run_editor run-editor test spec docs setup_dev setup-dev export_fgd export-fgd copy_fgd copy-fgd compile_map compile-map trenchbroom clean help

all: dirs deps bridge extension_list addons project_bindings game_dll game_exe

build: game_dll

dirs:
	@$(LAPIS) dirs

deps: dirs
	@$(LAPIS) deps -t $(BIN_DIR)

bridge: dirs
	@$(LAPIS) sync

extension_list: dirs
	@$(LAPIS) sync

addons:
	@$(LAPIS) build addons -p .
	@$(LAPIS) sync --addons-only

project_bindings project-bindings: dirs
	@$(LAPIS) bind project -p .

bindings: project_bindings

game_dll game-dll: dirs deps bridge extension_list addons project_bindings
	@$(LAPIS) build -e $(ENTRY) -o $(GAME_LIB) -l '$(LINK_FLAGS)' $(if $(filter 1,$(RELEASE)),-r,) -s $(SOURCE_DIR)
	@$(LAPIS) sync
	$(RM_PLUGIN)

game_exe game-exe: game_dll
	$(RM_EXPORT_CACHE)
	@$(LAPIS) package game -p . -n $(or $(NAME),7dayfps_2026) $(if $(filter 1,$(RELEASE)),-r,)
	$(RM_PLUGIN)

run: game_dll
	$(GODOT) --path .

editor: game_dll
	$(GODOT) --editor --path .

run_editor run-editor: game_dll
	@$(LAPIS) editor -p . $(if $(or $(QUIT),$(QUIT_AFTER)),--quit-after $(or $(QUIT),$(QUIT_AFTER)),)

setup_dev setup-dev:
	@$(LAPIS) setup $(if $(VERSION),-v "$(VERSION)",)
ifeq ($(OS),Windows_NT)
	@powershell -ExecutionPolicy Bypass -File ./setup-dev.ps1
endif

export_fgd export-fgd: game_dll
	$(GODOT) --headless --path . --script tools/export_fgds.gd
ifeq ($(OS),Windows_NT)
	@powershell -ExecutionPolicy Bypass -File ./copy-fgd.ps1
endif

copy_fgd copy-fgd:
ifeq ($(OS),Windows_NT)
	@powershell -ExecutionPolicy Bypass -File ./copy-fgd.ps1
endif

compile_map compile-map:
ifeq ($(OS),Windows_NT)
	@powershell -NoProfile -ExecutionPolicy Bypass -File ./compile-map.ps1 $(if $(MAP),-MasterMap "$(MAP)",) $(if $(filter 1,$(FORCE)),-Force,)
endif

trenchbroom:
ifeq ($(OS),Windows_NT)
	@$(LAPIS) sync --bins-only
	@start "" "./bin/trenchbroom/TrenchBroom.exe"
endif

test spec:
ifeq ($(OS),Windows_NT)
	@powershell -NoProfile -Command "$$env:PATH = \"$$PWD\\bin;$$env:PATH\"; $$env:CRYSTAL_PATH = \"$$PWD\\addons;$$PWD\\lib;\" + (crystal env CRYSTAL_PATH); crystal spec"
else
	@LD_LIBRARY_PATH="$(CURDIR)/bin:$$LD_LIBRARY_PATH" DYLD_LIBRARY_PATH="$(CURDIR)/bin:$$DYLD_LIBRARY_PATH" CRYSTAL_PATH="$(CURDIR)/addons:$(CURDIR)/lib:$$(crystal env CRYSTAL_PATH)" crystal spec
endif

docs:
	@$(LAPIS) docs

clean:
	@$(LAPIS) clean

rebuild: clean all

# --- Lapis WebAssembly & Android Targets ---
.PHONY: web wasm build-web package_web package-web run_web run-web
web wasm build-web:
	@$(LAPIS) build web -p . $(if $(filter 1,$(RELEASE)),-r,) $(if $(filter 1,$(FORCE)),-F,) $(if $(filter 1,$(THREADS)),--threads,)

package_web package-web:
	@$(LAPIS) package web -p . $(if $(NAME),-n "$(NAME)",) $(if $(filter 0,$(RELEASE)),,-r) $(if $(filter 1,$(FORCE)),-f,) $(if $(filter 1,$(THREADS)),--threads,)

run_web run-web:
	@$(LAPIS) run --web -p . $(if $(PORT),--port $(PORT),)

.PHONY: android build-android package_android package-android run_android run-android
android build-android:
	@$(LAPIS) build android -p . --abi="$(or $(ABI),arm64-v8a,x86_64)" $(if $(filter 0,$(RELEASE)),,-r) $(if $(filter 1,$(FORCE)),-F,)

package_android package-android:
	@$(LAPIS) package android -p . --abi="$(or $(ABI),arm64-v8a,x86_64)" $(if $(NAME),-n "$(NAME)",) $(if $(filter 0,$(RELEASE)),,-r) $(if $(filter 1,$(FORCE)),-f,)

run_android run-android:
	@$(LAPIS) run --android -p . $(if $(DEVICE),--device "$(DEVICE)",) $(if $(ABI),--abi "$(ABI)",)
