function summary = run_post_trigger_i6b1(options)
%RUN_POST_TRIGGER_I6B1 Run ordered post-trigger aggregate validation.

arguments
    options.RunStatic (1, 1) logical = true
    options.RebuildObservationAggregate (1, 1) logical = false
    options.AggregateMatrix (1, 1) logical = true
    options.GenerateReport (1, 1) logical = true
end

paths = i6b1_paths();
started = tic;
rows = repmat(struct('stage', "", 'execution_status', "", ...
    'artifact', ""), 12, 1);

audit = audit_i6a_i6b0_protected_inputs_i6b1();
rows(1) = stageRow('A0', audit.execution_status, ...
    fullfile(paths.results_dir, 'protected_inputs_audit_i6b1.json'));
assert(audit.pass, 'i6b1:RunProtectedGateFail', ...
    'Protected-input gate failed.');

if options.RunStatic
    static = validate_i6b1_static_configuration();
else
    static = requireJson(paths, 'static_validation_i6b1.json');
end
rows(2) = stageRow('A1', static.execution_status, ...
    fullfile(paths.results_dir, 'static_validation_i6b1.json'));

if options.RebuildObservationAggregate
    observation = build_post_trigger_observation_scan_i6b1( ...
        AggregateOnly=true);
else
    observation = requireJson(paths, ...
        'post_trigger_observation_scan.json');
end
rows(3) = stageRow('B', observation.execution_status, ...
    fullfile(paths.results_dir, 'post_trigger_observation_scan.json'));

identifiability = audit_post_trigger_identifiability_i6b1();
selection = select_post_trigger_windows_i6b1();
rows(4) = stageRow('C', identifiability.execution_status, ...
    fullfile(paths.results_dir, ...
    'post_trigger_identifiability_summary.json'));
rows(5) = stageRow('C-select', selection.execution_status, ...
    fullfile(paths.results_dir, ...
    'post_trigger_window_candidate_selection.json'));

zero = validate_zero_window_equivalence_i6b1();
rows(6) = stageRow('A4', zero.execution_status, ...
    fullfile(paths.results_dir, ...
    'post_trigger_zero_window_equivalence.json'));

if options.AggregateMatrix
    matrix = run_post_trigger_ton_matrix_i6b1(AggregateOnly=true);
else
    matrix = requireJson(paths, 'post_trigger_matrix_summary.json');
end
rows(7) = stageRow('D', matrix.execution_status, ...
    fullfile(paths.results_dir, 'post_trigger_matrix_summary.json'));

recoveryScript = fullfile(paths.verification_dir, ...
    'summarize_i6b1_recovery_evidence.ps1');
[recoveryStatus, recoveryOutput] = system(sprintf( ...
    'pwsh -NoProfile -File "%s"', recoveryScript));
assert(recoveryStatus == 0, 'i6b1:RunRecoverySummaryFail', ...
    'Recovery evidence summary failed: %s', recoveryOutput);
recovery = requireJson(paths, 'recovery_evidence_i6b1.json');
rows(8) = stageRow('D-recovery', recovery.execution_status, ...
    fullfile(paths.results_dir, 'recovery_evidence_i6b1.json'));

safety = validate_post_trigger_safety_closure_i6b1();
policies = validate_post_trigger_policy_baselines_i6b1();
pareto = build_post_trigger_window_pareto_i6b1();
dataset = build_post_trigger_ai_dataset_i6b1();
rows(9) = stageRow('E-safety', safety.execution_status, ...
    fullfile(paths.results_dir, 'post_trigger_safety_closure.json'));
rows(10) = stageRow('E-policy', policies.execution_status, ...
    fullfile(paths.results_dir, 'post_trigger_policy_baselines.json'));
rows(11) = stageRow('E-pareto', pareto.execution_status, ...
    fullfile(paths.results_dir, 'post_trigger_window_pareto.json'));
rows(12) = stageRow('E-dataset', dataset.execution_status, ...
    fullfile(paths.results_dir, ...
    'post_trigger_dataset_readiness.json'));

final = validate_post_trigger_i6b1();
if options.GenerateReport
    generate_post_trigger_i6b1_report();
end

summary = struct();
summary.schema_version = 'i6b1.ordered_run.v1';
summary.execution_status = final.execution_status;
summary.scientific_status = final.scientific_status;
summary.acceptance_state = final.acceptance_state;
summary.stages = rows;
summary.false_safe_count = final.false_safe_count;
summary.group_leakage = final.group_leakage;
summary.alias_leakage = final.alias_leakage;
summary.future_posthoc_online_feature_count = ...
    final.future_posthoc_online_feature_count;
summary.runtime_s = toc(started);
summary.generated_utc = utcNow();
summary.pass = final.execution_pass;
i6b1_write_json(fullfile(paths.results_dir, ...
    'run_post_trigger_i6b1_summary.json'), summary);
end

function row = stageRow(stage, status, artifact)
row = struct('stage', string(stage), ...
    'execution_status', string(status), 'artifact', string(artifact));
end

function value = requireJson(paths, name)
path = fullfile(paths.results_dir, name);
assert(isfile(path), 'i6b1:RunDependencyMissing', ...
    'Required result is missing: %s', path);
value = jsondecode(fileread(path));
assert(isfield(value, 'execution_status') && ...
    strcmp(value.execution_status, 'PASS'), ...
    'i6b1:RunDependencyNotPass', ...
    'Required result is not execution PASS: %s', path);
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
