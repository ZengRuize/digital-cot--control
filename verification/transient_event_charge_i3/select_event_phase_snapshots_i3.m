function [snapshots, evidence] = select_event_phase_snapshots_i3( ...
        logic, loadA, stableStartS, stableStopS)
%SELECT_EVENT_PHASE_SNAPSHOTS_I3 Select one diverse point per FSM/A bin.
%   The result contains exactly 5 FSM states x 4 accumulator bins. A
%   deterministic rare-stratum-first maximin rule promotes diversity in
%   t mod 1 us, Q pattern, Q age, next-threshold distance, and code-boundary
%   distance without weakening the exact stratification requirement.

arguments
    logic (1, 1) struct
    loadA (1, 1) double {mustBeFinite, mustBePositive}
    stableStartS (1, 1) double {mustBeFinite, mustBeNonnegative}
    stableStopS (1, 1) double {mustBeFinite, mustBePositive}
end

required = {'time_s', 'state', 'accumulator', 'u', 'q'};
assert(all(isfield(logic, required)), 'TransientI3:A2LogicSchema', ...
    'Snapshot selection logic is missing one or more required fields.');
time = double(logic.time_s(:));
state = double(logic.state(:));
accumulator = double(logic.accumulator(:));
u = double(logic.u(:));
q = logical(logic.q);
sampleCount = numel(time);
assert(stableStopS > stableStartS && ...
    stableStopS - stableStartS >= 20e-6, ...
    'TransientI3:A2StableWindowTooShort', ...
    'The qualified steady trace must span at least 20 us.');
assert(numel(state) == sampleCount && numel(accumulator) == sampleCount && ...
    numel(u) == sampleCount && isequal(size(q), [sampleCount, 4]), ...
    'TransientI3:A2LogicShape', ...
    'A2 logic signals must share one scalar logic timebase.');
assert(all(isfinite(time)) && all(diff(time) > 0) && ...
    all(isfinite(state)) && all(isfinite(accumulator)) && all(isfinite(u)), ...
    'TransientI3:A2LogicFinite', ...
    'A2 snapshot-selection inputs must be finite with increasing time.');
assert(all(state == fix(state) & state >= 0 & state <= 4), ...
    'TransientI3:A2StateRange', 'FSM state must be an integer from 0 to 4.');

binEdges = [0, 0.5e6, 1.0e6, 1.5e6, inf];
accumulatorBin = discretize(accumulator, binEdges);
stable = time >= stableStartS & time <= stableStopS;
assert(all(~isnan(accumulatorBin(stable))), ...
    'TransientI3:A2AccumulatorRange', ...
    'Stable-window accumulator values must be nonnegative.');

qPattern = sum(double(q) .* 2 .^ (0:3), 2);
qAge = qTransitionAge(q);
thresholds = [0.5e6, 1.0e6, 1.5e6, 2.0e6];
nextThreshold = thresholds(max(1, min(4, accumulatorBin))).';
nextDistance = max(nextThreshold - accumulator, 0);
mInstant = nan(sampleCount, 1);
validU = u > 0;
mInstant(validU) = ceil(2e6 ./ u(validU));
codeDistance = nan(sampleCount, 1);
codeDistance(validU) = codeBoundaryDistance( ...
    u(validU), mInstant(validU), 2e6);
timeModulo = mod(time, 1e-6);

strata = zeros(20, 3);
cursor = 0;
for fsmState = 0:4
    for bin = 1:4
        cursor = cursor + 1;
        count = sum(stable & state == fsmState & accumulatorBin == bin & ...
            validU & isfinite(codeDistance));
        assert(count > 0, 'TransientI3:A2MissingStratum', ...
            'Load %.17g A has no candidate for FSM state %d, bin %d.', ...
            loadA, fsmState, bin);
        strata(cursor, :) = [fsmState, bin, count];
    end
end
[~, order] = sortrows(strata, [3, 1, 2]);
strata = strata(order, :);

selected = zeros(20, 1);
selectionScore = zeros(20, 1);
ageScale = max(log1p(qAge(stable, :)), [], 1);
ageScale(ageScale == 0) = 1;
finiteCode = codeDistance(stable & isfinite(codeDistance));
codeScale = max(max(finiteCode) - min(finiteCode), 1);
for stratumIndex = 1:20
    fsmState = strata(stratumIndex, 1);
    bin = strata(stratumIndex, 2);
    candidates = find(stable & state == fsmState & ...
        accumulatorBin == bin & validU & isfinite(codeDistance));
    scores = diversityScore(candidates, selected(1:stratumIndex - 1), ...
        timeModulo, qPattern, qAge, nextDistance, codeDistance, ...
        ageScale, codeScale);
    [selectionScore(stratumIndex), best] = max(scores);
    selected(stratumIndex) = candidates(best);
end

% Restore the public table to deterministic state/bin order.
publicOrder = sortrows([(1:20).', strata(:, 1:2)], [2, 3]);
publicOrder = publicOrder(:, 1);
selected = selected(publicOrder);
selectionScore = selectionScore(publicOrder);
strata = strata(publicOrder, :);
caseId = strings(20, 1);
for index = 1:20
    caseId(index) = sprintf('L%03d_S%d_B%d', round(loadA), ...
        strata(index, 1), strata(index, 2));
end
activePhase = zeros(20, 1);
for index = 1:20
    bits = find(q(selected(index), :));
    if isscalar(bits)
        activePhase(index) = bits;
    end
end

snapshots = table(caseId, repmat(loadA, 20, 1), strata(:, 1), ...
    strata(:, 2), selected, time(selected), timeModulo(selected), ...
    qPattern(selected), activePhase, q(selected, 1), q(selected, 2), ...
    q(selected, 3), q(selected, 4), qAge(selected, 1), ...
    qAge(selected, 2), qAge(selected, 3), qAge(selected, 4), ...
    accumulator(selected), u(selected), nextDistance(selected), ...
    codeDistance(selected), selectionScore, strata(:, 3), ...
    'VariableNames', {'case_id', 'load_A', 'fsm_state', ...
    'accumulator_bin', 'logic_index', 'absolute_time_s', ...
    'time_mod_1us_s', 'q_pattern', 'active_phase', 'q1', 'q2', 'q3', ...
    'q4', 'q_age1_ticks', 'q_age2_ticks', 'q_age3_ticks', ...
    'q_age4_ticks', 'accumulator_counts', 'u_counts', ...
    'next_threshold_distance_counts', 'code_boundary_distance_counts', ...
    'selection_score', 'candidate_count'});
assert(height(snapshots) == 20 && ...
    height(unique(snapshots(:, {'fsm_state', 'accumulator_bin'}))) == 20, ...
    'TransientI3:A2Stratification', ...
    'Snapshot selector did not produce exact 5-by-4 stratification.');
evidence = struct( ...
    'pass', true, ...
    'load_A', loadA, ...
    'stable_start_s', stableStartS, ...
    'stable_stop_s', stableStopS, ...
    'stable_duration_s', stableStopS - stableStartS, ...
    'selected_count', height(snapshots), ...
    'stratum_count', 20, ...
    'q_pattern_count', numel(unique(snapshots.q_pattern)), ...
    'time_modulo_span_s', max(snapshots.time_mod_1us_s) - ...
    min(snapshots.time_mod_1us_s), ...
    'algorithm', ...
    ['deterministic rare-stratum-first maximin over equal-weight ' ...
    't-modulo, Q-pattern, Q-age, next-threshold, and code-boundary terms']);
end

function score = diversityScore(candidates, selected, timeModulo, ...
        qPattern, qAge, nextDistance, codeDistance, ageScale, codeScale)
if isempty(selected)
    goldenAnchor = (sqrt(5) - 1) / 2 * 1e-6;
    phaseTerm = circularDistance(timeModulo(candidates), goldenAnchor, 1e-6) ...
        / (0.5e-6);
    qTerm = sum(dec2bin(qPattern(candidates), 4) == '1', 2) / 4;
    ageTerm = sum(log1p(qAge(candidates, :)) ./ ageScale, 2) / 4;
    thresholdTerm = nextDistance(candidates) / 0.5e6;
    codeTerm = codeDistance(candidates) / codeScale;
    score = phaseTerm + qTerm + ageTerm + thresholdTerm + codeTerm;
    return;
end
score = inf(numel(candidates), 1);
for selectedIndex = 1:numel(selected)
    reference = selected(selectedIndex);
    phaseTerm = circularDistance(timeModulo(candidates), ...
        timeModulo(reference), 1e-6) / (0.5e-6);
    qTerm = bitHamming(qPattern(candidates), qPattern(reference)) / 4;
    ageTerm = sum(abs(log1p(qAge(candidates, :)) - ...
        log1p(qAge(reference, :))) ./ ageScale, 2) / 4;
    thresholdTerm = abs(nextDistance(candidates) - ...
        nextDistance(reference)) / 0.5e6;
    codeTerm = abs(codeDistance(candidates) - codeDistance(reference)) ...
        / codeScale;
    score = min(score, phaseTerm + qTerm + ageTerm + ...
        thresholdTerm + codeTerm);
end
end

function distance = circularDistance(first, second, period)
linear = abs(first - second);
distance = min(linear, period - linear);
end

function count = bitHamming(first, second)
count = zeros(size(first));
for bit = 1:4
    count = count + double(bitget(uint8(first), bit) ~= ...
        bitget(uint8(second), bit));
end
end

function age = qTransitionAge(q)
age = ones(size(q));
for phase = 1:4
    for index = 2:size(q, 1)
        if q(index, phase) == q(index - 1, phase)
            age(index, phase) = age(index - 1, phase) + 1;
        end
    end
end
end

function distance = codeBoundaryDistance(u, m, target)
lower = ceil(target ./ m);
upper = inf(size(m));
hasUpper = m > 1;
upper(hasUpper) = ceil(target ./ (m(hasUpper) - 1));
distance = max(min(u - lower, upper - u), 0);
end
