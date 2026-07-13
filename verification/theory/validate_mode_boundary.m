function summary = validate_mode_boundary()
%VALIDATE_MODE_BOUNDARY Validate the four-phase DCM/CCM load boundary.
%
% Mode classification uses only the raw analog phase currents (SIDs
% 374--377) after physical high-side QH falling edges (SIDs
% 78/99/120/141).  ADC current signals are deliberately not used.

config = theory_power_config();
if ~isfolder(config.results_folder)
    mkdir(config.results_folder);
end

[sweep, evidenceSource] = theory_power_get_sweep(config);
cases = sweep.cases;
parameters = sweep.parameters;

loadErrorA = abs(cases.physical_load_mean_A - cases.load_command_A);
finiteColumns = removevars(cases, 'mode');
finiteValues = table2array(finiteColumns);
rowPass = all(isfinite(finiteValues), 2) & loadErrorA <= 1e-6 & ...
    cases.total_cycle_count >= ...
    4 * config.minimum_cycles_per_phase;

lowLoadMask = cases.load_command_A <= 17.5;
highLoadMask = cases.load_command_A >= 22.5;
dcmMask = cases.mode == "DCM";
ccmMask = cases.mode == "CCM";

if any(dcmMask)
    highestDcmA = max(cases.load_command_A(dcmMask));
else
    highestDcmA = NaN;
end
if any(ccmMask)
    lowestCcmA = min(cases.load_command_A(ccmMask));
else
    lowestCcmA = NaN;
end

logicalBoundaryA = parameters.logical_boundary_A;
deadtimeBoundaryA = parameters.deadtime_aware_boundary_A;
deadtimeBoundaryBracketPass = isfinite(highestDcmA) && ...
    isfinite(lowestCcmA) && highestDcmA <= deadtimeBoundaryA && ...
    deadtimeBoundaryA <= lowestCcmA;
monotonicTolerance = 0.05;
dcmFractionIncrease = diff(cases.dcm_fraction);

checks = repmat(emptyCheck(), 0, 1);
checks(end + 1) = makeCheck('required_load_grid_exact', ...
    isequal(cases.load_command_A', config.loads_A), ...
    cases.load_command_A', config.loads_A);
checks(end + 1) = makeCheck('physical_load_override_exact', ...
    all(loadErrorA <= 1e-6), max(loadErrorA), '<=1e-6 A');
checks(end + 1) = makeCheck('finite_raw_evidence', ...
    all(isfinite(finiteValues), 'all'), ...
    nnz(~isfinite(finiteValues)), 0);
checks(end + 1) = makeCheck('sufficient_complete_cycles', ...
    all(cases.total_cycle_count >= ...
        4 * config.minimum_cycles_per_phase), ...
    min(cases.total_cycle_count), ...
    4 * config.minimum_cycles_per_phase);
checks(end + 1) = makeCheck('loads_5_to_17p5_are_dcm', ...
    all(cases.dcm_fraction(lowLoadMask) >= ...
        config.dcm_fraction_threshold), ...
    cases.dcm_fraction(lowLoadMask)', ...
    sprintf('>=%.3f', config.dcm_fraction_threshold));
checks(end + 1) = makeCheck('loads_22p5_to_40_are_ccm', ...
    all(cases.dcm_fraction(highLoadMask) <= ...
        config.ccm_fraction_threshold), ...
    cases.dcm_fraction(highLoadMask)', ...
    sprintf('<=%.3f', config.ccm_fraction_threshold));
checks(end + 1) = makeCheck('dcm_fraction_is_monotonic', ...
    all(dcmFractionIncrease <= monotonicTolerance), ...
    max(dcmFractionIncrease), ...
    sprintf('<=%.3f per increasing load step', monotonicTolerance));
checks(end + 1) = makeCheck('physical_deadtime_boundary_bracketed', ...
    deadtimeBoundaryBracketPass, ...
    [highestDcmA, deadtimeBoundaryA, lowestCcmA], ...
    'highest DCM <= deadtime-aware theory <= lowest CCM');
checks(end + 1) = makeCheck('logical_boundary_is_21p0833A', ...
    abs(logicalBoundaryA - 21.0833333333333) <= 1e-9, ...
    logicalBoundaryA, 21.0833333333333);
checks(end + 1) = makeCheck('frozen_46_21_tick_semantics', ...
    parameters.registered_q_high_ticks == 46 && ...
    parameters.effective_min_off_ticks == 21, ...
    [parameters.registered_q_high_ticks, ...
    parameters.effective_min_off_ticks], [46, 21]);
checks(end + 1) = makeCheck('raw_current_not_adc', ...
    ~sweep.signal_sources.adc_current_used && ...
    isequal(sweep.signal_sources.raw_phase_current_sids, ...
        config.raw_current_sids), ...
    strjoin(sweep.signal_sources.raw_phase_current_sids, ','), ...
    '374,375,376,377');

firstDifference = findFirstDifference( ...
    checks, cases, lowLoadMask, highLoadMask, rowPass, config);
pass = all([checks.pass]);

outputTable = cases;
outputTable.load_mean_error_A = loadErrorA;
outputTable.row_pass = rowPass;
csvPath = fullfile(config.results_folder, 'mode_boundary.csv');
jsonPath = fullfile(config.results_folder, ...
    'mode_boundary_summary.json');
matPath = fullfile(config.results_folder, 'mode_boundary.mat');
pngPath = fullfile(config.results_folder, 'mode_boundary.png');
writetable(outputTable, csvPath);

summary = struct();
summary.test = 'DCM/CCM mode boundary from raw analog phase current';
summary.model = sweep.model;
summary.repository_version = strtrim(fileread( ...
    fullfile(config.project_root, 'VERSION')));
summary.load_points_A = config.loads_A;
summary.stop_time_s = config.stop_time_s;
summary.steady_window_s = config.steady_window_s;
summary.max_step_s = config.max_step_s;
summary.simulation_elapsed_s = sweep.simulation_elapsed_s;
summary.evidence_source = evidenceSource;
summary.mode_rule = struct( ...
    'raw_current_threshold_A', config.zero_current_threshold_A, ...
    'minimum_zero_hold_s', config.zero_current_hold_s, ...
    'dcm_fraction_threshold', config.dcm_fraction_threshold, ...
    'ccm_fraction_threshold', config.ccm_fraction_threshold, ...
    'description', ['After each physical QH falling edge, a cycle is ' ...
    'DCM when raw IL <= 0.1 A persists for at least 10 ns.']);
summary.signal_sources = sweep.signal_sources;
summary.parameters = parameters;
summary.boundary = struct( ...
    'logical_46_tick_boundary_A', logicalBoundaryA, ...
    'logical_q_high_s', parameters.logical_q_high_s, ...
    'deadtime_s', parameters.Tdead_s, ...
    'physical_high_side_on_s', parameters.physical_high_side_on_s, ...
    'deadtime_aware_boundary_A', deadtimeBoundaryA, ...
    'highest_observed_dcm_load_A', highestDcmA, ...
    'lowest_observed_ccm_load_A', lowestCcmA, ...
    'deadtime_boundary_bracketed', deadtimeBoundaryBracketPass, ...
    'logical_boundary_inside_physical_bracket', ...
        highestDcmA <= logicalBoundaryA && ...
        logicalBoundaryA <= lowestCcmA, ...
    'interpretation', ['21.0833 A is the frozen 46-controller-clock ' ...
    'ideal boundary.  The 10 ns gate-driver dead time shortens physical ' ...
    'QH conduction and gives a distinct deadtime-aware boundary.']);
summary.cases = table2struct(outputTable);
summary.checks = checks;
summary.first_difference = firstDifference;
summary.pass = pass;
if summary.pass
    summary.status = 'PASS';
else
    summary.status = 'FAIL';
end

theory_power_write_json(jsonPath, summary);
save(matPath, 'summary', 'outputTable', 'sweep', 'config');
writeModeFigure(pngPath, outputTable, summary);

fprintf('MODE_BOUNDARY_LOGICAL_46_TICK_A=%.9f\n', logicalBoundaryA);
fprintf('MODE_BOUNDARY_DEADTIME_AWARE_A=%.9f\n', deadtimeBoundaryA);
fprintf('MODE_BOUNDARY_HIGHEST_DCM_A=%.9g\n', highestDcmA);
fprintf('MODE_BOUNDARY_LOWEST_CCM_A=%.9g\n', lowestCcmA);
fprintf('MODE_BOUNDARY_FIRST_DIFFERENCE_LOAD_A=%.9g\n', ...
    firstDifference.load_A);
fprintf('MODE_BOUNDARY_PASS=%d\n', summary.pass);

assert(summary.pass, 'ModeBoundary:ValidationFailed', ...
    'Mode-boundary validation failed at %s (load %.9g A).', ...
    firstDifference.check, firstDifference.load_A);
end

function result = makeCheck(name, pass, actual, expected)
result = emptyCheck();
result.name = name;
result.pass = logical(pass);
result.actual = valueText(actual);
result.expected = valueText(expected);
end

function result = emptyCheck()
result = struct('name', '', 'pass', false, 'actual', '', 'expected', '');
end

function text = valueText(value)
if isnumeric(value) || islogical(value)
    text = mat2str(value, 12);
elseif isstring(value)
    text = char(join(value, ','));
else
    text = char(string(value));
end
end

function first = findFirstDifference(checks, cases, lowMask, highMask, ...
        rowPass, config)
first = struct('check', '', 'load_A', -1, 'actual', '', 'expected', '');
failed = find(~[checks.pass], 1, 'first');
if isempty(failed)
    return;
end
first.check = checks(failed).name;
first.actual = checks(failed).actual;
first.expected = checks(failed).expected;

badRow = find(~rowPass, 1, 'first');
if strcmp(first.check, 'loads_5_to_17p5_are_dcm')
    candidates = find(lowMask & ...
        cases.dcm_fraction < config.dcm_fraction_threshold);
    badRow = candidates(1);
elseif strcmp(first.check, 'loads_22p5_to_40_are_ccm')
    candidates = find(highMask & ...
        cases.dcm_fraction > config.ccm_fraction_threshold);
    badRow = candidates(1);
elseif strcmp(first.check, 'dcm_fraction_is_monotonic')
    badRow = find(diff(cases.dcm_fraction) > 0.05, 1, 'first') + 1;
elseif strcmp(first.check, 'physical_deadtime_boundary_bracketed')
    [~, badRow] = min(abs(cases.load_command_A - 19.9833333333333));
end
if ~isempty(badRow)
    first.load_A = cases.load_command_A(badRow);
end
end

function writeModeFigure(path, cases, summary)
figureHandle = figure('Visible', 'off', 'Color', 'white', ...
    'Position', [100 100 1200 760]);
figureCleanup = onCleanup(@() close(figureHandle));
layout = tiledlayout(2, 1, 'TileSpacing', 'compact', ...
    'Padding', 'compact');
title(layout, ['Four-phase DCOT mode boundary: raw analog IL, ' ...
    'frozen 46/21 clocks']);

nexttile;
plot(cases.load_command_A, cases.dcm_fraction, 'o-', ...
    'LineWidth', 1.4, 'MarkerFaceColor', [0.2 0.45 0.8]);
hold on;
yline(summary.mode_rule.dcm_fraction_threshold, '--', 'DCM threshold');
yline(summary.mode_rule.ccm_fraction_threshold, '--', 'CCM threshold');
xline(summary.boundary.logical_46_tick_boundary_A, 'k-', ...
    '46-tick ideal');
xline(summary.boundary.deadtime_aware_boundary_A, 'r:', ...
    '10 ns deadtime-aware');
ylim([-0.05 1.05]);
xlim([min(cases.load_command_A), max(cases.load_command_A)]);
ylabel('DCM cycle fraction');
grid on;

nexttile;
phaseMin = [cases.phase1_current_min_A, cases.phase2_current_min_A, ...
    cases.phase3_current_min_A, cases.phase4_current_min_A];
plot(cases.load_command_A, phaseMin, 'o-', 'LineWidth', 1.0);
hold on;
yline(summary.mode_rule.raw_current_threshold_A, 'k--', '0.1 A rule');
xline(summary.boundary.logical_46_tick_boundary_A, 'k-');
xline(summary.boundary.deadtime_aware_boundary_A, 'r:');
xlabel('Physical load current (A)');
ylabel('Minimum raw phase current (A)');
legend('IL1', 'IL2', 'IL3', 'IL4', 'Location', 'northwest');
grid on;

exportgraphics(figureHandle, path, 'Resolution', 180);
clear figureCleanup;
end
