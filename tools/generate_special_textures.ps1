# Deterministic Pixel-Art Generator for `textures/special/*` (StandardMaterial3D, zero external shader dependency)
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

$RepoRoot = Split-Path -Parent $PSScriptRoot
$SpecialDir = Join-Path $RepoRoot "textures\special"
New-Item -ItemType Directory -Force -Path $SpecialDir | Out-Null

# Copy FuncGodot clip/skip/origin tool textures into textures/special/ as well
$FgTexDir = Join-Path $RepoRoot "addons\func_godot\textures"
foreach ($toolTex in @("clip.png", "skip.png", "origin.png")) {
    $src = Join-Path $FgTexDir $toolTex
    if (Test-Path $src) {
        Copy-Item -Force $src (Join-Path $SpecialDir $toolTex)
    }
}

function ConvertFrom-HexColor {
    param([Parameter(Mandatory = $true)][string]$Hex)
    $clean = $Hex.TrimStart('#')
    if ($clean.Length -eq 6) {
        $r = [Convert]::ToInt32($clean.Substring(0, 2), 16)
        $g = [Convert]::ToInt32($clean.Substring(2, 2), 16)
        $b = [Convert]::ToInt32($clean.Substring(4, 2), 16)
        return [System.Drawing.Color]::FromArgb(255, $r, $g, $b)
    } elseif ($clean.Length -eq 8) {
        $a = [Convert]::ToInt32($clean.Substring(0, 2), 16)
        $r = [Convert]::ToInt32($clean.Substring(2, 2), 16)
        $g = [Convert]::ToInt32($clean.Substring(4, 2), 16)
        $b = [Convert]::ToInt32($clean.Substring(6, 2), 16)
        return [System.Drawing.Color]::FromArgb($a, $r, $g, $b)
    }
    throw "Unsupported hex color: $Hex"
}

$Glyphs3x5 = @{
    '0' = @("111", "101", "101", "101", "111")
    '1' = @("010", "110", "010", "010", "111")
    '2' = @("111", "001", "111", "100", "111")
    '3' = @("111", "001", "011", "001", "111")
    '4' = @("101", "101", "111", "001", "001")
    '5' = @("111", "100", "111", "001", "111")
    '6' = @("111", "100", "111", "101", "111")
    '7' = @("111", "001", "010", "010", "010")
    '8' = @("111", "101", "111", "101", "111")
    '9' = @("111", "101", "111", "001", "111")
    'A' = @("010", "101", "111", "101", "101")
    'C' = @("111", "100", "100", "100", "111")
    'D' = @("110", "101", "101", "101", "110")
    'E' = @("111", "100", "110", "100", "111")
    'G' = @("111", "100", "101", "101", "111")
    'I' = @("111", "010", "010", "010", "111")
    'K' = @("101", "101", "110", "101", "101")
    'L' = @("100", "100", "100", "100", "111")
    'M' = @("101", "111", "111", "101", "101")
    'N' = @("111", "101", "101", "101", "101")
    'O' = @("111", "101", "101", "101", "111")
    'P' = @("111", "101", "111", "100", "100")
    'R' = @("110", "101", "110", "101", "101")
    'S' = @("111", "100", "111", "001", "111")
    'T' = @("111", "010", "010", "010", "010")
    'U' = @("101", "101", "101", "101", "111")
    'W' = @("101", "101", "111", "111", "101")
    'Y' = @("101", "101", "010", "010", "010")
}

function Set-MaskText3x5 {
    param([bool[,]]$Mask, [int]$Width, [int]$Height, [string]$Text, [int]$StartX, [int]$StartY)
    $upper = $Text.ToUpperInvariant()
    $cx = $StartX
    for ($i = 0; $i -lt $upper.Length; $i++) {
        $ch = [string]$upper[$i]
        if ($Glyphs3x5.ContainsKey($ch)) {
            $rows = $Glyphs3x5[$ch]
            for ($ry = 0; $ry -lt 5; $ry++) {
                $rowStr = $rows[$ry]
                for ($rx = 0; $rx -lt 3; $rx++) {
                    if ($rowStr[$rx] -eq '1') {
                        $px = $cx + $rx
                        $py = $StartY + $ry
                        if ($px -ge 0 -and $px -lt $Width -and $py -ge 0 -and $py -lt $Height) {
                            $Mask[$px, $py] = $true
                        }
                    }
                }
            }
        }
        $cx += 4
    }
}

function Set-MaskYUpArrow {
    param([bool[,]]$Mask, [int]$Width, [int]$Height, [int]$TipY, [int]$HeadHeight, [int]$StemBottomY, [int]$CenterLeftX = 15, [int]$StemHalfWidth = 2)
    for ($i = 0; $i -lt $HeadHeight; $i++) {
        $y = $TipY + $i
        $x0 = $CenterLeftX - $i
        $x1 = ($CenterLeftX + 1) + $i
        for ($x = $x0; $x -le $x1; $x++) {
            if ($x -ge 0 -and $x -lt $Width -and $y -ge 0 -and $y -lt $Height) {
                $Mask[$x, $y] = $true
            }
        }
    }
    $stemX0 = ($CenterLeftX + 1) - $StemHalfWidth
    $stemX1 = $CenterLeftX + $StemHalfWidth
    for ($y = ($TipY + $HeadHeight); $y -le $StemBottomY; $y++) {
        for ($x = $stemX0; $x -le $stemX1; $x++) {
            if ($x -ge 0 -and $x -lt $Width -and $y -ge 0 -and $y -lt $Height) {
                $Mask[$x, $y] = $true
            }
        }
    }
}

function Apply-MaskWithHalo {
    param([System.Drawing.Bitmap]$Bmp, [bool[,]]$Mask, [System.Drawing.Color]$FgColor, [System.Drawing.Color]$HaloColor, [int]$MinX = 1, [int]$MaxX = 30, [int]$MinY = 1, [int]$MaxY = 30)
    $w = $Bmp.Width
    $h = $Bmp.Height
    for ($y = $MinY; $y -le $MaxY; $y++) {
        for ($x = $MinX; $x -le $MaxX; $x++) {
            if ($Mask[$x, $y]) { continue }
            $adj = $false
            for ($dy = -1; $dy -le 1 -and -not $adj; $dy++) {
                for ($dx = -1; $dx -le 1; $dx++) {
                    if ($dx -eq 0 -and $dy -eq 0) { continue }
                    $nx = $x + $dx
                    $ny = $y + $dy
                    if ($nx -ge 0 -and $nx -lt $w -and $ny -ge 0 -and $ny -lt $h) {
                        if ($Mask[$nx, $ny]) { $adj = $true; break }
                    }
                }
            }
            if ($adj) { $Bmp.SetPixel($x, $y, $HaloColor) }
        }
    }
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($Mask[$x, $y]) { $Bmp.SetPixel($x, $y, $FgColor) }
        }
    }
}

function Save-PngExact {
    param([System.Drawing.Bitmap]$Bmp, [string]$OutPath)
    $Bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $Bmp.Dispose()
}

function Write-DirectionalArrowTile {
    param([string]$FileName, [string]$BaseHex, [string]$BorderHex, [string]$ArrowHex, [string]$HaloHex, [string]$PlusUDotHex)
    $w = 32; $h = 32
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $cBase = ConvertFrom-HexColor $BaseHex
    $cBorder = ConvertFrom-HexColor $BorderHex
    $cArrow = ConvertFrom-HexColor $ArrowHex
    $cHalo = ConvertFrom-HexColor $HaloHex
    $cDot = ConvertFrom-HexColor $PlusUDotHex
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($x -eq 0 -or $x -eq 31 -or $y -eq 0 -or $y -eq 31) { $bmp.SetPixel($x, $y, $cBorder) }
            else { $bmp.SetPixel($x, $y, $cBase) }
        }
    }
    for ($py = 27; $py -le 28; $py++) {
        for ($px = 27; $px -le 28; $px++) { $bmp.SetPixel($px, $py, $cDot) }
    }
    $mask = New-Object 'bool[,]' $w, $h
    Set-MaskYUpArrow -Mask $mask -Width $w -Height $h -TipY 4 -HeadHeight 8 -StemBottomY 26 -CenterLeftX 15 -StemHalfWidth 2
    Apply-MaskWithHalo -Bmp $bmp -Mask $mask -FgColor $cArrow -HaloColor $cHalo -MinX 1 -MaxX 30 -MinY 1 -MaxY 30
    Save-PngExact -Bmp $bmp -OutPath (Join-Path $SpecialDir $FileName)
}

$CoreArrowTiles = @(
    @{ BaseName = "frame";           Base = "#808080"; Border = "#484848"; Arrow = "#000000"; Halo = "#DADADA"; Dot = "#282828" }
    @{ BaseName = "marking_red";     Base = "#EE3046"; Border = "#8E1422"; Arrow = "#000000"; Halo = "#FFE8EC"; Dot = "#5C0A14" }
    @{ BaseName = "marking_orange";  Base = "#FF7F27"; Border = "#9E4306"; Arrow = "#000000"; Halo = "#FFF0DF"; Dot = "#662900" }
    @{ BaseName = "marking_yellow";  Base = "#FFF200"; Border = "#A68B00"; Arrow = "#000000"; Halo = "#FFFFFF"; Dot = "#6E5A00" }
    @{ BaseName = "marking_green";   Base = "#34B84A"; Border = "#196B27"; Arrow = "#000000"; Halo = "#E6FFEA"; Dot = "#0E4217" }
    @{ BaseName = "marking_cyan";    Base = "#18D8D8"; Border = "#0A7A80"; Arrow = "#000000"; Halo = "#EAFFFF"; Dot = "#064E52" }
    @{ BaseName = "marking_blue";    Base = "#00A2E8"; Border = "#005A8C"; Arrow = "#000000"; Halo = "#E4F7FF"; Dot = "#003857" }
    @{ BaseName = "marking_purple";  Base = "#9B42B8"; Border = "#561E6B"; Arrow = "#000000"; Halo = "#F7EAFF"; Dot = "#381047" }
    @{ BaseName = "marking_magenta"; Base = "#F028D8"; Border = "#8F0F80"; Arrow = "#000000"; Halo = "#FFE8FC"; Dot = "#59064F" }
    @{ BaseName = "marking_white";   Base = "#ECECEC"; Border = "#8A8A8A"; Arrow = "#000000"; Halo = "#FFFFFF"; Dot = "#4E4E4E" }
)
foreach ($tile in $CoreArrowTiles) {
    Write-DirectionalArrowTile -FileName "$($tile.BaseName).png" -BaseHex $tile.Base -BorderHex $tile.Border -ArrowHex $tile.Arrow -HaloHex $tile.Halo -PlusUDotHex $tile.Dot
}

function Write-LabeledToolTile {
    param([string]$FileName, [string]$Label, [string]$BaseHex, [string]$BorderHex, [string]$FgHex, [string]$HaloHex, [string]$AccentHex = "", [string]$Style = "solid")
    $w = 32; $h = 32
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $cBase = ConvertFrom-HexColor $BaseHex
    $cBorder = ConvertFrom-HexColor $BorderHex
    $cFg = ConvertFrom-HexColor $FgHex
    $cHalo = ConvertFrom-HexColor $HaloHex
    $cAccent = if ($AccentHex -ne "") { ConvertFrom-HexColor $AccentHex } else { $cBorder }
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $isOuter = ($x -eq 0 -or $x -eq 31 -or $y -eq 0 -or $y -eq 31)
            $isInner = ($x -eq 1 -or $x -eq 30 -or $y -eq 1 -or $y -eq 30)
            if ($Style -eq "hazard") {
                if ($isOuter -or $isInner) { $bmp.SetPixel($x, $y, $(if ((($x + $y) % 6) -lt 3) { $cBorder } else { $cAccent })) }
                else { $bmp.SetPixel($x, $y, $cBase) }
            } elseif ($Style -eq "dashed") {
                if ($isOuter) { $bmp.SetPixel($x, $y, $(if ((($x + $y) % 4) -lt 2) { $cBorder } else { $cAccent })) }
                else { $bmp.SetPixel($x, $y, $cBase) }
            } elseif ($Style -eq "cutout") {
                if ($isOuter) { $bmp.SetPixel($x, $y, $cBorder) }
                elseif ((($x + $y) % 8) -eq 0) { $bmp.SetPixel($x, $y, $cAccent) }
                else { $bmp.SetPixel($x, $y, $cBase) }
            } elseif ($Style -eq "link") {
                if ($isOuter) { $bmp.SetPixel($x, $y, $cBorder) }
                elseif ($isInner) { $bmp.SetPixel($x, $y, $cAccent) }
                else { $bmp.SetPixel($x, $y, $cBase) }
            } else {
                if ($isOuter) { $bmp.SetPixel($x, $y, $cBorder) }
                else { $bmp.SetPixel($x, $y, $cBase) }
            }
        }
    }
    $mask = New-Object 'bool[,]' $w, $h
    Set-MaskYUpArrow -Mask $mask -Width $w -Height $h -TipY 3 -HeadHeight 7 -StemBottomY 19 -CenterLeftX 15 -StemHalfWidth 2
    $textWidth = ($Label.Length * 4) - 1
    $textStartX = [int][Math]::Floor((32 - $textWidth) / 2.0)
    Set-MaskText3x5 -Mask $mask -Width $w -Height $h -Text $Label -StartX $textStartX -StartY 23
    $inset = if ($Style -eq "hazard" -or $Style -eq "link") { 2 } else { 1 }
    Apply-MaskWithHalo -Bmp $bmp -Mask $mask -FgColor $cFg -HaloColor $cHalo -MinX $inset -MaxX (31 - $inset) -MinY $inset -MaxY (31 - $inset)
    Save-PngExact -Bmp $bmp -OutPath (Join-Path $SpecialDir $FileName)
}

Write-LabeledToolTile -FileName "exclude.png"    -Label "CUT"  -BaseHex "#54101C" -BorderHex "#FF3B5C" -FgHex "#FFF2F5" -HaloHex "#26050B" -AccentHex "#701626" -Style "cutout"
Write-LabeledToolTile -FileName "trigger.png"    -Label "TRG"  -BaseHex "#E89A1E" -BorderHex "#854F00" -FgHex "#000000" -HaloHex "#FFF2D6"
Write-LabeledToolTile -FileName "camera.png"     -Label "CAM"  -BaseHex "#2EA8F8" -BorderHex "#0E5A94" -FgHex "#000000" -HaloHex "#E6F6FF"
Write-LabeledToolTile -FileName "waypoint.png"   -Label "WAY"  -BaseHex "#26C485" -BorderHex "#0E6E47" -FgHex "#000000" -HaloHex "#E3FFF3"
Write-LabeledToolTile -FileName "seam.png"       -Label "SEM"  -BaseHex "#7E52E8" -BorderHex "#412094" -FgHex "#F6F0FF" -HaloHex "#220E52"
Write-LabeledToolTile -FileName "sightline.png"  -Label "EYE"  -BaseHex "#F24E8E" -BorderHex "#8F1B4A" -FgHex "#000000" -HaloHex "#FFE8F1"
Write-LabeledToolTile -FileName "link.png"       -Label "LNK"  -BaseHex "#3CD4C8" -BorderHex "#166E68" -FgHex "#000000" -HaloHex "#EAFFFD" -AccentHex "#9B5CFF" -Style "link"
Write-LabeledToolTile -FileName "no_outline.png" -Label "NOL"  -BaseHex "#606C7A" -BorderHex "#2B323B" -FgHex "#000000" -HaloHex "#E2EAF2" -AccentHex "#A8B6C7" -Style "dashed"
Write-LabeledToolTile -FileName "todo.png"       -Label "TODO" -BaseHex "#FFE600" -BorderHex "#1E1E1E" -FgHex "#000000" -HaloHex "#FFFFFF" -AccentHex "#FFE600" -Style "hazard"
Write-LabeledToolTile -FileName "wip.png"        -Label "WIP"  -BaseHex "#FF7A18" -BorderHex "#1E1E1E" -FgHex "#000000" -HaloHex "#FFF2E6" -AccentHex "#FF7A18" -Style "hazard"

function Write-BlockoutGridTile {
    param([string]$FileName, [string]$BaseHex, [string]$SubGridHex, [string]$BorderHex, [string]$ArrowHex)
    $w = 32; $h = 32
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $cBase = ConvertFrom-HexColor $BaseHex
    $cSub = ConvertFrom-HexColor $SubGridHex
    $cBorder = ConvertFrom-HexColor $BorderHex
    $cArrow = ConvertFrom-HexColor $ArrowHex
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($x -eq 0 -or $x -eq 31 -or $y -eq 0 -or $y -eq 31) { $bmp.SetPixel($x, $y, $cBorder) }
            elseif (($x % 8) -eq 0 -or ($y % 8) -eq 0) { $bmp.SetPixel($x, $y, $cSub) }
            else { $bmp.SetPixel($x, $y, $cBase) }
        }
    }
    $mask = New-Object 'bool[,]' $w, $h
    Set-MaskYUpArrow -Mask $mask -Width $w -Height $h -TipY 9 -HeadHeight 5 -StemBottomY 22 -CenterLeftX 15 -StemHalfWidth 1
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($mask[$x, $y]) { $bmp.SetPixel($x, $y, $cArrow) }
        }
    }
    Save-PngExact -Bmp $bmp -OutPath (Join-Path $SpecialDir $FileName)
}

Write-BlockoutGridTile -FileName "blockout_white.png"  -BaseHex "#FFFFFF" -SubGridHex "#E5E5E5" -BorderHex "#BCBCBC" -ArrowHex "#C8C8C8"
Write-BlockoutGridTile -FileName "blockout_grey.png"   -BaseHex "#C3C3C3" -SubGridHex "#AEAEAE" -BorderHex "#828282" -ArrowHex "#909090"
Write-BlockoutGridTile -FileName "blockout_dark.png"   -BaseHex "#282828" -SubGridHex "#383838" -BorderHex "#585858" -ArrowHex "#4E4E4E"
Write-BlockoutGridTile -FileName "blockout_blue.png"   -BaseHex "#4876BB" -SubGridHex "#3D66A4" -BorderHex "#29497A" -ArrowHex "#6C98DA"
Write-BlockoutGridTile -FileName "blockout_orange.png" -BaseHex "#FF7F4F" -SubGridHex "#E66D40" -BorderHex "#B84C24" -ArrowHex "#FFA682"

function Write-RulerTile {
    $w = 32; $h = 64
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $cBg     = ConvertFrom-HexColor "#1C2430"
    $cSub    = ConvertFrom-HexColor "#2B3748"
    $cBorder = ConvertFrom-HexColor "#4E627D"
    $cTick   = ConvertFrom-HexColor "#9FB4CC"
    $c2M     = ConvertFrom-HexColor "#38E8FF"
    $cEye    = ConvertFrom-HexColor "#FFD838"
    $c1M     = ConvertFrom-HexColor "#FFFFFF"
    $cStep   = ConvertFrom-HexColor "#4AE868"
    $cDark   = ConvertFrom-HexColor "#0D1219"
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            if ($x -eq 0 -or $x -eq 31 -or $y -eq 63) { $bmp.SetPixel($x, $y, $cBorder) }
            elseif (($x % 8) -eq 0 -or ($y % 8) -eq 0) { $bmp.SetPixel($x, $y, $cSub) }
            else { $bmp.SetPixel($x, $y, $cBg) }
        }
    }
    for ($y = 1; $y -lt 63; $y++) {
        $uFromBottom = 64 - $y
        if (($uFromBottom % 8) -eq 0) { for ($x = 1; $x -le 5; $x++) { $bmp.SetPixel($x, $y, $cTick) } }
        elseif (($uFromBottom % 4) -eq 0) { for ($x = 1; $x -le 3; $x++) { $bmp.SetPixel($x, $y, $cTick) } }
    }
    for ($x = 0; $x -lt $w; $x++) {
        $bmp.SetPixel($x, 0, $c2M)
        $bmp.SetPixel($x, 12, $cEye)
        $bmp.SetPixel($x, 32, $c1M)
        $bmp.SetPixel($x, 48, $cStep)
    }
    $arrowMask = New-Object 'bool[,]' $w, $h
    Set-MaskYUpArrow -Mask $arrowMask -Width $w -Height $h -TipY 3 -HeadHeight 4 -StemBottomY 27 -CenterLeftX 10 -StemHalfWidth 1
    Apply-MaskWithHalo -Bmp $bmp -Mask $arrowMask -FgColor $c1M -HaloColor $cDark -MinX 1 -MaxX 30 -MinY 1 -MaxY 62
    Save-PngExact -Bmp $bmp -OutPath (Join-Path $SpecialDir "ruler.png")
}
Write-RulerTile

function Write-InvisibleSpecialTres {
    param([string]$BaseName)
    $tresPath = Join-Path $SpecialDir "$BaseName.tres"
    $content = @"
[gd_resource type="StandardMaterial3D" load_steps=2 format=3]

[ext_resource type="Texture2D" path="res://textures/special/$BaseName.png" id="1_tex"]

[resource]
resource_name = "special/$BaseName"
transparency = 1
albedo_color = Color(1, 1, 1, 0)
albedo_texture = ExtResource("1_tex")
metallic_specular = 0.0
texture_filter = 0
"@
    [System.IO.File]::WriteAllText($tresPath, ($content -replace "`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))
}

foreach ($name in @(
    "frame", "marking_red", "marking_orange", "marking_yellow", "marking_green",
    "marking_cyan", "marking_blue", "marking_purple", "marking_magenta", "marking_white",
    "exclude", "ruler", "trigger", "camera", "waypoint", "seam", "sightline",
    "link", "no_outline", "todo", "wip"
)) {
    Write-InvisibleSpecialTres -BaseName $name
}

function Write-BlockoutStandardTres {
    param([string]$BaseName)
    $tresPath = Join-Path $SpecialDir "$BaseName.tres"
    $content = @"
[gd_resource type="StandardMaterial3D" load_steps=2 format=3]

[ext_resource type="Texture2D" path="res://textures/special/$BaseName.png" id="1_tex"]

[resource]
resource_name = "special/$BaseName"
albedo_texture = ExtResource("1_tex")
roughness = 0.85
texture_filter = 0
"@
    [System.IO.File]::WriteAllText($tresPath, ($content -replace "`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))
}

foreach ($bname in @("blockout_white", "blockout_grey", "blockout_dark", "blockout_blue", "blockout_orange")) {
    Write-BlockoutStandardTres -BaseName $bname
}

Write-Host "[generate_special_textures] Generated special/* PNGs and StandardMaterial3D .tres materials in $SpecialDir" -ForegroundColor Green
