function report = analyze_prospective_family_statistics_i6b4()
%ANALYZE_PROSPECTIVE_FAMILY_STATISTICS_I6B4 Family-primary statistics.
paths = i6b4_paths();
path = fullfile(paths.results_dir, 'prospective_primary_statistics.json');
if ~isfile(path), i6b4_run_postprocess_stage("analyze"); end
report = jsondecode(fileread(path));
assert(report.family_count == 6 && ...
    report.family_bootstrap.repetitions == 10000, ...
    'i6b4:ProspectivePrimaryStatisticsFail', ...
    'Family-level primary statistics are incomplete.');
end
