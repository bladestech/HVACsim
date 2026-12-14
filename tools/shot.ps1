# Takes a screenshot of a scene without disturbing whoever is using the machine:
# the window opens off-screen, never takes focus and never grabs the mouse.
# Usage: tools/shot.ps1 out.png [scene] [extra dev args, e.g. --cam=x,y,z,yaw,pitch --tool=3]
param(
	[Parameter(Mandatory = $true)][string]$Out,
	[string]$Scene = "res://scenes/world/job_site.tscn",
	[Parameter(ValueFromRemainingArguments = $true)][string[]]$DevArgs
)
$godot = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine*\Godot_v*_win64.exe" |
	Where-Object Name -notmatch 'console' | Select-Object -First 1
$root = Split-Path $PSScriptRoot -Parent
$argsList = @("--path", $root, "--position", "-12000,-12000", "--resolution", "1920x1080", $Scene, "--", "--shot=$Out") + $DevArgs
& $godot.FullName @argsList 2>&1 | Out-Null
if (Test-Path $Out) { "saved $Out" } else { "no screenshot written" }
