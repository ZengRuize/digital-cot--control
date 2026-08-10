[CmdletBinding()]
param(
    [ValidateSet('Observation', 'Matrix', 'All')]
    [string]$Phase = 'All',
    [switch]$Smoke,
    [switch]$Force,
    [switch]$AggregateOnly,
    [ValidateRange(0, 100000)]
    [int]$MaximumPairs = 0,
    [ValidateRange(0, 100)]
    [int]$MaximumRestarts = 20,
    [ValidateRange(1, 10)]
    [int]$NoProgressLimit = 3,
    [string]$RuntimeTempRoot = '',
    [ValidateRange(1, 1000)]
    [int]$MinimumFreeSpaceGB = 20
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$verification = (Resolve-Path $PSScriptRoot).Path.Replace('\', '/')
$repoMatlab = $repo.Replace('\', '/')
$smokeText = $Smoke.IsPresent.ToString().ToLowerInvariant()
$forceText = $Force.IsPresent.ToString().ToLowerInvariant()
$aggregateText = $AggregateOnly.IsPresent.ToString().ToLowerInvariant()
$results = Join-Path $repo 'results\ton_post_trigger_i6b1'
$recoveryLog = Join-Path $results 'resumable_matrix_recovery.log'
$storageEvidencePath = Join-Path $results 'runtime_storage_relocation.json'

function Get-DriveFreeBytes {
    param([Parameter(Mandatory)][string]$Path)
    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))
    $driveName = $root.TrimEnd('\').TrimEnd(':')
    $drive = Get-PSDrive -Name $driveName -PSProvider FileSystem `
        -ErrorAction Stop
    return [int64]$drive.Free
}

if ([string]::IsNullOrWhiteSpace($RuntimeTempRoot)) {
    $candidates = @(
        'E:\Temp\zengruize\i6b1_runtime',
        'F:\DigitalCOTTemp\zengruize\i6b1_runtime',
        'D:\DigitalCOTTemp\zengruize\i6b1_runtime'
    )
    $minimumFreeBytes = [int64]$MinimumFreeSpaceGB * 1GB
    $RuntimeTempRoot = $candidates | Where-Object {
        (Test-Path -LiteralPath ([IO.Path]::GetPathRoot($_))) -and `
            (Get-DriveFreeBytes -Path $_) -ge $minimumFreeBytes
    } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($RuntimeTempRoot)) {
        throw "No runtime temp drive has at least $MinimumFreeSpaceGB GB free."
    }
}
$RuntimeTempRoot = [IO.Path]::GetFullPath($RuntimeTempRoot)
$runtimeFreeBytesBefore = Get-DriveFreeBytes -Path $RuntimeTempRoot
if ($runtimeFreeBytesBefore -lt ([int64]$MinimumFreeSpaceGB * 1GB)) {
    throw "Runtime temp drive has less than $MinimumFreeSpaceGB GB free."
}
$sdiStorageRoot = Join-Path $RuntimeTempRoot 'sdi'
New-Item -ItemType Directory -Force -Path $RuntimeTempRoot, `
    $sdiStorageRoot | Out-Null
$env:TEMP = $RuntimeTempRoot
$env:TMP = $RuntimeTempRoot
$storageEvidence = [ordered]@{
    schema_version = 'i6b1.runtime_storage.v1'
    generated_utc = [DateTime]::UtcNow.ToString('o')
    runtime_temp_root = $RuntimeTempRoot
    sdi_storage_root = $sdiStorageRoot
    free_bytes_before = $runtimeFreeBytesBefore
    minimum_free_space_gb = $MinimumFreeSpaceGB
    e_drive_free_bytes = if (Test-Path -LiteralPath 'E:\') {
        Get-DriveFreeBytes -Path 'E:\'
    } else { 0 }
    sdi_storage_mode = 'disk'
    sdi_auto_archive = $true
    sdi_archive_run_limit = 1
    sdi_clear_on_matlab_restart = $true
}
$storageEvidence | ConvertTo-Json -Depth 4 | Set-Content `
    -LiteralPath $storageEvidencePath -Encoding utf8

function Get-FormalMatrixProgress {
    $root = 'E:\DigitalCOTCache\i6b1\case_bank'
    $items = foreach ($file in Get-ChildItem -LiteralPath $root `
            -Filter 'progress.json' -File -Recurse -ErrorAction SilentlyContinue) {
        if ($file.Directory.Name -notlike 'matrix_*') {
            continue
        }
        try {
            $value = Get-Content -Raw -LiteralPath $file.FullName | `
                ConvertFrom-Json
            if ($value.schema_version -eq 'i6b1.matrix_progress.v1' -and `
                    $value.expected_pair_count_effective -eq 1960) {
                [pscustomobject]@{
                    Path = $file.FullName
                    Completed = [int]$value.completed_pair_count
                    RunKey = [string]$value.run_key
                    Pass = [bool]$value.pass
                    LastWriteTime = $file.LastWriteTimeUtc
                }
            }
        }
        catch {
            continue
        }
    }
    return $items | Sort-Object LastWriteTime -Descending | `
        Select-Object -First 1
}

function Write-RecoveryRecord {
    param(
        [int]$Attempt,
        [int]$ExitCode,
        $Before,
        $After,
        [int]$NoProgressCount
    )
    $record = [ordered]@{
        schema_version = 'i6b1.matrix_recovery_event.v1'
        generated_utc = [DateTime]::UtcNow.ToString('o')
        attempt = $Attempt
        matlab_exit_code = $ExitCode
        run_key = if ($null -ne $After) { $After.RunKey } `
            elseif ($null -ne $Before) { $Before.RunKey } else { '' }
        completed_before = if ($null -ne $Before) { $Before.Completed } `
            else { 0 }
        completed_after = if ($null -ne $After) { $After.Completed } `
            else { 0 }
        made_progress = $null -ne $After -and `
            $After.Completed -gt $(if ($null -ne $Before) {
                $Before.Completed
            } else { 0 })
        no_progress_count = $NoProgressCount
        progress_path = if ($null -ne $After) { $After.Path } `
            elseif ($null -ne $Before) { $Before.Path } else { '' }
    }
    Add-Content -LiteralPath $recoveryLog -Value `
        ($record | ConvertTo-Json -Compress) -Encoding utf8
}

$calls = [System.Collections.Generic.List[string]]::new()
if ($Phase -in @('Observation', 'All')) {
    $calls.Add("build_post_trigger_observation_scan_i6b1(Smoke=$smokeText,Force=$forceText,AggregateOnly=$aggregateText);")
}
if ($Phase -in @('Matrix', 'All')) {
    $calls.Add("run_post_trigger_ton_matrix_i6b1(Smoke=$smokeText,ForcePairs=$forceText,AggregateOnly=$aggregateText,MaximumPairs=$MaximumPairs);")
}
$sdiMatlab = $sdiStorageRoot.Replace('\', '/').Replace("'", "''")
$sdiSetup = "sdiRoot='$sdiMatlab'; " + `
    "if ~isfolder(sdiRoot), mkdir(sdiRoot); end; " + `
    "Simulink.sdi.setStorageLocation(sdiRoot); " + `
    "Simulink.sdi.setStorageMode('disk'); " + `
    "Simulink.sdi.setAutoArchiveMode(true); " + `
    "Simulink.sdi.setArchiveRunLimit(1); " + `
    "Simulink.sdi.clear; " + `
    "fprintf('I6B1_SDI_STORAGE_LOCATION=%s\\n', " + `
    "Simulink.sdi.getStorageLocation()); " + `
    "fprintf('I6B1_SDI_ARCHIVE_RUN_LIMIT=%d\\n', " + `
    "Simulink.sdi.getArchiveRunLimit()); "
$batch = "cd('$repoMatlab'); addpath('$verification'); $sdiSetup" + `
    ($calls -join ' ')
$attempt = 0
$noProgressCount = 0
while ($true) {
    $attempt++
    $before = Get-FormalMatrixProgress
    & matlab -batch $batch
    $exitCode = $LASTEXITCODE
    $after = Get-FormalMatrixProgress
    $beforeCount = if ($null -ne $before) { $before.Completed } else { 0 }
    $afterCount = if ($null -ne $after) { $after.Completed } else { 0 }
    if ($afterCount -gt $beforeCount) {
        $noProgressCount = 0
    }
    elseif ($exitCode -ne 0) {
        $noProgressCount++
    }
    Write-RecoveryRecord -Attempt $attempt -ExitCode $exitCode `
        -Before $before -After $after -NoProgressCount $noProgressCount
    if ($exitCode -eq 0) {
        break
    }
    if ($attempt -gt $MaximumRestarts) {
        throw "MATLAB restart limit exceeded after exit code $exitCode."
    }
    if ($noProgressCount -ge $NoProgressLimit) {
        throw "MATLAB made no progress for $noProgressCount attempts."
    }
}
