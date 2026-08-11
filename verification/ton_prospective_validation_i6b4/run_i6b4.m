function summary = run_i6b4()
%RUN_I6B4 Complete the preregistered i6B-4 workflow in gate order.
paths = i6b4_paths();
config = ton_prospective_i6b4_config();
audit_i6a_i6b0_protected_inputs_i6b4();
verify_protocol_immutability_i6b4(config.protocol_commit_sha);

matrixSummaryPath = fullfile(paths.results_dir, ...
    'prospective_matrix_summary.json');
matrixPass = false;
if isfile(matrixSummaryPath)
    matrixPass = jsondecode(fileread(matrixSummaryPath)).pass;
end
if ~matrixPass
    run_prospective_matrix_i6b4();
end

observationSummaryPath = fullfile(paths.results_dir, ...
    'prospective_observation_scan.json');
observationPass = false;
if isfile(observationSummaryPath)
    observationPass = jsondecode(fileread(observationSummaryPath)).pass;
end
if ~observationPass
    build_prospective_observation_scan_i6b4(Smoke=true);
    build_prospective_observation_scan_i6b4();
end

evaluate_prospective_models_i6b4();
run_i6b4_waveforms();
generate_i6b4_figures();
generate_i6b4_report();

regressionPath = fullfile(paths.results_dir, ...
    'final_full_regression_i6b4.json');
assert(~isfile(regressionPath), 'i6b4:FinalRegressionAlreadyRun', ...
    'The final full regression is permitted exactly once.');
pwsh = ['C:\Program Files\WindowsApps\' ...
    'Microsoft.PowerShell_7.6.4.0_x64__8wekyb3d8bbwe\pwsh.exe'];
script = fullfile(paths.verification_dir, ...
    'run_final_regression_i6b4.ps1');
[status, output] = system(sprintf('"%s" -NoProfile -File "%s"', ...
    pwsh, script), '-echo');
assert(status == 0, 'i6b4:FinalRegressionFail', '%s', output);
generate_i6b4_report();
summary = validate_i6b4();

shaScript = fullfile(paths.verification_dir, ...
    'generate_i6b4_sha256.ps1');
[status, output] = system(sprintf('"%s" -NoProfile -File "%s"', ...
    pwsh, shaScript), '-echo');
assert(status == 0, 'i6b4:ShaGenerationFail', '%s', output);
end
