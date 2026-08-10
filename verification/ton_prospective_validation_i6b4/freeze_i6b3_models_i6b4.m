function manifest = freeze_i6b3_models_i6b4()
%FREEZE_I6B3_MODELS_I6B4 Read deterministic final refit manifest.
i6b4_run_python_stage(); paths = i6b4_paths();
manifest = jsondecode(fileread(fullfile(paths.results_dir, 'frozen_model_manifest_i6b4.json')));
assert(manifest.prospective_rows_used_for_training == 0 && manifest.pass);
end
