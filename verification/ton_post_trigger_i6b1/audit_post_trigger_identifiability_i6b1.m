function report = audit_post_trigger_identifiability_i6b1(options)
%AUDIT_POST_TRIGGER_IDENTIFIABILITY_I6B1 Audit aliases per window/split.

arguments
    options.Smoke (1, 1) logical = false
end

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
suffix = ternary(options.Smoke, '_smoke', '');
featurePath = fullfile(paths.results_dir, ...
    ['post_trigger_observation_features' suffix '.csv']);
assert(isfile(featurePath), 'i6b1:ObservationFeatureFileMissing', ...
    'Post-trigger observation features are missing.');
features = readtable(featurePath, Delimiter=',', TextType='string', ...
    VariableNamingRule='preserve');
states = readtable(paths.i6a_state_summary, Delimiter=',', ...
    TextType='string', VariableNamingRule='preserve');
decision = readtable(paths.i6a_decision_pairs, Delimiter=',', ...
    TextType='string', VariableNamingRule='preserve');
features.state_id = string(features.state_id);
features.split = string(features.split);
states.state_id = string(states.state_id);
decision.state_id = string(decision.state_id);
decision.safe_mask = logicalColumn(decision.safe_mask, 'safe_mask');
states.best_label_available = logicalColumn( ...
    states.best_label_available, 'best_label_available');
states.trigger_feature_quality_pass = logicalColumn( ...
    states.trigger_feature_quality_pass, ...
    'trigger_feature_quality_pass');

labels = states(:, {'state_id', 'domain', 'best_label_available', ...
    'best_ton_label', 'best_objective_score'});
features = innerjoin(features, labels, Keys='state_id');
quality = logicalColumn(features.trigger_feature_quality_pass, ...
    'trigger_feature_quality_pass');
features = features(quality, :);
eligible = string(features.domain) == "CONTROLLABLE_DOMAIN" & ...
    features.best_label_available;
assert(any(eligible), 'i6b1:NoEligibleObservationStates', ...
    'No controllable post-trigger observation state is eligible.');

requiredOnline = string(config.allowed_online_features(:));
assert(all(ismember(requiredOnline, ...
    string(features.Properties.VariableNames))), ...
    'i6b1:ObservationOnlineSchemaMismatch', ...
    'Observation table is missing an allowed online feature.');
assert(all(isfinite(features{:, cellstr(requiredOnline)}), 'all'), ...
    'i6b1:ObservationOnlineFeatureNonFinite', ...
    'An allowed online feature is non-finite.');
assertCompleteDecisionMatrix(decision, config.ton_codebook);

windows = unique(features.window_ticks, 'sorted').';
assert(isequal(windows, config.observation_windows_ticks), ...
    'i6b1:ObservationWindowSetMismatch', ...
    'Observation features do not contain the frozen window set.');
if options.Smoke
    splits = unique(features.split, 'stable');
else
    splits = ["TRAIN"; "TEST_HELD_OUT"; "OOD"];
end
metricRows = repmat(emptyMetricRow(), ...
    numel(windows) * numel(splits), 1);
classParts = cell(numel(metricRows), 1);
rowIndex = 0;
for windowIndex = 1:numel(windows)
    for splitIndex = 1:numel(splits)
        rowIndex = rowIndex + 1;
        splitMask = features.window_ticks == windows(windowIndex) & ...
            features.split == splits(splitIndex);
        splitMembers = features(splitMask, :);
        assert(~isempty(splitMembers), 'i6b1:EmptyWindowSplit', ...
            'Window %d split %s has no eligible states.', ...
            windows(windowIndex), splits(splitIndex));
        memberEligible = string(splitMembers.domain) == ...
            "CONTROLLABLE_DOMAIN" & ...
            splitMembers.best_label_available;
        oracleAvailable = any(memberEligible);
        if oracleAvailable
            members = splitMembers(memberEligible, :);
            oracleStatus = "PASS";
        else
            members = splitMembers;
            oracleStatus = "NOT_APPLICABLE_NO_SAFE_ORACLE";
        end
        members.observation_key = composeObservationKey( ...
            members, requiredOnline);
        [groupIndex, keys] = findgroups(members.observation_key);
        keys = string(keys);
        rows = repmat(emptyAliasRow(), numel(keys), 1);
        for classIndex = 1:numel(keys)
            if oracleAvailable
                rows(classIndex) = analyzeAliasClass( ...
                    classIndex, windows(windowIndex), ...
                    splits(splitIndex), keys(classIndex), ...
                    members(groupIndex == classIndex, :), ...
                    decision, config);
            else
                rows(classIndex) = analyzeUnlabelledAliasClass( ...
                    classIndex, windows(windowIndex), ...
                    splits(splitIndex), keys(classIndex), ...
                    members(groupIndex == classIndex, :), ...
                    decision, config, oracleStatus);
            end
        end
        classes = struct2table(rows, AsArray=true);
        classes = sortrows(classes, ...
            {'oracle_conflict', 'state_count', ...
            'mean_irreducible_regret'}, ...
            {'descend', 'descend', 'descend'}, ...
            MissingPlacement='last');
        classParts{rowIndex} = classes;
        metricRows(rowIndex) = summarizeClasses( ...
            windows(windowIndex), splits(splitIndex), ...
            members, classes, height(splitMembers), ...
            oracleAvailable, oracleStatus);
    end
end

function row = analyzeUnlabelledAliasClass(classIndex, windowTicks, ...
        split, key, members, decision, config, oracleStatus)
memberIds = string(members.state_id);
memberDecision = decision(ismember(decision.state_id, memberIds), :);
nStates = height(members);
nCodes = numel(config.ton_codebook);
assert(height(memberDecision) == nStates * nCodes, ...
    'i6b1:IncompleteUnlabelledAliasActionMatrix', ...
    'Unlabelled alias class lacks a complete frozen action matrix.');
safeMatrix = false(nStates, nCodes);
for stateIndex = 1:nStates
    for codeIndex = 1:nCodes
        mask = memberDecision.state_id == memberIds(stateIndex) & ...
            memberDecision.candidate_NQ == config.ton_codebook(codeIndex);
        assert(nnz(mask) == 1, 'i6b1:UnlabelledStateActionMultiplicity', ...
            'An unlabelled state-action pair is missing or duplicated.');
        safeMatrix(stateIndex, codeIndex) = memberDecision.safe_mask(mask);
    end
end
commonSafe = all(safeMatrix, 1);
row = emptyAliasRow();
row.alias_class_id = classIndex;
row.window_ticks = windowTicks;
row.split = split;
row.observation_key = key;
row.state_count = nStates;
row.state_id_set = joinSet(memberIds);
row.oracle_metric_available = false;
row.oracle_metric_status = oracleStatus;
row.common_safe_ton_count = nnz(commonSafe);
row.common_safe_ton_set = joinNumericSet( ...
    config.ton_codebook(commonSafe));
row.representative_state_id = memberIds(1);
end
metrics = struct2table(metricRows, AsArray=true);
metrics = sortrows(metrics, {'window_ticks', 'split'});
classes = vertcat(classParts{:});

metricsPath = fullfile(paths.results_dir, ...
    ['post_trigger_identifiability_by_window' suffix '.csv']);
classesPath = fullfile(paths.results_dir, ...
    ['post_trigger_alias_classes_by_window' suffix '.csv']);
summaryPath = fullfile(paths.results_dir, ...
    ['post_trigger_identifiability_summary' suffix '.json']);
writetable(metrics, metricsPath);
i6b1_write_text(metricsPath, fileread(metricsPath));
writetable(classes, classesPath);
i6b1_write_text(classesPath, fileread(classesPath));

report = struct();
report.schema_version = 'i6b1.identifiability_by_window.v1';
report.execution_status = 'PASS';
report.scientific_status = 'DIAGNOSTIC_ONLY_PENDING_SELECTION';
report.first_execution_failure = 'NONE';
report.first_scientific_failure = 'NONE';
report.smoke = options.Smoke;
report.trigger_mode = config.trigger_mode;
report.oracle_label_semantics = [ ...
    'Frozen zero-delay i6A oracle labels are used only to select ' ...
    'positive windows worth real delayed-action simulation.'];
report.selection_leakage_guard = ...
    'Metrics are formed independently per split; only TRAIN may select.';
report.metrics = table2struct(metrics);
report.metric_row_count = height(metrics);
report.alias_class_row_count = height(classes);
report.generated_utc = utcNow();
report.pass = true;
i6b1_write_json(summaryPath, report);
fprintf('I6B1_IDENTIFIABILITY_METRIC_ROWS=%d\n', height(metrics));
fprintf('I6B1_IDENTIFIABILITY_AUDIT=PASS\n');
end

function key = composeObservationKey(rows, featureNames)
components = strings(height(rows), numel(featureNames));
for index = 1:numel(featureNames)
    components(:, index) = string(rows.(featureNames(index)));
end
key = join(components, '|', 2);
end

function row = analyzeAliasClass(classIndex, windowTicks, split, ...
        key, members, decision, config)
memberIds = string(members.state_id);
memberDecision = decision(ismember(decision.state_id, memberIds), :);
nStates = height(members);
nCodes = numel(config.ton_codebook);
assert(height(memberDecision) == nStates * nCodes, ...
    'i6b1:IncompleteAliasActionMatrix', ...
    'Alias class does not contain one row per state and Ton code.');
safeMatrix = false(nStates, nCodes);
objectiveMatrix = NaN(nStates, nCodes);
for stateIndex = 1:nStates
    for codeIndex = 1:nCodes
        mask = memberDecision.state_id == memberIds(stateIndex) & ...
            memberDecision.candidate_NQ == config.ton_codebook(codeIndex);
        assert(nnz(mask) == 1, 'i6b1:StateActionMultiplicity', ...
            'A state-action pair is missing or duplicated.');
        safeMatrix(stateIndex, codeIndex) = ...
            memberDecision.safe_mask(mask);
        objectiveMatrix(stateIndex, codeIndex) = ...
            memberDecision.objective_score(mask);
    end
end
commonSafe = all(safeMatrix, 1);
bestCommonTon = NaN;
meanRegret = NaN;
maxRegret = NaN;
if any(commonSafe)
    commonIndices = find(commonSafe);
    meanObjective = mean(objectiveMatrix(:, commonIndices), 1);
    [~, localIndex] = min(meanObjective);
    selectedIndex = commonIndices(localIndex);
    bestCommonTon = config.ton_codebook(selectedIndex);
    regret = objectiveMatrix(:, selectedIndex) - ...
        members.best_objective_score;
    assert(all(regret >= -config.numerical_tolerance), ...
        'i6b1:NegativeIrreducibleRegret', ...
        'A common-action objective is below a frozen oracle.');
    meanRegret = mean(max(regret, 0));
    maxRegret = max(max(regret, 0));
end
oracleTons = unique(members.best_ton_label, 'sorted');
row = emptyAliasRow();
row.alias_class_id = classIndex;
row.window_ticks = windowTicks;
row.split = split;
row.observation_key = key;
row.state_count = nStates;
row.state_id_set = joinSet(memberIds);
row.oracle_ton_set = joinNumericSet(oracleTons);
row.oracle_conflict = numel(oracleTons) >= 2;
row.common_safe_ton_count = nnz(commonSafe);
row.common_safe_ton_set = joinNumericSet( ...
    config.ton_codebook(commonSafe));
row.best_common_ton = bestCommonTon;
row.mean_irreducible_regret = meanRegret;
row.max_irreducible_regret = maxRegret;
row.representative_state_id = memberIds(1);
end

function row = summarizeClasses(windowTicks, split, members, classes, ...
        splitTotalStateCount, oracleAvailable, oracleStatus)
multiState = classes.state_count > 1;
conflicting = classes.oracle_conflict;
row = emptyMetricRow();
row.window_ticks = windowTicks;
row.window_ns = members.window_ns(1);
row.split = split;
row.audited_state_count = height(members);
row.split_total_state_count = splitTotalStateCount;
row.excluded_state_count = splitTotalStateCount - height(members);
row.oracle_metric_available = oracleAvailable;
row.oracle_metric_status = oracleStatus;
row.observation_class_count = height(classes);
row.multi_state_alias_class_count = nnz(multiState);
row.no_common_safe_alias_class_count = nnz( ...
    classes.common_safe_ton_count == 0);
if oracleAvailable
    row.oracle_conflict_class_count = nnz(conflicting);
    row.conflicting_state_count = sum(classes.state_count(conflicting));
    row.weighted_irreducible_regret_all_aliases = weightedMean( ...
        classes.mean_irreducible_regret, classes.state_count, 0);
    row.weighted_irreducible_regret_multi_state_aliases = weightedMean( ...
        classes.mean_irreducible_regret(multiState), ...
        classes.state_count(multiState), 0);
    row.weighted_irreducible_regret_conflicting_aliases = weightedMean( ...
        classes.mean_irreducible_regret(conflicting), ...
        classes.state_count(conflicting), 0);
else
    row.oracle_conflict_class_count = NaN;
    row.conflicting_state_count = NaN;
    row.weighted_irreducible_regret_all_aliases = NaN;
    row.weighted_irreducible_regret_multi_state_aliases = NaN;
    row.weighted_irreducible_regret_conflicting_aliases = NaN;
end
end

function assertCompleteDecisionMatrix(decision, codebook)
assert(all(ismember(decision.candidate_NQ, codebook)), ...
    'i6b1:CandidateOutsideCodebook', ...
    'A frozen decision candidate is outside the codebook.');
keys = decision.state_id + '|' + string(decision.candidate_NQ);
assert(numel(unique(keys)) == height(decision), ...
    'i6b1:DuplicateFrozenDecisionPair', ...
    'Frozen i6A decision pairs contain duplicates.');
end

function values = logicalColumn(input, name)
if islogical(input)
    values = input;
elseif isnumeric(input)
    assert(all(ismember(input, [0 1])), ...
        'i6b1:LogicalColumnValue', '%s must contain only 0/1.', name);
    values = logical(input);
else
    text = lower(strip(string(input)));
    assert(all(ismember(text, ["0", "1", "false", "true"])), ...
        'i6b1:LogicalColumnText', '%s has invalid logical text.', name);
    values = text == "1" | text == "true";
end
end

function value = weightedMean(values, weights, emptyValue)
valid = isfinite(values) & isfinite(weights) & weights > 0;
if any(valid)
    value = sum(values(valid) .* weights(valid)) / sum(weights(valid));
else
    value = emptyValue;
end
end

function text = joinSet(values)
text = strjoin(sort(unique(string(values))), ';');
end

function text = joinNumericSet(values)
values = unique(values(isfinite(values)), 'sorted');
text = strjoin(string(values(:).'), ';');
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
    'weighted_irreducible_regret_conflicting_aliases', 0);
end

function row = emptyAliasRow()
row = struct('alias_class_id', 0, 'window_ticks', 0, ...
    'split', "", 'observation_key', "", 'state_count', 0, ...
    'state_id_set', "", 'oracle_ton_set', "", ...
    'oracle_conflict', false, 'oracle_metric_available', true, ...
    'oracle_metric_status', "PASS", 'common_safe_ton_count', 0, ...
    'common_safe_ton_set', "", 'best_common_ton', NaN, ...
    'mean_irreducible_regret', NaN, ...
    'max_irreducible_regret', NaN, ...
    'representative_state_id', "");
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
