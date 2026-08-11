function audit = evaluate_prospective_models_i6b4()
%EVALUATE_PROSPECTIVE_MODELS_I6B4 Run inference-only frozen models.
i6b4_run_postprocess_stage("analyze");
paths = i6b4_paths();
audit = jsondecode(fileread(fullfile(paths.results_dir, ...
    'prospective_model_inference_audit.json')));
assert(audit.pass && audit.prospective_rows_used_for_training == 0, ...
    'i6b4:ProspectiveInferenceAuditFail', ...
    'Frozen-model inference or leakage audit failed.');
end
