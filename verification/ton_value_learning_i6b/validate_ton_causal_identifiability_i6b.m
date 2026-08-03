function validation = validate_ton_causal_identifiability_i6b()
%VALIDATE_TON_CAUSAL_IDENTIFIABILITY_I6B Independently verify i6B-0.

config = ton_value_learning_i6b_config();
projectRoot = resolveProjectRoot();
i6aResults = fullfile(projectRoot, config.source_i6a_results_dir);
i6bResults = fullfile(projectRoot, config.results_dir);

decisionPath = fullfile(i6aResults, 'ton_decision_pairs.csv');
statePath = fullfile(i6aResults, 'ton_state_summary.csv');
baselinePath = fullfile(i6aResults, 'ton_policy_baselines.json');
readinessPath = fullfile(i6aResults, 'ton_dataset_readiness.json');
classPath = fullfile(i6bResults, 'ton_causal_alias_classes_i6b.csv');
summaryPath = fullfile(i6bResults, ...
    'ton_causal_identifiability_summary_i6b.json');
reportPath = fullfile(i6bResults, ...
    'TON_CAUSAL_IDENTIFIABILITY_REPORT_I6B.md');
validationPath = fullfile(i6bResults, ...
    'ton_causal_identifiability_validation_i6b.json');

requiredPaths = [string(decisionPath); string(statePath); ...
    string(baselinePath); string(readinessPath); string(classPath); ...
    string(summaryPath); string(reportPath)];
assert(all(arrayfun(@(path) isfile(path), requiredPaths)), ...
    'i6b:ValidationDependencyMissing', ...
    'A required i6A input or generated i6B output is missing.');

decision = readtable(decisionPath, Delimiter=',', TextType='string', ...
    VariableNamingRule='preserve');
states = readtable(statePath, Delimiter=',', TextType='string', ...
    VariableNamingRule='preserve');
classes = readAliasTable(classPath);
summary = jsondecode(fileread(summaryPath));
baselines = jsondecode(fileread(baselinePath));
readiness = jsondecode(fileread(readinessPath));

decision.state_id = string(decision.state_id);
states.state_id = string(states.state_id);
states.transition_group = string(states.transition_group);
states.split = string(states.split);
classes.observation_key = string(classes.observation_key);
classes.state_id_set = string(classes.state_id_set);
classes.oracle_ton_set = string(classes.oracle_ton_set);
classes.common_safe_ton_set = string(classes.common_safe_ton_set);
decision.safe_mask = logicalColumn(decision.safe_mask, 'safe_mask');
bestAvailable = logicalColumn(states.best_label_available, ...
    'best_label_available');
triggerQuality = logicalColumn(states.trigger_feature_quality_pass, ...
    'trigger_feature_quality_pass');
classes.oracle_conflict = logicalColumn(classes.oracle_conflict, ...
    'oracle_conflict');

eligibleMask = string(states.domain) == "CONTROLLABLE_DOMAIN" & ...
    bestAvailable & triggerQuality;
states = states(eligibleMask, :);
states.trigger_feature_quality_pass = triggerQuality(eligibleMask);
states.observation_key = composeObservationKey(states, ...
    config.current_adc_counts_per_A);

requiredAliasColumns = [ ...
    "alias_class_id", "observation_key", "state_count", ...
    "state_id_set", "split_set", "transition_group_set", ...
    "slew_A_per_us_set", "oracle_ton_set", "oracle_conflict", ...
    "common_safe_ton_count", "common_safe_ton_set", ...
    "best_common_ton", "mean_irreducible_regret", ...
    "max_irreducible_regret", "representative_state_id"];
aliasSchemaPass = all(ismember(requiredAliasColumns, ...
    string(classes.Properties.VariableNames)));
assert(aliasSchemaPass, 'i6b:AliasSchemaMismatch', ...
    'Generated alias CSV is missing a required column.');

[recomputed, classMembershipPass] = recomputeClasses( ...
    states, decision, classes, config);
allCandidatesFrozen = all(ismember(decision.candidate_NQ, ...
    config.ton_codebook)) && ...
    isequal(sort(unique(decision.candidate_NQ)).', ...
    sort(config.ton_codebook));

auditPath = fullfile(projectRoot, 'verification', ...
    'ton_value_learning_i6b', ...
    'audit_ton_causal_identifiability_i6b.m');
auditSource = fileread(auditPath);
keyTokens = regexp(auditSource, ...
    '(?s)function key = composeObservationKey\(states\)(.*?)\nend', ...
    'tokens', 'once');
assert(~isempty(keyTokens), 'i6b:ObservationKeyFunctionMissing', ...
    'Cannot locate composeObservationKey in the audit source.');
keySource = lower(string(keyTokens{1}));
forbiddenInKeySource = config.forbidden_online_features(contains( ...
    keySource, lower(config.forbidden_online_features)));
reportedFeatures = string(summary.observation_features);
featureListPass = isequal(sort(reportedFeatures), ...
    sort(config.allowed_online_features));
componentCountPass = all( ...
    count(classes.observation_key, "|") + 1 == ...
    numel(config.allowed_online_features));
forbiddenFeaturePass = isempty(forbiddenInKeySource) && ...
    isempty(intersect(reportedFeatures, ...
    config.forbidden_online_features)) && componentCountPass;

quantizationPass = all(ismember(states.observation_key, ...
    classes.observation_key)) && featureListPass && ...
    summary.current_adc_counts_per_A == ...
    config.current_adc_counts_per_A && ...
    abs(summary.current_feature_quantization_A - ...
    1 / config.current_adc_counts_per_A) <= ...
    config.numerical_tolerance;

regretPass = all(recomputed.regret_nonnegative) && ...
    all(recomputed.mean_regret_matches) && ...
    all(recomputed.max_regret_matches);
conflictPass = all(recomputed.oracle_conflict_matches) && ...
    all(recomputed.oracle_set_matches);
commonSafePass = all(recomputed.common_safe_count_matches) && ...
    all(recomputed.common_safe_set_matches);
bestCommonPass = all(recomputed.best_common_ton_matches);

outputSchemaPass = aliasSchemaPass && ...
    strcmp(summary.schema_version, config.summary_schema_version) && ...
    strcmp(summary.alias_schema_version, config.alias_schema_version) && ...
    isfile(reportPath) && ...
    contains(string(fileread(reportPath)), ...
    string(summary.scientific_status));

[inputHashPass, inputHashDetails] = validateInputHashes( ...
    projectRoot, i6aResults, summary, config);
[inputDiffPaths, protectedDiffPaths] = protectedDiffs( ...
    projectRoot, config);
[treePass, treeDetails] = validateProtectedTrees( ...
    projectRoot, config);
[normativePass, normativeDetails] = validateNormativeHashes( ...
    i6aResults, config);
inputsUnmodifiedPass = isempty(inputDiffPaths) && ...
    isempty(protectedDiffPaths) && treePass && normativePass;

auditedCountPass = height(states) == readiness.controllable_state_count && ...
    summary.audited_state_count == height(states);
classCountPass = height(classes) > 0 && ...
    summary.observation_class_count == height(classes);

checks = repmat(checkTemplate(), 14, 1);
checks(1) = makeCheck(1, 'execution_status_pass', ...
    strcmp(summary.execution_status, 'PASS'), ...
    "summary.execution_status=" + string(summary.execution_status));
checks(2) = makeCheck(2, 'audited_state_count_matches_i6a', ...
    auditedCountPass, sprintf('audited=%d, i6A_controllable=%d', ...
    height(states), readiness.controllable_state_count));
checks(3) = makeCheck(3, 'observation_class_count_positive', ...
    classCountPass, sprintf('classes=%d', height(classes)));
checks(4) = makeCheck(4, 'one_class_per_audited_state', ...
    classMembershipPass, ...
    sprintf('states=%d, class_members=%d', height(states), ...
    sum(classes.state_count)));
checks(5) = makeCheck(5, 'candidate_ton_codebook_frozen', ...
    allCandidatesFrozen, "codebook=" + ...
    strjoin(string(config.ton_codebook), '/'));
checks(6) = makeCheck(6, 'observation_key_excludes_forbidden', ...
    forbiddenFeaturePass, "forbidden_in_key_source=" + ...
    emptyAsNone(forbiddenInKeySource));
checks(7) = makeCheck(7, 'current_quantization_matches_config', ...
    quantizationPass, sprintf('counts_per_A=%d', ...
    config.current_adc_counts_per_A));
checks(8) = makeCheck(8, 'regret_nonnegative_and_recomputed', ...
    regretPass, sprintf('minimum_recomputed_regret=%.15g', ...
    min(recomputed.minimum_regret, [], 'omitnan')));
checks(9) = makeCheck(9, 'oracle_conflict_definition_exact', ...
    conflictPass, sprintf('conflict_classes=%d', ...
    nnz(classes.oracle_conflict)));
checks(10) = makeCheck(10, 'common_safe_intersection_exact', ...
    commonSafePass, sprintf('empty_common_safe_classes=%d', ...
    nnz(classes.common_safe_ton_count == 0)));
checks(11) = makeCheck(11, 'best_common_ton_mean_objective_minimum', ...
    bestCommonPass, 'independent objective-matrix recomputation');
checks(12) = makeCheck(12, 'generated_output_schema_valid', ...
    outputSchemaPass, "summary_schema=" + ...
    string(summary.schema_version));
checks(13) = makeCheck(13, 'i6a_input_hashes_recorded', ...
    inputHashPass, inputHashDetails);
checks(14) = makeCheck(14, 'i6a_inputs_and_protected_trees_unchanged', ...
    inputsUnmodifiedPass, sprintf( ...
    'input_diff=%d, protected_diff=%d, tree_pass=%d, normative_pass=%d', ...
    numel(inputDiffPaths), numel(protectedDiffPaths), treePass, ...
    normativePass));

checkPass = [checks.pass];
firstFailure = "NONE";
if ~all(checkPass)
    firstFailure = string(checks(find(~checkPass, 1)).name);
end

validation = struct();
validation.schema_version = config.validation_schema_version;
validation.validation_status = char(ternary(all(checkPass), ...
    "PASS", "FAIL"));
validation.execution_status = validation.validation_status;
validation.source_i6a_commit = config.source_i6a_commit;
validation.matlab_version = version();
validation.audited_state_count = height(states);
validation.observation_class_count = height(classes);
validation.check_count = numel(checks);
validation.passed_check_count = nnz(checkPass);
validation.checks = checks;
validation.i6a_input_diff_count = numel(inputDiffPaths);
validation.i6a_input_diff_paths = cellstr(inputDiffPaths);
validation.i6a_protected_diff_count = numel(protectedDiffPaths);
validation.i6a_protected_diff_paths = cellstr(protectedDiffPaths);
validation.protected_tree_hashes = treeDetails;
validation.i6a_normative_hashes = normativeDetails;
validation.first_execution_failure = char(firstFailure);
validation.first_scientific_failure = ...
    summary.first_scientific_failure;
validation.scientific_observations = summarizeScientificEvidence( ...
    states, classes, summary, baselines);
validation.generated_utc = utcNow();
validation.pass = all(checkPass);
i6b_write_json(validationPath, validation);

persisted = jsondecode(fileread(validationPath));
assert(strcmp(persisted.schema_version, ...
    config.validation_schema_version), ...
    'i6b:ValidationSchemaWriteFailure', ...
    'Persisted validation JSON has the wrong schema.');
assert(strcmp(persisted.validation_status, ...
    validation.validation_status), ...
    'i6b:ValidationStatusWriteFailure', ...
    'Persisted validation JSON status does not match memory.');

fprintf('I6B_IDENTIFIABILITY_VALIDATION=%s\n', ...
    validation.validation_status);
fprintf('I6B_IDENTIFIABILITY_VALIDATION_CHECKS=%d/%d\n', ...
    validation.passed_check_count, validation.check_count);
fprintf('I6A_PROTECTED_DIFF_COUNT=%d\n', ...
    validation.i6a_protected_diff_count);
assert(all(checkPass), 'i6b:ValidationFailed', ...
    'i6B validation failed first at %s.', firstFailure);
end

function [result, membershipPass] = recomputeClasses( ...
        states, decision, classes, config)
nClasses = height(classes);
result = struct();
result.regret_nonnegative = false(nClasses, 1);
result.mean_regret_matches = false(nClasses, 1);
result.max_regret_matches = false(nClasses, 1);
result.oracle_conflict_matches = false(nClasses, 1);
result.oracle_set_matches = false(nClasses, 1);
result.common_safe_count_matches = false(nClasses, 1);
result.common_safe_set_matches = false(nClasses, 1);
result.best_common_ton_matches = false(nClasses, 1);
result.minimum_regret = NaN(nClasses, 1);

allMemberIds = strings(0, 1);
for classIndex = 1:nClasses
    memberIds = split(classes.state_id_set(classIndex), ';');
    memberIds = memberIds(strlength(memberIds) > 0);
    allMemberIds = [allMemberIds; memberIds]; %#ok<AGROW>
    members = states(ismember(states.state_id, memberIds), :);
    nStates = height(members);
    nCodes = numel(config.ton_codebook);
    memberRows = decision(ismember(decision.state_id, memberIds), :);
    safeMatrix = false(nStates, nCodes);
    objectiveMatrix = NaN(nStates, nCodes);
    for stateIndex = 1:nStates
        for codeIndex = 1:nCodes
            mask = memberRows.state_id == members.state_id(stateIndex) & ...
                memberRows.candidate_NQ == config.ton_codebook(codeIndex);
            assert(nnz(mask) == 1, 'i6b:ValidationPairMultiplicity', ...
                'Validation found a missing or duplicate state-action pair.');
            safeMatrix(stateIndex, codeIndex) = memberRows.safe_mask(mask);
            objectiveMatrix(stateIndex, codeIndex) = ...
                memberRows.objective_score(mask);
        end
    end

    oracleTons = unique(members.best_ton_label, 'sorted');
    expectedConflict = numel(oracleTons) >= 2;
    commonSafe = all(safeMatrix, 1);
    expectedBest = NaN;
    expectedMeanRegret = NaN;
    expectedMaxRegret = NaN;
    minimumRegret = NaN;
    if any(commonSafe)
        commonIndices = find(commonSafe);
        meanObjective = mean(objectiveMatrix(:, commonIndices), 1);
        [~, localIndex] = min(meanObjective);
        selectedIndex = commonIndices(localIndex);
        expectedBest = config.ton_codebook(selectedIndex);
        regrets = objectiveMatrix(:, selectedIndex) - ...
            members.best_objective_score;
        expectedMeanRegret = mean(regrets);
        expectedMaxRegret = max(regrets);
        minimumRegret = min(regrets);
    end

    result.regret_nonnegative(classIndex) = ...
        isnan(minimumRegret) || ...
        minimumRegret >= -config.numerical_tolerance;
    result.mean_regret_matches(classIndex) = sameNumber( ...
        classes.mean_irreducible_regret(classIndex), ...
        expectedMeanRegret, config.numerical_tolerance);
    result.max_regret_matches(classIndex) = sameNumber( ...
        classes.max_irreducible_regret(classIndex), ...
        expectedMaxRegret, config.numerical_tolerance);
    result.oracle_conflict_matches(classIndex) = ...
        classes.oracle_conflict(classIndex) == expectedConflict;
    result.oracle_set_matches(classIndex) = numericSetMatches( ...
        classes.oracle_ton_set(classIndex), oracleTons);
    result.common_safe_count_matches(classIndex) = ...
        classes.common_safe_ton_count(classIndex) == nnz(commonSafe);
    result.common_safe_set_matches(classIndex) = numericSetMatches( ...
        classes.common_safe_ton_set(classIndex), ...
        config.ton_codebook(commonSafe));
    result.best_common_ton_matches(classIndex) = sameNumber( ...
        classes.best_common_ton(classIndex), expectedBest, ...
        config.numerical_tolerance);
    result.minimum_regret(classIndex) = minimumRegret;
end

allMemberIds = sort(allMemberIds);
expectedIds = sort(states.state_id);
membershipPass = numel(allMemberIds) == numel(unique(allMemberIds)) && ...
    isequal(allMemberIds, expectedIds) && ...
    all(classes.state_count == arrayfun(@(index) ...
    nnz(states.observation_key == classes.observation_key(index)), ...
    (1:nClasses).'));
end

function key = composeObservationKey(states, countsPerA)
loadEstimateQ = round(states.causal_load_estimate_A * countsPerA);
phaseCurrentMaxQ = round(states.phase_current_max_A * countsPerA);
phaseCurrentMinQ = round(states.phase_current_min_A * countsPerA);
currentImbalanceQ = round(states.current_imbalance_A * countsPerA);
components = [ ...
    string(states.direction_code), ...
    string(states.operating_mode_code), ...
    string(loadEstimateQ), ...
    string(states.Vout_error_counts), ...
    string(states.iave_counts), ...
    string(phaseCurrentMaxQ), ...
    string(phaseCurrentMinQ), ...
    string(currentImbalanceQ), ...
    string(states.Q_pattern), ...
    string(states.Q_age_min_ticks), ...
    string(states.Q_age_max_ticks), ...
    string(states.Q_age_mean_ticks), ...
    string(double(states.trigger_feature_quality_pass))];
key = join(components, '|', 2);
end

function [pass, detail] = validateInputHashes( ...
        projectRoot, i6aResults, summary, config)
artifacts = summary.input_artifacts;
if iscell(artifacts)
    artifacts = vertcat(artifacts{:});
end
pass = numel(artifacts) == numel(config.input_result_files);
for index = 1:numel(config.input_result_files)
    name = config.input_result_files(index);
    path = fullfile(i6aResults, name);
    relative = normalizePath(relativePath(projectRoot, path));
    actual = string(i6b_sha256_file(path));
    matches = find(string({artifacts.relative_path}) == relative);
    pass = pass && numel(matches) == 1 && ...
        actual == config.expected_input_sha256(index);
    if numel(matches) == 1
        pass = pass && actual == string(artifacts(matches).sha256) && ...
            artifacts(matches).bytes == dir(path).bytes;
    end
end
detail = sprintf('recorded=%d, expected=%d', ...
    numel(artifacts), numel(config.input_result_files));
end

function [inputDiffPaths, protectedDiffPaths] = protectedDiffs( ...
        projectRoot, config)
inputPaths = normalizePath(fullfile(config.source_i6a_results_dir, ...
    config.input_result_files));
inputDiffPaths = gitChangedPaths(projectRoot, ...
    config.source_i6a_commit, inputPaths);
protectedDiffPaths = gitChangedPaths(projectRoot, ...
    config.source_i6a_commit, config.protected_paths);
end

function paths = gitChangedPaths(projectRoot, baseCommit, pathList)
quotedPaths = strjoin('"' + string(pathList) + '"', ' ');
diffCommand = sprintf('git -C "%s" diff --name-only %s -- %s', ...
    projectRoot, baseCommit, quotedPaths);
[diffStatus, diffText] = system(diffCommand);
assert(diffStatus == 0, 'i6b:GitDiffFailed', ...
    'git diff failed: %s', diffText);
untrackedCommand = sprintf([ ...
    'git -C "%s" ls-files --others --exclude-standard -- %s'], ...
    projectRoot, quotedPaths);
[untrackedStatus, untrackedText] = system(untrackedCommand);
assert(untrackedStatus == 0, 'i6b:GitUntrackedFailed', ...
    'git ls-files failed: %s', untrackedText);
paths = unique([nonemptyLines(diffText); nonemptyLines(untrackedText)]);
end

function [pass, details] = validateProtectedTrees(projectRoot, config)
template = struct('path', '', 'expected_sha1', '', ...
    'actual_sha1', '', 'pass', false);
details = repmat(template, ...
    numel(config.expected_protected_tree_paths), 1);
pass = true;
for index = 1:numel(config.expected_protected_tree_paths)
    treePath = config.expected_protected_tree_paths(index);
    command = sprintf('git -C "%s" rev-parse HEAD:%s', ...
        projectRoot, treePath);
    [status, output] = system(command);
    actual = strtrim(string(output));
    itemPass = status == 0 && ...
        actual == config.expected_protected_tree_sha1(index);
    details(index).path = char(treePath);
    details(index).expected_sha1 = char( ...
        config.expected_protected_tree_sha1(index));
    details(index).actual_sha1 = char(actual);
    details(index).pass = itemPass;
    pass = pass && itemPass;
end
end

function [pass, details] = validateNormativeHashes(i6aResults, config)
template = struct('file', '', 'expected_sha256', '', ...
    'actual_sha256', '', 'pass', false);
details = repmat(template, numel(config.i6a_normative_files), 1);
pass = true;
for index = 1:numel(config.i6a_normative_files)
    name = config.i6a_normative_files(index);
    path = fullfile(i6aResults, name);
    actual = string(i6b_sha256_file(path));
    itemPass = actual == config.expected_i6a_normative_sha256(index);
    details(index).file = char(name);
    details(index).expected_sha256 = char( ...
        config.expected_i6a_normative_sha256(index));
    details(index).actual_sha256 = char(actual);
    details(index).pass = itemPass;
    pass = pass && itemPass;
end
end

function evidence = summarizeScientificEvidence( ...
        states, classes, summary, baselines)
t080 = states(states.transition_group == "T080_020", :);
slews = parseSlewPerState(t080.state_id);
targetSlews = [10 50 100];
template = struct('slew_A_per_us', 0, 'state_count', 0, ...
    'oracle_ton_36_count', 0, 'oracle_ton_40_count', 0, ...
    'oracle_ton_mode', NaN, 'oracle_distribution', '');
slewSummary = repmat(template, numel(targetSlews), 1);
for index = 1:numel(targetSlews)
    mask = slews == targetSlews(index);
    labels = t080.best_ton_label(mask);
    codes = unique(labels, 'sorted');
    pieces = strings(numel(codes), 1);
    for codeIndex = 1:numel(codes)
        pieces(codeIndex) = string(codes(codeIndex)) + ':' + ...
            string(nnz(labels == codes(codeIndex)));
    end
    slewSummary(index).slew_A_per_us = targetSlews(index);
    slewSummary(index).state_count = nnz(mask);
    slewSummary(index).oracle_ton_36_count = nnz(labels == 36);
    slewSummary(index).oracle_ton_40_count = nnz(labels == 40);
    if ~isempty(labels)
        slewSummary(index).oracle_ton_mode = mode(labels);
    end
    slewSummary(index).oracle_distribution = char(strjoin(pieces, ';'));
end
threeSlewClass = contains(classes.transition_group_set, 'T080_020') & ...
    contains(classes.slew_A_per_us_set, '10') & ...
    contains(classes.slew_A_per_us_set, '50') & ...
    contains(classes.slew_A_per_us_set, '100');
evidence = struct();
evidence.t080_020_slew_oracle_summary = slewSummary;
evidence.t080_three_slew_alias_class_count = nnz(threeSlewClass);
evidence.t080_three_slew_conflict_class_count = nnz( ...
    threeSlewClass & classes.oracle_conflict);
evidence.r010_oracle_mode_is_40 = ...
    slewSummary(1).oracle_ton_mode == 40;
evidence.r050_oracle_mode_is_36 = ...
    slewSummary(2).oracle_ton_mode == 36;
evidence.r100_oracle_mode_is_36 = ...
    slewSummary(3).oracle_ton_mode == 36;
evidence.t080_020_focus_classes = summary.t080_020_focus_classes;
evidence.held_out_b1_mean_regret = readBaselineMetric( ...
    baselines, 'B1_DIRECTION_FIXED_TON', 'mean_regret_vs_oracle');
end

function values = parseSlewPerState(stateIds)
values = NaN(numel(stateIds), 1);
for index = 1:numel(stateIds)
    token = regexp(char(stateIds(index)), '_R(\d{3})_', ...
        'tokens', 'once');
    assert(~isempty(token), 'i6b:SlewParseFailed', ...
        'Cannot parse slew from %s.', stateIds(index));
    values(index) = str2double(token{1});
end
end

function value = readBaselineMetric(baselines, policy, field)
metrics = baselines.metrics;
if iscell(metrics)
    metrics = vertcat(metrics{:});
end
value = NaN;
for index = 1:numel(metrics)
    if string(metrics(index).policy) == string(policy)
        value = metrics(index).(field);
        break
    end
end
assert(isfinite(value), 'i6b:BaselineMetricMissing', ...
    'Required baseline metric is missing.');
end

function values = logicalColumn(input, name)
if islogical(input)
    values = input;
elseif isnumeric(input)
    assert(all(isfinite(input)) && all(input == 0 | input == 1), ...
        'i6b:InvalidLogicalColumn', ...
        '%s must contain finite 0/1 values.', name);
    values = input ~= 0;
else
    text = lower(strtrim(string(input)));
    assert(all(ismember(text, ["0", "1", "false", "true"])), ...
        'i6b:InvalidLogicalText', ...
        '%s contains unsupported logical text.', name);
    values = text == "1" | text == "true";
end
values = values(:);
end

function classes = readAliasTable(path)
options = detectImportOptions(path, Delimiter=',', ...
    VariableNamingRule='preserve');
textColumns = [ ...
    "observation_key", "state_id_set", "split_set", ...
    "transition_group_set", "slew_A_per_us_set", ...
    "oracle_ton_set", "common_safe_ton_set", ...
    "representative_state_id"];
options = setvartype(options, textColumns, 'string');
classes = readtable(path, options);
end

function pass = numericSetMatches(encoded, expected)
encoded = strtrim(string(encoded));
if ismissing(encoded) || strlength(encoded) == 0
    actual = zeros(1, 0);
else
    actual = sort(str2double(split(encoded, ';'))).';
end
expected = sort(expected(:)).';
pass = isequal(actual, expected);
end

function pass = sameNumber(actual, expected, tolerance)
pass = (isnan(actual) && isnan(expected)) || ...
    (isfinite(actual) && isfinite(expected) && ...
    abs(actual - expected) <= tolerance);
end

function lines = nonemptyLines(text)
lines = strip(splitlines(string(text)));
lines = lines(strlength(lines) > 0);
end

function text = emptyAsNone(values)
if isempty(values)
    text = "NONE";
else
    text = strjoin(string(values), ',');
end
end

function item = checkTemplate()
item = struct('id', 0, 'name', '', 'pass', false, 'detail', '');
end

function item = makeCheck(id, name, pass, detail)
item = checkTemplate();
item.id = id;
item.name = char(name);
item.pass = logical(pass);
item.detail = char(string(detail));
end

function root = resolveProjectRoot()
scriptDir = fileparts(mfilename('fullpath'));
root = fileparts(fileparts(scriptDir));
end

function text = relativePath(root, path)
text = string(java.io.File(root).toPath().relativize( ...
    java.io.File(path).toPath()).toString());
end

function text = normalizePath(path)
text = replace(string(path), filesep, "/");
end

function text = utcNow()
text = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, trueValue, falseValue)
if condition
    output = trueValue;
else
    output = falseValue;
end
end
