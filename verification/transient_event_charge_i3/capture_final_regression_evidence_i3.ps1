[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourceWorktree,
    [Parameter(Mandatory)][string]$LogPath,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')]
    [string]$SourceCommit
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ResultsRoot = Join-Path $ProjectRoot 'results\transient_event_charge_i3'
$SourceWorktree = (Resolve-Path -LiteralPath $SourceWorktree).Path
$LogPath = (Resolve-Path -LiteralPath $LogPath).Path
$SourceHead = (git -C $SourceWorktree rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $SourceHead -ne $SourceCommit) {
    throw "Source worktree HEAD does not equal $SourceCommit"
}

function Get-RelativePath {
    param([Parameter(Mandatory)][string]$Path)
    return ([IO.Path]::GetRelativePath($ProjectRoot, $Path)).Replace('\', '/')
}

function Get-Identity {
    param([Parameter(Mandatory)][string]$Path)
    $item = Get-Item -LiteralPath $Path
    return [pscustomobject][ordered]@{
        path = Get-RelativePath -Path $item.FullName
        sha256 = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        bytes = [long]$item.Length
        last_write_utc = $item.LastWriteTimeUtc.ToString('o')
    }
}

function Get-UniqueLogMetric {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Text
    )
    $matches = [regex]::Matches(
        $Text,
        "(?m)^$([regex]::Escape($Name))=(-?[0-9.eE+\-]+)\r?$"
    )
    if ($matches.Count -ne 1) {
        throw "Metric $Name appears $($matches.Count) times in final log."
    }
    return [double]::Parse(
        $matches[0].Groups[1].Value,
        [Globalization.CultureInfo]::InvariantCulture
    )
}

function Get-ProtectedDiff {
    param(
        [Parameter(Mandatory)][string]$Baseline,
        [Parameter(Mandatory)][string[]]$Paths
    )
    $arguments = @('-C', $SourceWorktree, 'diff', '--name-only', $Baseline, '--') + $Paths
    $committed = @(git @arguments | Where-Object { $_ })
    if ($LASTEXITCODE -ne 0) {
        throw "Protected diff command failed for baseline $Baseline"
    }
    $statusArguments = @('-C', $SourceWorktree, 'status', '--short', '--') + $Paths
    $worktree = @(git @statusArguments | Where-Object { $_ })
    if ($LASTEXITCODE -ne 0) {
        throw 'Protected worktree status command failed.'
    }
    return [pscustomobject][ordered]@{
        baseline_commit = $Baseline
        paths = $Paths
        committed_diff_files = $committed
        committed_diff_count = $committed.Count
        worktree_status_entries = $worktree
        worktree_status_count = $worktree.Count
        pass = ($committed.Count -eq 0 -and $worktree.Count -eq 0)
    }
}

$LogText = Get-Content -LiteralPath $LogPath -Raw
$EvidenceDirectory = Join-Path $ResultsRoot (
    'final_regression_evidence\' + $SourceCommit.Substring(0, 12))
New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
$Copies = [ordered]@{
    equivalence_summary = 'results\equivalence\equivalence_summary.json'
    joint_cosim_summary = 'results\equivalence\joint_cosim_summary.json'
    closed_loop_ab_metrics = 'results\equivalence\closed_loop_ab_metrics.json'
    closed_loop_native_metrics = 'results\equivalence\closed_loop_native_metrics.json'
    closed_loop_rtl_metrics = 'results\equivalence\closed_loop_rtl_metrics.json'
    model_audit_summary = 'results\equivalence\model_audit_summary.json'
    modelsim_equivalence_log = 'results\modelsim_equivalence.log'
    rtl_equivalence_status = 'results\rtl_equivalence_status.txt'
}
$Artifacts = [ordered]@{}
foreach ($entry in $Copies.GetEnumerator()) {
    $source = Join-Path $SourceWorktree $entry.Value
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Final regression artifact is missing: $source"
    }
    $destination = Join-Path $EvidenceDirectory ([IO.Path]::GetFileName($source))
    Copy-Item -LiteralPath $source -Destination $destination -Force
    $Artifacts[$entry.Key] = Get-Identity -Path $destination
}
$Artifacts['full_regression_log'] = Get-Identity -Path $LogPath

$Equivalence = Get-Content -LiteralPath (
    Join-Path $EvidenceDirectory 'equivalence_summary.json') -Raw | ConvertFrom-Json
$Joint = Get-Content -LiteralPath (
    Join-Path $EvidenceDirectory 'joint_cosim_summary.json') -Raw | ConvertFrom-Json
$ClosedLoop = Get-Content -LiteralPath (
    Join-Path $EvidenceDirectory 'closed_loop_ab_metrics.json') -Raw | ConvertFrom-Json
$ModelAudit = Get-Content -LiteralPath (
    Join-Path $EvidenceDirectory 'model_audit_summary.json') -Raw | ConvertFrom-Json

$Metrics = [ordered]@{
    NATIVE_RTL_TOTAL_MISMATCH = [double]$Equivalence.total_mismatches
    NATIVE_RTL_UNKNOWN_COUNT = [double]$Equivalence.unknown_count
    JOINT_COSIM_TOTAL_MISMATCH = [double]$Joint.total_mismatches
    JOINT_COSIM_UNKNOWN_COUNT = [double]$Joint.unknown_count
    AB_Q_MISMATCH = [double]$ClosedLoop.q_mismatch_count
    AB_INTERNAL_MISMATCH = [double]$ClosedLoop.internal_mismatch_count
    AB_MAX_DV_MV = [double]$ClosedLoop.vout_max_abs_delta_mV
    AB_MAX_DI_A = [double]$ClosedLoop.phase_current_max_abs_delta_A
    FINAL_MODEL_AUDIT_PARAMETER_MISMATCH = [double]$ModelAudit.critical_block_parameter_mismatch_count
    FULL_REGRESSION_PASS = Get-UniqueLogMetric -Name 'FULL_REGRESSION_PASS' -Text $LogText
    FINAL_REGRESSION_EXIT_CODE = Get-UniqueLogMetric -Name 'FINAL_REGRESSION_EXIT_CODE' -Text $LogText
}

$CrossChecks = [ordered]@{
    NATIVE_RTL_TOTAL_MISMATCH = Get-UniqueLogMetric -Name 'NATIVE_RTL_TOTAL_MISMATCH' -Text $LogText
    NATIVE_RTL_UNKNOWN_COUNT = Get-UniqueLogMetric -Name 'NATIVE_RTL_UNKNOWN_COUNT' -Text $LogText
    JOINT_COSIM_TOTAL_MISMATCH = Get-UniqueLogMetric -Name 'JOINT_COSIM_TOTAL_MISMATCH' -Text $LogText
    JOINT_COSIM_UNKNOWN_COUNT = Get-UniqueLogMetric -Name 'JOINT_COSIM_UNKNOWN_COUNT' -Text $LogText
    AB_Q_MISMATCH = Get-UniqueLogMetric -Name 'AB_Q_MISMATCH' -Text $LogText
    AB_MAX_DV_MV = Get-UniqueLogMetric -Name 'AB_MAX_DV_MV' -Text $LogText
    FINAL_MODEL_AUDIT_PARAMETER_MISMATCH = Get-UniqueLogMetric -Name 'FINAL_MODEL_AUDIT_PARAMETER_MISMATCH' -Text $LogText
}
foreach ($name in $CrossChecks.Keys) {
    if ([double]$CrossChecks[$name] -ne [double]$Metrics[$name]) {
        throw "Log/JSON cross-check failed for $name"
    }
}

$Expected = [ordered]@{
    NATIVE_RTL_TOTAL_MISMATCH = 0
    NATIVE_RTL_UNKNOWN_COUNT = 0
    JOINT_COSIM_TOTAL_MISMATCH = 0
    JOINT_COSIM_UNKNOWN_COUNT = 0
    AB_Q_MISMATCH = 0
    AB_INTERNAL_MISMATCH = 0
    AB_MAX_DV_MV = 0
    AB_MAX_DI_A = 0
    FINAL_MODEL_AUDIT_PARAMETER_MISMATCH = 0
    FULL_REGRESSION_PASS = 1
    FINAL_REGRESSION_EXIT_CODE = 0
}
$FailedMetrics = [Collections.Generic.List[string]]::new()
foreach ($name in $Expected.Keys) {
    if ([double]$Metrics[$name] -ne [double]$Expected[$name]) {
        $FailedMetrics.Add($name)
    }
}

$Protected = [ordered]@{
    release_model_and_rtl = Get-ProtectedDiff -Baseline 'b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2' -Paths @('model', 'rtl')
    theory_validation = Get-ProtectedDiff -Baseline 'b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2' -Paths @('results/theory_validation')
    ccm_frf_diagnostics_i2 = Get-ProtectedDiff -Baseline '250850a9b45374a399371c41f46d411525c039d5' -Paths @('results/ccm_frf_diagnostics_i2')
}
$ProtectedPass = $Protected.release_model_and_rtl.pass -and
    $Protected.theory_validation.pass -and
    $Protected.ccm_frf_diagnostics_i2.pass
$Pass = $FailedMetrics.Count -eq 0 -and $ProtectedPass -and
    $Equivalence.pass -and $Joint.pass -and $ClosedLoop.pass -and $ModelAudit.pass
$FirstFailure = ''
if ($FailedMetrics.Count -gt 0) {
    $FirstFailure = "Metric failed: $($FailedMetrics[0])"
}
elseif (-not $ProtectedPass) {
    $FirstFailure = 'A protected tree differs from its frozen baseline.'
}

$Payload = [ordered]@{
    schema_version = 'transient-i3-final-regression-v1'
    lifecycle_state = 'FINAL'
    generated_at_utc = [DateTime]::UtcNow.ToString('o')
    execution_status = $(if ($Pass) { 'PASS' } else { 'IMPLEMENTATION_FAIL' })
    final_full_regression_state = $(if ($Pass) { 'PASS' } else { 'IMPLEMENTATION_FAIL' })
    source_commit = $SourceCommit
    source_worktree = $SourceWorktree.Replace('\', '/')
    command = 'pwsh -NoProfile -File .\verification\run_full_regression.ps1'
    metrics = $Metrics
    expected_metrics = $Expected
    log_json_cross_checks = $CrossChecks
    protected_tree = $Protected
    protected_tree_pass = $ProtectedPass
    failed_metrics = @($FailedMetrics)
    first_failure = $FirstFailure
    artifacts = $Artifacts
    pass = $Pass
}
$OutputPath = Join-Path $ResultsRoot 'final_full_regression.json'
$TempPath = "$OutputPath.tmp"
$Json = ($Payload | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"
[IO.File]::WriteAllText($TempPath, $Json + "`n", [Text.UTF8Encoding]::new($false))
Move-Item -LiteralPath $TempPath -Destination $OutputPath -Force

"TRANSIENT_I3_FINAL_REGRESSION_SOURCE_COMMIT=$SourceCommit"
"TRANSIENT_I3_FINAL_REGRESSION_PROTECTED_TREE_PASS=$([int]$ProtectedPass)"
foreach ($name in $Metrics.Keys) {
    "TRANSIENT_I3_FINAL_$name=$($Metrics[$name])"
}
"TRANSIENT_I3_FINAL_REGRESSION_PASS=$([int]$Pass)"
if (-not $Pass) {
    exit 1
}
