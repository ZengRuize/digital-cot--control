function tableOut = analyze_prospective_nn_distance_i6b4()
%ANALYZE_PROSPECTIVE_NN_DISTANCE_I6B4 Read prospective NN diagnostics.
paths = i6b4_paths();
path = fullfile(paths.results_dir, 'prospective_nn_distance_analysis.csv');
if ~isfile(path), i6b4_run_postprocess_stage("analyze"); end
tableOut = readtable(path, TextType='string', ...
    VariableNamingRule='preserve');
assert(height(tableOut) == 168, ...
    'i6b4:ProspectiveNNAnalysisFail', ...
    'NN analysis must contain P0/P16 rows for 84 states.');
end
