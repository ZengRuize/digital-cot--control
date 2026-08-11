function summary = generate_i6b4_report()
%GENERATE_I6B4_REPORT Refresh report from frozen completed artifacts.
i6b4_run_postprocess_stage("report");
paths = i6b4_paths();
summary = jsondecode(fileread(fullfile(paths.results_dir, ...
    'ton_prospective_validation_summary.json')));
end
