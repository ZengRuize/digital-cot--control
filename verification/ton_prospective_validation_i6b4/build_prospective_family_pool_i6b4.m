function pool = build_prospective_family_pool_i6b4()
%BUILD_PROSPECTIVE_FAMILY_POOL_I6B4 Return deterministic physical pool.
i6b4_run_python_stage(); paths = i6b4_paths();
pool = readtable(fullfile(paths.results_dir, 'prospective_family_candidate_pool.csv'), TextType='string');
end
