$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$previewOutput = if ($env:IDLE_ELITE_ANDROID_OUTPUT) { $env:IDLE_ELITE_ANDROID_OUTPUT } else { Join-Path $projectRoot "builds\android" }
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$exportPresetsPath = Join-Path $projectRoot "export_presets.cfg"
$projectSettingsPath = Join-Path $projectRoot "project.godot"
$templateRoot = if ($env:IDLE_ELITE_ANDROID_TEMPLATE) { $env:IDLE_ELITE_ANDROID_TEMPLATE } else { Join-Path $projectRoot "android" }
$buildGradlePath = Join-Path $templateRoot "build\build.gradle"
$debugTemplateAar = Join-Path $templateRoot "build\libs\debug\godot-lib.template_debug.aar"
$assetPackGradlePath = Join-Path $templateRoot "build\assetPackInstallTime\build.gradle"
$assetPackManifestPath = Join-Path $templateRoot "build\assetPackInstallTime\src\main\AndroidManifest.xml"
$androidSdk = Join-Path $env:LOCALAPPDATA "Android\Sdk"
$javaHome = "C:\Program Files\Android\Android Studio\jbr"
$output = Join-Path $previewOutput "idle-elite-preview-debug.aab"
$stdoutLogPath = Join-Path $previewOutput "last-preview-build.stdout.log"
$stderrLogPath = Join-Path $previewOutput "last-preview-build.stderr.log"
$presetName = "Android Release"

foreach ($path in @($runner, $exportPresetsPath, $projectSettingsPath, $buildGradlePath, $debugTemplateAar, $assetPackGradlePath, $assetPackManifestPath, $androidSdk, $javaHome)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required path not found: $path"
    }
}

$projectSettings = Get-Content -Raw -LiteralPath $projectSettingsPath
if ($projectSettings -notmatch '(?m)^window/size/viewport_width=1080\r?$' -or
    $projectSettings -notmatch '(?m)^window/size/viewport_height=1920\r?$') {
    throw 'Android preview blocked: project.godot must use the native 1080 x 1920 viewport. The archived 2160 x 3840 project must not produce the shared preview package.'
}
if ($projectSettings -notmatch '(?m)^window/stretch/mode="viewport"\r?$') {
    throw 'Android preview blocked: project.godot must keep window/stretch/mode="viewport" to prevent full-screen pixel tearing on physical phones.'
}
if ($projectSettings -notmatch '(?m)^renderer/rendering_method="gl_compatibility"\r?$' -or
    $projectSettings -notmatch '(?m)^renderer/rendering_method\.mobile="gl_compatibility"\r?$') {
    throw 'Android preview blocked: the native 1080p Samsung build must keep both rendering methods on gl_compatibility to prevent Vulkan framebuffer corruption.'
}

$originalExportPresetBytes = [System.IO.File]::ReadAllBytes($exportPresetsPath)
$originalBuildGradleBytes = [System.IO.File]::ReadAllBytes($buildGradlePath)
$originalExportPresets = Get-Content -Raw -LiteralPath $exportPresetsPath
$originalBuildGradle = Get-Content -Raw -LiteralPath $buildGradlePath
$patchedExportPresets = $originalExportPresets `
    -replace '(?m)^package/unique_name="com\.idleelite\.game"\r?$', 'package/unique_name="com.idleelite.game.preview"' `
    -replace '(?m)^package/name="Idle Elite"\r?$', 'package/name="Idle Elite Preview"'
if ($env:IDLE_ELITE_ANDROID_TEMPLATE) {
    $templatePath = $templateRoot.Replace('\', '/')
    $patchedExportPresets = $patchedExportPresets.Replace('gradle_build/gradle_build_directory=""', ('gradle_build/gradle_build_directory="' + $templatePath + '"'))
}
$patchedBuildGradle = $originalBuildGradle -replace 'applicationId getExportPackageName\(\)', 'applicationId "com.idleelite.game.preview"'

if ($patchedExportPresets -eq $originalExportPresets) {
    throw "Could not patch the Android preview package metadata."
}
if ($patchedBuildGradle -eq $originalBuildGradle) {
    throw "Could not patch the Android preview applicationId."
}

$previousTimeout = $env:GODOT_RUN_TIMEOUT_SECONDS
$previousTestUserDataDir = $env:IDLE_ELITE_TEST_USER_DATA_DIR
$pushedLocation = $false
try {
    $env:ANDROID_HOME = $androidSdk
    $env:ANDROID_SDK_ROOT = $androidSdk
    $env:JAVA_HOME = $javaHome
    $env:GODOT_RUN_TIMEOUT_SECONDS = "1200"
    $outputDir = Split-Path -Parent $output
    $buildUserDataDir = Join-Path $outputDir "preview-build-user-data"
    New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
    New-Item -ItemType Directory -Force -Path $buildUserDataDir | Out-Null
    $env:IDLE_ELITE_TEST_USER_DATA_DIR = $buildUserDataDir
    foreach ($artifactPath in @($output, $stdoutLogPath, $stderrLogPath)) {
        if (Test-Path -LiteralPath $artifactPath) {
            Remove-Item -LiteralPath $artifactPath -Force
        }
    }
    Set-Content -LiteralPath $exportPresetsPath -Value $patchedExportPresets -NoNewline
    Set-Content -LiteralPath $buildGradlePath -Value $patchedBuildGradle -NoNewline
    Push-Location $projectRoot
    $pushedLocation = $true
    & $runner --path . --export-debug $presetName $output > $stdoutLogPath 2> $stderrLogPath
    $godotExitCode = $LASTEXITCODE
} finally {
    if ($pushedLocation) {
        Pop-Location
    }
    [System.IO.File]::WriteAllBytes($buildGradlePath, $originalBuildGradleBytes)
    [System.IO.File]::WriteAllBytes($exportPresetsPath, $originalExportPresetBytes)
    if ($null -eq $previousTimeout) {
        Remove-Item Env:\GODOT_RUN_TIMEOUT_SECONDS -ErrorAction SilentlyContinue
    } else {
        $env:GODOT_RUN_TIMEOUT_SECONDS = $previousTimeout
    }
    if ($null -eq $previousTestUserDataDir) {
        Remove-Item Env:\IDLE_ELITE_TEST_USER_DATA_DIR -ErrorAction SilentlyContinue
    } else {
        $env:IDLE_ELITE_TEST_USER_DATA_DIR = $previousTestUserDataDir
    }
}

if ($godotExitCode -ne 0) {
    throw "Godot preview export failed with exit code $godotExitCode. See $stdoutLogPath and $stderrLogPath"
}
if (-not (Test-Path -LiteralPath $output)) {
    throw "Android preview AAB was not created at $output"
}

$headless = @(Get-HeadlessGodotProcesses)
if ($headless.Count -gt 0) {
    $headless | Format-Table ProcessId, Name, CommandLine -AutoSize | Out-String | Write-Output
    throw "A headless Godot process is still running after the Android preview export."
}

$artifact = Get-Item -LiteralPath $output
Write-Output "Android preview AAB created: $($artifact.FullName)"
Write-Output "Size: $($artifact.Length) bytes"
Write-Output "Build stdout log: $stdoutLogPath"
Write-Output "Build stderr log: $stderrLogPath"
$artifact
