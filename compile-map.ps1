param (
    [Parameter(Position = 0)]
    [string]$TargetName = "",

    [string]$MasterMap = "",

    [string]$FromMap = "",

    [string]$ConfigPath = "maps/map_layers.yml",

    [switch]$SplitAll,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path $PSScriptRoot).Path

function Resolve-GodotExe {
    if (Test-Path (Join-Path $RepoRoot "godot.exe")) { return (Join-Path $RepoRoot "godot.exe") }
    if (Test-Path (Join-Path $RepoRoot "..\libgodot\godot.exe")) { return (Join-Path $RepoRoot "..\libgodot\godot.exe") }
    return "godot.exe"
}

function Invoke-GodotHeadless([string]$GodotExePath, [string[]]$Arguments) {
    # Always pin `--path $RepoRoot` so `compile-map.ps1` works regardless of caller CWD, and pipe stdout
    # through Out-Host so PowerShell waits synchronously on Win32 GUI-subsystem godot.exe.
    $FullArgs = @("--path", $RepoRoot) + $Arguments
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $GodotExePath @FullArgs | Out-Host
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
}

function Resolve-MessExe {
    if ($env:MESS_EXE -and (Test-Path $env:MESS_EXE)) { return (Resolve-Path $env:MESS_EXE).Path }
    $localMess = Join-Path $RepoRoot "bin\mess\MESS.exe"
    if (Test-Path $localMess) { return $localMess }
    $cmdMess = Get-Command "MESS.exe" -ErrorAction SilentlyContinue
    if ($cmdMess) { return $cmdMess.Source }
    throw "[compile-map] MESS.exe not found at bin/mess/MESS.exe. Run ./setup-dev.ps1 first."
}

function ConvertTo-LevelSlug([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "" }
    $s = ($Raw.Trim() -replace '\\', '/')
    if ($s.EndsWith(".tscn")) { $s = $s.Substring(0, $s.Length - 5) }
    elseif ($s.EndsWith(".map")) { $s = $s.Substring(0, $s.Length - 4) }
    $slashIdx = $s.LastIndexOf('/')
    if ($slashIdx -ge 0) { $s = $s.Substring($slashIdx + 1) }
    $lower = $s.ToLowerInvariant()
    $slug = ($lower -replace '[^a-z0-9_]+', '-').Trim('-')
    return $slug
}

function ConvertFrom-ResPath([string]$PathStr) {
    $clean = $PathStr.Trim().Trim('"', "'")
    if ($clean.StartsWith("res://")) {
        $rel = $clean.Substring(6) -replace '/', '\'
        return Join-Path $RepoRoot $rel
    }
    if ([System.IO.Path]::IsPathRooted($clean)) { return $clean }
    return Join-Path $RepoRoot ($clean -replace '/', '\')
}

function ConvertTo-ResPath([string]$DiskPath) {
    $full = [System.IO.Path]::GetFullPath($DiskPath) -replace '\\', '/'
    $rootFwd = ([System.IO.Path]::GetFullPath($RepoRoot) -replace '\\', '/').TrimEnd('/')
    if ($full.StartsWith($rootFwd + "/", [System.StringComparison]::OrdinalIgnoreCase)) {
        return "res://" + $full.Substring($rootFwd.Length + 1)
    }
    return $full
}

function Normalize-DiskKey([string]$DiskPath) {
    return ([System.IO.Path]::GetFullPath($DiskPath) -replace '\\', '/').ToLowerInvariant()
}

function Get-SceneReferencedMapDiskPaths([string]$SceneDiskPath) {
    $paths = [System.Collections.Generic.List[string]]::new()
    if (-not (Test-Path $SceneDiskPath)) { return $paths }
    $seen = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($rawLine in [System.IO.File]::ReadLines($SceneDiskPath)) {
        if ($rawLine -match '^\s*(local_map_file|global_map_file)\s*=\s*"([^"]+)"') {
            $rawMap = $Matches[2].Trim()
            if (-not [string]::IsNullOrWhiteSpace($rawMap)) {
                $diskMap = ConvertFrom-ResPath $rawMap
                $normKey = Normalize-DiskKey $diskMap
                if ($seen.Add($normKey)) {
                    $paths.Add($diskMap)
                }
            }
        }
    }
    return $paths
}

function Find-ScenesReferencingMap([string]$TargetMapDisk) {
    $matchedRes = [System.Collections.Generic.List[string]]::new()
    $targetKey = Normalize-DiskKey $TargetMapDisk
    $seenScenes = [System.Collections.Generic.HashSet[string]]::new()

    $searchDirs = @(
        (Join-Path $RepoRoot "scenes\levels"),
        (Join-Path $RepoRoot "scenes")
    )
    foreach ($dir in $searchDirs) {
        if (-not (Test-Path $dir)) { continue }
        foreach ($file in (Get-ChildItem -Path $dir -Filter "*.tscn" -File -ErrorAction SilentlyContinue)) {
            if ($file.Name -ieq "template_level.tscn") { continue }
            $sceneKey = Normalize-DiskKey $file.FullName
            if (-not $seenScenes.Add($sceneKey)) { continue }
            foreach ($refDisk in (Get-SceneReferencedMapDiskPaths $file.FullName)) {
                if ((Normalize-DiskKey $refDisk) -eq $targetKey) {
                    $matchedRes.Add((ConvertTo-ResPath $file.FullName))
                    break
                }
            }
        }
    }
    return $matchedRes
}

function Get-GameDllFingerprint {
    $candidates = @(
        (Join-Path $RepoRoot "addons\crystal_integration\bin\game.dll"),
        (Join-Path $RepoRoot "bin\game.dll")
    )
    foreach ($cand in $candidates) {
        if (Test-Path $cand) {
            return (Get-FileHash -Algorithm SHA256 -Path $cand).Hash
        }
    }
    return "NO_DLL"
}

function Get-LevelCompositeFingerprint([string]$LayerMapDisk, [string]$SceneDisk, [string]$DllHash) {
    $layerHash = if (Test-Path $LayerMapDisk) { (Get-FileHash -Algorithm SHA256 -Path $LayerMapDisk).Hash } else { "MISSING_LAYER_MAP" }
    $sceneHash = if (Test-Path $SceneDisk) { (Get-FileHash -Algorithm SHA256 -Path $SceneDisk).Hash } else { "MISSING_SCENE" }
    $layerKey = Normalize-DiskKey $LayerMapDisk
    $sibParts = [System.Collections.Generic.List[string]]::new()
    if (Test-Path $SceneDisk) {
        foreach ($refDisk in (Get-SceneReferencedMapDiskPaths $SceneDisk)) {
            $refKey = Normalize-DiskKey $refDisk
            if ($refKey -eq $layerKey) { continue }
            $refHash = if (Test-Path $refDisk) { (Get-FileHash -Algorithm SHA256 -Path $refDisk).Hash } else { "MISSING" }
            $sibParts.Add("$refKey=$refHash")
        }
        $sibParts.Sort()
    }
    $sibJoined = ($sibParts -join ";")
    return "$layerHash|$sceneHash|$sibJoined|$DllHash"
}

function Load-CompileState([string]$StateFilePath) {
    $table = @{}
    if (-not (Test-Path $StateFilePath)) { return $table }
    try {
        $rawJson = Get-Content -Path $StateFilePath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($rawJson)) { return $table }
        $parsed = $rawJson | ConvertFrom-Json -ErrorAction Stop
        if ($parsed -and $parsed.PSObject) {
            foreach ($prop in $parsed.PSObject.Properties) {
                $table[$prop.Name] = [string]$prop.Value
            }
        }
    } catch {
        # Ignore corrupt/partial state file and rebuild cleanly
    }
    return $table
}

function Save-CompileState([string]$StateFilePath, [hashtable]$StateTable) {
    $dir = Split-Path -Parent $StateFilePath
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $ordered = [ordered]@{}
    foreach ($k in ($StateTable.Keys | Sort-Object)) {
        $ordered[$k] = [string]$StateTable[$k]
    }
    $json = $ordered | ConvertTo-Json -Depth 4
    Set-Content -Path $StateFilePath -Value $json -Encoding UTF8
}

function Parse-MapLayersConfig([string]$FilePath) {
    $cfg = @{
        master_map           = "res://maps/main.map"
        output_maps_dir      = "res://maps/layers"
        levels_scene_dir     = "res://scenes/levels"
        starter_level        = "start"
        auto_discover_layers = $true
        levels               = [ordered]@{}
    }
    if (-not (Test-Path $FilePath)) { return $cfg }

    $inLevels = $false
    $currentSlug = ""
    foreach ($rawLine in (Get-Content -Path $FilePath)) {
        $stripped = ($rawLine -replace '#.*$', '').TrimEnd()
        if ([string]::IsNullOrWhiteSpace($stripped)) { continue }

        if ($rawLine -match '^\S') {
            $inLevels = $false
            $currentSlug = ""
            if ($stripped -match '^levels\s*:\s*$') {
                $inLevels = $true
                continue
            }
            if ($stripped -match '^([A-Za-z0-9_]+)\s*:\s*(.*)$') {
                $k = $Matches[1].Trim()
                $v = $Matches[2].Trim().Trim('"', "'")
                switch ($k) {
                    "master_map"           { if ($v) { $cfg.master_map = $v } }
                    "output_maps_dir"      { if ($v) { $cfg.output_maps_dir = $v } }
                    "levels_scene_dir"     { if ($v) { $cfg.levels_scene_dir = $v } }
                    "starter_level"        { if ($v) { $cfg.starter_level = $v } }
                    "auto_discover_layers" { $cfg.auto_discover_layers = ($v -match '^(true|1|yes)$') }
                }
            }
        } elseif ($inLevels) {
            if ($rawLine -match '^\s{2}([A-Za-z0-9_\-]+)\s*:\s*$') {
                $currentSlug = ConvertTo-LevelSlug $Matches[1]
                if (-not $cfg.levels.Contains($currentSlug)) {
                    $cfg.levels[$currentSlug] = @{
                        layers           = ""
                        adjacent_levels  = ""
                        persistent_level = $false
                    }
                }
            } elseif ($currentSlug -and ($rawLine -match '^\s{4,}([A-Za-z0-9_]+)\s*:\s*(.*)$')) {
                $prop = $Matches[1].Trim()
                $val = $Matches[2].Trim()
                if ($val.StartsWith("[") -and $val.EndsWith("]")) {
                    $inner = $val.Substring(1, $val.Length - 2)
                    $items = $inner -split ',' | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ -ne "" }
                    $val = ($items -join ",")
                } else {
                    $val = $val.Trim('"', "'")
                }
                switch ($prop) {
                    "layers"           { $cfg.levels[$currentSlug].layers = $val }
                    "adjacent_levels"  { $cfg.levels[$currentSlug].adjacent_levels = $val }
                    "persistent_level" { $cfg.levels[$currentSlug].persistent_level = ($val -match '^(true|1|yes)$') }
                }
            }
        }
    }
    return $cfg
}

function Discover-TrenchBroomLayers([string]$MapDiskPath) {
    $discovered = [System.Collections.Generic.List[hashtable]]::new()
    $seenSlugs = [System.Collections.Generic.HashSet[string]]::new()
    if (-not (Test-Path $MapDiskPath)) { return $discovered }

    $braceDepth = 0
    $inEntity = $false
    $classname = ""
    $tbType = ""
    $tbName = ""
    $omit = $false

    foreach ($rawLine in [System.IO.File]::ReadLines($MapDiskPath)) {
        $line = $rawLine.Trim()
        if ($line.Length -eq 0 -or $line.StartsWith("//")) { continue }

        if ($line -eq "{") {
            $braceDepth++
            if ($braceDepth -eq 1) {
                $inEntity = $true
                $classname = ""
                $tbType = ""
                $tbName = ""
                $omit = $false
            }
            continue
        } elseif ($line -eq "}") {
            if ($braceDepth -eq 1 -and $inEntity) {
                if ($classname -eq "func_group" -and $tbType -eq "_tb_layer" -and $tbName -ne "" -and $tbName -ne "Default Layer" -and -not $omit) {
                    $slug = ConvertTo-LevelSlug $tbName
                    if ($slug -ne "" -and $seenSlugs.Add($slug)) {
                        $discovered.Add(@{ name = $tbName; slug = $slug })
                    }
                }
                $inEntity = $false
            }
            if ($braceDepth -gt 0) { $braceDepth-- }
            continue
        }

        if ($inEntity -and $braceDepth -eq 1 -and $line.StartsWith('"')) {
            $parts = $line -split '" "', 2
            if ($parts.Count -eq 2) {
                $key = $parts[0].TrimStart('"')
                $val = $parts[1].TrimEnd('"')
                switch ($key) {
                    "classname"                  { $classname = $val }
                    "_tb_type"                   { $tbType = $val }
                    "_tb_name"                   { $tbName = $val }
                    "_tb_layer_omit_from_export" { $omit = ($val -eq "1" -or $val -eq "true") }
                }
            }
        }
    }
    return $discovered
}

$GodotExe = Resolve-GodotExe
$StateFileDisk = Join-Path $RepoRoot ".godot\map_compile_state.json"

# Legacy single-target mode (`./compile-map.ps1 <scene_name>` when no split flags are set)
if ($TargetName -ne "" -and -not $SplitAll -and $MasterMap -eq "" -and $FromMap -eq "") {
    $ec = Invoke-GodotHeadless $GodotExe @("--headless", "--script", "scripts/compile-map.gd", "--", $TargetName)
    exit $ec
}

$FullConfigPath = ConvertFrom-ResPath $ConfigPath
$Config = Parse-MapLayersConfig $FullConfigPath

$MasterMapRes = if ($MasterMap -ne "") { $MasterMap } else { $Config.master_map }
$MasterMapDisk = ConvertFrom-ResPath $MasterMapRes
$SourceMapDisk = if ($FromMap -ne "") { ConvertFrom-ResPath $FromMap } else { $MasterMapDisk }

if (-not (Test-Path $SourceMapDisk)) {
    Write-Error "[compile-map] Source .map file not found: $SourceMapDisk"
    exit 1
}

$OutMapsDirDisk = ConvertFrom-ResPath $Config.output_maps_dir
$LevelsDirDisk = ConvertFrom-ResPath $Config.levels_scene_dir
New-Item -ItemType Directory -Force -Path $OutMapsDirDisk | Out-Null
New-Item -ItemType Directory -Force -Path $LevelsDirDisk | Out-Null

# 1. If `-FromMap` was invoked on an already-split file inside `maps/layers/<slug>.map`, reconstruct that split Level scene
$NormFrom = Normalize-DiskKey $SourceMapDisk
$NormMaster = Normalize-DiskKey $MasterMapDisk
$NormOutDir = ((Normalize-DiskKey $OutMapsDirDisk).TrimEnd('/') + "/")

if ($FromMap -ne "" -and $NormFrom.StartsWith($NormOutDir)) {
    $singleSlug = ConvertTo-LevelSlug $SourceMapDisk
    $mapRes = ConvertTo-ResPath $SourceMapDisk
    $destSceneDisk = Join-Path $LevelsDirDisk ($singleSlug + ".tscn")
    $sceneRes = ConvertTo-ResPath $destSceneDisk
    $adj = if ($Config.levels.Contains($singleSlug)) { $Config.levels[$singleSlug].adjacent_levels } else { "" }
    $persist = if ($Config.levels.Contains($singleSlug) -and $Config.levels[$singleSlug].persistent_level) { "1" } else { "0" }
    Write-Host "[compile-map] Reconstructing split Level '$singleSlug' via Level#rebuild..." -ForegroundColor Cyan
    $ec = Invoke-GodotHeadless $GodotExe @("--headless", "--script", "scripts/compile-map.gd", "--", "--split-batch", "$singleSlug|$mapRes|$sceneRes|$adj|$persist")
    if ($ec -eq 0) {
        $CompileState = Load-CompileState $StateFileDisk
        $DllHash = Get-GameDllFingerprint
        $CompileState[$singleSlug] = Get-LevelCompositeFingerprint $SourceMapDisk $destSceneDisk $DllHash
        Save-CompileState $StateFileDisk $CompileState
    }
    exit $ec
}

# 2. If `-FromMap` points to a non-master sibling/standalone `.map` (e.g. `maps/solvin-labs-outside.map`),
#    find all Level `.tscn` scenes referencing it as a sibling `Map` (or compile its matching single scene)
#    without overwriting `master_map`'s layer splits.
if ($FromMap -ne "" -and $MasterMap -eq "" -and $NormFrom -ne $NormMaster -and -not $SplitAll) {
    $referencingScenes = Find-ScenesReferencingMap $SourceMapDisk
    if ($referencingScenes.Count -gt 0) {
        Write-Host "[compile-map] Reconstructing $($referencingScenes.Count) scene(s) referencing sibling map '$SourceMapDisk' via Level#rebuild..." -ForegroundColor Cyan
        $ec = Invoke-GodotHeadless $GodotExe (@("--headless", "--script", "scripts/compile-map.gd", "--") + $referencingScenes.ToArray())
        if ($ec -eq 0) {
            $CompileState = Load-CompileState $StateFileDisk
            $DllHash = Get-GameDllFingerprint
            foreach ($scRes in $referencingScenes) {
                $scDisk = ConvertFrom-ResPath $scRes
                $scSlug = ConvertTo-LevelSlug $scRes
                $layerMapDisk = Join-Path $OutMapsDirDisk ($scSlug + ".map")
                if (Test-Path $layerMapDisk) {
                    $CompileState[$scSlug] = Get-LevelCompositeFingerprint $layerMapDisk $scDisk $DllHash
                }
            }
            Save-CompileState $StateFileDisk $CompileState
        }
        exit $ec
    }

    $standaloneSlug = ConvertTo-LevelSlug $SourceMapDisk
    Write-Host "[compile-map] Compiling standalone map scene '$standaloneSlug' via Level#rebuild..." -ForegroundColor Cyan
    $ec = Invoke-GodotHeadless $GodotExe @("--headless", "--script", "scripts/compile-map.gd", "--", $standaloneSlug)
    exit $ec
}

# 3. Master continuous map mode: Build merged level table (explicit config entries + auto-discovered TrenchBroom layers)
$TargetLevels = [ordered]@{}
foreach ($slug in $Config.levels.Keys) {
    $entry = $Config.levels[$slug]
    if ($TargetName -ne "" -and (ConvertTo-LevelSlug $TargetName) -ne $slug) { continue }
    $TargetLevels[$slug] = @{
        slug             = $slug
        layers           = $entry.layers
        adjacent_levels  = $entry.adjacent_levels
        persistent_level = $entry.persistent_level
    }
}

if ($Config.auto_discover_layers) {
    $discoveredLayers = Discover-TrenchBroomLayers $SourceMapDisk
    foreach ($dl in $discoveredLayers) {
        $slug = $dl.slug
        if ($TargetName -ne "" -and (ConvertTo-LevelSlug $TargetName) -ne $slug) { continue }
        if (-not $TargetLevels.Contains($slug)) {
            $TargetLevels[$slug] = @{
                slug             = $slug
                layers           = $dl.name
                adjacent_levels  = ""
                persistent_level = $false
            }
        } elseif ([string]::IsNullOrWhiteSpace($TargetLevels[$slug].layers)) {
            $TargetLevels[$slug].layers = $dl.name
        }
    }
}

if ($TargetLevels.Count -eq 0) {
    Write-Host "[compile-map] No named TrenchBroom layers found in $SourceMapDisk; falling back to single-scene build." -ForegroundColor Yellow
    $fallbackScene = ConvertTo-LevelSlug $SourceMapDisk
    $ec = Invoke-GodotHeadless $GodotExe @("--headless", "--script", "scripts/compile-map.gd", "--", $fallbackScene)
    exit $ec
}

$MessExe = Resolve-MessExe
$MessWorkDir = Split-Path -Parent $MessExe
$TempDir = Join-Path $env:TEMP ("lsdjam_mess_split_" + $PID)
New-Item -ItemType Directory -Force -Path $TempDir | Out-Null

$CompileState = Load-CompileState $StateFileDisk
$DllHash = Get-GameDllFingerprint
$BatchSpecs = [System.Collections.Generic.List[string]]::new()
$CompiledSlugs = [System.Collections.Generic.List[string]]::new()

try {
    foreach ($slug in $TargetLevels.Keys) {
        $spec = $TargetLevels[$slug]
        $layerFilter = $spec.layers
        if ([string]::IsNullOrWhiteSpace($layerFilter)) { continue }

        $destMapDisk = Join-Path $OutMapsDirDisk ($slug + ".map")
        $destSceneDisk = Join-Path $LevelsDirDisk ($slug + ".tscn")
        $tempMapDisk = Join-Path $TempDir ($slug + ".map")

        Write-Host "[compile-map] [MESS] Extracting layer(s) '$layerFilter' -> maps/layers/$slug.map ..." -ForegroundColor Cyan
        Push-Location $MessWorkDir
        try {
            & $MessExe -log error -noomittedlayers -onlyvisgroups "$layerFilter" -convert "$SourceMapDisk" "$tempMapDisk"
            $messCode = $LASTEXITCODE
        } finally {
            Pop-Location
        }

        if ($messCode -ne 0 -or -not (Test-Path $tempMapDisk)) {
            throw "[compile-map] MESS failed extracting layer(s) '$layerFilter' from $SourceMapDisk (exit code $messCode)."
        }

        $mapChanged = $true
        if (Test-Path $destMapDisk) {
            $oldHash = (Get-FileHash -Algorithm SHA256 -Path $destMapDisk).Hash
            $newHash = (Get-FileHash -Algorithm SHA256 -Path $tempMapDisk).Hash
            if ($oldHash -eq $newHash) {
                $mapChanged = $false
            }
        }

        if ($mapChanged) {
            Copy-Item -Force -Path $tempMapDisk -Destination $destMapDisk
            Write-Host "  -> Updated maps/layers/$slug.map" -ForegroundColor Green
        } else {
            Write-Host "  -> Unchanged maps/layers/$slug.map (SHA-256 match)" -ForegroundColor DarkGray
        }

        $sceneExists = Test-Path $destSceneDisk
        $currentFp = Get-LevelCompositeFingerprint $destMapDisk $destSceneDisk $DllHash
        $savedFp = if ($CompileState.ContainsKey($slug)) { [string]$CompileState[$slug] } else { "" }
        $stateMismatch = ([string]::IsNullOrEmpty($savedFp)) -or ($savedFp -ne $currentFp)

        if ($mapChanged -or (-not $sceneExists) -or $stateMismatch -or $Force) {
            $mapRes = ConvertTo-ResPath $destMapDisk
            $sceneRes = ConvertTo-ResPath $destSceneDisk
            $persistFlag = if ($spec.persistent_level) { "1" } else { "0" }
            $BatchSpecs.Add("$slug|$mapRes|$sceneRes|$($spec.adjacent_levels)|$persistFlag")
            $CompiledSlugs.Add($slug)
        }
    }
} finally {
    Remove-Item -Recurse -Force $TempDir -ErrorAction SilentlyContinue
}

if ($BatchSpecs.Count -eq 0) {
    Write-Host "[compile-map] All $($TargetLevels.Count) split level scene(s) are already up to date! (Pass -Force to rebuild anyway.)" -ForegroundColor Green
    exit 0
}

Write-Host "[compile-map] [Godot] Reconstructing $($BatchSpecs.Count) level scene(s) via top-level Level#rebuild..." -ForegroundColor Cyan
$GodotArgs = @("--headless", "--script", "scripts/compile-map.gd", "--", "--split-batch") + $BatchSpecs.ToArray()
$exitCode = Invoke-GodotHeadless $GodotExe $GodotArgs
if ($exitCode -ne 0) {
    Write-Error "[compile-map] Headless Godot batch compilation failed with exit code $exitCode."
    exit $exitCode
}

# Only persist updated fingerprints after Godot finished reconstructing & saving all scenes cleanly
foreach ($slug in $CompiledSlugs) {
    $destMapDisk = Join-Path $OutMapsDirDisk ($slug + ".map")
    $destSceneDisk = Join-Path $LevelsDirDisk ($slug + ".tscn")
    $CompileState[$slug] = Get-LevelCompositeFingerprint $destMapDisk $destSceneDisk $DllHash
}
Save-CompileState $StateFileDisk $CompileState

Write-Host "[compile-map] Successfully split and reconstructed $($BatchSpecs.Count) level scene(s)!" -ForegroundColor Green
exit 0

