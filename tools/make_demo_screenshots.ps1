<#
.SYNOPSIS
  Builds and captures Cute Mirror's three real marketing screenshots (as-is, mirrored, zoomed)
  for every store, using the bundled demo photo instead of the live camera.

.DESCRIPTION
  Cute-Mirror-specific orchestration around the reusable, app-agnostic capture_screenshots.ps1
  tool that lives in the shared Vandengrid app playbook -- THIS script stays in this repo on
  purpose (see lib/main.dart's DEMO_IMAGE dart-defines and assets/demo/reflection.jpg): it
  hardcodes this app's own demo flags, states, and this one photo's crop fixes -- none of which
  any other Vandengrid app shares.

  For each of the three states (as-is / mirrored / zoomed), it builds a release Windows build
  (release, not `flutter run` -- so there's no debug banner possible, see lib/main.dart's
  debugShowCheckedModeBanner too) with DEMO_IMAGE=true plus that state's DEMO_MIRRORED/DEMO_ZOOMED,
  then runs the generic capture_screenshots.ps1 against it for every platform preset. DEMO_ZOOMED
  pivots on the photo's face automatically (see _kDemoFaceX/Y in lib/main.dart) so no extra
  per-platform work is needed there.

  Android's portrait crop is narrow enough that the default centered crop cuts into the ponytail
  on the right (as-is) / left (mirrored) -- so as-is and mirrored each get ONE extra android-only
  build with a DEMO_PAN_X nudge (opposite sign between the two, since the pan is applied after the
  mirror flip) layered on top of the general capture, overwriting just android's result.

  Output is grouped by platform, three files each, no subfolders: store-screenshots/<platform>/
  {as-is,mirrored,zoomed}.png. iOS's two device tiers get their own top-level folders
  (ios-iphone/, ios-ipad/) rather than sharing one, so that "three files, no subfolders" still
  holds per folder.

.PARAMETER ScreenshotToolDir
  Folder holding the shared capture_screenshots.ps1 and platform_specs.json. Defaults to the
  VANDENGRID_SCREENSHOT_TOOLS environment variable.

.EXAMPLE
  .\tools\make_demo_screenshots.ps1
#>
param(
    [string]$ScreenshotToolDir = $env:VANDENGRID_SCREENSHOT_TOOLS
)

$ErrorActionPreference = "Stop"

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$exePath = Join-Path $repoRoot "build\windows\x64\runner\Release\camera_mirror.exe"
if (-not $ScreenshotToolDir) {
    throw "Pass -ScreenshotToolDir (or set VANDENGRID_SCREENSHOT_TOOLS) to the folder holding the shared capture_screenshots.ps1."
}
$captureScript = Join-Path $ScreenshotToolDir "capture_screenshots.ps1"
$specFile = Join-Path $ScreenshotToolDir "platform_specs.json"
if (-not (Test-Path $captureScript)) {
    throw "Can't find capture_screenshots.ps1 in '$ScreenshotToolDir'."
}

$androidOnlySpec = Join-Path $env:TEMP "cute-mirror-android-only-spec.json"
'{ "presets": [ { "platform": "android", "name": "phone-1", "width": 1080, "height": 1920 } ] }' |
    Set-Content -Path $androidOnlySpec -Encoding utf8

$stagingRoot = Join-Path $env:TEMP "cute-mirror-demo-shots"
if (Test-Path $stagingRoot) { Remove-Item -Recurse -Force $stagingRoot }

function Build-Demo([string]$mirrored, [string]$zoomed, [string]$panX = "0") {
    Get-Process -Name camera_mirror -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 500
    Push-Location $repoRoot
    try {
        flutter build windows --release `
            --dart-define=DEMO_IMAGE=true `
            --dart-define=DEMO_MIRRORED=$mirrored `
            --dart-define=DEMO_ZOOMED=$zoomed `
            --dart-define=DEMO_PAN_X=$panX
        if ($LASTEXITCODE -ne 0) { throw "flutter build failed (mirrored=$mirrored zoomed=$zoomed panX=$panX)" }
    } finally {
        Pop-Location
    }
}

$states = @(
    @{ Name = "as-is";    Mirrored = "false"; Zoomed = "false"; AndroidPanX = "-120" },
    @{ Name = "mirrored"; Mirrored = "true";  Zoomed = "false"; AndroidPanX = "120" },
    @{ Name = "zoomed";   Mirrored = "false"; Zoomed = "true";  AndroidPanX = "0" }
)

foreach ($state in $states) {
    Write-Output "`n=== Building state: $($state.Name) (all platforms) ==="
    Build-Demo -mirrored $state.Mirrored -zoomed $state.Zoomed
    $outDir = Join-Path $stagingRoot $state.Name
    & $captureScript -ExePath $exePath -SpecFile $specFile -OutputDir $outDir

    if ($state.AndroidPanX -ne "0") {
        Write-Output "=== Building state: $($state.Name) (android-only, pan-corrected) ==="
        Build-Demo -mirrored $state.Mirrored -zoomed $state.Zoomed -panX $state.AndroidPanX
        & $captureScript -ExePath $exePath -SpecFile $androidOnlySpec -OutputDir $outDir
    }
}

Get-Process -Name camera_mirror -ErrorAction SilentlyContinue | Stop-Process -Force

# Reassemble into store-screenshots/<platform>/{as-is,mirrored,zoomed}.png -- iOS's two device
# tiers get their own top-level folders so every folder still holds exactly three files.
Write-Output "`n=== Assembling final store-screenshots/ layout ==="
$outputRoot = Join-Path $repoRoot "store-screenshots"
$layout = @(
    @{ Platform = "windows";    File = "windows\desktop-1.png" },
    @{ Platform = "android";    File = "android\phone-1.png" },
    @{ Platform = "ios-iphone"; File = "ios\iphone-6.9in-1.png" },
    @{ Platform = "ios-ipad";   File = "ios\ipad-13in-1.png" },
    @{ Platform = "macos";      File = "macos\mac-1.png" },
    @{ Platform = "web";        File = "web\hero-1.png" }
)
foreach ($entry in $layout) {
    $destDir = Join-Path $outputRoot $entry.Platform
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    foreach ($state in $states) {
        $src = Join-Path (Join-Path $stagingRoot $state.Name) $entry.File
        Copy-Item -Path $src -Destination (Join-Path $destDir "$($state.Name).png") -Force
    }
}

Write-Output "`nDone. store-screenshots\<platform>\{as-is,mirrored,zoomed}.png for: $($layout.Platform -join ', ')"
