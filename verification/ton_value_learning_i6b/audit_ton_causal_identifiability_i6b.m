function report = audit_ton_causal_identifiability_i6b()
%AUDIT_TON_CAUSAL_IDENTIFIABILITY_I6B Audit irreducible label aliasing.
%
% This audit runs before any AI training. It asks whether the frozen online
% feature vector can causally distinguish states that require different Ton
% actions. States are grouped after quantizing current-related features to
% the implemented current-ADC resolution. For each observational alias
% class, the script computes the best action that is safe for every member
% and the unavoidable regret relative to each member's oracle action.
%
% The audit never modifies i6A evidence.

projectRoot = resolveProjectRoot();
i6aResults = fullfile(projectRoot, 'results', ...
    'ton_code_only_vivado_cosim_i6a');
i6bResults = fullfile(projectRoot, 'results', ...
    'ton_value_learning_i6b');
if ~isfolder(i6bResults)
    mkdir(i6bResults);
end

decisionPath = fullfile(i6aResults, 'ton_decision_pairs.csv');
statePath = fullfile(i6aResults, 'ton_state_summary.csv');
baselinePath = fullfile(i6aResults, 'ton_policy_baselines.json');
assert(isfile(decisionPath) && isfile(statePath) && isfile(baselinePath), ...
    'i6b:DependencyMissing', ...
    'Required i6A dataset artifacts are missing.');

decision = readtable(decisionPath, 'TextType', 'string');
states = readtable(statePath, 'TextType', 'string');
baselines = jsondecode(fileread(baselinePath));

requiredStateColumns = [ ...
    "state_id", "transition_group", "split", "direction_code", ...
    "operating_mode_code", "causal_load_estimate_A", ...
    "Vout_error_counts", "iave_counts", "phase_current_max_A", ...
    "phase_current_min_A", "current_imbalance_A", "Q_pattern", ...
    "Q_age_min_ticks", "Q_age_max_ticks", "Q_age_mean_ticks", ...
    "trigger_feature_quality_pass", "domain", ...
    "best_label_available", "best_ton_label", ...
    "best_objective_score"];
requiredDecisionColumns = [ ...
    "state_id", "candidate_NQ", "objective_score", "safe_mask"];
assert(all(ismember(requiredStateColumns, string(states.Properties.VariableNames))), ...
    'i6b:StateSchemaMismatch', ...
    'ton_state_summary.csv does not match the frozen i6A schema.');
assert(all(ismember(requiredDecisionColumns, string(decision.Properties.VariableNames))), ...
    'i6b:DecisionSchemaMismatch', ...
    'ton_decision_pairs.csv does not match the frozen i6A schema.');

eligible = states.domain == "CONTROLLABLE_DOMAIN" & ...
    logical(states.best_label_available) & ...
    logical(states.trigger_feature_quality_pass);
states = states(eligible, :);
assert(~isempty(states), 'i6b:NoEligibleStates', ...
    'No controllable states are available for identifiability audit.');

% Quantize current-derived features to the frozen i6A ADC resolution.
currentCountsPerA = 205;
states.load_estimate_q = round(states.causal_load_estimate_A * ...
    currentCountsPerA);
states.phase_current_max_q = round(states.phase_current_max_A * ...
    currentCountsPerA);
states.phase_current_min_q = round(states.phase_current_min_A * ...
    currentCountsPerA);
states.current_imbalance_q = round(states.current_imbalance_A * ...
    currentCountsPerA);

states.observation_key = composeObservationKey(states);
[groupIndex, groupKeys] = findgroups(states.observation_key);
classCount = numel(groupKeys);
rows = repmat(emptyAliasRow(), classCount, 1);
for classIndex = 1:classCount
    members = states(groupIndex == classIndex, :);
    rows(classIndex) = analyzeAliasClass( ...
        classIndex, groupKeys(classIndex), members, decision);
end
classes = struct2table(rows, 'AsArray', true);
classes = sortrows(classes, ...
    {'oracle_conflict', 'state_count', 'mean_irreducible_regret'}, ...
    {'descend', 'descend', 'descend'});

multiState = classes.state_count > 1;
conflicting = multiState & classes.oracle_conflict;
conflictingStateCount = sum(classes.state_count(conflicting));
noCommonSafe = multiState & classes.common_safe_ton_count == 0;
weightedRegret = weightedMean( ...
    classes.mean_irreducible_regret(multiState), ...
    classes.state_count(multiState));
weightedConflictRegret = weightedMean( ...
    classes.mean_irreducible_regret(conflicting), ...
    classes.state_count(conflicting));

heldOutBaselineRegret = NaN;
for index = 1:numel(baselines.metrics)
    metric = baselines.metrics(index);
    if strcmp(metric.policy, 'B1_DIRECTION_FIXED_TON')
        heldOutBaselineRegret = metric.mean_regret_vs_oracle;
        break
    end
end

classPath = fullfile(i6bResults, ...
    'ton_causal_alias_classes_i6b.csv');
summaryPath = fullfile(i6bResults, ...
    'ton_causal_identifiability_summary_i6b.json');
writetable(classes, classPath);

report = struct();
report.schema_version = 'i6b.ton_causal_identifiability.v1';
report.execution_status = 'PASS';
report.scientific_status = ternary(any(conflicting), ...
    'IDENTIFIABILITY_LIMITED', ...
    'IDENTIFIABLE_WITH_FROZEN_FEATURES');
report.source_commit = ...
    '8649fe3ed9004bfe35f090819645f317d9f349ab';
report.source_branch = ...
    'research/ton-code-only-vivado-cosim-i6a';
report.audited_state_count = height(states);
report.observation_class_count = classCount;
report.multi_state_alias_class_count = nnz(multiState);
report.oracle_conflict_class_count = nnz(conflicting);
report.conflicting_state_count = conflictingStateCount;
report.no_common_safe_alias_class_count = nnz(noCommonSafe);
report.weighted_irreducible_regret_all_aliases = weightedRegret;
report.weighted_irreducible_regret_conflicting_aliases = ...
    weightedConflictRegret;
report.held_out_direction_fixed_mean_regret = heldOutBaselineRegret;
report.current_feature_quantization_A = 1 / currentCountsPerA;
report.action_selection_rule = ...
    'minimum mean objective over the intersection of safe actions';
report.interpretation = [ ...
    'A conflicting alias class contains observationally equivalent ', ...
    'causal states with different oracle Ton labels. No deterministic ', ...
    'policy using only the frozen feature vector can attain every oracle ', ...
    'label in such a class.'];
report.recommended_next_gate = ternary(any(conflicting), ...
    'BUILD_POST_TRIGGER_CAUSAL_OBSERVATION_WINDOW', ...
    'PROCEED_TO_VALUE_MODEL_TRAINING');
report.first_execution_failure = 'NONE';
report.generated_utc = char(datetime('now', 'TimeZone', 'UTC', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
report.pass = true;
writeJson(summaryPath, report);

fprintf('I6B_IDENTIFIABILITY_EXECUTION_STATUS=%s\n', ...
    report.execution_status);
fprintf('I6B_IDENTIFIABILITY_SCIENTIFIC_STATUS=%s\n', ...
    report.scientific_status);
fprintf('I6B_IDENTIFIABILITY_CONFLICT_CLASS_COUNT=%d\n', ...
    report.oracle_conflict_class_count);
fprintf('I6B_IDENTIFIABILITY_WEIGHTED_CONFLICT_REGRET=%.12g\n', ...
    report.weighted_irreducible_regret_conflicting_aliases);
end

function root = resolveProjectRoot()
scriptDir = fileparts(mfilename('fullpath'));
verificationDir = fileparts(scriptDir);
root = fileparts(verificationDir);
end

function key = composeObservationKey(states)
key = string(states.direction_code) + "|" + ...
    string(states.operating_mode_code) + "|" + ...
    string(states.load_estimate_q) + "|" + ...
    string(states.Vout_error_counts) + "|" + ...
    string(states.iave_counts) + "|" + ...
    string(states.phase_current_max_q) + "|" + ...
    string(states.phase_current_min_q) + "|" + ...
    string(states.current_imbalance_q) + "|" + ...
    string(states.Q_pattern) + "|" + ...
    string(states.Q_age_min_ticks) + "|" + ...
    string(states.Q_age_max_ticks) + "|" + ...
    string(states.Q_age_mean_ticks) + "|" + ...
    string(double(states.trigger_feature_quality_pass));
end

function row = analyzeAliasClass(classIndex, key, members, decision)
stateIds = members.state_id;
memberDecision = decision(ismember(decision.state_id, stateIds), :);
codes = unique(memberDecision.candidate_NQ, 'sorted');
meanObjective = NaN(numel(codes), 1);
commonSafe = false(numel(codes), 1);
for codeIndex = 1:numel(codes)
    codeRows = memberDecision(memberDecision.candidate_NQ == ...
        codes(codeIndex), :);
    assert(height(codeRows) == height(members), ...
        'i6b:IncompleteAliasActionMatrix', ...
        'Alias class does not contain one row per state and Ton code.');
    commonSafe(codeIndex) = all(logical(codeRows.safe_mask)) && ...
        all(isfinite(codeRows.objective_score));
    if commonSafe(codeIndex)
        meanObjective(codeIndex) = mean(codeRows.objective_score);
    end
end

bestCommonTon = NaN;
meanRegret = NaN;
maxRegret = NaN;
if any(commonSafe)
    safeIndices = find(commonSafe);
    [~, localIndex] = min(meanObjective(safeIndices));
    selectedCodeIndex = safeIndices(localIndex);
    bestCommonTon = codes(selectedCodeIndex);
    selectedRows = memberDecision(memberDecision.candidate_NQ == ...
        bestCommonTon, :);
    [~, order] = ismember(members.state_id, selectedRows.state_id);
    selectedObjective = selectedRows.objective_score(order);
    regret = selectedObjective - members.best_objective_score;
    meanRegret = mean(regret);
    maxRegret = max(regret);
end

oracleTons = unique(members.best_ton_label(isfinite( ...
    members.best_ton_label)), 'sorted');
slewValues = parseSlew(members.state_id);
row = emptyAliasRow();
row.alias_class_id = classIndex;
row.observation_key = key;
row.state_count = height(members);
row.split_set = joinSet(members.split);
row.transition_group_set = joinSet(members.transition_group);
row.slew_A_per_us_set = joinNumericSet(slewValues);
row.oracle_ton_set = joinNumericSet(oracleTons);
row.oracle_conflict = numel(oracleTons) > 1;
row.common_safe_ton_count = nnz(commonSafe);
row.best_common_ton = bestCommonTon;
row.mean_irreducible_regret = meanRegret;
row.max_irreducible_regret = maxRegret;
row.representative_state_id = members.state_id(1);
end

function values = parseSlew(stateIds)
values = NaN(numel(stateIds), 1);
for index = 1:numel(stateIds)
    token = regexp(char(stateIds(index)), '_R(\d{3})_', ...
        'tokens', 'once');
    if ~isempty(token)
        values(index) = str2double(token{1});
    end
end
values = unique(values(isfinite(values)), 'sorted');
end

function text = joinSet(values)
values = unique(string(values), 'stable');
text = strjoin(cellstr(values), ';');
end

function text = joinNumericSet(values)
values = unique(values(isfinite(values)), 'sorted');
if isempty(values)
    text = "";
else
    text = strjoin(cellstr(string(values(:).')), ';');
end
end

function value = weightedMean(values, weights)
valid = isfinite(values) & isfinite(weights) & weights > 0;
if ~any(valid)
    value = NaN;
else
    value = sum(values(valid) .* weights(valid)) / sum(weights(valid));
end
end

function row = emptyAliasRow()
row = struct( ...
    'alias_class_id', 0, ...
    'observation_key', "", ...
    'state_count', 0, ...
    'split_set', "", ...
    'transition_group_set', "", ...
    'slew_A_per_us_set', "", ...
    'oracle_ton_set', "", ...
    'oracle_conflict', false, ...
    'common_safe_ton_count', 0, ...
    'best_common_ton', NaN, ...
    'mean_irreducible_regret', NaN, ...
    'max_irreducible_regret', NaN, ...
    'representative_state_id', "");
end

function writeJson(path, value)
text = jsonencode(value, 'PrettyPrint', true);
fid = fopen(path, 'w', 'n', 'UTF-8');
assert(fid >= 0, 'i6b:JsonOpenFailed', ...
    'Unable to open JSON output: %s', path);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
fwrite(fid, text, 'char');
fwrite(fid, newline, 'char');
end

function output = ternary(condition, trueValue, falseValue)
if condition
    output = trueValue;
else
    output = falseValue;
end
end
