function selection = select_prospective_families_i6b4()
%SELECT_PROSPECTIVE_FAMILIES_I6B4 Read the pre-registered selection.
i6b4_run_python_stage(); paths = i6b4_paths();
selection = jsondecode(fileread(fullfile(paths.results_dir, 'prospective_family_selection.json')));
assert(selection.selected_family_count == 6 && ~selection.selection_used_model_predictions);
end
