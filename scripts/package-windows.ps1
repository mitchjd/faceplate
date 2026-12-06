# Builds Faceplate for Windows and packs it with the runtime DLLs it needs, so it runs without Swift installed.
# Usage (on Windows, with the Swift toolchain on PATH): scripts\package-windows.ps1 [-Version 0.1.0]
param([string]$Version = "dev")
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

# The exe's icon: a resource compiled from docs\brand\Faceplate.ico and linked in. rc.exe comes with the
# Windows SDK; the Swift toolchain's llvm-rc does the same job.
New-Item -ItemType Directory -Force build | Out-Null
$rcTool = (Get-Command rc.exe, llvm-rc.exe -ErrorAction SilentlyContinue | Select-Object -First 1)
$linkIcon = @()
if ($rcTool) {
    & $rcTool.Source /nologo /fo build\Faceplate.res docs\brand\Faceplate.rc
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $linkIcon = @("-Xlinker", "build\Faceplate.res")
} else {
    Write-Warning "No resource compiler on PATH, so the exe gets no icon."
}

swift build -c release --product FaceplateWindows @linkIcon
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$dist = "build\Faceplate"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
Copy-Item ".build\release\FaceplateWindows.exe" "$dist\Faceplate.exe"
# The app reads its version from here to know whether a release is newer. "dev" never updates.
Set-Content "$dist\version.txt" $Version -NoNewline

# The Swift runtime: the standard library, Foundation and its ICU data, Dispatch, and friends.
$swiftCore = (where.exe swiftCore.dll | Select-Object -First 1)
if (-not $swiftCore) { throw "swiftCore.dll isn't on PATH" }
$runtime = Split-Path $swiftCore
Write-Host "Swift runtime: $runtime"
Copy-Item "$runtime\*.dll" $dist

# The Visual C++ runtime. Most PCs have it, but not all, and it may be shipped beside the app.
foreach ($dll in "vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll") {
    $path = Join-Path $env:SystemRoot "System32\$dll"
    if (Test-Path $path) { Copy-Item $path $dist }
}

$zip = "build\Faceplate-$Version-windows-x64.zip"
Remove-Item $zip -ErrorAction SilentlyContinue
Compress-Archive -Path $dist -DestinationPath $zip
Write-Host "Packed $zip"
