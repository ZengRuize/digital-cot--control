[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$result = Join-Path $repo 'results\ton_prospective_validation_i6b4'
$regression = Join-Path $repo 'verification\run_full_regression.ps1'
$stdout = Join-Path $result 'final_full_regression_i6b4.stdout.log'
$stderr = Join-Path $result 'final_full_regression_i6b4.stderr.log'
$combined = Join-Path $result 'final_full_regression_i6b4.log'
$summaryPath = Join-Path $result 'final_full_regression_i6b4.json'
$base = 'a270a52e1ee4a66dc879df5e596b0ab4250b7a2d'
$started = [DateTime]::UtcNow

if (Test-Path -LiteralPath $summaryPath) {
    $existing = Get-Content -LiteralPath $summaryPath -Raw | ConvertFrom-Json
    if ([int]$existing.run_count_this_stage -ge 1) {
        throw 'Final full regression has already been run once for i6B-4.'
    }
}

$pwsh = (Get-Command pwsh -All -ErrorAction Stop | Select-Object -First 1).Source
Push-Location $repo
try {
    $preExistingOutside = @(
        git diff --name-only $base
        git ls-files --others --exclude-standard
    ) | Where-Object {
        $_ -and $_ -notlike 'verification/ton_prospective_validation_i6b4/*' -and
        $_ -notlike 'results/ton_prospective_validation_i6b4/*'
    } | Sort-Object -Unique
    if ($preExistingOutside.Count) {
        throw "Protected changes existed before final regression: $($preExistingOutside -join ', ')"
    }

    $stale = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessName -match '^(vsim|modelsim|questasim)$'
    })
    foreach ($process in $stale) {
        Stop-Process -Id $process.Id -Force -ErrorAction Stop
    }

    $arguments = @('-NoProfile', '-File', $regression)
    $process = Start-Process -FilePath $pwsh -ArgumentList $arguments `
        -WindowStyle Hidden -Wait -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $out = if (Test-Path $stdout) { Get-Content -LiteralPath $stdout } else { @() }
    $err = if (Test-Path $stderr) { Get-Content -LiteralPath $stderr } else { @() }
    $all = @($out) + @($err)
    [IO.File]::WriteAllLines($combined, $all, [Text.UTF8Encoding]::new($false))
    $all | ForEach-Object { Write-Output $_ }
    if ($process.ExitCode -ne 0) { throw "run_full_regression.ps1 exited $($process.ExitCode)" }
    if (-not ($all | Where-Object { $_.Trim() -eq 'FULL_REGRESSION_PASS=1' })) {
        throw 'FULL_REGRESSION_PASS=1 marker missing.'
    }

    $equivalence = Get-Content results\equivalence\equivalence_summary.json -Raw | ConvertFrom-Json
    $joint = Get-Content results\equivalence\joint_cosim_summary.json -Raw | ConvertFrom-Json
    $closed = Get-Content results\equivalence\closed_loop_ab_metrics.json -Raw | ConvertFrom-Json
    $audit = Get-Content results\equivalence\model_audit_summary.json -Raw | ConvertFrom-Json
    $timing = Get-Content results\theory_validation\q_timing_summary.json -Raw | ConvertFrom-Json
    $rtl = Get-Content results\rtl_equivalence_status.txt -Raw
    $shaCount = @(Get-Content results\equivalence\SHA256SUMS.txt |
        Where-Object { $_ -match '^[0-9A-Fa-f]{64} [ *]' }).Count
    $checks = [ordered]@{
        q_high_ticks = [int]$timing.directed.normal_q_high_ticks_rtl
        q_low_ticks = [int]$timing.directed.minimum_q_low_ticks_rtl
        rtl_status_pass = [bool]($rtl -match '^PASS cycles=12000')
        native_rtl_pass = [bool]$equivalence.pass
        native_rtl_total_mismatches = [int]$equivalence.total_mismatches
        native_rtl_unknown_count = [int]$equivalence.unknown_count
        joint_cosim_pass = [bool]$joint.pass
        joint_cosim_total_mismatches = [int]$joint.total_mismatches
        joint_cosim_unknown_count = [int]$joint.unknown_count
        closed_loop_pass = [bool]$closed.pass
        closed_loop_q_mismatch = [int]$closed.q_mismatch_count
        closed_loop_internal_mismatch = [int]$closed.internal_mismatch_count
        closed_loop_vout_max_delta_mV = [double]$closed.vout_max_abs_delta_mV
        closed_loop_phase_current_max_delta_A = [double]$closed.phase_current_max_abs_delta_A
        final_model_audit_pass = [bool]$audit.pass
        final_model_parameter_mismatch = [int]$audit.critical_block_parameter_mismatch_count
        equivalence_sha256_record_count = $shaCount
        stale_modelsim_sessions_cleaned = $stale.Count
    }
    $pass = $checks.q_high_ticks -eq 46 -and $checks.q_low_ticks -eq 21 -and
        $checks.rtl_status_pass -and $checks.native_rtl_pass -and
        $checks.native_rtl_total_mismatches -eq 0 -and
        $checks.native_rtl_unknown_count -eq 0 -and
        $checks.joint_cosim_pass -and $checks.joint_cosim_total_mismatches -eq 0 -and
        $checks.joint_cosim_unknown_count -eq 0 -and $checks.closed_loop_pass -and
        $checks.closed_loop_q_mismatch -eq 0 -and
        $checks.closed_loop_internal_mismatch -eq 0 -and
        $checks.closed_loop_vout_max_delta_mV -eq 0 -and
        $checks.closed_loop_phase_current_max_delta_A -eq 0 -and
        $checks.final_model_audit_pass -and
        $checks.final_model_parameter_mismatch -eq 0 -and $shaCount -eq 70
    if (-not $pass) { throw 'Final regression artifacts failed frozen acceptance gates.' }

    $snapshot = Join-Path $result 'final_regression_artifacts'
    New-Item -ItemType Directory -Force -Path $snapshot | Out-Null
    $map = [ordered]@{
        'equivalence_summary.json' = 'results\equivalence\equivalence_summary.json'
        'joint_cosim_summary.json' = 'results\equivalence\joint_cosim_summary.json'
        'closed_loop_ab_metrics.json' = 'results\equivalence\closed_loop_ab_metrics.json'
        'model_audit_summary.json' = 'results\equivalence\model_audit_summary.json'
        'rtl_equivalence_status.txt' = 'results\rtl_equivalence_status.txt'
        'equivalence_SHA256SUMS.txt' = 'results\equivalence\SHA256SUMS.txt'
        'modelsim_equivalence.log' = 'results\modelsim_equivalence.log'
        'closed_loop_ab.png' = 'results\equivalence\closed_loop_ab.png'
        'q_timing_summary.json' = 'results\theory_validation\q_timing_summary.json'
    }
    foreach ($entry in $map.GetEnumerator()) {
        Copy-Item -LiteralPath (Join-Path $repo $entry.Value) `
            -Destination (Join-Path $snapshot $entry.Key) -Force
    }

    $summary = [ordered]@{
        schema_version = 'i6b4.final_regression.v1'
        started_utc = $started.ToString('o')
        completed_utc = [DateTime]::UtcNow.ToString('o')
        FULL_REGRESSION_PASS = 1
        pass = $true
        checks = $checks
        source_command = 'pwsh -NoProfile -File verification/run_full_regression.ps1'
        run_count_this_stage = 1
    }
    [IO.File]::WriteAllText($summaryPath,
        (($summary | ConvertTo-Json -Depth 8) + "`n"),
        [Text.UTF8Encoding]::new($false))

    $changed = @(git diff --name-only; git diff --cached --name-only) |
        Where-Object { $_ } | Sort-Object -Unique
    $outside = @($changed | Where-Object {
        $_ -notlike 'verification/ton_prospective_validation_i6b4/*' -and
        $_ -notlike 'results/ton_prospective_validation_i6b4/*'
    })
    if ($outside.Count) {
        git restore --source $base --staged --worktree -- $outside
        if ($LASTEXITCODE) { throw 'Failed to restore regression-generated protected changes.' }
    }
    $untrackedOutside = @(git ls-files --others --exclude-standard | Where-Object {
        $_ -notlike 'verification/ton_prospective_validation_i6b4/*' -and
        $_ -notlike 'results/ton_prospective_validation_i6b4/*'
    })
    if ($untrackedOutside.Count) {
        throw "Regression left untracked protected artifacts: $($untrackedOutside -join ', ')"
    }
    $remaining = @(git diff --name-only $base -- model rtl `
        verification/ton_code_only_vivado_cosim_i6a results/ton_code_only_vivado_cosim_i6a `
        verification/ton_value_learning_i6b results/ton_value_learning_i6b `
        verification/ton_post_trigger_i6b1 results/ton_post_trigger_i6b1 `
        verification/ton_results_report_i6b2 results/ton_results_report_i6b2 `
        verification/ton_value_learning_i6b2 results/ton_value_learning_i6b2 `
        verification/ton_advantage_ranking_i6b3 results/ton_advantage_ranking_i6b3)
    if ($remaining.Count) { throw "Protected diff remains: $($remaining -join ', ')" }
    Write-Output 'I6B4_FINAL_FULL_REGRESSION=PASS'
}
finally { Pop-Location }
