[CmdletBinding()]
param(
    [string]$RegressionWorktree = `
        'F:\DigitalCOTTemp\zengruize\i6b1_regression_worktree',
    [string]$TempRoot = `
        'F:\DigitalCOTTemp\zengruize\i6b1_regression_temp'
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$results = Join-Path $repo 'results\ton_post_trigger_i6b1'
$baseCommit = 'e6be5b9e102c27ca272b47d4a886c1c4da7032da'
$logPath = Join-Path $results 'final_full_regression_i6b1.log'
$jsonPath = Join-Path $results 'final_full_regression_i6b1.json'
$RegressionWorktree = [IO.Path]::GetFullPath($RegressionWorktree)
$TempRoot = [IO.Path]::GetFullPath($TempRoot)

New-Item -ItemType Directory -Force -Path $TempRoot | Out-Null
$env:TEMP = $TempRoot
$env:TMP = $TempRoot

$registered = & git -C $repo worktree list --porcelain
$registeredPath = $registered | Where-Object {
    $_ -like 'worktree *'
} | ForEach-Object { $_.Substring(9) } | Where-Object {
    [IO.Path]::GetFullPath($_) -eq $RegressionWorktree
}
if (-not $registeredPath) {
    if (Test-Path -LiteralPath $RegressionWorktree) {
        throw "Unregistered regression worktree path already exists: $RegressionWorktree"
    }
    & git -C $repo worktree add --detach $RegressionWorktree $baseCommit
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not create the detached regression worktree.'
    }
}

$worktreeHead = (& git -C $RegressionWorktree rev-parse HEAD).Trim()
$worktreeStatusBefore = @(& git -C $RegressionWorktree status --short)
if ($worktreeHead -ne $baseCommit -or $worktreeStatusBefore.Count -ne 0) {
    throw 'Regression worktree is not the clean frozen i6B-0 baseline.'
}
$protectedBefore = @(& git -C $RegressionWorktree diff --name-only `
    $baseCommit -- model rtl)

$started = [DateTime]::UtcNow
$runner = Join-Path $RegressionWorktree `
    'verification\run_full_regression.ps1'
$output = @(& pwsh -NoProfile -File $runner 2>&1)
$exitCode = $LASTEXITCODE
$output | Set-Content -LiteralPath $logPath -Encoding utf8
$protectedAfter = @(& git -C $RegressionWorktree diff --name-only `
    $baseCommit -- model rtl)
$fullPass = $exitCode -eq 0 -and `
    ($output -match '^FULL_REGRESSION_PASS=1$').Count -gt 0
$protectedPass = $protectedBefore.Count -eq 0 -and `
    $protectedAfter.Count -eq 0
$pass = $fullPass -and $protectedPass

$result = [ordered]@{
    schema_version = 'i6b1.final_full_regression.v1'
    execution_status = if ($pass) { 'PASS' } else { 'IMPLEMENTATION_FAIL' }
    first_execution_failure = if (-not $fullPass) {
        'FULL_REGRESSION_FAIL'
    } elseif (-not $protectedPass) {
        'FULL_REGRESSION_PROTECTED_DIFF'
    } else { 'NONE' }
    source_commit = $baseCommit
    regression_worktree = $RegressionWorktree
    worktree_head = $worktreeHead
    command = "pwsh -NoProfile -File $runner"
    exit_code = $exitCode
    FULL_REGRESSION_PASS = if ($fullPass) { 1 } else { 0 }
    protected_model_rtl_diff_count_before = $protectedBefore.Count
    protected_model_rtl_diff_count_after = $protectedAfter.Count
    output_log = $logPath
    output_tail = ($output | Select-Object -Last 80) -join "`n"
    runtime_s = ([DateTime]::UtcNow - $started).TotalSeconds
    generated_utc = [DateTime]::UtcNow.ToString('o')
    pass = $pass
}
$result | ConvertTo-Json -Depth 6 | Set-Content `
    -LiteralPath $jsonPath -Encoding utf8

Write-Output "I6B1_FINAL_REGRESSION_SOURCE_COMMIT=$baseCommit"
Write-Output "I6B1_FINAL_REGRESSION_MODEL_RTL_DIFF_COUNT=$($protectedAfter.Count)"
Write-Output "FULL_REGRESSION_PASS=$($result.FULL_REGRESSION_PASS)"
if (-not $pass) {
    throw "i6B-1 final regression failed; see $logPath"
}
