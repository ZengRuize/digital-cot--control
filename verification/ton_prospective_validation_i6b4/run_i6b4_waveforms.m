function summary = run_i6b4_waveforms(options)
%RUN_I6B4_WAVEFORMS Run selected real xsim traces with baseline overlays.
arguments
    options.ForcePairs (1,1) logical = false
    options.AggregateOnly (1,1) logical = false
end
assert(~(options.ForcePairs && options.AggregateOnly), ...
    'i6b4:WaveformForceAggregateConflict', ...
    'ForcePairs and AggregateOnly cannot both be true.');
audit_i6a_i6b0_protected_inputs_i6b4();
prepare_i6b4_vivado_runtime();
paths = i6b4_paths();
policyPath = fullfile(paths.results_dir, ...
    'prospective_waveform_policy_manifest.csv');
planPath = fullfile(paths.results_dir, 'prospective_waveform_plan.csv');
assert(isfile(policyPath) && isfile(planPath), ...
    'i6b4:WaveformPlanMissing', ...
    'Frozen inference must create the waveform plan before reruns.');
[name, generatedPath, generatedHash] = ...
    materialize_i6b4_waveform_runner();
generatedDir = fileparts(generatedPath);
addpath(generatedDir);
cleanup = onCleanup(@() rmpath(generatedDir)); %#ok<NASGU>
matrixReport = feval(name, ForcePairs=options.ForcePairs, ...
    AggregateOnly=options.AggregateOnly);

loaded = load(fullfile(paths.results_dir, ...
    'prospective_state_action_matrix_waveform.mat'), 'plan');
plan = loaded.plan;
requested = readtable(planPath, TextType='string', ...
    VariableNamingRule='preserve');
policy = readtable(policyPath, TextType='string', ...
    VariableNamingRule='preserve');
requested.state_id = string(requested.state_id);
policy.state_id = string(policy.state_id);
waveformRecords = cell(height(requested), 1);
recordIndex = zeros(height(requested), 1);
caseSha = strings(height(requested), 1);
contentHash = strings(height(requested), 1);
elapsedS = zeros(height(requested), 1);
for index = 1:height(requested)
    location = find(plan.state_id == requested.state_id(index) & ...
        plan.window_ticks == requested.window_ticks(index) & ...
        plan.candidate_NQ == requested.candidate_NQ(index), 1);
    assert(~isempty(location), 'i6b4:WaveformCaseJoin', ...
        'Generated waveform case is missing from the plan.');
    item = load(plan.case_mat(location), 'record');
    assert(isfield(item.record, 'waveform') && ...
        numel(item.record.waveform.time_s) >= 2, ...
        'i6b4:WaveformRecordMissing', ...
        'Real waveform record is missing or empty.');
    waveformRecords{index} = item.record;
    recordIndex(index) = index;
    caseSha(index) = string(i6b4_sha256_file(plan.case_mat(location)));
    contentHash(index) = string(item.record.content_hash);
    elapsedS(index) = item.record.elapsed_s;
end
requested.waveform_record_index = recordIndex;
requested.case_mat_sha256 = caseSha;
requested.xsim_content_hash = contentHash;
requested.elapsed_s = elapsedS;
manifest = outerjoin(policy, requested(:, { ...
    'state_id', 'window_ticks', 'candidate_NQ', ...
    'waveform_record_index', 'case_mat_sha256', ...
    'xsim_content_hash', 'elapsed_s'}), ...
    Keys={'state_id', 'window_ticks', 'candidate_NQ'}, ...
    MergeKeys=true, Type='left');
manifest = sortrows(manifest, {'waveform_group', 'policy'});
manifestPath = fullfile(paths.results_dir, ...
    'prospective_waveform_manifest.csv');
writetable(manifest, manifestPath);
i6b4_write_text(manifestPath, fileread(manifestPath));
matPath = fullfile(paths.results_dir, 'prospective_waveforms.mat');
save(matPath, 'waveformRecords', 'manifest', 'requested', ...
    'generatedHash', '-v7.3');

groups = unique(manifest.waveform_group);
p0Groups = unique(manifest.waveform_group(manifest.window_ticks == 0));
p16Groups = unique(manifest.waveform_group(manifest.window_ticks == 16));
requiredP0 = ["FIXED46", "B5_NEAREST_NEIGHBOR_TON", ...
    "M3C_STATE_CENTERED_VALUE", "ORACLE_SAFE"];
requiredP16 = ["FIXED46", "B5_NEAREST_NEIGHBOR_TON", ...
    "M8_PHYSICS_ADVANTAGE_RESIDUAL", "ORACLE_SAFE"];
p0Complete = true;
for index = 1:numel(p0Groups)
    present = manifest.policy(manifest.waveform_group == p0Groups(index));
    p0Complete = p0Complete && all(ismember(requiredP0, present));
end
p16Complete = true;
for index = 1:numel(p16Groups)
    present = manifest.policy(manifest.waveform_group == p16Groups(index));
    p16Complete = p16Complete && all(ismember(requiredP16, present));
end
abstainRows = manifest.abstain_required ~= 0;
abstainDiagnosticOk = all(manifest.candidate_NQ(abstainRows) == 46) && ...
    all(isnan(manifest.policy_selected_NQ(abstainRows))) && ...
    all(manifest.waveform_execution_role(abstainRows) == ...
        "ABSTAIN_DIAGNOSTIC_FALLBACK_FIXED46");
pass = matrixReport.pass && height(manifest) == 32 && ...
    numel(groups) == 8 && numel(p0Groups) == 6 && ...
    numel(p16Groups) == 2 && p0Complete && p16Complete && ...
    all(isfinite(manifest.waveform_record_index)) && abstainDiagnosticOk;
summary = struct();
summary.schema_version = 'i6b4.waveform_summary.v1';
summary.execution_status = ternary(pass, 'PASS', 'IMPLEMENTATION_FAIL');
summary.first_execution_failure = ternary(pass, 'NONE', ...
    'REAL_WAVEFORM_GATE_FAIL');
summary.generated_runner_sha256 = generatedHash;
summary.real_simulink_hdl_xsim = true;
summary.waveform_group_count = numel(groups);
summary.p0_waveform_group_count = numel(p0Groups);
summary.p16_waveform_group_count = numel(p16Groups);
summary.policy_manifest_row_count = height(manifest);
summary.unique_real_pair_count = height(requested);
summary.fixed46_included = ismember("FIXED46", manifest.policy);
summary.b5_included = ismember("B5_NEAREST_NEIGHBOR_TON", manifest.policy);
summary.m3c_included = ismember("M3C_STATE_CENTERED_VALUE", manifest.policy);
summary.m8_included = ismember("M8_PHYSICS_ADVANTAGE_RESIDUAL", manifest.policy);
summary.oracle_included = ismember("ORACLE_SAFE", manifest.policy);
summary.abstain_manifest_row_count = sum(abstainRows);
summary.abstain_fallback_is_diagnostic = true;
summary.abstain_policy_action_forced = false;
summary.model_identity_unchanged = matrixReport.model_identity_unchanged;
summary.elapsed_s_total = sum(elapsedS);
summary.artifacts = struct( ...
    'manifest_sha256', i6b4_sha256_file(manifestPath), ...
    'waveforms_mat_sha256', i6b4_sha256_file(matPath));
summary.pass = pass;
i6b4_write_json(fullfile(paths.results_dir, ...
    'prospective_waveform_summary.json'), summary);
assert(pass, 'i6b4:RealWaveformGateFail', ...
    'Real P0/P16 waveform evidence is incomplete.');
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
