function report = validate_prospective_safety_i6b4()
%VALIDATE_PROSPECTIVE_SAFETY_I6B4 Read frozen-UCB safety closure.
paths = i6b4_paths();
path = fullfile(paths.results_dir, 'prospective_safety_closure.json');
if ~isfile(path), i6b4_run_postprocess_stage("analyze"); end
report = jsondecode(fileread(path));
assert(report.false_safe_count == 0, ...
    'i6b4:ProspectiveFalseSafe', ...
    'Prospective safety closure contains false-safe actions.');
end
