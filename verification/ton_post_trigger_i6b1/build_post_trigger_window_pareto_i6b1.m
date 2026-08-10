function report = build_post_trigger_window_pareto_i6b1()
%BUILD_POST_TRIGGER_WINDOW_PARETO_I6B1 Compare d=0 and delayed windows.

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
positivePath = fullfile(paths.results_dir, ...
    'post_trigger_safety_dataset.csv');
featurePath = fullfile(paths.results_dir, ...
    'post_trigger_observation_features.csv');
matrixSummaryPath = fullfile(paths.results_dir, ...
    'post_trigger_matrix_summary.json');
zeroEquivalencePath = fullfile(paths.results_dir, ...
    'post_trigger_zero_window_equivalence.json');
safetySummaryPath = fullfile(paths.results_dir, ...
    'post_trigger_safety_closure.json');
assert(isfile(positivePath) && isfile(featurePath) && ...
    isfile(matrixSummaryPath) && isfile(zeroEquivalencePath) && ...
    isfile(safetySummaryPath), 'i6b1:ParetoInputMissing', ...
    'Formal delayed safety, observation, or matrix evidence is missing.');

positive = readtable(positivePath, Delimiter=',', TextType='string', ...
    VariableNamingRule='preserve');
zero = readtable(paths.i6a_safe_mask, Delimiter=',', ...
    TextType='string', VariableNamingRule='preserve');
features = readtable(featurePath, Delimiter=',', TextType='string', ...
    VariableNamingRule='preserve');
matrixSummary = jsondecode(fileread(matrixSummaryPath));
zeroEquivalence = jsondecode(fileread(zeroEquivalencePath));
safetySummary = jsondecode(fileread(safetySummaryPath));
assert(strcmp(matrixSummary.execution_status, 'PASS'), ...
    'i6b1:ParetoMatrixNotPass', ...
    'Pareto analysis requires delayed matrix execution PASS.');
assert(zeroEquivalence.pass && ...
    zeroEquivalence.mismatch_count == 0, ...
    'i6b1:ParetoZeroEquivalenceNotPass', ...
    'Pareto analysis requires exact d=0 frozen equivalence.');
assert(strcmp(safetySummary.execution_status, 'PASS'), ...
    'i6b1:ParetoSafetyExecutionNotPass', ...
    'Pareto analysis requires safety closure execution PASS.');
positive = normalizeDecision(positive, false, config);
zero = normalizeDecision(zero, true, config);
decision = [zero; positive];
features.state_id = string(features.state_id);
features.split = string(features.split);
online = string(config.allowed_online_features(:));

windows = unique(decision.window_ticks, 'sorted').';
splits = ["TRAIN", "TEST_HELD_OUT", "OOD"];
metricRows = repmat(emptyMetricRow(), numel(windows) * numel(splits), 1);
classParts = cell(numel(metricRows), 1);
rowIndex = 0;
for windowIndex = 1:numel(windows)
    stateSummary = buildStateOracle(decision( ...
        decision.window_ticks == windows(windowIndex), :));
    windowFeatures = features(features.window_ticks == ...
        windows(windowIndex), :);
    allMembers = innerjoin(windowFeatures, stateSummary, Keys='state_id');
    for splitIndex = 1:numel(splits)
        rowIndex = rowIndex + 1;
        splitMembers = allMembers( ...
            allMembers.split == splits(splitIndex), :);
        assert(~isempty(splitMembers), 'i6b1:ParetoSplitEmpty', ...
            'Window %d split %s has no state.', ...
            windows(windowIndex), splits(splitIndex));
        memberEligible = splitMembers.best_label_available & ...
            splitMembers.domain == "CONTROLLABLE_DOMAIN";
        oracleAvailable = any(memberEligible);
        if oracleAvailable
            selected = splitMembers(memberEligible, :);
            oracleStatus = "PASS";
        else
            selected = splitMembers;
            oracleStatus = "NOT_APPLICABLE_NO_SAFE_ORACLE";
        end
        selected.observation_key = composeObservationKey(selected, online);
        [groupIndex, keys] = findgroups(selected.observation_key);
        keys = string(keys);
        classRows = repmat(emptyAliasRow(), numel(keys), 1);
        for classIndex = 1:numel(keys)
            if oracleAvailable
                classRows(classIndex) = analyzeClass(classIndex, ...
                    windows(windowIndex), splits(splitIndex), ...
                    keys(classIndex), selected( ...
                    groupIndex == classIndex, :), decision, config);
            else
                classRows(classIndex) = analyzeUnlabelledClass( ...
                    classIndex, windows(windowIndex), ...
                    splits(splitIndex), keys(classIndex), ...
                    selected(groupIndex == classIndex, :), ...
                    decision, config, oracleStatus);
            end
        end
        classes = struct2table(classRows, AsArray=true);
        classParts{rowIndex} = classes;
        metricRows(rowIndex) = summarizeWindowSplit( ...
            windows(windowIndex), splits(splitIndex), selected, ...
            classes, decision, height(splitMembers), ...
            oracleAvailable, oracleStatus, config);
    end
end
metrics = struct2table(metricRows, AsArray=true);
metrics = sortrows(metrics, {'window_ticks', 'split'});
classes = vertcat(classParts{:});
train = metrics(metrics.split == "TRAIN", :);
train = sortrows(train, 'window_ticks');
baseline = train(train.window_ticks == 0, :);
train.observation_delay_penalty_vs_d0 = ...
    train.mean_oracle_objective - baseline.mean_oracle_objective;
train.pareto_member = false(height(train), 1);
eligible = train.safety_closure_state == "PASS";
dimensions = [train.window_ticks, train.mean_oracle_objective, ...
    train.weighted_irreducible_regret_conflicting_aliases, ...
    train.oracle_conflict_class_count];
for index = find(eligible).'
    other = find(eligible);
    dominates = all(dimensions(other, :) <= dimensions(index, :), 2) & ...
        any(dimensions(other, :) < dimensions(index, :), 2);
    train.pareto_member(index) = ~any(dominates);
end

metricPath = fullfile(paths.results_dir, ...
    'post_trigger_final_identifiability_by_window.csv');
classPath = fullfile(paths.results_dir, ...
    'post_trigger_final_alias_classes.csv');
paretoPath = fullfile(paths.results_dir, ...
    'post_trigger_window_pareto.csv');
summaryPath = fullfile(paths.results_dir, ...
    'post_trigger_window_pareto.json');
writetable(metrics, metricPath);
i6b1_write_text(metricPath, fileread(metricPath));
writetable(classes, classPath);
i6b1_write_text(classPath, fileread(classPath));
writetable(train, paretoPath);
i6b1_write_text(paretoPath, fileread(paretoPath));

paretoWindows = train.window_ticks(train.pareto_member).';
positivePareto = paretoWindows(paretoWindows > 0);
if isempty(positivePareto)
    scientificStatus = 'POST_TRIGGER_DELAY_DOMINATES_BENEFIT';
    firstScientificFailure = 'POST_TRIGGER_NO_POSITIVE_PARETO_WINDOW';
else
    positiveTrain = train(train.window_ticks > 0, :);
    nonIncreasing = positiveTrain.oracle_conflict_class_count <= ...
        baseline.oracle_conflict_class_count & ...
        positiveTrain.weighted_irreducible_regret_conflicting_aliases <= ...
        baseline.weighted_irreducible_regret_conflicting_aliases;
    strictGain = positiveTrain.oracle_conflict_class_count < ...
        baseline.oracle_conflict_class_count | ...
        positiveTrain.weighted_irreducible_regret_conflicting_aliases < ...
        baseline.weighted_irreducible_regret_conflicting_aliases;
    if any(nonIncreasing & strictGain)
        scientificStatus = 'POST_TRIGGER_IDENTIFIABILITY_IMPROVED';
    else
        scientificStatus = ...
            'POST_TRIGGER_IDENTIFIABILITY_PARTIALLY_IMPROVED';
    end
    firstScientificFailure = 'NONE';
end
executionPass = all(isfinite(train.mean_oracle_objective)) && ...
    all(isfinite(train.weighted_irreducible_regret_all_aliases));
report = struct();
report.schema_version = 'i6b1.post_trigger_window_pareto.v1';
report.execution_status = ternary(executionPass, ...
    'PASS', 'IMPLEMENTATION_FAIL');
report.scientific_status = scientificStatus;
report.first_execution_failure = ternary(executionPass, 'NONE', ...
    'POST_TRIGGER_PARETO_EXECUTION_FAIL');
report.first_scientific_failure = firstScientificFailure;
report.selection_used_split = 'TRAIN';
report.test_used_for_selection = false;
report.ood_used_for_selection = false;
report.zero_window_equivalence_mismatch_count = ...
    zeroEquivalence.mismatch_count;
report.delayed_matrix_run_key = matrixSummary.run_key;
report.safety_closure_state = safetySummary.safety_closure_state;
report.pareto_dimensions = {'observation_window_ticks', ...
    'TRAIN_mean_oracle_objective', ...
    'TRAIN_weighted_irreducible_regret', ...
    'TRAIN_oracle_conflict_count'};
report.pareto_windows_ticks = paretoWindows;
report.positive_pareto_windows_ticks = positivePareto;
report.train_metrics = table2struct(train);
report.artifacts = struct('metrics_csv', fileIdentity(metricPath), ...
    'classes_csv', fileIdentity(classPath), ...
    'pareto_csv', fileIdentity(paretoPath));
report.generated_utc = utcNow();
report.pass = executionPass;
i6b1_write_json(summaryPath, report);
fprintf('I6B1_PARETO_WINDOWS=%s\n', ...
    strjoin(string(paretoWindows), ','));
assert(executionPass, 'i6b1:ParetoExecutionFail', ...
    'Post-trigger Pareto analysis execution failed.');
end

function tableValue = normalizeDecision(tableValue, isZero, config)
tableValue.state_id = string(tableValue.state_id);
tableValue.group_id = string(tableValue.group_id);
tableValue.transition_group = string(tableValue.transition_group);
if ismember('split', tableValue.Properties.VariableNames)
    tableValue.split = string(tableValue.split);
else
    tableValue.split = assignSplit(tableValue.transition_group, config);
end
tableValue.domain = string(tableValue.domain);
if isZero
    tableValue.window_ticks = zeros(height(tableValue), 1);
    tableValue.window_ns = zeros(height(tableValue), 1);
    tableValue.candidate_NQ = tableValue.ton_nq_cmd;
end
keep = {'state_id', 'group_id', 'transition_group', 'split', ...
    'window_ticks', 'window_ns', 'candidate_NQ', 'objective_score', ...
    'safe_mask', 'actual_safe', 'domain', 'minimum_q_low_ticks', ...
    'minimum_dead_time_s', 'shoot_through_any', ...
    'interface_bypass_detected', 'unknown_count'};
tableValue = tableValue(:, keep);
tableValue.safe_mask = logicalColumn(tableValue.safe_mask);
tableValue.actual_safe = logicalColumn(tableValue.actual_safe);
tableValue.shoot_through_any = logicalColumn( ...
    tableValue.shoot_through_any);
tableValue.interface_bypass_detected = logicalColumn( ...
    tableValue.interface_bypass_detected);
end

function split = assignSplit(groups, config)
split = repmat("TRAIN", size(groups));
split(groups == string(config.test_transition_group)) = "TEST_HELD_OUT";
split(groups == string(config.ood_transition_group)) = "OOD";
end

function summary = buildStateOracle(decision)
stateIds = unique(decision.state_id, 'stable');
rows = repmat(struct('state_id', "", 'domain', "", ...
    'best_label_available', false, 'best_ton_label', NaN, ...
    'best_objective_score', NaN), numel(stateIds), 1);
for index = 1:numel(stateIds)
    selected = decision(decision.state_id == stateIds(index), :);
    safe = selected(selected.safe_mask ~= 0, :);
    code = NaN;
    objective = NaN;
    if ~isempty(safe)
        [objective, best] = min(safe.objective_score);
        code = safe.candidate_NQ(best);
    end
    rows(index) = struct('state_id', stateIds(index), ...
        'domain', selected.domain(1), ...
        'best_label_available', ~isempty(safe), ...
        'best_ton_label', code, 'best_objective_score', objective);
end
summary = struct2table(rows, AsArray=true);
end

function key = composeObservationKey(rows, featureNames)
components = strings(height(rows), numel(featureNames));
for index = 1:numel(featureNames)
    components(:, index) = string(rows.(featureNames(index)));
end
key = join(components, '|', 2);
end

function row = analyzeClass(classIndex, window, split, key, ...
        members, decision, config)
memberIds = string(members.state_id);
rows = decision(decision.window_ticks == window & ...
    ismember(decision.state_id, memberIds), :);
nStates = height(members);
nCodes = numel(config.ton_codebook);
assert(height(rows) == nStates * nCodes, ...
    'i6b1:ParetoAliasMatrixIncomplete', ...
    'A delayed alias class lacks a complete Ton codebook.');
safe = false(nStates, nCodes);
objective = NaN(nStates, nCodes);
for stateIndex = 1:nStates
    for codeIndex = 1:nCodes
        mask = rows.state_id == memberIds(stateIndex) & ...
            rows.candidate_NQ == config.ton_codebook(codeIndex);
        assert(nnz(mask) == 1, 'i6b1:ParetoPairMultiplicity', ...
            'A state-action row is missing or duplicated.');
        safe(stateIndex, codeIndex) = rows.safe_mask(mask);
        objective(stateIndex, codeIndex) = rows.objective_score(mask);
    end
end
commonSafe = all(safe, 1);
meanRegret = NaN;
maxRegret = NaN;
bestCommon = NaN;
if any(commonSafe)
    indices = find(commonSafe);
    [~, local] = min(mean(objective(:, indices), 1));
    selected = indices(local);
    bestCommon = config.ton_codebook(selected);
    regret = objective(:, selected) - members.best_objective_score;
    assert(all(regret >= -config.numerical_tolerance), ...
        'i6b1:ParetoNegativeRegret', ...
        'A common safe action is below the delayed oracle.');
    meanRegret = mean(max(regret, 0));
    maxRegret = max(max(regret, 0));
end
oracleCodes = unique(members.best_ton_label, 'sorted');
row = emptyAliasRow();
row.alias_class_id = classIndex;
row.window_ticks = window;
row.split = split;
row.observation_key = key;
row.state_count = nStates;
row.state_id_set = strjoin(sort(memberIds), ';');
row.oracle_ton_set = strjoin(string(oracleCodes.'), ';');
row.oracle_conflict = numel(oracleCodes) >= 2;
row.oracle_metric_available = true;
row.oracle_metric_status = "PASS";
row.common_safe_ton_count = nnz(commonSafe);
row.common_safe_ton_set = strjoin(string( ...
    config.ton_codebook(commonSafe)), ';');
row.best_common_ton = bestCommon;
row.mean_irreducible_regret = meanRegret;
row.max_irreducible_regret = maxRegret;
end

function row = analyzeUnlabelledClass(classIndex, window, split, key, ...
        members, decision, config, oracleStatus)
memberIds = string(members.state_id);
rows = decision(decision.window_ticks == window & ...
    ismember(decision.state_id, memberIds), :);
nStates = height(members);
nCodes = numel(config.ton_codebook);
assert(height(rows) == nStates * nCodes, ...
    'i6b1:ParetoUnlabelledMatrixIncomplete', ...
    'An unlabelled delayed alias class lacks a complete Ton codebook.');
safe = false(nStates, nCodes);
for stateIndex = 1:nStates
    for codeIndex = 1:nCodes
        mask = rows.state_id == memberIds(stateIndex) & ...
            rows.candidate_NQ == config.ton_codebook(codeIndex);
        assert(nnz(mask) == 1, ...
            'i6b1:ParetoUnlabelledPairMultiplicity', ...
            'An unlabelled state-action row is missing or duplicated.');
        safe(stateIndex, codeIndex) = rows.safe_mask(mask);
    end
end
commonSafe = all(safe, 1);
row = emptyAliasRow();
row.alias_class_id = classIndex;
row.window_ticks = window;
row.split = split;
row.observation_key = key;
row.state_count = nStates;
row.state_id_set = strjoin(sort(memberIds), ';');
row.oracle_metric_available = false;
row.oracle_metric_status = oracleStatus;
row.common_safe_ton_count = nnz(commonSafe);
row.common_safe_ton_set = strjoin(string( ...
    config.ton_codebook(commonSafe)), ';');
end

function row = summarizeWindowSplit(window, split, members, classes, ...
        decision, splitTotalStateCount, oracleAvailable, ...
        oracleStatus, config)
multi = classes.state_count > 1;
conflict = classes.oracle_conflict;
windowRows = decision(decision.window_ticks == window, :);
rows = windowRows(windowRows.split == split, :);
falseSafe = rows.safe_mask & ~rows.actual_safe;
row = emptyMetricRow();
row.window_ticks = window;
row.window_ns = members.window_ns(1);
row.split = split;
row.audited_state_count = height(members);
row.split_total_state_count = splitTotalStateCount;
row.excluded_state_count = splitTotalStateCount - height(members);
row.oracle_metric_available = oracleAvailable;
row.oracle_metric_status = oracleStatus;
row.observation_class_count = height(classes);
row.multi_state_alias_class_count = nnz(multi);
row.no_common_safe_alias_class_count = nnz( ...
    classes.common_safe_ton_count == 0);
if oracleAvailable
    row.oracle_conflict_class_count = nnz(conflict);
    row.conflicting_state_count = sum(classes.state_count(conflict));
    row.weighted_irreducible_regret_all_aliases = weightedMean( ...
        classes.mean_irreducible_regret, classes.state_count, 0);
    row.weighted_irreducible_regret_multi_state_aliases = weightedMean( ...
        classes.mean_irreducible_regret(multi), ...
        classes.state_count(multi), 0);
    row.weighted_irreducible_regret_conflicting_aliases = weightedMean( ...
        classes.mean_irreducible_regret(conflict), ...
        classes.state_count(conflict), 0);
    row.mean_oracle_objective = mean(members.best_objective_score);
else
    row.oracle_conflict_class_count = NaN;
    row.conflicting_state_count = NaN;
    row.weighted_irreducible_regret_all_aliases = NaN;
    row.weighted_irreducible_regret_multi_state_aliases = NaN;
    row.weighted_irreducible_regret_conflicting_aliases = NaN;
    row.mean_oracle_objective = NaN;
end
row.false_safe_count = nnz(falseSafe);
row.abstain_state_count = numel(unique(rows.state_id( ...
    rows.domain ~= "CONTROLLABLE_DOMAIN")));
windowFalseSafe = windowRows.safe_mask & ~windowRows.actual_safe;
engineeringPass = all(isfinite(windowRows.minimum_q_low_ticks)) && ...
    all(windowRows.minimum_q_low_ticks >= ...
    config.minimum_q_low_ticks) && ...
    all(isfinite(windowRows.minimum_dead_time_s)) && ...
    all(windowRows.minimum_dead_time_s >= config.dead_time_s - ...
    config.dead_time_numerical_tolerance_s) && ...
    ~any(windowRows.shoot_through_any) && ...
    ~any(windowRows.interface_bypass_detected) && ...
    all(windowRows.unknown_count == 0);
row.safety_closure_state = string(ternary( ...
    ~any(windowFalseSafe) && engineeringPass, 'PASS', 'MODEL_FAIL'));
end

function value = weightedMean(values, weights, emptyValue)
valid = isfinite(values) & isfinite(weights) & weights > 0;
if any(valid)
    value = sum(values(valid) .* weights(valid)) / sum(weights(valid));
else
    value = emptyValue;
end
end

function values = logicalColumn(input)
if islogical(input)
    values = input;
elseif isnumeric(input)
    values = logical(input);
else
    text = lower(strip(string(input)));
    values = text == "1" | text == "true";
end
end

function row = emptyMetricRow()
row = struct('window_ticks', 0, 'window_ns', 0, 'split', "", ...
    'audited_state_count', 0, 'split_total_state_count', 0, ...
    'excluded_state_count', 0, 'oracle_metric_available', false, ...
    'oracle_metric_status', "", 'observation_class_count', 0, ...
    'multi_state_alias_class_count', 0, ...
    'oracle_conflict_class_count', 0, 'conflicting_state_count', 0, ...
    'no_common_safe_alias_class_count', 0, ...
    'weighted_irreducible_regret_all_aliases', 0, ...
    'weighted_irreducible_regret_multi_state_aliases', 0, ...
    'weighted_irreducible_regret_conflicting_aliases', 0, ...
    'mean_oracle_objective', NaN, 'false_safe_count', 0, ...
    'abstain_state_count', 0, 'safety_closure_state', "");
end

function row = emptyAliasRow()
row = struct('alias_class_id', 0, 'window_ticks', 0, ...
    'split', "", 'observation_key', "", 'state_count', 0, ...
    'state_id_set', "", 'oracle_ton_set', "", ...
    'oracle_conflict', false, 'oracle_metric_available', true, ...
    'oracle_metric_status', "PASS", 'common_safe_ton_count', 0, ...
    'common_safe_ton_set', "", 'best_common_ton', NaN, ...
    'mean_irreducible_regret', NaN, 'max_irreducible_regret', NaN);
end

function identity = fileIdentity(path)
info = dir(path);
identity = struct('path', char(path), ...
    'sha256', i6b1_sha256_file(path), 'bytes', info.bytes);
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
