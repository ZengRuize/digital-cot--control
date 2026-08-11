[CmdletBinding()]
param([switch]$Smoke)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$resultsDir = Join-Path $repoRoot 'results\ton_prospective_validation_i6b4'
$suffix = if ($Smoke) { '_smoke' } else { '' }
$driverLog = Join-Path $resultsDir "observation_driver_i6b4$suffix.log"
$statusPath = Join-Path $resultsDir "observation_driver_status_i6b4$suffix.json"
$tempRoot = 'F:\DigitalCOTTemp\zengruize\i6b4_runtime\temp'
$matlab = (Get-Command matlab -ErrorAction Stop).Source

function Write-AtomicJson([object]$Value, [string]$Path) {
    $temporary = "$Path.tmp_$PID"
    $Value | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $temporary -Encoding utf8
    Move-Item -LiteralPath $temporary -Destination $Path -Force
}

New-Item -ItemType Directory -Path $resultsDir -Force | Out-Null
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
$active = Get-CimInstance Win32_Process | Where-Object {
    $_.Name -match '^MATLAB\.exe$' -and
    $_.CommandLine -like '*build_prospective_observation_scan_i6b4*' -and
    $null -ne (Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue)
}
if ($active) { throw 'An i6B-4 observation MATLAB process is already active.' }
$smokeText = if ($Smoke) { 'Smoke=true' } else { '' }
$batch = "cd('F:/DigitalCOTTemp/zengruize/i6b4_prospective_validation'); addpath('verification/ton_prospective_validation_i6b4'); build_prospective_observation_scan_i6b4($smokeText);"
Write-AtomicJson ([ordered]@{
    schema_version='i6b4.observation_driver.v1'; execution_status='RUNNING'
    first_execution_failure='NONE'; driver_pid=$PID; smoke=[bool]$Smoke
    expected_trajectory_count=$(if($Smoke){1}else{84})
    started_utc=[DateTime]::UtcNow.ToString('o')
}) $statusPath
$env:TEMP = $tempRoot
$env:TMP = $tempRoot
Push-Location $repoRoot
try {
    "I6B4_OBSERVATION_DRIVER_START_UTC=$([DateTime]::UtcNow.ToString('o'))" |
        Tee-Object -FilePath $driverLog -Append
    & $matlab -batch $batch 2>&1 | Tee-Object -FilePath $driverLog -Append
    $exitCode = $LASTEXITCODE
}
finally { Pop-Location }
$summaryPath = Join-Path $resultsDir "prospective_observation_scan$suffix.json"
$summary = if (Test-Path $summaryPath) {
    Get-Content -LiteralPath $summaryPath -Raw | ConvertFrom-Json
} else { $null }
$pass = $exitCode -eq 0 -and $null -ne $summary -and [bool]$summary.pass
Write-AtomicJson ([ordered]@{
    schema_version='i6b4.observation_driver.v1'
    execution_status=$(if($pass){'PASS'}else{'IMPLEMENTATION_FAIL'})
    first_execution_failure=$(if($pass){'NONE'}else{'OBSERVATION_DRIVER_OR_GATE_FAIL'})
    driver_pid=$PID; smoke=[bool]$Smoke; matlab_exit_code=$exitCode
    completed_trajectory_count=$(if($null -ne $summary){[int]$summary.baseline_trajectory_count}else{0})
    pass=$pass; updated_utc=[DateTime]::UtcNow.ToString('o')
}) $statusPath
exit $exitCode
