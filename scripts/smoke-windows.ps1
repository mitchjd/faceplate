# Launches the packed Windows app with only Windows' own folders on PATH, so a missing runtime DLL fails here.
# Plays an effect, screenshots the screen, and prints the app's own report. Used by CI; needs a desktop session.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$report = Join-Path (Resolve-Path build) "smoke-report.txt"
Remove-Item $report -ErrorAction SilentlyContinue
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot"
$app = Start-Process -FilePath "build\NeonDeck\NeonDeck.exe" -ArgumentList "-playEffect", "skyline", "-smoke", "6", "`"$report`"" -PassThru

Start-Sleep -Seconds 3
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$shot = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
$graphics = [System.Drawing.Graphics]::FromImage($shot)
$graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
$shot.Save((Join-Path (Resolve-Path build) "smoke-screen.png"))

if (-not $app.WaitForExit(20000)) { $app.Kill(); throw "NeonDeck didn't quit on its own" }
if (-not (Test-Path $report)) { throw "NeonDeck exited with code $($app.ExitCode) and wrote no report" }
Get-Content $report
if ((Get-Content $report -Raw) -match "frames drawn: 0") { throw "NeonDeck drew nothing" }
