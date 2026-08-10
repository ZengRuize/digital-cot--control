function catalog = audit_historical_transition_families_i6b4()
%AUDIT_HISTORICAL_TRANSITION_FAMILIES_I6B4 Return frozen Phase-A catalog.
i6b4_run_python_stage();
paths = i6b4_paths();
catalog = readtable(fullfile(paths.results_dir, 'historical_transition_family_catalog.csv'), TextType='string');
assert(height(catalog) == 14, 'i6b4:HistoricalFamilyCount', ...
    'Historical complete-triple family count must be 14.');
end
