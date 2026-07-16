[CmdletBinding()]
param(
    [switch]$LibraryOnly,
    [switch]$SelfTestStopExitCode,
    [string]$SelfTestLogPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Utf8NoBom = [Text.UTF8Encoding]::new($false)

function Add-A0LogLine {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Line
    )

    [IO.File]::AppendAllText($Path, $Line + [Environment]::NewLine, $Utf8NoBom)
}

function Stop-A0Run {
    param(
        [Parameter(Mandatory)][string]$LogPath,
        [Parameter(Mandatory)][string]$Reason,
        [int]$ExitCode = 1
    )

    $singleLineReason = $Reason -replace '[\r\n]+', ' '
    Add-A0LogLine -Path $LogPath -Line "A0_WRAPPER_FAILURE=$singleLineReason"
    Add-A0LogLine -Path $LogPath -Line 'A0_WRAPPER_PASS=0'
    [Console]::Error.WriteLine($singleLineReason)
    exit $ExitCode
}

function Get-A0FileSha256 {
    param([Parameter(Mandatory)][string]$Path)

    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-A0StringSha256 {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $algorithm = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $Utf8NoBom.GetBytes($Text)
        return ([Convert]::ToHexString($algorithm.ComputeHash($bytes))).ToLowerInvariant()
    }
    finally {
        $algorithm.Dispose()
    }
}

function Get-A0UniqueMarker {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$Name
    )

    $values = @(Get-A0MarkerValues -Text $Text -Name $Name)
    if ($values.Count -ne 1) {
        throw "Marker $Name occurs $($values.Count) times; expected exactly once."
    }
    return $values[0]
}

function Get-A0MarkerValues {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$Name
    )

    $escapedName = [regex]::Escape($Name)
    $matches = [regex]::Matches(
        $Text,
        "(?m)^(?:#\s*)?$escapedName=([^\r\n]+)\s*$")
    return @($matches | ForEach-Object { $_.Groups[1].Value.Trim() })
}

function ConvertTo-A0FiniteDouble {
    param(
        [Parameter(Mandatory)][object]$Value,
        [Parameter(Mandatory)][string]$FieldName
    )

    try {
        $number = [Convert]::ToDouble(
            $Value,
            [Globalization.CultureInfo]::InvariantCulture)
    }
    catch {
        throw "A/B JSON field $FieldName is not numeric."
    }
    if ([double]::IsNaN($number) -or [double]::IsInfinity($number)) {
        throw "A/B JSON field $FieldName is not finite."
    }
    return $number
}

function Enter-A0ExclusiveLock {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$RunId
    )

    $parent = Split-Path -Parent $Path
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $stream = [IO.File]::Open(
        $Path,
        [IO.FileMode]::OpenOrCreate,
        [IO.FileAccess]::ReadWrite,
        [IO.FileShare]::None)
    try {
        $stream.SetLength(0)
        $bytes = $Utf8NoBom.GetBytes($RunId + [Environment]::NewLine)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
        return $stream
    }
    catch {
        $stream.Dispose()
        throw
    }
}

function Get-A0RtlManifest {
    param([Parameter(Mandatory)][string]$ProjectRoot)

    $paths = @(& git -C $ProjectRoot ls-files -- rtl)
    if ($LASTEXITCODE -ne 0) {
        throw 'git ls-files failed while constructing the RTL manifest.'
    }
    [Array]::Sort($paths, [StringComparer]::OrdinalIgnoreCase)
    $lines = foreach ($relativePath in $paths) {
        $absolutePath = Join-Path $ProjectRoot $relativePath
        if (-not (Test-Path -LiteralPath $absolutePath -PathType Leaf)) {
            throw "Tracked RTL manifest file is missing: $relativePath"
        }
        "$(Get-A0FileSha256 -Path $absolutePath)  $($relativePath -replace '\\','/')"
    }
    $text = if ($lines.Count -eq 0) {
        ''
    }
    else {
        [string]::Join("`n", $lines) + "`n"
    }
    return [pscustomobject]@{
        Count = $paths.Count
        Sha256 = Get-A0StringSha256 -Text $text
    }
}

if ($LibraryOnly) {
    return
}

if ($SelfTestStopExitCode) {
    if ([string]::IsNullOrWhiteSpace($SelfTestLogPath)) {
        [Console]::Error.WriteLine('SelfTestLogPath is required.')
        exit 2
    }
    [IO.File]::WriteAllText($SelfTestLogPath, '', $Utf8NoBom)
    Stop-A0Run -LogPath $SelfTestLogPath -Reason 'intentional exit-code self-test' -ExitCode 37
}

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$runStart = [DateTimeOffset]::UtcNow
$runIdTimestamp = $runStart.UtcDateTime.ToString(
    "yyyyMMdd'T'HHmmssfffffff'Z'",
    [Globalization.CultureInfo]::InvariantCulture)
$runId = "${runIdTimestamp}_$([Guid]::NewGuid().ToString('N'))"
$fileName = "a0_full_regression_${runId}.log"
$targetLogsDirectory = Join-Path $projectRoot 'results\transient_event_charge_i3\logs'
$logPath = Join-Path $targetLogsDirectory $fileName

try {
    New-Item -ItemType Directory -Path $targetLogsDirectory -Force | Out-Null
    [IO.File]::WriteAllText(
        $logPath,
        "A0_RUN_ID=$runId$([Environment]::NewLine)",
        $Utf8NoBom)
}
catch {
    $fallbackDirectory = Join-Path ([IO.Path]::GetTempPath()) 'transient_event_charge_i3\logs'
    New-Item -ItemType Directory -Path $fallbackDirectory -Force | Out-Null
    $logPath = Join-Path $fallbackDirectory $fileName
    [IO.File]::WriteAllText(
        $logPath,
        "A0_RUN_ID=$runId$([Environment]::NewLine)",
        $Utf8NoBom)
    Add-A0LogLine -Path $logPath -Line 'A0_LOG_FALLBACK=1'
    Stop-A0Run -LogPath $logPath -Reason "Cannot create target A0 log directory: $targetLogsDirectory" -ExitCode 74
}

Add-A0LogLine -Path $logPath -Line 'A0_LOG_FALLBACK=0'
Add-A0LogLine -Path $logPath -Line "A0_REGRESSION_RUN_START_UTC=$($runStart.ToString('o'))"
Add-A0LogLine -Path $logPath -Line "A0_REGRESSION_RUN_START_UTC_EPOCH_MS=$($runStart.ToUnixTimeMilliseconds())"
Add-A0LogLine -Path $logPath -Line "A0_REGRESSION_RUN_START_UTC_TICKS=$($runStart.UtcDateTime.Ticks)"

$regressionScript = Join-Path $projectRoot 'verification\run_full_regression.ps1'
$compileDo = Join-Path $projectRoot 'verification\cosim_modelsim\hdlverifier_compile_design.do'
$auditScript = Join-Path $PSScriptRoot 'audit_protected_tree_i3.m'
$configScript = Join-Path $PSScriptRoot 'transient_i3_config.m'
$jsonWriter = Join-Path $PSScriptRoot 'transient_i3_write_json.m'
$wrapperScript = $PSCommandPath
$abJsonPath = Join-Path $projectRoot 'results\equivalence\closed_loop_ab_metrics.json'
$lockPath = Join-Path $projectRoot 'results\transient_event_charge_i3\cache\a0_full_regression.lock'
$requiredFiles = @(
    $regressionScript,
    $compileDo,
    $auditScript,
    $configScript,
    $jsonWriter,
    $wrapperScript
)

foreach ($requiredFile in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $requiredFile -PathType Leaf)) {
        Stop-A0Run -LogPath $logPath -Reason "Missing A0 dependency: $requiredFile"
    }
}

try {
    $gitHead = (& git -C $projectRoot rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'git rev-parse HEAD failed.' }
    $gitBranch = (& git -C $projectRoot branch --show-current).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'git branch --show-current failed.' }
    $statusLines = @(& git -C $projectRoot status --porcelain=v1 --untracked-files=all)
    if ($LASTEXITCODE -ne 0) { throw 'git status --porcelain failed.' }
    $statusText = if ($statusLines.Count -eq 0) { '' } else {
        [string]::Join("`n", $statusLines) + "`n"
    }
    $rtlManifest = Get-A0RtlManifest -ProjectRoot $projectRoot
    if ($rtlManifest.Count -ne 11) {
        throw "RTL manifest contains $($rtlManifest.Count) files; expected 11."
    }
}
catch {
    Stop-A0Run -LogPath $logPath -Reason $_.Exception.Message
}

Add-A0LogLine -Path $logPath -Line "A0_GIT_HEAD=$gitHead"
Add-A0LogLine -Path $logPath -Line "A0_GIT_BRANCH=$gitBranch"
Add-A0LogLine -Path $logPath -Line "A0_GIT_STATUS_PORCELAIN_SHA256=$(Get-A0StringSha256 -Text $statusText)"
Add-A0LogLine -Path $logPath -Line "A0_GIT_STATUS_PORCELAIN_ENTRY_COUNT=$($statusLines.Count)"
Add-A0LogLine -Path $logPath -Line "A0_WRAPPER_SHA256=$(Get-A0FileSha256 -Path $wrapperScript)"
Add-A0LogLine -Path $logPath -Line "A0_FULL_REGRESSION_SCRIPT_SHA256=$(Get-A0FileSha256 -Path $regressionScript)"
Add-A0LogLine -Path $logPath -Line "A0_HDL_COMPILE_DO_SHA256=$(Get-A0FileSha256 -Path $compileDo)"
Add-A0LogLine -Path $logPath -Line "A0_AUDIT_SCRIPT_SHA256=$(Get-A0FileSha256 -Path $auditScript)"
Add-A0LogLine -Path $logPath -Line "A0_CONFIG_SCRIPT_SHA256=$(Get-A0FileSha256 -Path $configScript)"
Add-A0LogLine -Path $logPath -Line "A0_JSON_WRITER_SCRIPT_SHA256=$(Get-A0FileSha256 -Path $jsonWriter)"
Add-A0LogLine -Path $logPath -Line "A0_RTL_MANIFEST_FILE_COUNT=$($rtlManifest.Count)"
Add-A0LogLine -Path $logPath -Line "A0_RTL_MANIFEST_SHA256=$($rtlManifest.Sha256)"

try {
    $lockStream = Enter-A0ExclusiveLock -Path $lockPath -RunId $runId
}
catch {
    Stop-A0Run -LogPath $logPath -Reason "A0 exclusive lock is held by another run: $lockPath" -ExitCode 73
}

try {
    try {
        $pwshPath = (Get-Command pwsh -ErrorAction Stop).Source
        & $pwshPath -NoProfile -File $regressionScript *>&1 |
            Tee-Object -FilePath $logPath -Append
        $regressionExitCode = $LASTEXITCODE
        Add-A0LogLine -Path $logPath -Line "A0_FULL_REGRESSION_EXIT_CODE=$regressionExitCode"
        if ($regressionExitCode -ne 0) {
            Stop-A0Run -LogPath $logPath -Reason "run_full_regression.ps1 exited $regressionExitCode." -ExitCode $regressionExitCode
        }

        $regressionLogText = Get-Content -LiteralPath $logPath -Raw
        $fullRegressionPass = Get-A0UniqueMarker -Text $regressionLogText -Name 'FULL_REGRESSION_PASS'
        if ($fullRegressionPass -ne '1') {
            throw "FULL_REGRESSION_PASS=$fullRegressionPass; expected 1."
        }
        $compiledRtlRoots = @(Get-A0MarkerValues -Text $regressionLogText -Name 'HDLVERIFIER_COMPILED_RTL_ROOT')
        $expectedRtlRoot = (Resolve-Path (Join-Path $projectRoot 'rtl')).Path -replace '\\','/'
        if ($compiledRtlRoots.Count -ne 2) {
            throw "HDL compile-root marker occurs $($compiledRtlRoots.Count) times; expected 2."
        }
        $wrongCompiledRoots = @($compiledRtlRoots | Where-Object {
            ($_ -replace '\\','/') -ne $expectedRtlRoot
        })
        if ($wrongCompiledRoots.Count -ne 0) {
            throw "An HDL compiled RTL root is not current worktree rtl: $($wrongCompiledRoots -join ', ')."
        }
        Add-A0LogLine -Path $logPath -Line 'A0_HDL_COMPILE_ROOT_MARKER_COUNT=2'
        Add-A0LogLine -Path $logPath -Line "A0_COMPILED_RTL_ROOT=$expectedRtlRoot"

        if (-not (Test-Path -LiteralPath $abJsonPath -PathType Leaf)) {
            throw 'A/B metrics JSON was not produced.'
        }
        $abJsonItem = Get-Item -LiteralPath $abJsonPath
        $abLastWrite = [DateTimeOffset]::new($abJsonItem.LastWriteTimeUtc)
        $abLastWriteEpochMs = $abLastWrite.ToUnixTimeMilliseconds()
        if ($abLastWriteEpochMs -lt $runStart.ToUnixTimeMilliseconds()) {
            Add-A0LogLine -Path $logPath -Line 'A0_AB_METRICS_JSON_FRESH=0'
            throw 'A/B metrics JSON predates this regression run.'
        }
        $abJson = Get-Content -LiteralPath $abJsonPath -Raw | ConvertFrom-Json
        $internalProperty = $abJson.PSObject.Properties['internal_mismatch_count']
        $currentProperty = $abJson.PSObject.Properties['phase_current_max_abs_delta_A']
        $passProperty = $abJson.PSObject.Properties['pass']
        if ($null -eq $internalProperty -or $null -eq $currentProperty) {
            throw 'A/B metrics JSON is missing a required numeric field.'
        }
        if ($null -eq $passProperty -or $passProperty.Value -ne $true) {
            throw 'A/B metrics JSON pass field is missing or false.'
        }
        $internalMismatch = ConvertTo-A0FiniteDouble -Value $internalProperty.Value -FieldName 'internal_mismatch_count'
        $maxDiA = ConvertTo-A0FiniteDouble -Value $currentProperty.Value -FieldName 'phase_current_max_abs_delta_A'
        $invariant = [Globalization.CultureInfo]::InvariantCulture
        $relativeAbPath = 'results/equivalence/closed_loop_ab_metrics.json'
        Add-A0LogLine -Path $logPath -Line "A0_AB_METRICS_JSON_PATH=$relativeAbPath"
        Add-A0LogLine -Path $logPath -Line "A0_AB_METRICS_JSON_SHA256=$(Get-A0FileSha256 -Path $abJsonPath)"
        Add-A0LogLine -Path $logPath -Line "A0_AB_METRICS_JSON_LAST_WRITE_UTC=$($abLastWrite.ToString('o'))"
        Add-A0LogLine -Path $logPath -Line "A0_AB_METRICS_JSON_LAST_WRITE_UTC_EPOCH_MS=$abLastWriteEpochMs"
        Add-A0LogLine -Path $logPath -Line "AB_INTERNAL_MISMATCH=$($internalMismatch.ToString('R', $invariant))"
        Add-A0LogLine -Path $logPath -Line "AB_MAX_DI_A=$($maxDiA.ToString('R', $invariant))"
        Add-A0LogLine -Path $logPath -Line 'A0_AB_METRICS_JSON_FRESH=1'
        Add-A0LogLine -Path $logPath -Line 'A0_AB_METRICS_JSON_BOUND=1'
        if ($internalMismatch -ne 0.0 -or $maxDiA -ne 0.0) {
            throw 'A/B internal mismatch or phase-current delta is nonzero.'
        }

        $runEnd = [DateTimeOffset]::UtcNow
        if ($abLastWriteEpochMs -gt ($runEnd.ToUnixTimeMilliseconds() + 1000)) {
            throw 'A/B metrics JSON mtime is later than the wrapper run end.'
        }
        Add-A0LogLine -Path $logPath -Line "A0_REGRESSION_RUN_END_UTC=$($runEnd.ToString('o'))"
        Add-A0LogLine -Path $logPath -Line "A0_REGRESSION_RUN_END_UTC_EPOCH_MS=$($runEnd.ToUnixTimeMilliseconds())"
        Add-A0LogLine -Path $logPath -Line "A0_REGRESSION_RUN_END_UTC_TICKS=$($runEnd.UtcDateTime.Ticks)"
        Add-A0LogLine -Path $logPath -Line 'A0_WRAPPER_PASS=1'
        Add-A0LogLine -Path $logPath -Line 'A0_RUN_COMPLETE=1'
    }
    catch {
        Stop-A0Run -LogPath $logPath -Reason $_.Exception.Message
    }
}
finally {
    $lockStream.Dispose()
}

Write-Output "A0_FULL_REGRESSION_LOG=$logPath"
Write-Output 'A0_FULL_REGRESSION_WRAPPER_PASS=1'
