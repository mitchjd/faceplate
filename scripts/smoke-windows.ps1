# Launches the packed Windows app with only Windows' own folders on PATH, so a missing runtime DLL fails here.
# Screenshots it playing an effect, after importing a theme file, with its menu open and with its settings window
# open, and prints the app's own reports.
# Used by CI; needs a desktop session. Output lands in build\smoke-*.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$build = Resolve-Path build
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot"

function Invoke-Deck([string]$name, [string[]]$arguments, [int]$shotAfter) {
    $report = Join-Path $build "smoke-$name.txt"
    Remove-Item $report -ErrorAction SilentlyContinue
    $app = Start-Process -FilePath "build\Faceplate\Faceplate.exe" -ArgumentList ($arguments + "-smoke", "6", "`"$report`"") -PassThru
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
