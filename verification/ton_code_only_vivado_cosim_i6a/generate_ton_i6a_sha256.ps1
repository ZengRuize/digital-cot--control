param(
    [string]$ProjectRoot = "",
    [switch]$Verify
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}
$results = Join-Path $ProjectRoot "results\ton_code_only_vivado_cosim_i6a"
$verification = Join-Path $ProjectRoot "verification\ton_code_only_vivado_cosim_i6a"
$checksumPath = Join-Path $results "SHA256SUMS.txt"
$normativePath = Join-Path $results "NORMATIVE_ARTIFACTS.txt"
$nonNormativePath = Join-Path $results "NON_NORMATIVE_ARTIFACTS.txt"

$requiredResults = @(
    "TON_CODE_ONLY_VIVADO_COSIM_REPORT.md",
    "ton_code_only_vivado_summary.json",
    "vivado_toolchain_audit.json",
    "vivado_version.txt",
    "matlab_version.txt",
    "cosim_wizard_manifest.json",
    "port_manifest.json",
    "clock_timebase_audit.json",
    "xsim_unit_summary.json",
    "xsim_logic_equivalence.json",
    "disabled_closed_loop_equivalence.json",
    "initial_full_regression.json",
    "ton_static_model_summary.json",
    "ccm_ton_model.csv",
    "dcm_ton_charge.csv",
    "mode_boundary.csv",
    "ton_state_catalog.csv",
    "expanded_ton_state_action_matrix.csv",
    "expanded_ton_state_action_matrix.mat",
    "ton_transient_matrix_summary.json",
    "ton_snapshot_replay_audit.json",
    "ton_robust_safe_mask.csv",
    "ton_domain_partition.csv",
    "ton_safety_residual_ucb.csv",
    "ton_safety_closure.json",
    "ton_policy_baseline_results.csv",
    "ton_policy_baseline_metrics.csv",
    "ton_policy_baselines.json",
    "ton_decision_pairs.csv",
    "ton_state_summary.csv",
    "ton_safety_dataset.csv",
    "ton_feature_manifest.json",
    "ton_split_manifest.json",
    "ton_dataset_readiness.json",
    "final_full_regression.json",
    "hdl_compile.log",
    "hdl_elaborate.log",
    "xsim_unit.log",
    "xsim_equivalence.log",
    "xsim_cosim.log"
)

$requiredVerification = @(
    "README_CN.md",
    "ton_code_i6a_config.m",
    "audit_protected_tree_i6a.m",
    "audit_vivado_toolchain_i6a.m",
    "validate_ton_cmd_unit_xsim_i6a.m",
    "validate_disabled_logic_equivalence_xsim_i6a.m",
    "validate_disabled_closed_loop_equivalence_i6a.m",
    "validate_ton_static_models_i6a.m",
    "validate_ton_transient_matrix_i6a.m",
    "validate_ton_safety_closure_i6a.m",
    "validate_ton_policy_baselines_i6a.m",
    "build_ton_ai_dataset_i6a.m",
    "run_ton_code_only_vivado_i6a.m",
    "run_full_regression_i6a.ps1",
    "verify_ton_i6a_commit_artifacts.ps1",
    "generated\vivado_cosim_block.slx",
    "generated\vivado_combined_cosim_block.slx",
    "generated\vivado_fixed_reference_cosim_block.slx",
    "generated\four_phase_dcot_ton_cmd_vivado_cosim_i6a.slx",
    "generated\four_phase_dcot_fixed_ref_vivado_cosim_i6a.slx",
    "rtl\dcot_ton_gen_cmd.v",
    "rtl\dcot_4phase_ton_cmd_top.v",
    "rtl\dcot_4phase_ton_cmd_cosim_wrapper.v",
    "rtl\dcot_4phase_adc_ton_cmd_cosim_wrapper.v",
    "rtl\dcot_4phase_adc_fixed_ref_cosim_wrapper.v",
    "rtl\tb_ton_cmd_equivalence.sv",
    "rtl\tb_disabled_logic_equivalence.sv",
    "vivado\compile_order.txt",
    "vivado\wizard_generation_manifest.json"
)

$files = New-Object System.Collections.Generic.List[string]
foreach ($relative in $requiredResults) {
    $path = Join-Path $results $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing required i6A result: $relative"
    }
    $files.Add($path)
}
# Every root-level i6A result is publishable evidence.  Classification and
# checksum manifests are added after their own contents are generated.
foreach ($file in Get-ChildItem -LiteralPath $results -File) {
    if ($file.FullName -notin @(
            $checksumPath, $normativePath, $nonNormativePath)) {
        $files.Add($file.FullName)
    }
}
# The 300 us settling pilots justify the frozen absolute event-time plan and
# are small, publishable scientific evidence rather than replay cache data.
$settlePilotDirectory = Join-Path $results "settle_pilots"
if (-not (Test-Path -LiteralPath $settlePilotDirectory -PathType Container)) {
    throw "Missing required i6A settling-pilot evidence directory."
}
foreach ($file in Get-ChildItem -LiteralPath $settlePilotDirectory -File) {
    $files.Add($file.FullName)
}
foreach ($relative in $requiredVerification) {
    $path = Join-Path $verification $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing required i6A verification artifact: $relative"
    }
    $files.Add($path)
}

# Include every publishable verification source/model/Wizard artifact, while
# keeping generated Vivado projects and simulator work products local.
$excludedVerificationPrefixes = @(
    "generated/wizard_work/",
    "generated/combined_wizard_work/",
    "generated/fixed_ref_wiz/",
    "generated/fixed_reference_wizard_work/"
)
foreach ($file in Get-ChildItem -LiteralPath $verification -Recurse -File) {
    $relative = ([IO.Path]::GetRelativePath(
        $verification, $file.FullName)).Replace('\', '/')
    $excludedGeneratedFiles = @(
        "generated/xelab.log",
        "generated/xelab.pb",
        "generated/xvlog.log",
        "generated/xvlog.pb"
    )
    $excluded = $file.Extension -eq ".autosave" -or
        $relative -in $excludedGeneratedFiles
    foreach ($prefix in $excludedVerificationPrefixes) {
        $excluded = $excluded -or $relative.StartsWith(
            $prefix, [StringComparison]::OrdinalIgnoreCase)
    }
    if (-not $excluded) {
        $files.Add($file.FullName)
    }
}

# The exact initial/final regression logs are normative command-level
# evidence. Their timestamped paths are resolved from the JSON records.
foreach ($stage in @("initial", "final")) {
    $recordPath = Join-Path $results "${stage}_full_regression.json"
    if (-not (Test-Path -LiteralPath $recordPath -PathType Leaf)) {
        throw "Missing ${stage} full-regression JSON"
    }
    $record = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
    $logPath = Join-Path $ProjectRoot $record.log_path
    if (-not (Test-Path -LiteralPath $logPath -PathType Leaf)) {
        throw "Missing ${stage} full-regression log: $($record.log_path)"
    }
    $actualLogHash = (Get-FileHash -Algorithm SHA256 `
        -LiteralPath $logPath).Hash.ToLowerInvariant()
    if ($actualLogHash -ne $record.log_sha256.ToLowerInvariant()) {
        throw "${stage} full-regression log hash mismatch"
    }
    $files.Add($logPath)
}

$files = $files | Sort-Object -Unique
if (-not $Verify) {
    $relativeFiles = @($files | ForEach-Object {
        ([IO.Path]::GetRelativePath(
            $ProjectRoot, $_)).Replace('\', '/')
    })
    $classificationFiles = @(
        ([IO.Path]::GetRelativePath(
            $ProjectRoot, $normativePath)).Replace('\', '/'),
        ([IO.Path]::GetRelativePath(
            $ProjectRoot, $nonNormativePath)).Replace('\', '/'),
        ([IO.Path]::GetRelativePath(
            $ProjectRoot, $checksumPath)).Replace('\', '/')
    )
    $normativeLines = @(
        "# i6A normative artifact allowlist",
        "# SHA256SUMS.txt is normative but cannot hash itself.",
        ""
    ) + @($relativeFiles + $classificationFiles |
        Sort-Object -Unique)
    [IO.File]::WriteAllLines(
        $normativePath,
        $normativeLines,
        [Text.UTF8Encoding]::new($false)
    )
    $nonNormativeLines = @(
        "# i6A non-normative or local-only artifacts",
        "",
        "results/ton_code_only_vivado_cosim_i6a/case_bank/** | local content-addressed replay cache; never commit",
        "results/ton_code_only_vivado_cosim_i6a/vivado_work/** | local Vivado work products; never commit",
        "verification/ton_code_only_vivado_cosim_i6a/generated/wizard_work/** | local Wizard project; never commit",
        "verification/ton_code_only_vivado_cosim_i6a/generated/combined_wizard_work/** | local Wizard project; never commit",
        "verification/ton_code_only_vivado_cosim_i6a/generated/fixed_ref_wiz/** | local Wizard project; never commit",
        "verification/ton_code_only_vivado_cosim_i6a/generated/fixed_reference_wizard_work/** | local Wizard project; never commit",
        "verification/ton_code_only_vivado_cosim_i6a/generated/xelab.* | local Vivado elaboration work product; never commit",
        "verification/ton_code_only_vivado_cosim_i6a/generated/xvlog.* | local Vivado compile work product; never commit",
        "results/ton_code_only_vivado_cosim_i6a/logs/*first_failure* | preserved failure evidence; committed when applicable but excluded from normative SHA",
        "results/ton_code_only_vivado_cosim_i6a/logs/static_* | diagnostic launch logs; committed selectively and excluded from normative SHA",
        "*.autosave, slprj/**, *.slxc, *.wlf | local generated products; never commit"
    )
    [IO.File]::WriteAllLines(
        $nonNormativePath,
        $nonNormativeLines,
        [Text.UTF8Encoding]::new($false)
    )
}
foreach ($classificationPath in @($normativePath, $nonNormativePath)) {
    if (-not (Test-Path -LiteralPath $classificationPath -PathType Leaf)) {
        throw "Missing artifact classification manifest: $classificationPath"
    }
    $files += $classificationPath
}
$files = $files | Sort-Object -Unique
if ($Verify) {
    if (-not (Test-Path -LiteralPath $checksumPath -PathType Leaf)) {
        throw "Missing checksum manifest: $checksumPath"
    }
    $expected = @{}
    foreach ($line in Get-Content -LiteralPath $checksumPath) {
        if ($line -match '^([0-9a-fA-F]{64})  (.+)$') {
            $expected[$Matches[2]] = $Matches[1].ToLowerInvariant()
        }
    }
    foreach ($file in $files) {
        $relative = ([IO.Path]::GetRelativePath(
            $ProjectRoot, $file)).Replace('\', '/')
        if (-not $expected.ContainsKey($relative)) {
            throw "Checksum entry missing: $relative"
        }
        $actual = ((Get-FileHash -Algorithm SHA256 `
            -LiteralPath $file).Hash).ToLowerInvariant()
        if ($actual -ne $expected[$relative]) {
            throw "Checksum mismatch: $relative"
        }
    }
    $listed = @(Get-Content -LiteralPath $normativePath |
        Where-Object { $_ -and -not $_.StartsWith("#") })
    $expectedListed = @($files | ForEach-Object {
        ([IO.Path]::GetRelativePath(
            $ProjectRoot, $_)).Replace('\', '/')
    }) + ([IO.Path]::GetRelativePath(
        $ProjectRoot, $checksumPath)).Replace('\', '/')
    $listed = @($listed | Sort-Object -Unique)
    $expectedListed = @($expectedListed | Sort-Object -Unique)
    if (Compare-Object $listed $expectedListed) {
        throw "NORMATIVE_ARTIFACTS.txt does not match the checksum allowlist"
    }
    Write-Output "I6A_SHA256_VERIFY=PASS"
    Write-Output "I6A_SHA256_FILE_COUNT=$($files.Count)"
    exit 0
}

$lines = foreach ($file in $files) {
    $relative = ([IO.Path]::GetRelativePath(
        $ProjectRoot, $file)).Replace('\', '/')
    $hash = ((Get-FileHash -Algorithm SHA256 `
        -LiteralPath $file).Hash).ToLowerInvariant()
    "$hash  $relative"
}
[IO.File]::WriteAllLines(
    $checksumPath,
    $lines,
    [Text.UTF8Encoding]::new($false)
)
Write-Output "I6A_SHA256_GENERATE=PASS"
Write-Output "I6A_SHA256_FILE_COUNT=$($files.Count)"
