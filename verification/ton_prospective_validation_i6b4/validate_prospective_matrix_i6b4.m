function report = validate_prospective_matrix_i6b4()
%VALIDATE_PROSPECTIVE_MATRIX_I6B4 Validate completed 1680-pair evidence.
paths = i6b4_paths();
path = fullfile(paths.results_dir, 'prospective_matrix_validation.json');
if ~isfile(path), i6b4_run_postprocess_stage("analyze"); end
report = jsondecode(fileread(path));
assert(report.pass && report.row_count == 1680 && ...
    report.p0_pair_count == 840 && report.p16_pair_count == 840, ...
    'i6b4:ProspectiveMatrixValidationFail', ...
    'Prospective matrix validation did not pass 1680/1680.');
end
