function report = validate_event_phase_causality_i4(varargin)
%VALIDATE_EVENT_PHASE_CAUSALITY_I4 Isolate reachable event-state effects.
%   Uses only the frozen 160-case i3 bank.  Matching never writes internal
%   state and grouped CV prevents source-snapshot/transition leakage.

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
config = event_phase_i4_config();
audit = audit_protected_tree_i4();
assert(audit.pass, 'TransientI4:A0Gate', ...
    'B cannot run because A0 failed: %s', audit.first_failure);
a1 = jsondecode(fileread(fullfile(i4.results_dir, ...
    'snapshot_replay.json')));
assert(a1.pass && a1.case_count >= i4.a1.minimum_replay_case_count, ...
    'TransientI4:A1Gate', 'B cannot run before full A1 PASS.');
signature = freeze_event_phase_config_i4();

suffix = '';
if smoke
    suffix = '_smoke';
end
resultPath = fullfile(i4.results_dir, ...
    ['event_phase_causality' suffix '.json']);
pairsPath = fullfile(i4.results_dir, ...
    ['event_phase_matched_pairs' suffix '.csv']);
ablationPath = fullfile(i4.results_dir, ...
    ['event_phase_ablation' suffix '.csv']);
matPath = fullfile(i4.results_dir, ...
    ['event_phase_causality' suffix '.mat']);
pngPath = fullfile(i4.results_dir, ...
    ['event_phase_causality' suffix '.png']);
if aggregateOnly
    report = readFinal(resultPath, 'B aggregate-only result');
    printMarkers(report, true);
    return;
end

caseCsvPath = fullfile(i4.project_root, 'results', ...
    'transient_event_charge_i3', 'transient_cases.csv');
caseCsvIdentity = transient_i4_file_identity(caseCsvPath);
runPayload = struct( ...
    'schema_version', 'transient-supervisor-policy-i4-b-run-key-v1', ...
    'source_case_csv_sha256', caseCsvIdentity.sha256, ...
    'config_signature_sha256', signature.payload_sha256, ...
    'smoke', smoke);
runKey = transient_i4_sha256_text(jsonencode(runPayload));
if ~forceRerun && isfile(resultPath)
    cached = jsondecode(fileread(resultPath));
    if strcmp(cached.lifecycle_state, 'FINAL') && ...
            strcmp(cached.run_key, runKey)
        report = cached;
        printMarkers(report, true);
        return;
    end
    assert(resume, 'TransientI4:BInvalidCache', ...
        'B cache differs from the signed run key and Resume=false.');
end

pending = struct( ...
    'schema_version', 'transient-supervisor-policy-i4-b-v1', ...
    'lifecycle_state', 'STARTED_PENDING', ...
    'execution_status', 'IMPLEMENTATION_FAIL', ...
    'scientific_state', 'INCONCLUSIVE', ...
    'started_at', transient_i4_timestamp_now(), ...
    'run_key', runKey, ...
    'smoke', smoke, ...
    'completed_case_count', 0, ...
    'first_failure', 'B event-phase causality analysis is running.');
transient_i4_write_json(resultPath, pending);

cases = readtable(caseCsvPath, 'TextType', 'string');
validateCaseCatalog(cases);
if smoke
    cases = smokeSubset(cases);
end
caseCount = height(cases);
physical = zeros(caseCount, 7);
event = zeros(caseCount, 20);
peak_mV = 1e3 * cases.first_peak_deviation_V;
iae_Vs = cases.IAE_Vs;
direction = strings(caseCount, 1);
for index = 1:caseCount
    casePath = fullfile(i4.project_root, ...
        strrep(char(cases.case_mat(index)), '/', filesep));
    identity = transient_i4_file_identity(casePath);
    assert(strcmp(identity.sha256, char(cases.case_mat_sha256(index))) && ...
        identity.bytes == cases.case_mat_bytes(index), ...
        'TransientI4:BCaseIdentity', ...
        'Frozen i3 case identity changed: %s', cases.case_id(index));
    loaded = load(casePath, 'event_case');
    assert(strcmp(loaded.event_case.metadata.case_id, ...
        cases.case_id(index)) && loaded.event_case.metadata.pass, ...
        'TransientI4:BCaseBinding', ...
        'Frozen i3 case binding/pass failed: %s', cases.case_id(index));
    [physical(index, :), event(index, :), direction(index)] = ...
        extractReachableState(loaded.event_case, config);
    pending.completed_case_count = index;
    if mod(index, 20) == 0 || index == caseCount
        transient_i4_write_json(resultPath, pending);
    end
end
assert(all(isfinite(physical), 'all') && all(isfinite(event), 'all'), ...
    'TransientI4:BFeatureFinite', ...
    'B extracted a non-finite reachable feature.');

[pairs, pairSummary] = buildMatchedPairs(cases, direction, physical, ...
    event, peak_mV, iae_Vs, config);
atomicWriteTable(pairsPath, pairs);
pairsIdentity = transient_i4_file_identity(pairsPath);

fold = groupedFolds(cases, config.cv_fold_count, config.cv_seed);
[ablation, predictorSummary, prediction] = groupedPredictors( ...
    cases, physical, event, peak_mV, iae_Vs, fold, config);
atomicWriteTable(ablationPath, ablation);
ablationIdentity = transient_i4_file_identity(ablationPath);

statistics = causalStatistics(pairs, prediction, cases, ...
    signature.payload.fixed_statistical_thresholds, config);
scientificState = classifyScientificState(pairSummary, statistics, ...
    config);
writeCausalityFigure(pngPath, pairs, predictorSummary, ...
    signature.payload.fixed_statistical_thresholds);
pngIdentity = transient_i4_file_identity(pngPath);
matIdentity = transient_i4_atomic_save_mat(matPath, struct( ...
    'cases', cases, 'physical_features', physical, ...
    'event_features', event, 'matched_pairs', pairs, ...
    'ablation', ablation, 'predictor_summary', predictorSummary, ...
    'statistics', statistics, 'fold', fold, ...
    'config', config, 'run_payload', runPayload));

report = struct( ...
    'schema_version', 'transient-supervisor-policy-i4-b-v1', ...
    'lifecycle_state', 'FINAL', ...
    'execution_status', 'PASS', ...
    'scientific_state', scientificState, ...
    'event_phase_causality_state', scientificState, ...
    'started_at', pending.started_at, ...
    'finished_at', transient_i4_timestamp_now(), ...
    'run_key', runKey, ...
    'smoke', smoke, ...
    'config_signature_sha256', signature.payload_sha256, ...
    'source_case_count', caseCount, ...
    'source_case_csv', artifact(i4.project_root, caseCsvPath, ...
        caseCsvIdentity), ...
    'reachable_state_only', true, ...
    'counterfactual_internal_state_written', false, ...
    'match_definition', config.matching_policy, ...
    'cv_group_definition', config.cv_group_definition, ...
    'predictor_parameter_budget', config.predictor_parameter_budget, ...
    'pair_summary', pairSummary, ...
    'predictor_summary', predictorSummary, ...
    'statistics', statistics, ...
    'matched_pairs_artifact', artifact(i4.project_root, pairsPath, ...
        pairsIdentity), ...
    'ablation_artifact', artifact(i4.project_root, ablationPath, ...
        ablationIdentity), ...
    'mat_artifact', artifact(i4.project_root, matPath, matIdentity), ...
    'png_artifact', artifact(i4.project_root, pngPath, pngIdentity), ...
    'pass', true, ...
    'first_failure', '', ...
    'first_scientific_limitation', scientificLimitation( ...
        scientificState, pairSummary, statistics, config));
transient_i4_write_json(resultPath, report);
printMarkers(report, false);
end

function [physical, event, direction] = extractReachableState(value, config)
tLoad = value.timeline.t_load_command_s;
p = value.trace.physical;
vout = sampleAtOrBefore(p.vout_V, tLoad);
phase = [sampleAtOrBefore(p.il1_A, tLoad), ...
    sampleAtOrBefore(p.il2_A, tLoad), ...
    sampleAtOrBefore(p.il3_A, tLoad), ...
    sampleAtOrBefore(p.il4_A, tLoad)];
l = value.trace.logic;
logicIndex = find(l.time_s <= tLoad + 1e-15, 1, 'last');
assert(~isempty(logicIndex), 'TransientI4:BLogicSample', ...
    'No logic sample exists at/before the event.');
u = double(l.u_k_iramp(logicIndex));
physical = [vout, phase, sum(phase), u];

state = double(l.state(logicIndex));
assert(state >= 0 && state <= 4, 'TransientI4:BFsmState', ...
    'FSM state is outside S0-S4.');
oneHot = zeros(1, 5);
oneHot(state + 1) = 1;
accumulator = double(l.A(logicIndex));
thresholds = [0.5e6, 1e6, 1.5e6, 2e6];
candidate = thresholds(find(thresholds > accumulator, 1));
if isempty(candidate)
    candidate = thresholds(end);
end
nextDistance = max(candidate - accumulator, 0);
q = [logical(l.q1), logical(l.q2), logical(l.q3), logical(l.q4)];
qNow = double(q(logicIndex, :));
qAge = zeros(1, 4);
offAge = zeros(1, 4);
for phaseIndex = 1:4
    qAge(phaseIndex) = trailingAge(q(1:logicIndex, phaseIndex));
    offAge(phaseIndex) = trailingAge(~q(1:logicIndex, phaseIndex));
end
assert(u > 0, 'TransientI4:BUPositive', ...
    'u must be positive at the reachable event state.');
M = ceil(config.accumulator_threshold_counts / u);
event = [oneHot, accumulator / config.accumulator_threshold_counts, ...
    nextDistance / config.accumulator_threshold_counts, qNow, ...
    qAge / config.q_high_ticks, ...
    min(offAge, config.minimum_q_low_ticks) / ...
        config.minimum_q_low_ticks, M / config.M_code_scale];
direction = "DOWN";
if value.metadata.final_load_A > value.metadata.initial_load_A
    direction = "UP";
end
end

function value = sampleAtOrBefore(signal, time)
index = find(signal.time_s <= time + 1e-15, 1, 'last');
assert(~isempty(index), 'TransientI4:BPhysicalSample', ...
    'No physical sample exists at/before the event.');
value = double(signal.data(index));
end

function count = trailingAge(mask)
count = 0;
for index = numel(mask):-1:1
    if ~mask(index)
        break;
    end
    count = count + 1;
end
end

function [pairs, summary] = buildMatchedPairs(cases, direction, ...
        physical, event, peak_mV, iae_Vs, config)
groups = string(cases.transition_id) + "|" + direction + "|" + ...
    string(cases.slew_A_per_us) + "|" + ...
    string(cases.initial_load_A) + "|" + string(cases.final_load_A);
rows = repmat(emptyPair(), 0, 1);
groupNames = unique(groups, 'stable');
for groupIndex = 1:numel(groupNames)
    indices = find(groups == groupNames(groupIndex));
    candidates = repmat(emptyCandidate(), 0, 1);
    for first = 1:numel(indices) - 1
        for second = first + 1:numel(indices)
            a = indices(first);
            b = indices(second);
            physicalDistance = sqrt(mean(((physical(a, :) - ...
                physical(b, :)) ./ config.physical_feature_scales).^2));
            eventDistance = sqrt(mean((event(a, :) - event(b, :)).^2));
            if physicalDistance <= ...
                    config.maximum_normalized_physical_distance && ...
                    eventDistance >= ...
                    config.minimum_normalized_event_distance
                candidate = struct( ...
                    'a', a, 'b', b, ...
                    'physical_distance', physicalDistance, ...
                    'event_distance', eventDistance);
                candidates(end + 1, 1) = candidate; %#ok<AGROW>
            end
        end
    end
    if isempty(candidates)
        continue;
    end
    orderTable = table([candidates.physical_distance]', ...
        -[candidates.event_distance]', (1:numel(candidates))', ...
        'VariableNames', {'physical', 'negative_event', 'index'});
    orderTable = sortrows(orderTable, ...
        {'physical', 'negative_event', 'index'});
    used = false(height(cases), 1);
    for orderIndex = 1:height(orderTable)
        candidate = candidates(orderTable.index(orderIndex));
        if used(candidate.a) || used(candidate.b)
            continue;
        end
        used([candidate.a, candidate.b]) = true;
        rows(end + 1, 1) = makePair(numel(rows) + 1, ...
            cases, direction, physical, event, peak_mV, iae_Vs, ...
            candidate); %#ok<AGROW>
    end
end
pairs = struct2table(rows);
summary = struct( ...
    'eligible_group_count', numel(groupNames), ...
    'matched_pair_count', height(pairs), ...
    'minimum_required_pair_count', config.minimum_matched_pair_count, ...
    'data_quality_pass', height(pairs) >= ...
        config.minimum_matched_pair_count, ...
    'maximum_physical_distance', maximumOrNaN( ...
        pairs.physical_distance), ...
    'minimum_event_distance', minimumOrNaN(pairs.event_distance), ...
    'same_transition_direction_slew_loads_all', ...
        matchedConstraintsPass(pairs));
end

function row = makePair(ordinal, cases, direction, physical, event, ...
        peak_mV, iae_Vs, candidate)
a = candidate.a;
b = candidate.b;
denominator = max(mean(abs([iae_Vs(a), iae_Vs(b)])), eps);
row = emptyPair();
row.pair_id = "PAIR_" + compose('%03d', ordinal);
row.case_a = cases.case_id(a);
row.case_b = cases.case_id(b);
row.snapshot_a = cases.snapshot_case_id(a);
row.snapshot_b = cases.snapshot_case_id(b);
row.transition_id = cases.transition_id(a);
row.direction = direction(a);
row.slew_A_per_us = cases.slew_A_per_us(a);
row.initial_load_A = cases.initial_load_A(a);
row.final_load_A = cases.final_load_A(a);
row.physical_distance = candidate.physical_distance;
row.event_distance = candidate.event_distance;
row.vout_difference_mV = 1e3 * abs(physical(a, 1) - physical(b, 1));
row.iSum_difference_A = abs(physical(a, 6) - physical(b, 6));
row.u_difference_counts = abs(physical(a, 7) - physical(b, 7));
row.fsm_a = cases.fsm_state(a);
row.fsm_b = cases.fsm_state(b);
row.accumulator_fraction_a = event(a, 6);
row.accumulator_fraction_b = event(b, 6);
row.q_pattern_a = cases.q_pattern(a);
row.q_pattern_b = cases.q_pattern(b);
row.M_code_a = 20 * event(a, end);
row.M_code_b = 20 * event(b, end);
row.peak_a_mV = peak_mV(a);
row.peak_b_mV = peak_mV(b);
row.peak_effect_mV = abs(peak_mV(a) - peak_mV(b));
row.IAE_a_Vs = iae_Vs(a);
row.IAE_b_Vs = iae_Vs(b);
row.IAE_effect_percent = 100 * abs(iae_Vs(a) - iae_Vs(b)) / ...
    denominator;
end

function value = emptyPair()
value = struct( ...
    'pair_id', "", 'case_a', "", 'case_b', "", ...
    'snapshot_a', "", 'snapshot_b', "", ...
    'transition_id', "", 'direction', "", ...
    'slew_A_per_us', 0, 'initial_load_A', 0, 'final_load_A', 0, ...
    'physical_distance', 0, 'event_distance', 0, ...
    'vout_difference_mV', 0, 'iSum_difference_A', 0, ...
    'u_difference_counts', 0, 'fsm_a', 0, 'fsm_b', 0, ...
    'accumulator_fraction_a', 0, 'accumulator_fraction_b', 0, ...
    'q_pattern_a', 0, 'q_pattern_b', 0, ...
    'M_code_a', 0, 'M_code_b', 0, ...
    'peak_a_mV', 0, 'peak_b_mV', 0, 'peak_effect_mV', 0, ...
    'IAE_a_Vs', 0, 'IAE_b_Vs', 0, 'IAE_effect_percent', 0);
end

function value = emptyCandidate()
value = struct('a', 0, 'b', 0, ...
    'physical_distance', 0, 'event_distance', 0);
end

function fold = groupedFolds(cases, count, seed)
group = string(cases.snapshot_case_id) + "|" + ...
    string(cases.transition_id);
fold = zeros(height(cases), 1);
stream = RandStream('mt19937ar', 'Seed', seed);
transitions = unique(cases.transition_id, 'stable');
for transitionIndex = 1:numel(transitions)
    mask = cases.transition_id == transitions(transitionIndex);
    names = unique(group(mask), 'sorted');
    names = names(randperm(stream, numel(names)));
    for index = 1:numel(names)
        fold(group == names(index)) = mod(index - 1, count) + 1;
    end
end
assert(all(fold > 0) && all(histcounts(fold, 0.5:1:count + 0.5) > 0), ...
    'TransientI4:BFoldAssignment', 'Grouped CV has an empty fold.');
for index = 1:numel(unique(group))
    names = unique(group, 'stable');
    assert(isscalar(unique(fold(group == names(index)))), ...
        'TransientI4:BCvLeakage', ...
        'A source snapshot/transition group crosses folds.');
end
end

function [ablation, summary, prediction] = groupedPredictors( ...
        cases, physical, event, peak_mV, iae_Vs, fold, config)
models = ["P_PHYS", "P_EVENT", "P_FULL"];
features = {physical, event, [physical, event]};
targets = {peak_mV, iae_Vs};
targetNames = ["PEAK_MV", "IAE_VS"];
sampleCount = height(cases);
predictions = cell(2, 1);
rows = repmat(emptyAblation(), 0, 1);
for targetIndex = 1:2
    y = targets{targetIndex};
    matrix = nan(sampleCount, numel(models));
    for modelIndex = 1:numel(models)
        X = features{modelIndex};
        for foldIndex = 1:config.cv_fold_count
            test = fold == foldIndex;
            train = ~test;
            matrix(test, modelIndex) = fitPredict( ...
                X(train, :), y(train), X(test, :), ...
                config.predictor_latent_dimension, ...
                config.ridge_lambda);
        end
        for index = 1:sampleCount
            observed = y(index);
            predicted = matrix(index, modelIndex);
            row = emptyAblation();
            row.case_id = cases.case_id(index);
            row.group_id = cases.snapshot_case_id(index) + "|" + ...
                cases.transition_id(index);
            row.fold = fold(index);
            row.predictor = models(modelIndex);
            row.target = targetNames(targetIndex);
            row.observed = observed;
            row.predicted = predicted;
            row.absolute_error = abs(predicted - observed);
            row.relative_error_percent = 100 * row.absolute_error / ...
                max(abs(observed), eps);
            row.parameter_budget = config.predictor_parameter_budget;
            rows(end + 1, 1) = row; %#ok<AGROW>
        end
    end
    predictions{targetIndex} = matrix;
end
ablation = struct2table(rows);
summaryRows = repmat(emptyPredictorSummary(), 0, 1);
for targetIndex = 1:2
    y = targets{targetIndex};
    matrix = predictions{targetIndex};
    for modelIndex = 1:numel(models)
        error = matrix(:, modelIndex) - y;
        row = emptyPredictorSummary();
        row.predictor = char(models(modelIndex));
        row.target = char(targetNames(targetIndex));
        row.parameter_budget = config.predictor_parameter_budget;
        row.MAE = mean(abs(error));
        row.RMSE = sqrt(mean(error.^2));
        row.mean_relative_abs_error_percent = mean( ...
            100 * abs(error) ./ max(abs(y), eps));
        summaryRows(end + 1, 1) = row; %#ok<AGROW>
    end
end
summary = summaryRows;
prediction = struct( ...
    'peak_mV', predictions{1}, ...
    'IAE_Vs', predictions{2}, ...
    'model_names', models, ...
    'fold', fold);
end

function prediction = fitPredict(trainX, trainY, testX, dimension, lambda)
mu = mean(trainX, 1);
sigma = std(trainX, 0, 1);
sigma(sigma <= eps) = 1;
trainZ = (trainX - mu) ./ sigma;
testZ = (testX - mu) ./ sigma;
[~, ~, vectors] = svd(trainZ, 'econ');
assert(size(vectors, 2) >= dimension, ...
    'TransientI4:BPredictorBudget', ...
    'A predictor cannot supply the fixed latent dimension.');
vectors = vectors(:, 1:dimension);
trainScore = trainZ * vectors;
testScore = testZ * vectors;
yMean = mean(trainY);
yScale = std(trainY);
if yScale <= eps
    yScale = 1;
end
y = (trainY - yMean) / yScale;
design = [ones(size(trainScore, 1), 1), trainScore];
ridge = diag([0, lambda * ones(1, dimension)]);
beta = (design' * design + ridge) \ (design' * y);
prediction = ([ones(size(testScore, 1), 1), testScore] * beta) * ...
    yScale + yMean;
end

function row = emptyAblation()
row = struct( ...
    'case_id', "", 'group_id', "", 'fold', 0, ...
    'predictor', "", 'target', "", 'observed', 0, ...
    'predicted', 0, 'absolute_error', 0, ...
    'relative_error_percent', 0, 'parameter_budget', 0);
end

function row = emptyPredictorSummary()
row = struct('predictor', '', 'target', '', 'parameter_budget', 0, ...
    'MAE', 0, 'RMSE', 0, 'mean_relative_abs_error_percent', 0);
end

function statistics = causalStatistics(pairs, prediction, cases, ...
        thresholds, config)
statistics = struct();
statistics.bootstrap_count = thresholds.bootstrap_count;
statistics.alpha = thresholds.alpha;
statistics.peak_practical_effect_mV = ...
    thresholds.peak_practical_effect_mV;
statistics.IAE_practical_effect_percent = ...
    thresholds.IAE_practical_effect_percent;
statistics.matched_peak_effect = bootstrapInterval( ...
    pairs.peak_effect_mV, thresholds.bootstrap_count, ...
    thresholds.alpha, config.bootstrap_seed + 1);
statistics.matched_IAE_effect_percent = bootstrapInterval( ...
    pairs.IAE_effect_percent, thresholds.bootstrap_count, ...
    thresholds.alpha, config.bootstrap_seed + 2);

peakObserved = 1e3 * cases.first_peak_deviation_V;
peakErrorPhys = abs(prediction.peak_mV(:, 1) - peakObserved);
peakErrorFull = abs(prediction.peak_mV(:, 3) - peakObserved);
iaeObserved = cases.IAE_Vs;
iaeErrorPhys = 100 * abs(prediction.IAE_Vs(:, 1) - iaeObserved) ./ ...
    max(abs(iaeObserved), eps);
iaeErrorFull = 100 * abs(prediction.IAE_Vs(:, 3) - iaeObserved) ./ ...
    max(abs(iaeObserved), eps);
group = string(cases.snapshot_case_id) + "|" + ...
    string(cases.transition_id);
statistics.P_FULL_minus_P_PHYS_peak_MAE_improvement_mV = ...
    groupedBootstrapInterval(peakErrorPhys - peakErrorFull, group, ...
    thresholds.bootstrap_count, thresholds.alpha, ...
    config.bootstrap_seed + 3);
statistics.P_FULL_minus_P_PHYS_IAE_error_improvement_percent_points = ...
    groupedBootstrapInterval(iaeErrorPhys - iaeErrorFull, group, ...
    thresholds.bootstrap_count, thresholds.alpha, ...
    config.bootstrap_seed + 4);
statistics.peak_equivalence_supported = ...
    statistics.matched_peak_effect.upper_one_sided_95 < ...
    thresholds.peak_practical_effect_mV;
statistics.IAE_equivalence_supported = ...
    statistics.matched_IAE_effect_percent.upper_one_sided_95 < ...
    thresholds.IAE_practical_effect_percent;
statistics.peak_material_effect_supported = ...
    statistics.matched_peak_effect.lower_one_sided_95 > ...
    thresholds.peak_practical_effect_mV;
statistics.IAE_material_effect_supported = ...
    statistics.matched_IAE_effect_percent.lower_one_sided_95 > ...
    thresholds.IAE_practical_effect_percent;
statistics.peak_predictive_gain_supported = ...
    statistics.P_FULL_minus_P_PHYS_peak_MAE_improvement_mV. ...
        lower_one_sided_95 > 0;
statistics.IAE_predictive_gain_supported = ...
    statistics.P_FULL_minus_P_PHYS_IAE_error_improvement_percent_points. ...
        lower_one_sided_95 > 0;
end

function state = classifyScientificState(pairSummary, statistics, config)
if ~pairSummary.data_quality_pass || ...
        pairSummary.matched_pair_count < config.minimum_matched_pair_count
    state = 'INCONCLUSIVE';
elseif (statistics.peak_material_effect_supported && ...
        statistics.peak_predictive_gain_supported) || ...
        (statistics.IAE_material_effect_supported && ...
        statistics.IAE_predictive_gain_supported)
    state = 'MATERIAL';
elseif statistics.peak_equivalence_supported && ...
        statistics.IAE_equivalence_supported
    state = 'NOT_MATERIAL';
else
    state = 'INCONCLUSIVE';
end
end

function interval = bootstrapInterval(values, count, alpha, seed)
values = values(isfinite(values));
if isempty(values)
    interval = emptyInterval();
    return;
end
stream = RandStream('mt19937ar', 'Seed', seed);
estimates = zeros(count, 1);
for index = 1:count
    rows = randi(stream, numel(values), numel(values), 1);
    estimates(index) = mean(values(rows));
end
interval = makeInterval(mean(values), estimates, alpha, numel(values));
end

function interval = groupedBootstrapInterval(values, groups, count, ...
        alpha, seed)
groupNames = unique(groups, 'stable');
stream = RandStream('mt19937ar', 'Seed', seed);
estimates = zeros(count, 1);
for index = 1:count
    selected = randi(stream, numel(groupNames), numel(groupNames), 1);
    total = 0;
    sampleCount = 0;
    for groupIndex = 1:numel(selected)
        groupValues = values(groups == groupNames(selected(groupIndex)));
        total = total + sum(groupValues);
        sampleCount = sampleCount + numel(groupValues);
    end
    estimates(index) = total / sampleCount;
end
interval = makeInterval(mean(values), estimates, alpha, ...
    numel(groupNames));
end

function interval = makeInterval(estimate, samples, alpha, sampleCount)
samples = sort(samples);
interval = struct( ...
    'estimate', estimate, ...
    'lower_95', percentile(samples, alpha / 2), ...
    'upper_95', percentile(samples, 1 - alpha / 2), ...
    'lower_one_sided_95', percentile(samples, alpha), ...
    'upper_one_sided_95', percentile(samples, 1 - alpha), ...
    'sample_or_group_count', sampleCount);
end

function interval = emptyInterval()
interval = struct( ...
    'estimate', NaN, 'lower_95', NaN, 'upper_95', NaN, ...
    'lower_one_sided_95', NaN, 'upper_one_sided_95', NaN, ...
    'sample_or_group_count', 0);
end

function value = percentile(sortedValues, probability)
if isscalar(sortedValues)
    value = sortedValues(1);
    return;
end
position = 1 + (numel(sortedValues) - 1) * probability;
lower = floor(position);
upper = ceil(position);
weight = position - lower;
value = sortedValues(lower) * (1 - weight) + ...
    sortedValues(upper) * weight;
end

function writeCausalityFigure(path, pairs, summary, thresholds)
figureHandle = figure('Visible', 'off', 'Color', 'white', ...
    'Position', [100 100 1200 780]);
tiledlayout(2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
nexttile;
scatter(pairs.event_distance, pairs.peak_effect_mV, 32, ...
    pairs.physical_distance, 'filled');
yline(thresholds.peak_practical_effect_mV, '--r');
xlabel('event-state distance'); ylabel('|\Delta peak| (mV)');
title('Reachable matched pairs: peak'); grid on; colorbar;
nexttile;
scatter(pairs.event_distance, pairs.IAE_effect_percent, 32, ...
    pairs.physical_distance, 'filled');
yline(thresholds.IAE_practical_effect_percent, '--r');
xlabel('event-state distance'); ylabel('|\Delta IAE| (%)');
title('Reachable matched pairs: IAE'); grid on; colorbar;
nexttile;
mask = strcmp({summary.target}, 'PEAK_MV');
bar([summary(mask).MAE]);
set(gca, 'XTickLabel', {summary(mask).predictor});
ylabel('MAE (mV)'); title('Grouped CV peak predictor'); grid on;
nexttile;
mask = strcmp({summary.target}, 'IAE_VS');
bar([summary(mask).mean_relative_abs_error_percent]);
set(gca, 'XTickLabel', {summary(mask).predictor});
ylabel('mean absolute error (%)');
title('Grouped CV IAE predictor'); grid on;
temporaryPath = [tempname(fileparts(path)) '.png'];
exportgraphics(figureHandle, temporaryPath, 'Resolution', 160);
close(figureHandle);
[ok, message] = movefile(temporaryPath, path, 'f');
assert(ok, 'TransientI4:BPngCommit', ...
    'Cannot commit B PNG %s: %s', path, message);
end

function pass = matchedConstraintsPass(pairs)
if isempty(pairs)
    pass = false;
    return;
end
pass = all(pairs.case_a ~= pairs.case_b) && ...
    all(pairs.snapshot_a ~= pairs.snapshot_b);
end

function limitation = scientificLimitation(state, pairSummary, ...
        statistics, config)
if ~strcmp(state, 'INCONCLUSIVE')
    limitation = '';
elseif ~pairSummary.data_quality_pass
    limitation = sprintf('Only %d matched pairs; fixed minimum is %d.', ...
        pairSummary.matched_pair_count, config.minimum_matched_pair_count);
elseif ~(statistics.peak_equivalence_supported && ...
        statistics.IAE_equivalence_supported)
    limitation = ['Equivalence is not supported for both peak and IAE, ' ...
        'while the material-effect plus predictive-gain rule also fails.'];
else
    limitation = 'Scientific classification remains inconclusive.';
end
end

function cases = smokeSubset(cases)
group = string(cases.snapshot_case_id) + "|" + ...
    string(cases.transition_id);
keep = false(height(cases), 1);
transitions = unique(cases.transition_id, 'stable');
for index = 1:numel(transitions)
    mask = cases.transition_id == transitions(index);
    names = unique(group(mask), 'sorted');
    selected = names(1:min(5, numel(names)));
    keep = keep | ismember(group, selected);
end
cases = cases(keep, :);
assert(height(cases) == 40, 'TransientI4:BSmokeCardinality', ...
    'B smoke must contain 40 grouped cases.');
end

function validateCaseCatalog(cases)
required = {'case_id', 'transition_id', 'initial_load_A', ...
    'final_load_A', 'slew_A_per_us', 'snapshot_case_id', ...
    'fsm_state', 'q_pattern', 'first_peak_deviation_V', 'IAE_Vs', ...
    'case_mat', 'case_mat_sha256', 'case_mat_bytes', 'pass'};
assert(height(cases) == 160 && ...
    all(ismember(required, cases.Properties.VariableNames)) && ...
    numel(unique(cases.case_id)) == 160 && all(cases.pass), ...
    'TransientI4:BCaseCatalog', ...
    'B requires the final 160-case i3 catalog.');
end

function report = readFinal(path, label)
assert(isfile(path), 'TransientI4:BMissingResult', ...
    '%s is missing: %s', label, path);
report = jsondecode(fileread(path));
assert(strcmp(report.lifecycle_state, 'FINAL'), ...
    'TransientI4:BNonFinalResult', '%s is not FINAL.', label);
end

function value = maximumOrNaN(values)
if isempty(values)
    value = NaN;
else
    value = max(values);
end
end

function value = minimumOrNaN(values)
if isempty(values)
    value = NaN;
else
    value = min(values);
end
end

function atomicWriteTable(path, value)
temporaryPath = [tempname(fileparts(path)) '.csv'];
cleanup = onCleanup(@() deleteIfPresent(temporaryPath));
writetable(value, temporaryPath, 'FileType', 'text');
[ok, message] = movefile(temporaryPath, path, 'f');
assert(ok, 'TransientI4:BCsvCommit', ...
    'Cannot commit CSV %s: %s', path, message);
clear cleanup;
end

function deleteIfPresent(path)
if isfile(path)
    delete(path);
end
end

function value = artifact(projectRoot, path, identity)
root = strrep(char(java.io.File(projectRoot).getCanonicalPath()), '\', '/');
canonical = strrep(char(java.io.File(path).getCanonicalPath()), '\', '/');
prefix = [root '/'];
assert(startsWith(lower(canonical), lower(prefix)), ...
    'TransientI4:BForeignArtifact', 'B artifact is outside the project.');
value = struct( ...
    'path', extractAfter(canonical, strlength(prefix)), ...
    'sha256', identity.sha256, 'bytes', identity.bytes);
end

function valid = isScalarLogicalLike(value)
valid = (islogical(value) || isnumeric(value)) && isscalar(value);
end

function printMarkers(report, cacheHit)
fprintf('TRANSIENT_I4_B_CACHE_HIT=%d\n', cacheHit);
fprintf('TRANSIENT_I4_B_CASE_COUNT=%d\n', report.source_case_count);
fprintf('TRANSIENT_I4_B_MATCHED_PAIR_COUNT=%d\n', ...
    report.pair_summary.matched_pair_count);
fprintf('TRANSIENT_I4_B_EVENT_PHASE_STATE=%s\n', ...
    report.event_phase_causality_state);
fprintf('TRANSIENT_I4_B_EXECUTION_PASS=%d\n', report.pass);
end
