function report = validate_policy_baselines_i4(varargin)
%VALIDATE_POLICY_BASELINES_I4 Evaluate grouped held-out B0-B3 policies.

parser = inputParser;
parser.FunctionName = mfilename;
addParameter(parser, 'Smoke', false, @isScalarLogicalLike);
addParameter(parser, 'ForceRerun', false, @isScalarLogicalLike);
addParameter(parser, 'Resume', true, @isScalarLogicalLike);
addParameter(parser, 'AggregateOnly', false, @isScalarLogicalLike);
parse(parser, varargin{:});
smoke = logical(parser.Results.Smoke);
forceRerun = logical(parser.Results.ForceRerun);
resume = logical(parser.Results.Resume);
aggregateOnly = logical(parser.Results.AggregateOnly);

i4 = transient_i4_config();
config = policy_i4_config();
audit = audit_protected_tree_i4();
assert(audit.pass, 'TransientI4:A0Gate', ...
    'F cannot run because A0 failed: %s', audit.first_failure);
e = jsondecode(fileread(fullfile(i4.results_dir, ...
    'state_action_matrix.json')));
assert(strcmp(e.execution_status, 'PASS'), 'TransientI4:EGate', ...
    'F requires E execution_status=PASS.');
signature = freeze_policy_config_i4();

suffix = '';
if smoke, suffix = '_smoke'; end
reportPath = fullfile(i4.results_dir, ...
    ['policy_baseline_summary' suffix '.json']);
csvPath = fullfile(i4.results_dir, ...
    ['policy_baseline_results' suffix '.csv']);
figurePath = fullfile(i4.results_dir, ...
    ['policy_generalization' suffix '.png']);
matrixPath = fullfile(i4.results_dir, 'state_action_matrix.csv');
runPayload = struct( ...
    'schema_version', 'transient-supervisor-policy-i4-f-run-key-v1', ...
    'matrix_sha256', transient_i4_file_identity(matrixPath).sha256, ...
    'config_signature_sha256', signature.payload_sha256, ...
    'validation_script_sha256', transient_i4_file_identity(fullfile( ...
        i4.verification_dir, 'validate_policy_baselines_i4.m')).sha256, ...
    'smoke', smoke);
runKey = transient_i4_sha256_text(jsonencode(runPayload));
if ~forceRerun && isfile(reportPath)
    cached = jsondecode(fileread(reportPath));
    if strcmp(cached.lifecycle_state, 'FINAL') && ...
            strcmp(cached.run_key, runKey)
        report = cached;
        printMarkers(report, true);
        return;
    end
    assert(resume, 'TransientI4:FInvalidCache', ...
        'F cache differs from the signed run key.');
end
if aggregateOnly
    assert(isfile(csvPath), 'TransientI4:FNoAggregate', ...
        'No F result exists for AggregateOnly.');
end

pending = struct( ...
    'schema_version', 'transient-supervisor-policy-i4-f-v1', ...
    'lifecycle_state', 'STARTED_PENDING', ...
    'execution_status', 'IMPLEMENTATION_FAIL', ...
    'baseline_policy_state', 'INCONCLUSIVE', ...
    'started_at', transient_i4_timestamp_now(), 'run_key', runKey, ...
    'first_failure', 'F policy baseline evaluation is running.');
transient_i4_write_json(reportPath, pending);

matrix = readtable(matrixPath, 'TextType', 'string');
matrix.split = assignSplits(matrix, config);
assertNoGroupLeakage(matrix);
matrix.load_bin = assignLoadBins(matrix.initial_load_A, config);
matrix.cost_J = computeCosts(matrix, config);
states = unique(matrix(:, {'state_id', 'group_id', 'base_case_id', ...
    'transition_id', 'direction', 'initial_load_A', 'final_load_A', ...
    'slew_A_per_us', 'snapshot_case_id', 'fsm_state', ...
    'accumulator_bin', 'accumulator_fraction', 'q_pattern', ...
    'u_counts', 'M_code', 'safety_zone', 'split', 'load_bin'}), ...
    'rows', 'stable');
if smoke
    groups = unique(states.group_id, 'stable');
    states = states(ismember(states.group_id, groups(1:min(8, ...
        numel(groups)))), :);
end

models = trainPolicyModels(matrix, states, config);
results = evaluatePolicies(matrix, states, models, config);
metrics = aggregatePolicyMetrics(results, config);
atomicWriteTable(csvPath, results);
writePolicyFigure(figurePath, metrics, config);

testMetrics = metrics(metrics.split == "TEST", :);
b0 = testMetrics(testMetrics.policy == "B0_BASELINE_ONLY", :);
challengers = testMetrics(testMetrics.policy ~= "B0_BASELINE_ONLY", :);
beatsB0 = challengers.mean_cost_J < ...
    b0.mean_cost_J - config.minimum_test_cost_improvement;
anyHeldoutBeatsB0 = any(beatsB0);
emptyMaskStates = unique(results.state_id(results.empty_safe_mask));
unsafeSelections = results.selected_safe == false & ...
    results.empty_safe_mask == false;
executionPass = height(results) == height(states) * ...
    numel(config.policies) && ~any(unsafeSelections);
if ~executionPass
    policyState = 'INCONCLUSIVE';
elseif ~isempty(emptyMaskStates)
    policyState = 'MODEL_FAIL';
elseif anyHeldoutBeatsB0
    policyState = 'PASS';
else
    policyState = 'MODEL_FAIL';
end
firstFailure = "";
if any(unsafeSelections)
    index = find(unsafeSelections, 1);
    firstFailure = results.state_id(index) + ...
        ": POLICY_SELECTED_UNSAFE_TOKEN";
elseif ~isempty(emptyMaskStates)
    firstFailure = emptyMaskStates(1) + ": EMPTY_SAFE_MASK";
elseif ~anyHeldoutBeatsB0
    firstFailure = "NO_HELDOUT_POLICY_BEATS_B0";
end

report = struct( ...
    'schema_version', 'transient-supervisor-policy-i4-f-v1', ...
    'lifecycle_state', 'FINAL', ...
    'execution_status', ternary(executionPass, 'PASS', ...
        'IMPLEMENTATION_FAIL'), ...
    'baseline_policy_state', policyState, ...
    'policy_comparison_state', ternary(anyHeldoutBeatsB0, ...
        'PASS', 'MODEL_FAIL'), ...
    'started_at', pending.started_at, ...
    'finished_at', transient_i4_timestamp_now(), ...
    'run_key', runKey, 'smoke', smoke, ...
    'config_signature_sha256', signature.payload_sha256, ...
    'state_count', height(states), ...
    'result_row_count', height(results), ...
    'train_group_count', numel(unique(states.group_id( ...
        states.split == "TRAIN"))), ...
    'validation_group_count', numel(unique(states.group_id( ...
        states.split == "VALIDATION"))), ...
    'test_group_count', numel(unique(states.group_id( ...
        states.split == "TEST"))), ...
    'group_leakage_count', groupLeakageCount(matrix), ...
    'empty_safe_mask_state_count', numel(emptyMaskStates), ...
    'empty_safe_mask_state_ids', {cellstr(emptyMaskStates)}, ...
    'unsafe_selected_state_count', sum(unsafeSelections), ...
    'any_heldout_policy_beats_B0', anyHeldoutBeatsB0, ...
    'heldout_beating_policies', ...
        {cellstr(challengers.policy(beatsB0))}, ...
    'B1_global_token', models.B1_global_token, ...
    'B2_direction_global_fallback', ...
        models.B2_direction_global_fallback, ...
    'cost_definition', config.cost_definition, ...
    'hard_safety_definition', config.hard_safety_definition, ...
    'policy_metrics', table2struct(metrics), ...
    'artifacts', struct( ...
        'results_csv', transient_i4_file_identity(csvPath), ...
        'generalization_png', transient_i4_file_identity(figurePath)), ...
    'first_failure', char(firstFailure), 'pass', executionPass);
transient_i4_write_json(reportPath, report);
printMarkers(report, false);
end

function split = assignSplits(matrix, config)
split = repmat("TRAIN", height(matrix), 1);
test = ismember(matrix.transition_id, string(config.test_transitions));
split(test) = "TEST";
validation = ~test & endsWith(matrix.snapshot_case_id, ...
    string(config.validation_snapshot_suffix));
split(validation) = "VALIDATION";
end

function assertNoGroupLeakage(matrix)
assert(groupLeakageCount(matrix) == 0, 'TransientI4:FGroupLeakage', ...
    'One source group appears in more than one split.');
end

function count = groupLeakageCount(matrix)
groups = unique(matrix.group_id);
count = 0;
for index = 1:numel(groups)
    count = count + numel(unique(matrix.split( ...
        matrix.group_id == groups(index)))) > 1;
end
end

function bins = assignLoadBins(loadA, config)
bins = strings(size(loadA));
for index = 1:numel(config.load_bin_names)
    mask = loadA >= config.load_bin_edges_A(index) & ...
        loadA < config.load_bin_edges_A(index + 1);
    bins(mask) = string(config.load_bin_names{index});
end
assert(all(strlength(bins) > 0), 'TransientI4:FLoadBin', ...
    'A load is outside frozen LUT bins.');
end

function cost = computeCosts(matrix, config)
cost = inf(height(matrix), 1);
states = unique(matrix.state_id, 'stable');
horizon = state_action_i4_config().stop_time_relative_s - ...
    state_action_i4_config().event_start_relative_s;
w = config.cost_weights;
for stateIndex = 1:numel(states)
    mask = matrix.state_id == states(stateIndex);
    baseline = find(mask & matrix.token_id == ...
        string(config.baseline_token_id), 1);
    assert(~isempty(baseline), 'TransientI4:FBaselineMissing', ...
        'State has no B0 row: %s', states(stateIndex));
    peakDen = max(matrix.architecture_bound_residual_nonnegative_mV( ...
        baseline), config.minimum_peak_residual_normalizer_mV);
    iaeDen = max(matrix.IAE_Vs(baseline), ...
        config.minimum_IAE_normalizer_Vs);
    baselineSettling = matrix.settling_time_s(baseline);
    if ~isfinite(baselineSettling), baselineSettling = horizon; end
    settlingDen = max(baselineSettling, ...
        config.minimum_settling_normalizer_s);
    eligible = find(mask & matrix.scientific_eligible);
    for row = reshape(eligible, 1, [])
        settling = matrix.settling_time_s(row);
        if ~isfinite(settling), settling = horizon; end
        peakTerm = matrix.architecture_bound_residual_nonnegative_mV(row) / ...
            peakDen;
        iaeTerm = matrix.IAE_Vs(row) / iaeDen;
        settlingTerm = settling / settlingDen;
        currentTerm = matrix.maximum_phase_current_A(row) / ...
            config.projected_peak_limit_A;
        overlapTerm = matrix.phase_overlap_duration_s(row) / horizon;
        effortTerm = matrix.action_effort(row);
        cost(row) = w.peak_residual * peakTerm + ...
            w.IAE * iaeTerm + w.settling * settlingTerm + ...
            w.peak_current * currentTerm + ...
            w.overlap * overlapTerm + w.action_effort * effortTerm;
    end
end
end

function models = trainPolicyModels(matrix, states, config)
trainStates = states(states.split == "TRAIN", :);
models = struct();
models.B1_global_token = bestFixedToken(matrix, trainStates, ...
    unique(matrix.token_id, 'stable'), config);
directions = ["UP", "DOWN"];
fallback = struct();
lut = struct();
for direction = directions
    directionStates = trainStates(trainStates.direction == direction, :);
    fallback.(char(direction)) = bestFixedToken(matrix, ...
        directionStates, unique(matrix.token_id, 'stable'), config);
    bins = unique(directionStates.load_bin, 'stable');
    for bin = reshape(bins, 1, [])
        binStates = directionStates(directionStates.load_bin == bin, :);
        field = matlab.lang.makeValidName(char(direction + "__" + bin));
        lut.(field) = bestFixedToken(matrix, binStates, ...
            unique(matrix.token_id, 'stable'), config);
    end
end
models.B2_direction_global_fallback = fallback;
models.B2_lut = lut;
end

function token = bestFixedToken(matrix, states, candidates, config)
best = Inf;
token = config.baseline_token_id;
for candidate = reshape(candidates, 1, [])
    costs = zeros(0, 1);
    for stateIndex = 1:height(states)
        rows = matrix(matrix.state_id == states.state_id(stateIndex), :);
        selected = rows(rows.token_id == candidate & ...
            isfinite(rows.cost_J), :);
        if isempty(selected)
            selected = rows(rows.token_id == ...
                string(config.baseline_token_id) & ...
                isfinite(rows.cost_J), :);
        end
        if ~isempty(selected)
            costs(end + 1, 1) = selected.cost_J(1); %#ok<AGROW>
        end
    end
    if ~isempty(costs) && mean(costs) < best
        best = mean(costs);
        token = char(candidate);
    end
end
end

function results = evaluatePolicies(matrix, states, models, config)
rows = repmat(emptyPolicyRow(), height(states) * ...
    numel(config.policies), 1);
cursor = 0;
for stateIndex = 1:height(states)
    state = states(stateIndex, :);
    stateRows = matrix(matrix.state_id == state.state_id, :);
    eligible = stateRows(isfinite(stateRows.cost_J), :);
    emptyMask = isempty(eligible);
    if emptyMask
        oracleToken = string(config.fallback_token_id);
        oracleCost = Inf;
        safeMask = "";
    else
        [oracleCost, bestIndex] = min(eligible.cost_J);
        oracleToken = eligible.token_id(bestIndex);
        safeMask = strjoin(eligible.token_id, '|');
    end
    for policyIndex = 1:numel(config.policies)
        cursor = cursor + 1;
        policy = string(config.policies{policyIndex});
        proposed = proposedToken(policy, state, stateRows, models, config);
        selected = stateRows(stateRows.token_id == proposed & ...
            isfinite(stateRows.cost_J), :);
        fallbackUsed = false;
        if isempty(selected)
            fallbackUsed = true;
            selected = stateRows(stateRows.token_id == ...
                string(config.baseline_token_id) & ...
                isfinite(stateRows.cost_J), :);
        end
        if isempty(selected)
            selectedToken = string(config.fallback_token_id);
            selectedCost = Inf;
            selectedSafe = false;
        else
            selectedToken = selected.token_id(1);
            selectedCost = selected.cost_J(1);
            selectedSafe = true;
        end
        baseline = stateRows(stateRows.token_id == ...
            string(config.baseline_token_id), :);
        baselineCost = baseline.cost_J(1);
        row = emptyPolicyRow();
        row.policy = policy;
        row.state_id = state.state_id;
        row.group_id = state.group_id;
        row.split = state.split;
        row.transition_id = state.transition_id;
        row.direction = state.direction;
        row.initial_load_A = state.initial_load_A;
        row.slew_A_per_us = state.slew_A_per_us;
        row.snapshot_case_id = state.snapshot_case_id;
        row.load_bin = state.load_bin;
        row.safe_token_mask = safeMask;
        row.empty_safe_mask = emptyMask;
        row.proposed_token = proposed;
        row.selected_token = selectedToken;
        row.fallback_used = fallbackUsed;
        row.selected_safe = selectedSafe;
        row.cost_J = selectedCost;
        row.baseline_cost_J = baselineCost;
        row.cost_improvement_vs_B0 = baselineCost - selectedCost;
        row.oracle_token = oracleToken;
        row.oracle_cost_J = oracleCost;
        row.oracle_regret_J = selectedCost - oracleCost;
        rows(cursor) = row;
    end
end
results = struct2table(rows);
end

function token = proposedToken(policy, state, stateRows, models, config)
switch policy
    case "B0_BASELINE_ONLY"
        token = string(config.baseline_token_id);
    case "B1_GLOBAL_FIXED"
        token = string(models.B1_global_token);
    case "B2_DIRECTION_LOAD_LUT"
        field = matlab.lang.makeValidName(char(state.direction + ...
            "__" + state.load_bin));
        if isfield(models.B2_lut, field)
            token = string(models.B2_lut.(field));
        else
            token = string(models.B2_direction_global_fallback.( ...
                char(state.direction)));
        end
    case "B3_D2_ANALYTIC"
        token = analyticToken(state, stateRows, config);
    otherwise
        error('TransientI4:FPolicyName', 'Unknown policy: %s', policy);
end
end

function token = analyticToken(state, rows, config)
eligible = rows(isfinite(rows.cost_J), :);
if isempty(eligible)
    token = string(config.fallback_token_id);
    return;
end
headroom = max(config.projected_peak_limit_A - ...
    max([state.initial_load_A / 4, 0]), 0);
headroomFactor = min(headroom / ...
    config.analytic_selector.headroom_reference_A, 1);
score = -inf(height(eligible), 1);
for index = 1:height(eligible)
    if eligible.action_type(index) == "BASELINE"
        score(index) = 0;
    elseif state.direction == "UP"
        strength = 0.45 * (eligible.gamma_u(index) - 1) + ...
            0.35 * max(eligible.nq_ticks(index) - 46, 0) / 6 + ...
            0.20 * eligible.hold_cycles(index) / 2;
        score(index) = headroomFactor * strength - ...
            0.20 * eligible.action_effort(index);
    else
        strength = 0.45 * eligible.block_opportunities(index) / 4 + ...
            0.35 * (46 - eligible.nq_ticks(index)) / 18 + ...
            0.20 * eligible.hold_cycles(index) / 4;
        score(index) = strength - 0.20 * eligible.action_effort(index);
    end
end
[~, best] = max(score);
token = eligible.token_id(best);
end

function metrics = aggregatePolicyMetrics(results, config)
rows = repmat(struct('policy', "", 'split', "", 'state_count', 0, ...
    'finite_cost_count', 0, 'selected_safe_count', 0, ...
    'empty_safe_mask_count', 0, 'mean_cost_J', Inf, ...
    'median_cost_J', Inf, 'mean_baseline_cost_J', Inf, ...
    'mean_improvement_vs_B0', NaN, 'win_fraction_vs_B0', NaN, ...
    'mean_oracle_regret_J', NaN), 0, 1);
for policy = string(config.policies)
    for split = ["TRAIN", "VALIDATION", "TEST"]
        part = results(results.policy == policy & ...
            results.split == split, :);
        finite = isfinite(part.cost_J) & isfinite(part.baseline_cost_J);
        row = struct('policy', policy, 'split', split, ...
            'state_count', height(part), ...
            'finite_cost_count', sum(isfinite(part.cost_J)), ...
            'selected_safe_count', sum(part.selected_safe), ...
            'empty_safe_mask_count', sum(part.empty_safe_mask), ...
            'mean_cost_J', meanOrInf(part.cost_J), ...
            'median_cost_J', medianOrInf(part.cost_J), ...
            'mean_baseline_cost_J', meanOrInf(part.baseline_cost_J), ...
            'mean_improvement_vs_B0', ...
                meanOrNaN(part.cost_improvement_vs_B0(finite)), ...
            'win_fraction_vs_B0', meanOrNaN(double( ...
                part.cost_improvement_vs_B0(finite) > 0)), ...
            'mean_oracle_regret_J', ...
                meanOrNaN(part.oracle_regret_J(isfinite( ...
                part.oracle_regret_J))));
        rows(end + 1, 1) = row; %#ok<AGROW>
    end
end
metrics = struct2table(rows);
end

function value = meanOrInf(values)
values = values(isfinite(values));
if isempty(values), value = Inf; else, value = mean(values); end
end

function value = medianOrInf(values)
values = values(isfinite(values));
if isempty(values), value = Inf; else, value = median(values); end
end

function value = meanOrNaN(values)
values = values(isfinite(values));
if isempty(values), value = NaN; else, value = mean(values); end
end

function row = emptyPolicyRow()
row = struct('policy', "", 'state_id', "", 'group_id', "", ...
    'split', "", 'transition_id', "", 'direction', "", ...
    'initial_load_A', 0, 'slew_A_per_us', 0, ...
    'snapshot_case_id', "", 'load_bin', "", ...
    'safe_token_mask', "", 'empty_safe_mask', false, ...
    'proposed_token', "", 'selected_token', "", ...
    'fallback_used', false, 'selected_safe', false, ...
    'cost_J', Inf, 'baseline_cost_J', Inf, ...
    'cost_improvement_vs_B0', NaN, 'oracle_token', "", ...
    'oracle_cost_J', Inf, 'oracle_regret_J', NaN);
end

function writePolicyFigure(path, metrics, config)
test = metrics(metrics.split == "TEST", :);
order = string(config.policies);
values = nan(numel(order), 1);
for index = 1:numel(order)
    values(index) = test.mean_cost_J(test.policy == order(index));
end
figureHandle = figure('Visible', 'off', 'Color', 'w', ...
    'Position', [100 100 1000 620]);
cleanup = onCleanup(@() close(figureHandle));
bar(values, 'FaceColor', [0.20 0.45 0.75]);
xticks(1:numel(order));
xticklabels(strrep(order, '_', ' '));
xtickangle(18);
ylabel('Held-out mean finite J');
title('i4 grouped held-out deterministic policy baselines');
grid on;
exportgraphics(figureHandle, path, 'Resolution', 160);
clear cleanup;
end

function atomicWriteTable(path, value)
temporaryPath = [path '.tmp.csv'];
cleanup = onCleanup(@() deleteIfPresent(temporaryPath));
writetable(value, temporaryPath, 'FileType', 'text');
[ok, message] = movefile(temporaryPath, path, 'f');
assert(ok, 'TransientI4:FTableCommit', ...
    'Cannot commit table %s: %s', path, message);
clear cleanup;
end

function deleteIfPresent(path)
if isfile(path), delete(path); end
end

function printMarkers(report, cacheHit)
fprintf('I4_F_EXECUTION_STATUS=%s\n', report.execution_status);
fprintf('I4_BASELINE_POLICY_STATE=%s\n', report.baseline_policy_state);
fprintf('I4_POLICY_COMPARISON_STATE=%s\n', ...
    report.policy_comparison_state);
fprintf('I4_HELDOUT_BEATS_B0=%d\n', ...
    report.any_heldout_policy_beats_B0);
fprintf('I4_POLICY_CACHE_HIT=%d\n', cacheHit);
end

function result = ternary(condition, yesValue, noValue)
if condition, result = yesValue; else, result = noValue; end
end

function tf = isScalarLogicalLike(value)
tf = (islogical(value) || isnumeric(value)) && isscalar(value) && ...
    isfinite(double(value)) && any(double(value) == [0 1]);
end
