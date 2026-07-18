function [timeline, metrics] = extract_causal_timeline_i3(trace, request)
%EXTRACT_CAUSAL_TIMELINE_I3 Derive the B/C event chain from one trace.
%   Times are relative to the operating-point replay start. A causal Q is
%   accepted only after a post-load sampled-data S0->S4 update and its
%   subsequent threshold/set chain; pre-arranged pulses are excluded.

arguments
    trace (1, 1) struct
    request (1, 1) struct
end

requiredRequest = {'case_id', 'initial_load_A', 'final_load_A', ...
    'event_start_s', 'ramp_end_s', 'stop_time_s', 'logic_sample_s'};
assert(all(isfield(request, requiredRequest)), ...
    'TransientI3:CausalRequestSchema', ...
    'Event request lacks a required causal-timeline field.');
assertTraceSchema(trace);

commandToleranceA = 1e-9;
measuredToleranceA = 1e-6;
settlingBandV = 2e-3;
settlingFilterWindowS = 200e-9;
peakSearchWindowS = 10e-6;
acceptanceWindowTicks = 8;

command = trace.physical.load_command_A;
measured = trace.physical.load_measured_A;
tLoadCommandDetected = firstDeviation(command, request.initial_load_A, ...
    request.event_start_s, commandToleranceA);
preMeasured = preEventLevel(measured, request.event_start_s, ...
    request.initial_load_A);
tLoadPhysicalStart = firstDeviation(measured, preMeasured, ...
    request.event_start_s, measuredToleranceA);

logic = trace.logic;
tVoltageAdcChange = firstDataChange(logic.time_s, ...
    logic.vfb_logic, tLoadPhysicalStart);
currentChanged = false(size(trace.adc.time_s));
for phase = 1:4
    name = sprintf('il%d_A', phase);
    data = trace.adc.(name);
    referenceIndex = find(trace.adc.time_s <= tLoadPhysicalStart, ...
        1, 'last');
    assert(~isempty(referenceIndex), 'TransientI3:CausalAdcPreSample', ...
        'No pre-event current ADC sample exists.');
    currentChanged = currentChanged | data ~= data(referenceIndex);
end
currentIndex = find(trace.adc.time_s > tLoadPhysicalStart & ...
    currentChanged, 1, 'first');
tCurrentAdcChange = valueOrNaN(trace.adc.time_s, currentIndex);

dataChangeTimes = [tVoltageAdcChange, tCurrentAdcChange];
dataChangeTimes = dataChangeTimes(isfinite(dataChangeTimes));
if isempty(dataChangeTimes)
    tFirstDataChange = NaN;
else
    tFirstDataChange = min(dataChangeTimes);
end
[entryIndices, entryValues] = stateEntries(logic.state);
entryTimes = logic.time_s(entryIndices);
s0Location = find(entryValues == 0 & entryTimes >= tFirstDataChange, ...
    1, 'first');
tPostS0 = valueOrNaN(entryTimes, s0Location);
s4Location = [];
pipelinePass = false;
if ~isempty(s0Location)
    candidate = find(entryValues == 4 & ...
        (1:numel(entryValues)).' > s0Location, 1, 'first');
    if ~isempty(candidate)
        between = entryValues(s0Location:candidate).';
        pipelinePass = containsSubsequence(between, [0 1 2 3 4]);
        if pipelinePass
            s4Location = candidate;
        end
    end
end
tPostS4 = valueOrNaN(entryTimes, s4Location);
tPostU = tPostS4;
uAtPostUpdate = sampleAtOrAfter(logic.time_s, logic.u_k_iramp, tPostU);

compareHigh = false(size(logic.time_s));
for phase = 1:4
    compareHigh = compareHigh | logical( ...
        logic.(sprintf('vtr%d_compare', phase)));
end
compareRise = compareHigh & [true; ~compareHigh(1:end - 1)];
thresholdIndex = find(logic.time_s >= tPostS4 & compareRise, 1, 'first');
tThreshold = valueOrNaN(logic.time_s, thresholdIndex);

setEvents = classifySetEvents(logic, tPostS4, ...
    acceptanceWindowTicks, request.logic_sample_s);
if isempty(setEvents)
    tFirstSet = NaN;
    tFirstAcceptedQ = NaN;
    firstAcceptedPhase = 0;
    tFirstRejectedSet = NaN;
else
    setTimes = [setEvents.time_s];
    if isfinite(tThreshold)
        causalSet = find(setTimes >= tThreshold, 1, 'first');
    else
        causalSet = 1;
    end
    tFirstSet = valueOrNaN(setTimes, causalSet);
    accepted = [setEvents.accepted] & setTimes >= tFirstSet;
    acceptedIndex = find(accepted, 1, 'first');
    if isempty(acceptedIndex)
        tFirstAcceptedQ = NaN;
        firstAcceptedPhase = 0;
    else
        tFirstAcceptedQ = setEvents(acceptedIndex).q_rise_time_s;
        firstAcceptedPhase = setEvents(acceptedIndex).phase;
    end
    rejectedIndex = find(~[setEvents.accepted] & ...
        setTimes >= tFirstSet, 1, 'first');
    tFirstRejectedSet = valueOrNaN(setTimes, rejectedIndex);
end

[physical, metrics] = physicalMetrics(trace, request, ...
    settlingBandV, settlingFilterWindowS, peakSearchWindowS, ...
    setEvents);
tCurrentCatchup = currentCatchupTime(physical, request, ...
    tLoadPhysicalStart);

orderedRequired = [request.event_start_s, tLoadPhysicalStart, ...
    tFirstDataChange, tPostS0, tPostS4, tThreshold, tFirstSet, ...
    tFirstAcceptedQ];
dataQualityPass = all(isfinite([ ...
    trace.physical.vout_V.data(:); physical.iSigma_A(:); ...
    physical.iLoad_A(:)])) && all(diff(physical.time_s) > 0);
causalChainPass = pipelinePass && all(isfinite(orderedRequired)) && ...
    all(diff(orderedRequired) >= -1e-15);
failure = '';
if ~dataQualityPass
    failure = 'non-finite or non-monotonic physical trace';
elseif ~pipelinePass
    failure = 'post-load S0->S1->S2->S3->S4 sequence absent';
elseif ~causalChainPass
    failure = ['required command/load/ADC/S0/S4/threshold/set/' ...
        'accepted-Q causal order is incomplete or non-monotonic'];
end

timeline = struct( ...
    'case_id', string(request.case_id), ...
    't_load_command_s', request.event_start_s, ...
    't_load_command_detected_s', tLoadCommandDetected, ...
    't_load_physical_start_s', tLoadPhysicalStart, ...
    't_first_voltage_adc_change_s', tVoltageAdcChange, ...
    't_first_current_adc_change_s', tCurrentAdcChange, ...
    't_first_post_step_S0_s', tPostS0, ...
    't_first_post_step_u_s', tPostU, ...
    'first_post_step_u_counts', double(uAtPostUpdate), ...
    't_first_post_step_S4_s', tPostS4, ...
    't_first_threshold_cross_s', tThreshold, ...
    't_first_set_s', tFirstSet, ...
    't_first_accepted_Q_s', tFirstAcceptedQ, ...
    'first_accepted_phase', firstAcceptedPhase, ...
    't_first_rejected_set_s', tFirstRejectedSet, ...
    't_first_peak_s', metrics.first_peak_time_s, ...
    't_current_catchup_s', tCurrentCatchup, ...
    'accepted_set_count', metrics.accepted_set_count, ...
    'rejected_set_count', metrics.rejected_set_count, ...
    'pipeline_sequence_pass', pipelinePass, ...
    'data_quality_pass', dataQualityPass, ...
    'causal_chain_pass', causalChainPass, ...
    'pass', dataQualityPass && causalChainPass, ...
    'failure', string(failure), ...
    'definition_version', "C-causal-timeline-v1");
end

function assertTraceSchema(trace)
assert(isfield(trace, 'physical') && isfield(trace, 'adc') && ...
    isfield(trace, 'logic'), 'TransientI3:CausalTraceSchema', ...
    'Trace must contain physical, adc and logic domains.');
physicalNames = {'vout_V', 'load_command_A', 'load_measured_A', ...
    'il1_A', 'il2_A', 'il3_A', 'il4_A'};
for index = 1:numel(physicalNames)
    signal = trace.physical.(physicalNames{index});
    assert(isfield(signal, 'time_s') && isfield(signal, 'data') && ...
        numel(signal.time_s) == numel(signal.data), ...
        'TransientI3:CausalPhysicalSchema', ...
        'Malformed physical signal: %s', physicalNames{index});
end
adcNames = {'time_s', 'il1_A', 'il2_A', 'il3_A', 'il4_A'};
logicNames = {'time_s', 'state', 'u_k_iramp', 'set', ...
    'vfb_logic', 'q1', 'q2', 'q3', 'q4', ...
    'vtr1_compare', 'vtr2_compare', 'vtr3_compare', 'vtr4_compare', ...
    'new_set1', 'new_set2', 'new_set3', 'new_set4', 'ocp'};
assert(all(isfield(trace.adc, adcNames)) && ...
    all(isfield(trace.logic, logicNames)), ...
    'TransientI3:CausalLogicSchema', ...
    'ADC or logic trace lacks a required field.');
end

function level = preEventLevel(signal, eventStartS, fallback)
mask = signal.time_s >= eventStartS - 1e-6 & ...
    signal.time_s <= eventStartS;
if any(mask)
    level = median(double(signal.data(mask)));
else
    level = fallback;
end
end

function time = firstDeviation(signal, level, startS, tolerance)
index = find(signal.time_s >= startS & ...
    abs(double(signal.data) - level) > tolerance, 1, 'first');
time = valueOrNaN(signal.time_s, index);
end

function time = firstDataChange(timebase, data, startS)
referenceIndex = find(timebase <= startS, 1, 'last');
assert(~isempty(referenceIndex), 'TransientI3:CausalLogicPreSample', ...
    'No pre-event logic sample exists.');
index = find(timebase > startS & data ~= data(referenceIndex), 1, 'first');
time = valueOrNaN(timebase, index);
end

function [indices, values] = stateEntries(state)
state = double(state(:));
indices = [1; find(state(2:end) ~= state(1:end - 1)) + 1];
values = state(indices);
end

function pass = containsSubsequence(values, sequence)
pass = false;
if numel(values) < numel(sequence)
    return;
end
for index = 1:(numel(values) - numel(sequence) + 1)
    if isequal(values(index:index + numel(sequence) - 1), sequence)
        pass = true;
        return;
    end
end
end

function value = sampleAtOrAfter(timebase, data, time)
if ~isfinite(time)
    value = NaN;
    return;
end
index = find(timebase >= time - 1e-15, 1, 'first');
value = data(index);
end

function events = classifySetEvents(logic, startS, windowTicks, tickS)
setCode = double(logic.set(:));
setStart = setCode ~= 0 & [true; setCode(1:end - 1) ~= setCode(2:end)];
indices = find(setStart & logic.time_s >= startS);
events = repmat(struct('time_s', 0, 'code', 0, 'phase', 0, ...
    'accepted', false, 'q_rise_time_s', NaN), numel(indices), 1);
for index = 1:numel(indices)
    location = indices(index);
    code = round(setCode(location));
    phase = find(code == 2 .^ (0:3), 1, 'first');
    assert(~isempty(phase), 'TransientI3:CausalSetCode', ...
        'Set code is not one-hot: %.17g', setCode(location));
    time = logic.time_s(location);
    window = logic.time_s >= time - 1e-15 & ...
        logic.time_s <= time + windowTicks * tickS + 1e-15;
    newSet = logical(logic.(sprintf('new_set%d', phase)));
    q = logical(logic.(sprintf('q%d', phase)));
    qRise = q & [true; ~q(1:end - 1)];
    qIndex = find(window & qRise, 1, 'first');
    events(index).time_s = time;
    events(index).code = code;
    events(index).phase = phase;
    events(index).accepted = any(window & newSet) && ~isempty(qIndex);
    events(index).q_rise_time_s = valueOrNaN(logic.time_s, qIndex);
end
end

function [physical, metrics] = physicalMetrics(trace, request, ...
        settlingBandV, filterWindowS, peakWindowS, setEvents)
t = double(trace.physical.vout_V.time_s(:));
vout = double(trace.physical.vout_V.data(:));
iLoad = interpolateSignal(trace.physical.load_measured_A, t);
phaseCurrent = zeros(numel(t), 4);
for phase = 1:4
    phaseCurrent(:, phase) = interpolateSignal( ...
        trace.physical.(sprintf('il%d_A', phase)), t);
end
iSigma = sum(phaseCurrent, 2);
baselineMask = t >= request.event_start_s - 1e-6 & ...
    t <= request.event_start_s;
assert(any(baselineMask), 'TransientI3:CausalPeakBaseline', ...
    'No 1 us pre-event Vout baseline exists.');
baselineV = mean(vout(baselineMask));
peakMask = t >= request.event_start_s & ...
    t <= min(request.stop_time_s, request.event_start_s + peakWindowS);
assert(any(peakMask), 'TransientI3:CausalPeakWindow', ...
    'The fixed first-peak search window is empty.');
peakLocations = find(peakMask);
if request.final_load_A > request.initial_load_A
    [peakV, localIndex] = min(vout(peakMask));
    peakDeviation = baselineV - peakV;
    direction = 1;
else
    [peakV, localIndex] = max(vout(peakMask));
    peakDeviation = peakV - baselineV;
    direction = -1;
end
peakIndex = peakLocations(localIndex);
peakTime = t(peakIndex);
dt = median(diff(t));
filterSamples = max(1, round(filterWindowS / dt));
filteredVout = movmean(vout, filterSamples, 'Endpoints', 'shrink');
afterPeak = t >= peakTime;
outside = afterPeak & abs(filteredVout - baselineV) > settlingBandV;
lastOutside = find(outside, 1, 'last');
if isempty(lastOutside)
    settlingTime = peakTime;
elseif lastOutside < numel(t)
    settlingTime = t(lastOutside + 1);
else
    settlingTime = NaN;
end
postMask = t >= request.event_start_s;
deficit = iLoad - iSigma;
qDef = trapz(t(postMask), max(deficit(postMask), 0));
qExc = trapz(t(postMask), max(-deficit(postMask), 0));
iae = trapz(t(postMask), abs(vout(postMask) - baselineV));

qMatrix = false(numel(trace.logic.time_s), 4);
for phase = 1:4
    qMatrix(:, phase) = logical(trace.logic.(sprintf('q%d', phase)));
end
onCount = sum(qMatrix, 2);
overlap = onCount > 1;
overlapEpisodes = sum(overlap & [true; ~overlap(1:end - 1)]);
overlapDuration = sum(diff(trace.logic.time_s) .* double(overlap(1:end - 1)));
acceptedCount = sum([setEvents.accepted]);
rejectedCount = numel(setEvents) - acceptedCount;
metrics = struct( ...
    'baseline_vout_V', baselineV, ...
    'first_peak_vout_V', peakV, ...
    'first_peak_deviation_V', peakDeviation, ...
    'first_peak_time_s', peakTime, ...
    'settling_absolute_time_s', settlingTime, ...
    'settling_time_from_command_s', settlingTime - request.event_start_s, ...
    'settling_band_V', settlingBandV, ...
    'settling_filter_window_s', filterWindowS, ...
    'peak_search_window_s', peakWindowS, ...
    'IAE_Vs', iae, ...
    'q_def_C', qDef, ...
    'q_exc_C', qExc, ...
    'maximum_phase_current_A', max(phaseCurrent, [], 'all'), ...
    'accepted_set_count', acceptedCount, ...
    'rejected_set_count', rejectedCount, ...
    'phase_overlap_episode_count', overlapEpisodes, ...
    'phase_overlap_duration_s', overlapDuration, ...
    'maximum_simultaneously_on_phase_count', max(onCount), ...
    'ocp_any', any(logical(trace.logic.ocp)), ...
    'direction_sign', direction);
physical = struct('time_s', t, 'vout_V', vout, ...
    'iLoad_A', iLoad, 'phase_current_A', phaseCurrent, ...
    'iSigma_A', iSigma);
end

function time = currentCatchupTime(physical, request, startS)
if request.final_load_A > request.initial_load_A
    gap = physical.iSigma_A - physical.iLoad_A;
else
    gap = physical.iLoad_A - physical.iSigma_A;
end
cross = gap >= 0 & [false; gap(1:end - 1) < 0];
index = find(physical.time_s >= startS & cross, 1, 'first');
time = valueOrNaN(physical.time_s, index);
end

function data = interpolateSignal(signal, targetTime)
time = double(signal.time_s(:));
value = double(signal.data(:));
[uniqueTime, indices] = unique(time, 'last');
[uniqueTime, order] = sort(uniqueTime);
indices = indices(order);
assert(numel(uniqueTime) >= 2, 'TransientI3:CausalInterpolation', ...
    'A physical signal has fewer than two unique time samples.');
data = interp1(uniqueTime, value(indices), targetTime, 'linear', 'extrap');
end

function value = valueOrNaN(values, index)
if isempty(index)
    value = NaN;
else
    value = values(index);
end
end
