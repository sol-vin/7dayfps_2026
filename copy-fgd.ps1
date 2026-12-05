$ErrorActionPreference = "Stop"
$RepoDir = (Resolve-Path $PSScriptRoot).Path
$GameName = "7dayfps_2026"
$SourceDir = Join-Path $RepoDir "editor\games\$GameName"
$TbLocalGames = Join-Path $RepoDir "bin\trenchbroom\games\$GameName"
$TbDefaultsGames = Join-Path $RepoDir "bin\trenchbroom\defaults\games\$GameName"
$TbAppDataGames = Join-Path $env:APPDATA "TrenchBroom\games\$GameName"
$ModelsDir = Join-Path $RepoDir "models"

if (-not (Test-Path $SourceDir)) {
    Write-Warning "[copy-fgd] $SourceDir does not exist yet. Run 'make export-fgd' or 'Project -> Tools -> Update FGD' in Godot first."
    exit 0
}

foreach ($Dest in @($TbLocalGames, $TbDefaultsGames, $TbAppDataGames)) {
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    Get-ChildItem -Path $SourceDir -File | Where-Object { $_.Extension -ne ".import" -and $_.Extension -ne ".uid" } | ForEach-Object {
        Copy-Item -Force $_.FullName (Join-Path $Dest $_.Name)
    }
    if (Test-Path "$ModelsDir\*.gltf") {
        $DestModels = Join-Path $Dest "models"
        New-Item -ItemType Directory -Force -Path $DestModels | Out-Null
        Copy-Item -Force "$ModelsDir\*.gltf" $DestModels
    }
    Write-Host "[copy-fgd] Synced $GameName FGD and GameConfig to: $Dest" -ForegroundColor Green
}
