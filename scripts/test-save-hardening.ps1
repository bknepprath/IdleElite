$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$runner = Join-Path $projectRoot "run-godot-safe.ps1"
$previousTestUserData = $env:IDLE_ELITE_TEST_USER_DATA_DIR
$testParent = Join-Path $projectRoot ".codex-tmp"
$testName = "save-hardening-" + [guid]::NewGuid().ToString("N")
$testUserData = Join-Path $testParent $testName

Assert-True (Test-Path -LiteralPath $runner) "Missing run-godot-safe.ps1."

try {
    $env:IDLE_ELITE_TEST_USER_DATA_DIR = $testUserData
    $output = & $runner --path $projectRoot --script "res://scripts/tests/save_hardening_test.gd" 2>&1
    $output | ForEach-Object { Write-Host $_ }
    Assert-NoUnexpectedGodotErrors $output "save hardening" -RequireCleanShutdown
    $renderedOutput = $output | Out-String -Width 4096
    if ($LASTEXITCODE -ne 0) {
        throw "Save hardening test exited with code $LASTEXITCODE."
    }
    if ($renderedOutput -match "SCRIPT ERROR:") {
        throw "Save hardening test reported a Godot script error."
    }
    if ($renderedOutput -notmatch "save-hardening-test: PASS") {
        throw "Save hardening test did not report success."
    }

    $previousHeadlessSmoke = $env:IDLE_ELITE_HEADLESS_BOOT_SMOKE
    $previousHeadlessSmokeSeconds = $env:IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS
    try {
        $env:IDLE_ELITE_HEADLESS_BOOT_SMOKE = "1"
        $env:IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS = "600"
        $integrationOutput = & $runner --path $projectRoot --script "res://scripts/tests/v1_save_update_integration.gd" 2>&1
        $integrationOutput | ForEach-Object { Write-Host $_ }
        Assert-NoUnexpectedGodotErrors $integrationOutput "save migration" -RequireCleanShutdown
        $renderedIntegrationOutput = $integrationOutput | Out-String -Width 4096
        if ($LASTEXITCODE -ne 0) {
            throw "V1 save update integration test exited with code $LASTEXITCODE."
        }
        if ($renderedIntegrationOutput -match "SCRIPT ERROR:") {
            throw "V1 save update integration test reported a Godot script error."
        }
        if ($renderedIntegrationOutput -notmatch "v1-save-update-integration: PASS") {
            throw "V1 save update integration test did not report success."
        }

        Assert-NoHeadlessGodotProcesses "save migration"
        $env:IDLE_ELITE_TEST_USER_DATA_DIR = Join-Path $testUserData "barrier-test"
        $barrierOutput = & $runner --path $projectRoot --script "res://scripts/tests/barrier_compatibility.gd" --audio-driver Dummy 2>&1
        $barrierExit = $LASTEXITCODE
        $barrierOutput | ForEach-Object { Write-Host $_ }
        Assert-NoHeadlessGodotProcesses "barrier migration"
        Assert-NoUnexpectedGodotErrors $barrierOutput "barrier migration" -RequireCleanShutdown
        if ($barrierExit -ne 0 -or -not ($barrierOutput | Out-String).Contains("BARRIER_COMPAT failures=[]")) {
            throw "Barrier compatibility test failed."
        }

        $env:IDLE_ELITE_TEST_USER_DATA_DIR = Join-Path $testUserData "backup-test"
        $restoreOutput = & $runner --path $projectRoot --script "res://scripts/tests/save_backup_round_trip.gd" --audio-driver Dummy 2>&1
        $restoreExit = $LASTEXITCODE
        $restoreOutput | ForEach-Object { Write-Host $_ }
        Assert-NoHeadlessGodotProcesses "save backup round trip"
        Assert-NoUnexpectedGodotErrors $restoreOutput "save backup round trip" -RequireCleanShutdown
        if ($restoreExit -ne 0 -or -not ($restoreOutput | Out-String).Contains("BACKUP_ROUND_TRIP failures=[]")) {
            throw "Save backup round trip failed."
        }
    }
    finally {
        $env:IDLE_ELITE_HEADLESS_BOOT_SMOKE = $previousHeadlessSmoke
        $env:IDLE_ELITE_HEADLESS_BOOT_SMOKE_SECONDS = $previousHeadlessSmokeSeconds
    }
}
finally {
    $env:IDLE_ELITE_TEST_USER_DATA_DIR = $previousTestUserData
    if (Test-Path -LiteralPath $testUserData) {
        $folder = Get-Item -LiteralPath $testUserData
        if ($folder.Parent.FullName -ne $testParent -or $folder.Name -ne $testName -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Unexpected save test folder. Cleanup skipped."
        }
        Remove-Item -LiteralPath $testUserData -Recurse -Force
    }
}
