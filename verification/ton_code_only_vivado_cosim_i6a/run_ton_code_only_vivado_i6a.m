function summary = run_ton_code_only_vivado_i6a(options)
%RUN_TON_CODE_ONLY_VIVADO_I6A Run the ordered i6A validation stages.

arguments
    options.Smoke (1, 1) logical = false
    options.RunCompletedStages (1, 1) logical = false
    options.ForceStatic (1, 1) logical = false
    options.ForceSnapshots (1, 1) logical = false
    options.ForcePairs (1, 1) logical = false
    options.AggregateOnly (1, 1) logical = false
    options.RunFinalRegression (1, 1) logical = true
end

paths = i6a_paths();
config = ton_code_i6a_config();
started = tic;
stages = repmat(struct( ...
    'stage', "", 'status', "", 'artifact', ""), 12, 1);

protected = audit_protected_tree_i6a();
stages(1) = stageRow('A0', protected.execution_status, ...
    fullfile(paths.results_dir, 'protected_tree_audit.json'));
assert(protected.pass, 'i6a:RunA0Fail', ...
    'A0 protected-tree gate failed.');

toolchain = audit_vivado_toolchain_i6a();
stages(2) = stageRow('A1', toolchain.execution_status, ...
    fullfile(paths.results_dir, 'vivado_toolchain_audit.json'));
assert(toolchain.pass, 'i6a:RunA1Fail', ...
    'A1 Vivado toolchain gate failed.');

historical = readHistoricalRegression(paths);
stages(3) = stageRow('A2', historical.execution_status, ...
    historical.path);
assert(historical.pass, 'i6a:RunA2Fail', ...
    'A2 historical regression gate failed.');

unit = requireResult(paths, 'xsim_unit_summary.json', ...
    'dynamic_ton_unit_state');
stages(4) = stageRow('B', unit.execution_status, ...
    fullfile(paths.results_dir, 'xsim_unit_summary.json'));
logic = requireResult(paths, 'xsim_logic_equivalence.json', ...
    'disabled_logic_equivalence_state');
stages(5) = stageRow('C', logic.execution_status, ...
    fullfile(paths.results_dir, 'xsim_logic_equivalence.json'));
build = requireResult(paths, 'closed_loop_build_manifest.json', ...
    '');
stages(6) = stageRow('D', build.execution_status, ...
    fullfile(paths.results_dir, 'closed_loop_build_manifest.json'));
closedLoop = requireResult(paths, ...
    'disabled_closed_loop_equivalence.json', '');
stages(7) = stageRow('E', closedLoop.execution_status, ...
    fullfile(paths.results_dir, ...
    'disabled_closed_loop_equivalence.json'));

if options.RunCompletedStages
    validate_ton_cmd_unit_xsim_i6a();
    validate_disabled_logic_equivalence_xsim_i6a();
    validate_vivado_cosim_smoke_i6a();
    validate_disabled_closed_loop_equivalence_i6a();
end

if options.Smoke
    static = validate_ton_static_models_i6a( ...
        LoadsA=10, InitialSettleS=0.1e-3, ...
        SegmentS=60e-6, AnalysisS=40e-6, ...
        Force=options.ForceStatic);
else
    static = validate_ton_static_models_i6a( ...
        Force=options.ForceStatic);
end
stages(8) = stageRow('F', static.execution_status, ...
    fullfile(paths.results_dir, 'ton_static_model_summary.json'));

matrix = validate_ton_transient_matrix_i6a( ...
    Smoke=options.Smoke, ...
    ForceSnapshots=options.ForceSnapshots, ...
    ForcePairs=options.ForcePairs, ...
    AggregateOnly=options.AggregateOnly);
stages(9) = stageRow('G-H', matrix.execution_status, ...
    fullfile(paths.results_dir, matrixArtifact(options.Smoke)));

safety = validate_ton_safety_closure_i6a( ...
    Smoke=options.Smoke);
stages(10) = stageRow('I', safety.execution_status, ...
    fullfile(paths.results_dir, safetyArtifact(options.Smoke)));
policy = validate_ton_policy_baselines_i6a( ...
    Smoke=options.Smoke);
stages(11) = stageRow('J', policy.execution_status, ...
    fullfile(paths.results_dir, policyArtifact(options.Smoke)));
dataset = build_ton_ai_dataset_i6a(Smoke=options.Smoke);
stages(12) = stageRow('K', dataset.execution_status, ...
    fullfile(paths.results_dir, datasetArtifact(options.Smoke)));

regression = struct('execution_status', 'NOT_RUN', ...
    'pass', false, 'FULL_REGRESSION_PASS', 0);
if options.RunFinalRegression && ~options.Smoke
    regression = runFinalRegression(paths);
end

summary = struct();
summary.schema_version = 'i6a.ton_code_only_vivado_summary.v1';
summary.execution_status = ternary( ...
    all(string({stages.status}) == "PASS") && ...
    (options.Smoke || ~options.RunFinalRegression || ...
    regression.pass), 'PASS', 'IMPLEMENTATION_FAIL');
summary.TON_CODE_ONLY_VIVADO_AI_READINESS = ternary( ...
    strcmp(summary.execution_status, 'PASS') && ...
    strcmp(safety.safety_closure_state, 'PASS') && ...
    strcmp(dataset.dataset_readiness_state, 'PASS'), ...
    'PASS', 'FAIL');
summary.branch = config.expected_branch;
summary.base_commit = config.base_commit;
summary.smoke = options.Smoke;
summary.stages = stages;
summary.static_scientific_status = static.scientific_status;
summary.safety_closure_state = safety.safety_closure_state;
summary.policy_baselines_state = policy.policy_baselines_state;
summary.dataset_readiness_state = dataset.dataset_readiness_state;
summary.false_safe_count = safety.false_safe_count;
summary.action_induced_failure_count = ...
    safety.action_induced_posthoc_failure_count;
summary.controllable_empty_safe_mask_count = ...
    safety.controllable_empty_safe_mask_count;
summary.group_leakage = dataset.group_leakage;
summary.alias_leakage = dataset.alias_leakage;
summary.train_ood_count = dataset.train_ood_count;
summary.final_full_regression = regression;
summary.runtime_s = toc(started);
summary.generated_utc = utcNow();
summary.pass = strcmp( ...
    summary.TON_CODE_ONLY_VIVADO_AI_READINESS, 'PASS');
suffix = ternary(options.Smoke, '_smoke', '');
i6a_write_json(fullfile(paths.results_dir, ...
    ['ton_code_only_vivado_summary' suffix '.json']), summary);
end

function row = stageRow(stage, status, artifact)
row = struct('stage', string(stage), ...
    'status', string(status), 'artifact', string(artifact));
end

function result = requireResult(paths, name, stateField)
path = fullfile(paths.results_dir, name);
assert(isfile(path), 'i6a:RunResultMissing', ...
    'Required result is missing: %s', path);
result = jsondecode(fileread(path));
assert(isfield(result, 'pass') && logical(result.pass), ...
    'i6a:RunResultNotPass', ...
    'Required result is not PASS: %s', path);
if ~isfield(result, 'execution_status')
    result.execution_status = 'PASS';
end
if ~isempty(stateField) && isfield(result, stateField)
    assert(strcmp(result.(stateField), 'PASS'), ...
        'i6a:RunStateNotPass', ...
        'Required state %s is not PASS.', stateField);
end
end

function result = readHistoricalRegression(paths)
path = fullfile(paths.results_dir, 'initial_full_regression.json');
assert(isfile(path), 'i6a:HistoricalRegressionMissing', ...
    'Current i6A initial full-regression reproduction is missing.');
result = jsondecode(fileread(path));
result.path = path;
assert(result.FULL_REGRESSION_PASS == 1 && result.pass, ...
    'i6a:HistoricalRegressionNotPass', ...
    'Current i6A initial full-regression reproduction is not PASS.');
end

function result = runFinalRegression(paths)
runner = fullfile(paths.verification_dir, ...
    'run_full_regression_i6a.ps1');
command = sprintf(['pwsh -NoProfile -File "%s" -Stage final ' ...
    '-ProjectRoot "%s"'], runner, paths.project_root);
[status, output] = system(command);
resultPath = fullfile(paths.results_dir, ...
    'final_full_regression.json');
assert(isfile(resultPath), 'i6a:FinalRegressionResultMissing', ...
    'Final regression wrapper did not write its JSON result.');
result = jsondecode(fileread(resultPath));
result.wrapper_command = command;
result.wrapper_exit_code = status;
result.wrapper_output_tail = output(max(1, end - 4000):end);
i6a_write_json(resultPath, result);
assert(result.pass, 'i6a:FinalRegressionFail', ...
    'Final full regression failed.');
end

function name = matrixArtifact(smoke)
name = ['ton_transient_matrix_summary' ...
    ternary(smoke, '_smoke', '') '.json'];
end

function name = safetyArtifact(smoke)
name = ['ton_safety_closure' ...
    ternary(smoke, '_smoke', '') '.json'];
end

function name = policyArtifact(smoke)
name = ['ton_policy_baselines' ...
    ternary(smoke, '_smoke', '') '.json'];
end

function name = datasetArtifact(smoke)
name = ['ton_dataset_readiness' ...
    ternary(smoke, '_smoke', '') '.json'];
end

function value = utcNow()
value = char(datetime('now', 'TimeZone', 'UTC', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSSXXX'));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition
    output = whenTrue;
else
    output = whenFalse;
end
end
