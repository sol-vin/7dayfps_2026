# =============================================================================
# 7dayfps_2026 Developer Environment Setup (FuncGodot + TrenchBroom + MESS)
# =============================================================================
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$RepoDir = (Resolve-Path $PSScriptRoot).Path
$RepoDirForward = $RepoDir -replace '\\', '/'
$BinDir = Join-Path $RepoDir "bin"
$TrenchBroomDir = Join-Path $BinDir "trenchbroom"
$TrenchBroomExe = Join-Path $TrenchBroomDir "TrenchBroom.exe"
$TrenchBroomExeForward = $TrenchBroomExe -replace '\\', '/'
$MessDir = Join-Path $BinDir "mess"
$MessExe = Join-Path $MessDir "MESS.exe"
$MessExeForward = $MessExe -replace '\\', '/'
$GodotExeForward = (Join-Path $RepoDir "godot.exe") -replace '\\', '/'
$FuncGodotAddonDir = Join-Path $RepoDir "addons\func_godot"
$GameName = "7dayfps_2026"
$EditorGameDir = Join-Path $RepoDir "editor\games\$GameName"
$EditorGameDirForward = $EditorGameDir -replace '\\', '/'

New-Item -ItemType Directory -Force -Path $BinDir | Out-Null

# 1. Remove recursive shard symlinks (lib/*/lib -> ..) that break TrenchBroom's Windows scanner
Get-ChildItem -Path (Join-Path $RepoDir "lib\*\lib") -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint } |
    ForEach-Object {
        Write-Host "[setup-dev] Removing recursive shard symlink: $($_.FullName)" -ForegroundColor Yellow
        cmd.exe /c rmdir "$($_.FullName)" | Out-Null
    }

# 2. Ensure FuncGodot 2025.12 is installed
if (-not (Test-Path (Join-Path $FuncGodotAddonDir "plugin.cfg"))) {
    $ZDriveFg = "Z:\varia-anavasi\addons\func_godot"
    if (Test-Path (Join-Path $ZDriveFg "plugin.cfg")) {
        New-Item -ItemType Directory -Force -Path (Join-Path $RepoDir "addons") | Out-Null
        Copy-Item -Recurse -Force $ZDriveFg $FuncGodotAddonDir
        Write-Host "[setup-dev] Provisioned FuncGodot 2025.12 from Z:\ cache." -ForegroundColor Green
    } else {
        Write-Host "[setup-dev] Downloading FuncGodot 2025.12..." -ForegroundColor Cyan
        $FgZip = Join-Path $env:TEMP "func_godot_2025_12.zip"
        $FgExtract = Join-Path $env:TEMP "func_godot_extract"
        Invoke-WebRequest -Uri "https://github.com/func-godot/func_godot_plugin/releases/download/2025.12/func_godot_2025_12.zip" -OutFile $FgZip
        if (Test-Path $FgExtract) { Remove-Item -Recurse -Force $FgExtract }
        Expand-Archive -Path $FgZip -DestinationPath $FgExtract -Force
        New-Item -ItemType Directory -Force -Path (Join-Path $RepoDir "addons") | Out-Null
        Copy-Item -Recurse -Force (Join-Path $FgExtract "addons\func_godot") $FuncGodotAddonDir
        Write-Host "[setup-dev] FuncGodot 2025.12 installed to addons/func_godot." -ForegroundColor Green
    }
}

# 3. Install / Copy TrenchBroom v2026.2
if (-not (Test-Path $TrenchBroomExe)) {
    $ZDriveTbCandidates = @(
        "Z:\lsdjam_2026\bin\trenchbroom",
        "Z:\varia-anavasi\bin\trenchbroom"
    )
    $CopiedTb = $false
    foreach ($Cand in $ZDriveTbCandidates) {
        if (Test-Path (Join-Path $Cand "TrenchBroom.exe")) {
            New-Item -ItemType Directory -Force -Path $TrenchBroomDir | Out-Null
            Copy-Item -Recurse -Force "$Cand\*" $TrenchBroomDir
            $CopiedTb = $true
            Write-Host "[setup-dev] Provisioned TrenchBroom from $Cand." -ForegroundColor Green
            break
        }
    }
    if (-not $CopiedTb) {
        $TbUrl = "https://github.com/TrenchBroom/TrenchBroom/releases/download/v2026.2/TrenchBroom-Win64-AMD64-v2026.2-Release.zip"
        $TbZip = Join-Path $env:TEMP "TrenchBroom-Win64-AMD64-v2026.2-Release.zip"
        Write-Host "[setup-dev] Downloading TrenchBroom v2026.2 from $TbUrl ..." -ForegroundColor Cyan
        Invoke-WebRequest -Uri $TbUrl -OutFile $TbZip
        New-Item -ItemType Directory -Force -Path $TrenchBroomDir | Out-Null
        Expand-Archive -Path $TbZip -DestinationPath $TrenchBroomDir -Force
        Remove-Item $TbZip -Force -ErrorAction SilentlyContinue
        Write-Host "[setup-dev] TrenchBroom v2026.2 extracted to bin/trenchbroom." -ForegroundColor Green
    }
}
Set-Content -Path (Join-Path $TrenchBroomDir ".gdignore") -Value "" -NoNewline

# 4. Install / Copy MESS v1.2.3
if (-not (Test-Path $MessExe)) {
    $ZDriveMessCandidates = @(
        "Z:\lsdjam_2026\bin\mess",
        "Z:\varia-anavasi\bin\mess"
    )
    $CopiedMess = $false
    foreach ($Cand in $ZDriveMessCandidates) {
        if (Test-Path (Join-Path $Cand "MESS.exe")) {
            New-Item -ItemType Directory -Force -Path $MessDir | Out-Null
            Copy-Item -Recurse -Force "$Cand\*" $MessDir
            $CopiedMess = $true
            Write-Host "[setup-dev] Provisioned MESS v1.2.3 from $Cand." -ForegroundColor Green
            break
        }
    }
    if (-not $CopiedMess) {
        $MessUrl = "https://github.com/pwitvoet/mess/releases/download/1.2.3/mess_1.2.3_win64.zip"
        $MessZip = Join-Path $env:TEMP "mess_1.2.3_win64.zip"
        $MessExtract = Join-Path $env:TEMP "mess_1_2_3_extract"
        Write-Host "[setup-dev] Downloading MESS v1.2.3 from $MessUrl ..." -ForegroundColor Cyan
        Invoke-WebRequest -Uri $MessUrl -OutFile $MessZip
        if (Test-Path $MessExtract) { Remove-Item -Recurse -Force $MessExtract }
        Expand-Archive -Path $MessZip -DestinationPath $MessExtract -Force
        New-Item -ItemType Directory -Force -Path $MessDir | Out-Null
        $InnerDir = Get-ChildItem -Path $MessExtract -Directory | Select-Object -First 1
        if ($InnerDir -and (Test-Path (Join-Path $InnerDir.FullName "MESS.exe"))) {
            Copy-Item -Recurse -Force "$($InnerDir.FullName)\*" $MessDir
        } else {
            Copy-Item -Recurse -Force "$MessExtract\*" $MessDir
        }
        Remove-Item $MessZip -Force -ErrorAction SilentlyContinue
        Remove-Item -Recurse -Force $MessExtract -ErrorAction SilentlyContinue
        Write-Host "[setup-dev] MESS v1.2.3 extracted to bin/mess." -ForegroundColor Green
    }
}
New-Item -ItemType Directory -Force -Path $MessDir | Out-Null
Set-Content -Path (Join-Path $MessDir ".gdignore") -Value "" -NoNewline

# 5. Create game config directories & sync existing editor/games/7dayfps_2026 files
$TbBundledGameDir = Join-Path $TrenchBroomDir "games\$GameName"
$TbAppDataDir = Join-Path $env:APPDATA "TrenchBroom"
$TbAppDataGameDir = Join-Path $TbAppDataDir "games\$GameName"
$TbAppDataGameDirForward = $TbAppDataGameDir -replace '\\', '/'
New-Item -ItemType Directory -Force -Path $EditorGameDir | Out-Null
New-Item -ItemType Directory -Force -Path $TbBundledGameDir | Out-Null
New-Item -ItemType Directory -Force -Path $TbAppDataGameDir | Out-Null

if (Test-Path $EditorGameDir) {
    Get-ChildItem -Path $EditorGameDir -File | Where-Object { $_.Extension -ne ".import" } | ForEach-Object {
        Copy-Item -Force $_.FullName (Join-Path $TbBundledGameDir $_.Name)
        Copy-Item -Force $_.FullName (Join-Path $TbAppDataGameDir $_.Name)
    }
}

# 6. Link TrenchBroom and project paths in FuncGodot Local Config (user://)
$GodotUserDirs = @(
    (Join-Path $env:APPDATA "Godot\app_userdata\7dayfps_2026"),
    (Join-Path $env:APPDATA "Godot\app_userdata\7dayfps 2026")
)
$FuncGodotConfigObj = [ordered]@{
    "FGD_OUTPUT_FOLDER"                  = $EditorGameDirForward
    "TRENCHBROOM_GAME_CONFIG_FOLDER"     = $TbAppDataGameDirForward
    "TRENCHBROOM_EXECUTABLE_PATH"        = $TrenchBroomExeForward
    "NETRADIANT_CUSTOM_GAMEPACKS_FOLDER" = ""
    "MAP_EDITOR_GAME_PATH"               = $RepoDirForward
}
$FuncGodotConfigJson = $FuncGodotConfigObj | ConvertTo-Json -Compress
foreach ($UserDir in $GodotUserDirs) {
    New-Item -ItemType Directory -Force -Path $UserDir | Out-Null
    Set-Content -Path (Join-Path $UserDir "func_godot_config.json") -Value $FuncGodotConfigJson -Encoding UTF8
}

# 7. Configure TrenchBroom Preferences.json
New-Item -ItemType Directory -Force -Path $TbAppDataDir | Out-Null
$TbPrefsPath = Join-Path $TbAppDataDir "Preferences.json"
$PrefsTable = [ordered]@{}
if (Test-Path $TbPrefsPath) {
    try {
        $ExistingRaw = Get-Content -Path $TbPrefsPath -Raw -ErrorAction Stop
        if (-not [string]::IsNullOrWhiteSpace($ExistingRaw)) {
            $Parsed = $ExistingRaw | ConvertFrom-Json
            foreach ($Prop in $Parsed.PSObject.Properties) {
                $PrefsTable[$Prop.Name] = $Prop.Value
            }
        }
    } catch {}
}
$PrefsTable["Games/$GameName/Path"] = $RepoDirForward
$PrefsTable["Games/$GameName/Tool Path/mess"] = $MessExeForward
$PrefsTable["Games/$GameName/Tool Path/godot"] = $GodotExeForward
Set-Content -Path $TbPrefsPath -Value ($PrefsTable | ConvertTo-Json -Depth 10) -Encoding UTF8

Write-Host "[setup-dev] 7dayfps_2026 FuncGodot + TrenchBroom + MESS setup complete!" -ForegroundColor Green
