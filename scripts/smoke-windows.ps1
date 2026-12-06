# Launches the packed Windows app with only Windows' own folders on PATH, so a missing runtime DLL fails here.
# Screenshots it playing an effect, after importing a theme file, with its menu open and with its settings window
# open, and prints the app's own reports. Then checks updating: a copy that says it's an old version checks GitHub,
# and installs the packed zip over itself.
# Used by CI; needs a desktop session. Output lands in build\smoke-*.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$build = Resolve-Path build
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot"

function Invoke-Deck([string]$name, [string[]]$arguments, [int]$shotAfter, [string]$exe = "build\Faceplate\Faceplate.exe") {
    $report = Join-Path $build "smoke-$name.txt"
    Remove-Item $report -ErrorAction SilentlyContinue
    $app = Start-Process -FilePath $exe -ArgumentList ($arguments + "-smoke", "6", "`"$report`"") -PassThru
    Start-Sleep -Seconds $shotAfter
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $shot = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    [System.Drawing.Graphics]::FromImage($shot).CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $shot.Save((Join-Path $build "smoke-$name.png"))
    if (-not $app.WaitForExit(20000)) { $app.Kill(); throw "Faceplate ($name) didn't quit on its own" }
    if (-not (Test-Path $report)) { throw "Faceplate ($name) exited with code $($app.ExitCode) and wrote no report" }
    Write-Host "== $name"
    Get-Content $report
    if ((Get-Content $report -Raw) -match "frames drawn: 0") { throw "Faceplate ($name) drew nothing" }
}

Invoke-Deck "effect" @("-playEffect", "skyline") 3
# Imports the example theme file, which switches the deck to its theme and style, and plays its scene picture.
Invoke-Deck "import" @("-importFile", "`"$(Resolve-Path docs\themes\sunset-strip.faceplate.json)`"", "-playEffect", "Palms") 3
# The menu opens at the mouse pointer, so put the pointer somewhere with room.
[System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point 300, 200
Invoke-Deck "menu" @("-openMenu", "1") 3
Invoke-Deck "settings" @("-openSettings", "display") 3

# Updating. A copy of the app that says it's version 0.0.1 checks GitHub for a newer release as it starts.
$copy = Join-Path $build "smoke-update"
Remove-Item -Recurse -Force $copy -ErrorAction SilentlyContinue
New-Item -ItemType Directory $copy | Out-Null
Copy-Item -Recurse build\Faceplate $copy
$copyExe = Join-Path $copy "Faceplate\Faceplate.exe"
Set-Content (Join-Path $copy "Faceplate\version.txt") "0.0.1" -NoNewline
Invoke-Deck "update-check" @() 3 $copyExe
$checked = Get-Content (Join-Path $build "smoke-update-check.txt") | Select-String "^updates: "
if ($checked -match "Checking|Not checked") { Write-Warning "The update check hadn't finished: $checked" }

# Then it installs the packed zip over itself and restarts. The restarted app, the packed build, writes the report.
$zip = (Resolve-Path build\Faceplate-*-windows-x64.zip | Select-Object -First 1).Path
$report = Join-Path $build "smoke-update-install.txt"
Remove-Item $report -ErrorAction SilentlyContinue
$old = Start-Process -FilePath $copyExe -ArgumentList "-installUpdate", "`"$zip`"", "-smoke", "6", "`"$report`"" -PassThru
$deadline = (Get-Date).AddSeconds(90)
while (-not (Test-Path $report) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 1 }
if (-not (Test-Path $report)) {
    Get-Process Faceplate -ErrorAction SilentlyContinue | Stop-Process -Force
    throw "The update didn't install and restart (the installing app exited with code $($old.ExitCode))"
}
Start-Sleep -Seconds 2
Write-Host "== update-install"
Get-Content $report
$installed = Get-Content (Join-Path $copy "Faceplate\version.txt") -Raw
$packed = Get-Content build\Faceplate\version.txt -Raw
if ($installed -ne $packed) { throw "After updating, the copy is version $installed, not $packed" }
$left = Get-ChildItem -Recurse $copy -Filter *.old
if ($left) { throw "The restarted app didn't clean up: $($left.Name -join ', ')" }
