# 7dayfps_2026

Starter template for **7DFPS 2026**, built with **Godot 4.8** and **[Lapis](https://github.com/sol-vin/lapis)** (Crystal).

## Installed Stack

- **[Lapis](https://github.com/sol-vin/lapis)** (`4.8-stable`): Native Crystal gameplay & `@[Tool]` GDExtension toolchain for Godot 4.8.
- **[Diorite](https://github.com/sol-vin/diorite)**: High-priority 2D/3D debug drawing plugin & frame DSL.
- **[CrShader](https://github.com/sol-vin/crshader)**: Crystal shading language transpiler & palette resources.
- **[SUCC-CR](https://github.com/sol-vin/succ-cr)**: Quake / GoldSrc / Source 3D character movement controller ported to Crystal.
- **[FuncGodot](https://github.com/func-godot/func_godot_plugin)** (`2025.12`) + **`solvin-trenchbroom`**: Modular FGD registry, TrenchBroom v9 game config & MESS layer-splitting compiler, triggers, buttons, areas, and expressions.

## Quick Start

```powershell
# 1. Install Crystal shards & provision Godot 4.8 + TrenchBroom + MESS
shards install
lapis setup
./setup-dev.ps1

# 2. Build addons & game library
make game-dll

# 3. Export FGDs & compile starter TrenchBroom map
make export-fgd
./compile-map.ps1 -Force

# 4. Open in Godot Editor or TrenchBroom
lapis editor
./bin/trenchbroom/TrenchBroom.exe
```
