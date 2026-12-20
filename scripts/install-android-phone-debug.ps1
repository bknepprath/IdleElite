# Export a debug Android build and install it on the connected phone.
# Uses com.idleelite.game.preview when the release-signed app is already installed.

param(
    # Reuse a preview bundle already built and verified from this checkout.
    [switch]$SkipBuild,
    # Leave the current phone activity in front when updating a background preview.
    [switch]$SkipLaunch
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$previewOutput = if ($env:IDLE_ELITE_ANDROID_OUTPUT) { $env:IDLE_ELITE_ANDROID_OUTPUT } else { Join-Path $projectRoot "builds\android" }
$buildScript = Join-Path $PSScriptRoot "build-android-preview.ps1"
$adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
$aapt2 = Join-Path $env:LOCALAPPDATA "Android\Sdk\build-tools\36.1.0\aapt2.exe"
$java = Join-Path "C:\Program Files\Android\Android Studio\jbr\bin" "java.exe"
$ks = Join-Path $env:USERPROFILE ".android\debug.keystore"
$aab = Join-Path $previewOutput "idle-elite-preview-debug.aab"
$apks = Join-Path $previewOutput "idle-elite-preview-debug.apks"
$packageName = "com.idleelite.game.preview"

function Assert-CommandSucceeded {
    param([string] $Action)
    if ($LASTEXITCODE -ne 0) {
        throw "$Action failed with exit code $LASTEXITCODE"
    }
}

$gitCommonDir = (& git -C $projectRoot rev-parse --git-common-dir).Trim()
Assert-CommandSucceeded "Resolve Git common directory"
if (-not [System.IO.Path]::IsPathRooted($gitCommonDir)) {
    $gitCommonDir = [System.IO.Path]::GetFullPath((Join-Path $projectRoot $gitCommonDir))
}
$sharedProjectRoot = Split-Path -Parent $gitCommonDir
$bundletoolCandidates = @(
    (Join-Path $projectRoot ".codex-tools\bundletool-all-1.18.3.jar"),
    (Join-Path $sharedProjectRoot ".codex-tools\bundletool-all-1.18.3.jar")
)
$bundletool = $bundletoolCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $bundletool) {
    throw "Required bundletool file was not found. Checked: $($bundletoolCandidates -join ', ')"
}

foreach ($path in @($buildScript, $adb, $aapt2, $java, $bundletool, $ks)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required file not found: $path"
    }
}

& $adb devices -l
$devices = (& $adb devices | Select-String "device$" | Where-Object { $_ -notmatch "List of devices" })
if ($devices.Count -eq 0) {
    throw "No authorized Android device found. Accept the USB debugging prompt and retry."
}
if ($devices.Count -ne 1) {
    throw "Connect exactly one intended Android device before installing the preview."
}

if (-not $SkipBuild) {
    & $buildScript | Out-Host
}

if (-not (Test-Path -LiteralPath $aab)) { throw "Preview bundle was not produced: $aab" }

if (Test-Path -LiteralPath $apks) {
    Remove-Item -LiteralPath $apks -Force
}

& $java -jar $bundletool build-apks `
    --bundle=$aab `
    --output=$apks `
    --mode=universal `
    --ks=$ks `
    --ks-pass=pass:android `
    --ks-key-alias=androiddebugkey `
    --key-pass=pass:android `
    --aapt2=$aapt2
Assert-CommandSucceeded "bundletool build-apks"

# bundletool prints progress to stderr; under "Stop" Windows PowerShell 5.1 would
# abort on it before the install finishes. Judge success by the exit code instead.
$ErrorActionPreference = "Continue"
& $java -jar $bundletool install-apks --apks=$apks --adb=$adb 2>&1 | Out-Host
$ErrorActionPreference = "Stop"
Assert-CommandSucceeded "bundletool install-apks"

if ($SkipLaunch) {
    Write-Output "Installed $packageName from $apks"
    return
}

$ErrorActionPreference = "Continue"
& $adb shell monkey -p $packageName -c android.intent.category.LAUNCHER 1 2>&1 | Out-Host
$ErrorActionPreference = "Stop"
Assert-CommandSucceeded "Launch $packageName"

Write-Output "Installed and launched $packageName from $apks"
