$ErrorActionPreference = "Stop"

function Assert-True {
    param(
        [Parameter(Mandatory = $true)][bool]$Condition,
        [Parameter(Mandatory = $true)][string]$Message
    )

    if (-not $Condition) {
        throw $Message
    }
}

function Get-HeadlessGodotProcesses {
    if (@(Get-Process godot* -ErrorAction SilentlyContinue).Count -eq 0) {
        return @()
    }
    $processes = @(Get-CimInstance Win32_Process -Filter "name like 'Godot%'" -ErrorAction SilentlyContinue)
    @($processes | Where-Object { $_.CommandLine -match '(^|\s)--headless(?:\s|$)' })
}

function Assert-NoHeadlessGodotProcesses {
    param([Parameter(Mandatory = $true)][string]$Context)

    $headless = @()
    for ($attempt = 1; $attempt -le 30; $attempt++) {
        $headless = @(Get-HeadlessGodotProcesses)
        if ($headless.Count -eq 0) {
            return
        }
        Start-Sleep -Milliseconds 500
    }

    if ($headless.Count -gt 0) {
        $headless | Format-Table ProcessId, Name, CommandLine -AutoSize | Out-String | Write-Output
        throw "A headless Godot process is still running after $Context."
    }
}

function Assert-NoUnexpectedGodotErrors {
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$Output,
        [Parameter(Mandatory = $true)][string]$Context,
        [switch]$RequireCleanShutdown
    )

    if ($null -eq $Output) {
        return
    }

    foreach ($line in @($Output)) {
        $text = [string]$line
        if ($RequireCleanShutdown -and $text -match 'leaked at exit|instances were leaked|resources still in use at exit|RIDs of type .+ were leaked') {
            throw "Godot resource leak during ${Context}: $text"
        }
        if ($text -notmatch '(ERROR|SCRIPT ERROR|powershell\.exe : ERROR):') {
            continue
        }
        $knownShutdownNoise = (
            $text -match 'ERROR: \d+ RID allocations of type .+ were leaked at exit\.' -or
            $text -match 'ERROR: \d+ resources still in use at exit \(run with --verbose for details\)\.' -or
            $text -match 'ERROR: Failed to read the root certificate store\.'
        )
        if (-not $knownShutdownNoise) {
            throw "Unexpected Godot error during ${Context}: $text"
        }
    }
}
