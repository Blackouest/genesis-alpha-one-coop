# Builds the kit for a friend: UE4SS (from the test copy) + CoopProbe (from this repo) + host.txt + notice.
# Usage: pwsh tools/make_kit.ps1 [-Ue4ss <Win64\ue4ss folder>] [-Out <folder>]
# The kit goes outside the repo: never commit it (it holds UE4SS binaries).
param(
  [string]$Ue4ss = "C:\EpicGame\GenesisCoopTest\Genesis_EGS\Binaries\Win64\ue4ss",
  [string]$Out = (Join-Path $PSScriptRoot "..\..\kit-genesis-coop")
)
$ErrorActionPreference = "Stop"
$Out = [IO.Path]::GetFullPath($Out)
$repo = Split-Path $PSScriptRoot
if (-not (Test-Path "$Ue4ss\UE4SS.dll")) { throw "UE4SS.dll not found in $Ue4ss" }
if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
$win64 = New-Item -ItemType Directory -Force "$Out\Win64"

Copy-Item (Join-Path (Split-Path $Ue4ss) "dwmapi.dll") $win64
# UE4SS without logs, window layout, backups or this PC's mod runtime files
robocopy $Ue4ss "$win64\ue4ss" /E /NFL /NDL /NJH /NJS /XF *.log imgui.ini *.orig /XD "$Ue4ss\Mods\CoopProbe" | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }

$mod = New-Item -ItemType Directory -Force "$win64\ue4ss\Mods\CoopProbe\Scripts"
Copy-Item "$repo\mod\CoopProbe\Scripts\*.lua" $mod
$base = Split-Path $mod
Set-Content "$base\host.txt" "127.0.0.1" -NoNewline   # the friend replaces it with the host's Radmin address
New-Item -ItemType File "$base\noimpersonate.txt" | Out-Null
Copy-Item "$repo\docs\LISEZMOI_kit.txt" "$Out\LISEZMOI.txt"
Copy-Item "$repo\mod\Jouer_coop.bat" $win64   # own save folder, the real saves stay untouched

# Self-check: everything the game needs is there, nothing personal slipped in
foreach ($f in "Win64\dwmapi.dll", "Win64\ue4ss\UE4SS.dll", "Win64\ue4ss\UE4SS-settings.ini",
               "Win64\ue4ss\Mods\mods.txt", "Win64\ue4ss\Mods\CoopProbe\Scripts\main.lua",
               "Win64\ue4ss\Mods\CoopProbe\host.txt", "Win64\ue4ss\Mods\CoopProbe\noimpersonate.txt", "Win64\Jouer_coop.bat", "LISEZMOI.txt") {
  if (-not (Test-Path "$Out\$f")) { throw "missing in kit: $f" }
}
$leaks = Get-ChildItem -Recurse $Out -File | ? { $_.Extension -in ".log", ".sav" -or $_.Name -like "levels.txt" }
if ($leaks) { throw "unexpected files in kit: $($leaks.FullName -join ', ')" }

$zip = "$Out.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path "$Out\*" -DestinationPath $zip
"kit: $zip ($([int]((Get-Item $zip).Length / 1MB)) MB)"
exit 0  # robocopy leaves a non-zero $LASTEXITCODE on success
