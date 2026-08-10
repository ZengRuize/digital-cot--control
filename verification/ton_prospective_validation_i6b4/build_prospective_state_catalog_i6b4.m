function states = build_prospective_state_catalog_i6b4()
%BUILD_PROSPECTIVE_STATE_CATALOG_I6B4 Return 6 x 14 frozen states.
i6b4_run_python_stage(); paths = i6b4_paths();
states = readtable(paths.state_catalog, TextType='string');
assert(height(states) == 84 && numel(unique(states.state_id)) == 84);
end
