function summary = validate_phase_slots()
%VALIDATE_PHASE_SLOTS Prove 4->3->2->1 order and balanced area slots.

paths = theory_logic_paths();
harness = run_constant_u_harness(false);
[~, phaseRows, ~, diagnostics] = ...
    theory_logic_analyze_harness(harness);

checks = [ ...
    theory_logic_phase_check('four_rows_per_M', ...
        height(phaseRows) == 4 * 151), ...
    theory_logic_phase_check('phase_order_4_3_2_1', ...
        all(phaseRows.phase == 5 - phaseRows.threshold_index_p) && ...
        all(phaseRows.order_rank_measured == ...
        phaseRows.order_rank_theory)), ...
    theory_logic_phase_check('Mp_equals_ceiling_formula', ...
        all(phaseRows.Mp_measured == phaseRows.Mp_theory)), ...
    theory_logic_phase_check('Sp_equals_adjacent_Mp_difference', ...
        all(phaseRows.Sp_measured == phaseRows.Sp_theory)), ...
    theory_logic_phase_check('slot_spread_at_most_one', ...
        all(phaseRows.slot_spread <= 1)), ...
    theory_logic_phase_check('registered_threshold_and_set_delays', ...
        all(phaseRows.vtr_delay_ticks == 1) && ...
        all(phaseRows.vtr_to_set_delay_ticks == 1) && ...
        all(phaseRows.cross_to_set_delay_ticks == 2)), ...
    theory_logic_phase_check('four_events_three_periods_each', ...
        all(phaseRows.set_rise_count_measured >= 4) && ...
        all(phaseRows.adjacent_period_count == 3)), ...
    theory_logic_phase_check('native_live_RTL_equal', ...
        diagnostics.native_rtl_total_mismatches == 0 && ...
        diagnostics.native_rtl_unknown_count == 0)];

firstDifference = theory_logic_phase_first_difference(phaseRows);
pass = all([checks.pass]) && all(phaseRows.pass) && harness.pass;

writetable(phaseRows, paths.phase_csv);

summary = struct();
summary.test = 'four-phase accumulator slots';
summary.repository_version = harness.repository_version;
summary.git_head = harness.git_head;
summary.constants = harness.constants;
summary.phase_order = [4, 3, 2, 1];
summary.formula = struct( ...
    'Mp', 'ceil(p*AT/(4*u))', ...
    'Sp', 'Mp(p)-Mp(p-1), M0=0', ...
    'phase', '5-p');
summary.sweep = struct( ...
    'case_count', numel(unique(phaseRows.M_target)), ...
    'row_count', height(phaseRows), ...
    'maximum_slot_spread', max(phaseRows.slot_spread), ...
    'maximum_abs_Mp_error', ...
        max(abs(phaseRows.Mp_measured - phaseRows.Mp_theory)), ...
    'maximum_abs_Sp_error', ...
        max(abs(phaseRows.Sp_measured - phaseRows.Sp_theory)), ...
    'minimum_set_rise_count', ...
        min(phaseRows.set_rise_count_measured));
summary.native_live_rtl = struct( ...
    'total_mismatches', diagnostics.native_rtl_total_mismatches, ...
    'unknown_count', diagnostics.native_rtl_unknown_count);
summary.checks = checks;
summary.first_difference = firstDifference;
summary.first_difference_sample = firstDifference.sample;
summary.first_difference_M = firstDifference.M_target;
summary.pass = logical(pass);
if summary.pass
    summary.status = 'PASS';
else
    summary.status = 'FAIL';
end

theory_logic_write_json(paths.phase_json, summary);
save(paths.phase_mat, 'summary', 'phaseRows', 'checks', ...
    'firstDifference');
theory_logic_phase_figure(paths.phase_png, phaseRows);

fprintf('PHASE_SLOTS_ROWS=%d\n', height(phaseRows));
fprintf('PHASE_SLOTS_ORDER=4,3,2,1\n');
fprintf('PHASE_SLOTS_MAX_MP_ERROR=%g\n', ...
    max(abs(phaseRows.Mp_measured - phaseRows.Mp_theory)));
fprintf('PHASE_SLOTS_MAX_SPREAD=%g\n', max(phaseRows.slot_spread));
fprintf('PHASE_SLOTS_FIRST_DIFFERENCE=%d\n', ...
    firstDifference.sample);
fprintf('PHASE_SLOTS_PASS=%d\n', summary.pass);

assert(summary.pass, 'TheoryLogic:PhaseSlotsFailed', ...
    ['Phase-slot validation failed at M=%g, sample=%g, signal=%s. ' ...
    'Evidence retained in %s'], firstDifference.M_target, ...
    firstDifference.sample, firstDifference.signal, paths.phase_csv);
end

function result = theory_logic_phase_check(name, pass)
result = struct('name', name, 'pass', logical(pass));
end

function first = theory_logic_phase_first_difference(rows)
first = struct('M_target', -1, 'sample', -1, 'signal', '', ...
    'actual_value', NaN, 'expected_value', NaN);
failed = find(~rows.pass, 1, 'first');
if isempty(failed)
    return;
end
row = rows(failed, :);
first.M_target = row.M_target;
first.sample = row.cross_sample;
if row.order_rank_measured ~= row.order_rank_theory
    first.signal = 'phase_order_rank';
    first.actual_value = row.order_rank_measured;
    first.expected_value = row.order_rank_theory;
elseif row.Mp_measured ~= row.Mp_theory
    first.signal = 'Mp';
    first.actual_value = row.Mp_measured;
    first.expected_value = row.Mp_theory;
elseif row.Sp_measured ~= row.Sp_theory
    first.signal = 'Sp';
    first.actual_value = row.Sp_measured;
    first.expected_value = row.Sp_theory;
elseif row.slot_spread > 1
    first.signal = 'slot_spread';
    first.actual_value = row.slot_spread;
    first.expected_value = 1;
elseif row.cross_to_set_delay_ticks ~= 2
    first.signal = 'cross_to_set_delay_ticks';
    first.actual_value = row.cross_to_set_delay_ticks;
    first.expected_value = 2;
elseif row.set_rise_count_measured < 4
    first.signal = 'set_rise_count_measured';
    first.actual_value = row.set_rise_count_measured;
    first.expected_value = 4;
else
    first.signal = 'adjacent_period_error';
    first.actual_value = row.period_max_abs_error_ticks;
    first.expected_value = 0;
end
end

function theory_logic_phase_figure(path, rows)
figureHandle = figure('Visible', 'off', 'Color', 'w', ...
    'Position', [100 100 1280 820]);
figureCleanup = onCleanup(@() close(figureHandle));
layout = tiledlayout(3, 1, 'TileSpacing', 'compact', ...
    'Padding', 'compact');
title(layout, 'Four-phase threshold slots: order 4 -> 3 -> 2 -> 1');
colors = lines(4);

nexttile;
hold on;
for p = 1:4
    subset = rows(rows.threshold_index_p == p, :);
    plot(subset.M_target, subset.Sp_measured, ...
        'Color', colors(p, :), 'LineWidth', 1.1);
end
ylabel('Measured S_p (updates)');
legend('phase 4', 'phase 3', 'phase 2', 'phase 1', ...
    'Location', 'northwest');
grid on;

nexttile;
hold on;
for p = 1:4
    subset = rows(rows.threshold_index_p == p, :);
    plot(subset.M_target, subset.Mp_measured - subset.Mp_theory, ...
        'Color', colors(p, :), 'LineWidth', 1.0);
end
ylabel('M_p error');
grid on;

nexttile;
firstRows = rows(rows.threshold_index_p == 1, :);
plot(firstRows.M_target, firstRows.slot_spread, ...
    'k-', 'LineWidth', 1.3);
yline(1, 'r--', 'Allowed maximum');
xlabel('M');
ylabel('max(S_p)-min(S_p)');
ylim([-0.1 1.3]);
grid on;

exportgraphics(figureHandle, path, 'Resolution', 180);
clear figureCleanup;
end
