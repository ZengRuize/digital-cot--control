[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$resultsDir = Join-Path $repoRoot 'results\ton_prospective_validation_i6b4'
$driverLog = Join-Path $resultsDir 'waveform_driver_i6b4.log'
$statusPath = Join-Path $resultsDir 'waveform_driver_status_i6b4.json'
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
    $_.CommandLine -like '*run_i6b4_waveforms*' -and
    $null -ne (Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue)
}
if ($active) { throw 'An i6B-4 waveform MATLAB process is already active.' }
$batch = "cd('F:/DigitalCOTTemp/zengruize/i6b4_prospective_validation'); addpath('verification/ton_prospective_validation_i6b4'); run_i6b4_waveforms();"
Write-AtomicJson ([ordered]@{
    schema_version='i6b4.waveform_driver.v1'; execution_status='RUNNING'
    first_execution_failure='NONE'; driver_pid=$PID
    started_utc=[DateTime]::UtcNow.ToString('o')
}) $statusPath
$env:TEMP = $tempRoot
$env:TMP = $tempRoot
Push-Location $repoRoot
try {
    "I6B4_WAVEFORM_DRIVER_START_UTC=$([DateTime]::UtcNow.ToString('o'))" |
        Tee-Object -FilePath $driverLog -Append
    & $matlab -batch $batch 2>&1 | Tee-Object -FilePath $driverLog -Append
    $exitCode = $LASTEXITCODE
}
finally { Pop-Location }
$summaryPath = Join-Path $resultsDir 'prospective_waveform_summary.json'
$summary = if (Test-Path $summaryPath) {
    Get-Content -LiteralPath $summaryPath -Raw | ConvertFrom-Json
} else { $null }
$pass = $exitCode -eq 0 -and $null -ne $summary -and [bool]$summary.pass
Write-AtomicJson ([ordered]@{
    schema_version='i6b4.waveform_driver.v1'
    execution_status=$(if($pass){'PASS'}else{'IMPLEMENTATION_FAIL'})
    first_execution_failure=$(if($pass){'NONE'}else{'WAVEFORM_DRIVER_OR_GATE_FAIL'})
    driver_pid=$PID; matlab_exit_code=$exitCode
    completed_unique_pair_count=$(if($null -ne $summary){[int]$summary.unique_real_pair_count}else{0})
    pass=$pass; updated_utc=[DateTime]::UtcNow.ToString('o')
}) $statusPath
exit $exitCode
