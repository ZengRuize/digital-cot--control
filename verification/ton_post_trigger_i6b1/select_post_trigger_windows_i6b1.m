function report = select_post_trigger_windows_i6b1(options)
%SELECT_POST_TRIGGER_WINDOWS_I6B1 Select at most two windows using TRAIN.

arguments
    options.Smoke (1, 1) logical = false
end

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
suffix = ternary(options.Smoke, '_smoke', '');
metricsPath = fullfile(paths.results_dir, ...
    ['post_trigger_identifiability_by_window' suffix '.csv']);
assert(isfile(metricsPath), 'i6b1:IdentifiabilityMetricsMissing', ...
    'Run the identifiability audit before window selection.');
metrics = readtable(metricsPath, Delimiter=',', TextType='string', ...
    VariableNamingRule='preserve');
train = metrics(string(metrics.split) == "TRAIN", :);
assert(~isempty(train), 'i6b1:TrainMetricsMissing', ...
    'TRAIN metrics are required for window selection.');
train = sortrows(train, 'window_ticks');
if options.Smoke
    selected = zeros(1, 0);
    scientificStatus = 'SMOKE_SCHEMA_PASS';
    candidates = false(height(train), 1);
else
    assert(isequal(train.window_ticks.', ...
        config.observation_windows_ticks), ...
        'i6b1:TrainWindowCoverageMismatch', ...
        'TRAIN metrics must cover all frozen windows.');
    baseline = train(train.window_ticks == 0, :);
    conflict = train.oracle_conflict_class_count;
    regret = train.weighted_irreducible_regret_conflicting_aliases;
    candidates = train.window_ticks > 0 & ...
        conflict <= baseline.oracle_conflict_class_count & ...
        regret <= baseline.weighted_irreducible_regret_conflicting_aliases + ...
        config.numerical_tolerance & ...
        (conflict < baseline.oracle_conflict_class_count | ...
        regret < baseline.weighted_irreducible_regret_conflicting_aliases - ...
        config.numerical_tolerance);
    eligible = train(candidates, :);
    if isempty(eligible)
        selected = zeros(1, 0);
        scientificStatus = ...
            'POST_TRIGGER_OBSERVATION_NO_IDENTIFIABILITY_GAIN';
    else
        candidateA = min(eligible.window_ticks);
        minimumRegret = min( ...
            eligible.weighted_irreducible_regret_conflicting_aliases);
        best = eligible(abs( ...
            eligible.weighted_irreducible_regret_conflicting_aliases - ...
            minimumRegret) <= config.numerical_tolerance, :);
        candidateB = min(best.window_ticks);
        selected = unique([candidateA candidateB], 'stable');
        selected = selected(1:min(numel(selected), ...
            config.maximum_selected_positive_windows));
        scientificStatus = 'POST_TRIGGER_IDENTIFIABILITY_IMPROVED';
    end
end

rows = table2struct(train);
for index = 1:numel(rows)
    rows(index).pareto_improvement_candidate = candidates(index);
end
report = struct();
report.schema_version = 'i6b1.window_candidate_selection.v1';
report.execution_status = 'PASS';
report.scientific_status = scientificStatus;
report.first_execution_failure = 'NONE';
report.first_scientific_failure = ternary(isempty(selected) && ...
    ~options.Smoke, ...
    'POST_TRIGGER_OBSERVATION_NO_IDENTIFIABILITY_GAIN', 'NONE');
report.smoke = options.Smoke;
report.selection_used_split = 'TRAIN';
report.test_used_for_selection = false;
report.ood_used_for_selection = false;
report.selected_windows_ticks = selected;
report.selection_rule = [ ...
    'Relative to d=0, conflict count and conflicting-alias regret ' ...
    'must not increase and at least one must strictly decrease; ' ...
    'choose smallest positive window and minimum-regret window.'];
report.window_metrics = rows;
report.selection_leakage_count = 0;
report.generated_utc = utcNow();
report.pass = true;
output = fullfile(paths.results_dir, ...
    ['post_trigger_window_candidate_selection' suffix '.json']);
i6b1_write_json(output, report);
fprintf('I6B1_WINDOW_SELECTION_LEAKAGE=0\n');
fprintf('I6B1_SELECTED_WINDOW_COUNT=%d\n', numel(selected));
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
