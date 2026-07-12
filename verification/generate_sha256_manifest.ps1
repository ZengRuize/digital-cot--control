[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Output = Join-Path $ProjectRoot 'results\equivalence\SHA256SUMS.txt'
# Cover every v1.0.1 repository file except SHA256SUMS.txt itself, which
# cannot contain a stable hash of its own contents.
$RelativePaths = @(
    '.gitattributes'
    '.gitignore'
    'VERSION'
    'CHANGELOG.md'
    'PROJECT_MANIFEST.json'
    'docs\RESEARCH_HANDOFF_CN.md'
    'README.md'
    'README_CN.md'
    'rtl\README_CN.md'
    'verification\VERIFICATION_REPORT_CN.md'
    'model\four_phase_dcot.slx'
    'model\four_phase_dcot_logic_native.slx'
    'model\four_phase_dcot_logic_equiv.slx'
    'model\four_phase_dcot_native_bittrue.slx'
    'model\four_phase_dcot_rtl_cosim.slx'
    'model\init_four_phase_dcot.m'
    'model\verify_four_phase_dcot.m'
    'model\build_dcot_logic_equiv_model.m'
    'model\build_dcot_logic_joint_cosim_model.m'
    'model\build_four_phase_dcot_native_bittrue.m'
    'model\build_four_phase_dcot_rtl_cosim.m'
    'rtl\dcot_state_5cycle.v'
    'rtl\dcot_average_current_4phase.v'
    'rtl\dcot_control_4phase.v'
    'rtl\dcot_pulse_gen.v'
    'rtl\dcot_ton_gen.v'
    'rtl\dcot_pwm_latch.v'
    'rtl\dcot_4phase_top.v'
    'rtl\dcot_4phase_cosim_wrapper.v'
    'rtl\tb_dcot_4phase_top.v'
    'rtl\tb_dcot_equivalence.sv'
    'sim\modelsim\.gitignore'
    'sim\modelsim\compile_equivalence.do'
    'sim\modelsim\run_equivalence.do'
    'sim\modelsim\run_equivalence.ps1'
    'verification\generate_modelsim_cosim.m'
    'verification\launch_modelsim_cosim_batch.m'
    'verification\compare_native_to_rtl_trace.m'
    'verification\run_joint_cosim_equivalence.m'
    'verification\run_closed_loop_ab.m'
    'verification\audit_final_models.m'
    'verification\run_full_regression.ps1'
    'verification\generate_sha256_manifest.ps1'
    'verification\cosim_modelsim\compile_and_launch.tcl'
    'verification\cosim_modelsim\compile_hdl_design_dcot_4phase_cosim_wrapper.m'
    'verification\cosim_modelsim\cosimWizard_dcot_4phase_cosim_wrapper.mat'
    'verification\cosim_modelsim\hdlverifier_wizard_dcot_4phase_cosim_wrapper.slx'
    'verification\cosim_modelsim\hdlverifier_compile_design.do'
    'verification\cosim_modelsim\hdlverifier_rstclk_waveform.jpg'
    'verification\cosim_modelsim\launch_hdl_simulator_dcot_4phase_cosim_wrapper.m'
    'verification\cosim_modelsim\parameter_dcot_4phase_cosim_wrapper.cfg'
    'verification\cosim_modelsim\tmw_esl_vsim_launch.bat'
    'results\four_phase_dcot_metrics.json'
    'results\four_phase_dcot_metrics.mat'
    'results\four_phase_dcot_transient.png'
    'results\rtl_equivalence_trace.csv'
    'results\rtl_equivalence_status.txt'
    'results\modelsim_equivalence_compile.log'
    'results\modelsim_equivalence.log'
    'results\equivalence\equivalence_summary.json'
    'results\equivalence\native_outputs.csv'
    'results\equivalence\joint_cosim_summary.json'
    'results\equivalence\joint_cosim_outputs.csv'
    'results\equivalence\joint_cosim_output.mat'
    'results\equivalence\closed_loop_native_metrics.json'
    'results\equivalence\closed_loop_rtl_metrics.json'
    'results\equivalence\closed_loop_ab_metrics.json'
    'results\equivalence\closed_loop_ab_metrics.mat'
    'results\equivalence\closed_loop_ab.png'
    'results\equivalence\model_audit_summary.json'
)

# Keep published text artifacts byte-stable across Windows and Web/Linux
# checkouts before calculating their SHA-256 values.
$TextExtensions = @(
    '.m', '.v', '.sv', '.do', '.ps1', '.md', '.json', '.cfg',
    '.tcl', '.csv', '.log', '.txt', '.bat'
)
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)
foreach ($RelativePath in $RelativePaths) {
    $AbsolutePath = Join-Path $ProjectRoot $RelativePath
    $Extension = [System.IO.Path]::GetExtension($AbsolutePath).ToLowerInvariant()
    $LeafName = Split-Path -Leaf $AbsolutePath
    if ($TextExtensions -contains $Extension -or
        $LeafName -in @('VERSION', '.gitignore', '.gitattributes')) {
        $Original = [System.IO.File]::ReadAllText($AbsolutePath)
        $Normalized = $Original.Replace("`r`n", "`n").Replace("`r", "`n")
        $Normalized = [System.Text.RegularExpressions.Regex]::Replace(
            $Normalized,
            '[ \t]+(?=\n|$)',
            ''
        )
        $Normalized = $Normalized.TrimEnd("`n") + "`n"
        if ($Normalized -cne $Original) {
            [System.IO.File]::WriteAllText($AbsolutePath, $Normalized, $Utf8NoBom)
        }
    }
}

$Lines = foreach ($RelativePath in $RelativePaths) {
    $AbsolutePath = Join-Path $ProjectRoot $RelativePath
    if (-not (Test-Path -LiteralPath $AbsolutePath -PathType Leaf)) {
        throw "Manifest input is missing: $AbsolutePath"
    }
    $Hash = (Get-FileHash -LiteralPath $AbsolutePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $PortablePath = $RelativePath.Replace('\', '/')
    "$Hash *$PortablePath"
}

$OutputDirectory = Split-Path -Parent $Output
if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
}
[System.IO.File]::WriteAllText(
    $Output,
    ($Lines -join "`n") + "`n",
    $Utf8NoBom
)
Write-Host "SHA256_MANIFEST=$Output"
Write-Host "SHA256_FILE_COUNT=$($Lines.Count)"
