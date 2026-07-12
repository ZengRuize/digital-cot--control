function ab = run_closed_loop_ab()
%RUN_CLOSED_LOOP_AB Compare native and live-RTL controllers on one plant.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
modelFolder = fullfile(projectRoot, 'model');
resultsFolder = fullfile(projectRoot, 'results', 'equivalence');
if ~isfolder(resultsFolder)
    mkdir(resultsFolder);
end
run(fullfile(modelFolder, 'init_four_phase_dcot.m'));
addpath(fullfile(projectRoot, 'verification'));

nativeRun = runOneModel('four_phase_dcot_native_bittrue', false, ...
    modelFolder, load_stop_time, max_step_cont);
nativeMetrics = calculateMetrics(nativeRun.logs, ...
    'four_phase_dcot_native_bittrue', load_stop_time, ...
    max_step_cont, powergui_Ts, Ts_ctrl, Ts_logic, ...
    IL_adc_counts_per_A, Vo_ref, load_t1, load_t2, load_t3, load_t4, ...
    load_I1, load_I2, load_I3, load_I4, load_I5);
writeJson(fullfile(resultsFolder, ...
    'closed_loop_native_metrics.json'), nativeMetrics);

rtlRun = runOneModel('four_phase_dcot_rtl_cosim', true, ...
    modelFolder, load_stop_time, max_step_cont);
rtlMetrics = calculateMetrics(rtlRun.logs, ...
    'four_phase_dcot_rtl_cosim', load_stop_time, ...
    max_step_cont, powergui_Ts, Ts_ctrl, Ts_logic, ...
    IL_adc_counts_per_A, Vo_ref, load_t1, load_t2, load_t3, load_t4, ...
    load_I1, load_I2, load_I3, load_I4, load_I5);
writeJson(fullfile(resultsFolder, ...
    'closed_loop_rtl_metrics.json'), rtlMetrics);

ab = compareRuns(nativeRun.logs, rtlRun.logs, nativeMetrics, rtlMetrics);
ab.native_model = nativeMetrics.model;
ab.rtl_model = rtlMetrics.model;
ab.logic_sample_s = Ts_logic;
ab.adc_sample_s = Ts_ctrl;
ab.current_adc_delay_s = 5 * Ts_ctrl;
ab.powergui_sample_s = powergui_Ts;
ab.max_step_s = max_step_cont;
ab.load_profile_A = [load_I1, load_I2, load_I3, load_I4, load_I5];
ab.pass = nativeMetrics.pass && rtlMetrics.pass && ab.pass_waveform_match;

writeJson(fullfile(resultsFolder, ...
    'closed_loop_ab_metrics.json'), ab);
save(fullfile(resultsFolder, 'closed_loop_ab_metrics.mat'), ...
    'nativeMetrics', 'rtlMetrics', 'ab');
saveComparisonPlot(nativeRun.logs, rtlRun.logs, resultsFolder);

fprintf('NATIVE_CLOSED_LOOP_PASS=%d\n', nativeMetrics.pass);
fprintf('RTL_CLOSED_LOOP_PASS=%d\n', rtlMetrics.pass);
fprintf('AB_MAX_DV_MV=%.9g\n', ab.vout_max_abs_delta_mV);
fprintf('AB_Q_MISMATCH=%d\n', ab.q_mismatch_count);
fprintf('CLOSED_LOOP_AB_PASS=%d\n', ab.pass);
assert(ab.pass, 'Closed-loop native/RTL A/B verification failed.');
end

function result = runOneModel(modelName, useRtl, modelFolder, stopTime, maxStep)
modelFile = fullfile(modelFolder, [modelName '.slx']);
assert(isfile(modelFile), 'Missing closed-loop model: %s', modelFile);
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
load_system(modelFile);
modelCleanup = onCleanup(@() close_system(modelName, 0));
clearStreamingMarks(modelName);

controller = [modelName '/DCOT_Verilog_Equivalent_4Phase'];
specifications = {
    [modelName '/Voltage Measurement'], 1, 'vout';
    [modelName '/Load_Profile_No_Function'], 1, 'load_cmd';
    [modelName '/Normalize_IL1_Back_To_sfix14'], 1, 'il1_adc';
    [modelName '/From28'], 1, 'il2_adc';
    [modelName '/Normalize_IL3_Back_To_sfix14'], 1, 'il3_adc';
    [modelName '/From30'], 1, 'il4_adc';
    controller, 1, 'q1';
    controller, 2, 'q2';
    controller, 3, 'q3';
    controller, 4, 'q4';
    controller, 5, 'state';
    controller, 6, 'iave_adc';
    controller, 7, 'accumulator';
    controller, 8, 'set_bus';
    [modelName '/GateDriver_1Phase1'], 1, 'qh1';
    [modelName '/GateDriver_1Phase2'], 1, 'qh2';
    [modelName '/GateDriver_1Phase3'], 1, 'qh3';
    [modelName '/GateDriver_1Phase4'], 1, 'qh4';
    [modelName '/LowSide1_ZeroCurrentClamp'], 1, 'ql1';
    [modelName '/LowSide2_ZeroCurrentClamp'], 1, 'ql2';
    [modelName '/LowSide3_ZeroCurrentClamp'], 1, 'ql3';
    [modelName '/LowSide4_ZeroCurrentClamp'], 1, 'ql4'};
for index = 1:size(specifications, 1)
    instrumentPort(specifications{index, 1}, ...
        specifications{index, 2}, specifications{index, 3});
end

if useRtl
    launch_modelsim_cosim_batch();
    pause(6);
end

simulationInput = Simulink.SimulationInput(modelName);
if useRtl
    cosim = [controller '/RTL_HDL_Cosimulation'];
    simulationInput = simulationInput.setBlockParameter(cosim, ...
        'PortTimes', '[-ones(1,6),Ts_logic*ones(1,12)]');
    simulationInput = simulationInput.setBlockParameter(cosim, ...
        'TimingScaleFactor', '0.99999984');
end
simulationInput = simulationInput.setModelParameter( ...
    'StopTime', num2str(stopTime, '%.17g'), ...
    'MaxStep', num2str(maxStep, '%.17g'), ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'ReturnWorkspaceOutputs', 'on');
simulationOutput = sim(simulationInput);
result.logs = simulationOutput.logsout;
clear modelCleanup;
end

function metrics = calculateMetrics(logs, modelName, stopTime, maxStep, ...
        powerguiStep, adcSample, logicSample, currentScale, voutReference, ...
        t1, t2, t3, t4, i1, i2, i3, i4, i5)
voutSeries = logs.get('vout').Values;
time = double(voutSeries.Time);
vout = squeeze(double(voutSeries.Data));
plateauNames = {'10A', '60A', '100A', '50A', '20A'};
plateauWindows = [
    0.90e-3, 1.19e-3;
    1.25e-3, 1.40e-3;
    1.45e-3, 1.60e-3;
    1.65e-3, 1.80e-3;
    1.85e-3, 2.05e-3];

metrics.model = fullfile(fileparts(fileparts(mfilename('fullpath'))), ...
    'model', [modelName '.slx']);
metrics.stop_time_s = stopTime;
metrics.max_step_s = maxStep;
metrics.powergui_sample_s = powerguiStep;
metrics.adc_sample_s = adcSample;
metrics.logic_clock_s = logicSample;
metrics.current_adc_counts_per_A = currentScale;
metrics.function_block_count = forbiddenFunctionCount(modelName);
metrics.nonfinite_value_count = nonfiniteValueCount(logs, {
    'vout', 'load_cmd', 'q1', 'q2', 'q3', 'q4', ...
    'state', 'iave_adc', 'accumulator', 'set_bus', ...
    'il1_adc', 'il2_adc', 'il3_adc', 'il4_adc', ...
    'qh1', 'qh2', 'qh3', 'qh4', 'ql1', 'ql2', 'ql3', 'ql4'});
metrics.plateaus = repmat(emptyPlateau(), 1, numel(plateauNames));
for index = 1:numel(plateauNames)
    mask = time >= plateauWindows(index, 1) & ...
        time <= plateauWindows(index, 2);
    metrics.plateaus(index).name = plateauNames{index};
    metrics.plateaus(index).vout_mean_V = mean(vout(mask));
    metrics.plateaus(index).vout_min_V = min(vout(mask));
    metrics.plateaus(index).vout_max_V = max(vout(mask));
    metrics.plateaus(index).vout_ripple_pp_mV = ...
        1e3 * (max(vout(mask)) - min(vout(mask)));
    metrics.plateaus(index).phase_frequency_kHz = zeros(1, 4);
    metrics.plateaus(index).phase_current_mean_A = zeros(1, 4);
    for phase = 1:4
        metrics.plateaus(index).phase_frequency_kHz(phase) = ...
            risingEdgeFrequency(logs, ['qh' num2str(phase)], ...
            plateauWindows(index, :)) / 1e3;
        series = logs.get(['il' num2str(phase) '_adc']).Values;
        currentMask = series.Time >= plateauWindows(index, 1) & ...
            series.Time <= plateauWindows(index, 2);
        metrics.plateaus(index).phase_current_mean_A(phase) = ...
            mean(double(series.Data(currentMask))) / currentScale;
    end
    currents = metrics.plateaus(index).phase_current_mean_A;
    metrics.plateaus(index).phase_current_imbalance_A = ...
        max(currents) - min(currents);
end

events = [t1, i1, i2; t2, i2, i3; t3, i3, i4; t4, i4, i5];
metrics.events = repmat(emptyEvent(), 1, size(events, 1));
for index = 1:size(events, 1)
    eventTime = events(index, 1);
    preMask = time >= eventTime - 20e-6 & time < eventTime;
    eventMask = time >= eventTime & time <= eventTime + 80e-6;
    preMean = mean(vout(preMask));
    metrics.events(index).time_s = eventTime;
    metrics.events(index).from_A = events(index, 2);
    metrics.events(index).to_A = events(index, 3);
    metrics.events(index).pre_vout_mean_V = preMean;
    metrics.events(index).min_V = min(vout(eventMask));
    metrics.events(index).max_V = max(vout(eventMask));
    metrics.events(index).undershoot_from_pre_mV = ...
        max(0, preMean - metrics.events(index).min_V) * 1e3;
    metrics.events(index).overshoot_from_pre_mV = ...
        max(0, metrics.events(index).max_V - preMean) * 1e3;
end

regulatedMask = time >= plateauWindows(1, 1);
metrics.vout_global_min_V = min(vout(regulatedMask));
metrics.vout_global_max_V = max(vout(regulatedMask));
metrics.vout_worst_abs_error_mV = 1e3 * ...
    max(abs(vout(regulatedMask) - voutReference));
metrics.phase_current_min_A = zeros(1, 4);
metrics.phase_current_max_A = zeros(1, 4);
metrics.shootthrough_detected = false(1, 4);
for phase = 1:4
    currentSeries = logs.get(['il' num2str(phase) '_adc']).Values;
    currentA = double(currentSeries.Data) / currentScale;
    metrics.phase_current_min_A(phase) = min(currentA);
    metrics.phase_current_max_A(phase) = max(currentA);
    metrics.shootthrough_detected(phase) = ...
        gateOverlapDetected(logs, phase, plateauWindows(1, 1));
end

plateauMeans = [metrics.plateaus.vout_mean_V];
plateauRipple = [metrics.plateaus.vout_ripple_pp_mV];
phaseFrequencies = vertcat(metrics.plateaus.phase_frequency_kHz);
eventUndershoot = [metrics.events.undershoot_from_pre_mV];
eventOvershoot = [metrics.events.overshoot_from_pre_mV];
metrics.pass_plateau_regulation = ...
    all(abs(plateauMeans - voutReference) <= 20e-3);
metrics.pass_global_regulation = metrics.vout_worst_abs_error_mV <= 50;
metrics.pass_ripple = all(plateauRipple <= 10);
metrics.pass_event_transient = ...
    all(eventUndershoot <= 50) && all(eventOvershoot <= 50);
metrics.pass_switching_active = ...
    all(phaseFrequencies(:) >= 50 & phaseFrequencies(:) <= 1000);
metrics.pass_no_shootthrough = ~any(metrics.shootthrough_detected);
metrics.pass_phase_balance = ...
    max([metrics.plateaus.phase_current_imbalance_A]) <= 0.5;
metrics.pass_peak_current_limit = max(metrics.phase_current_max_A) <= 36;
metrics.pass_finite_signals = metrics.nonfinite_value_count == 0;
metrics.pass_no_function_blocks = metrics.function_block_count == 0;
metrics.pass = metrics.pass_plateau_regulation && ...
    metrics.pass_global_regulation && metrics.pass_ripple && ...
    metrics.pass_event_transient && metrics.pass_switching_active && ...
    metrics.pass_no_shootthrough && metrics.pass_phase_balance && ...
    metrics.pass_peak_current_limit && metrics.pass_finite_signals && ...
    metrics.pass_no_function_blocks;
end

function ab = compareRuns(nativeLogs, rtlLogs, nativeMetrics, rtlMetrics)
nativeVout = nativeLogs.get('vout').Values;
rtlVout = rtlLogs.get('vout').Values;
[time, nativeData, rtlData] = alignSeries(nativeVout, rtlVout, 'linear');
delta = nativeData - rtlData;
mask = time >= 0.9e-3;
assert(any(mask), 'No overlapping regulated Vout samples for A/B comparison.');
ab.vout_max_abs_delta_mV = 1e3 * max(abs(delta(mask)));
ab.vout_rmse_delta_mV = 1e3 * sqrt(mean(delta(mask).^2));
ab.comparison_start_s = time(1);
ab.comparison_stop_s = time(end);
ab.nonfinite_value_count = nnz(~isfinite(nativeData)) + ...
    nnz(~isfinite(rtlData));

ab.q_mismatch_count = 0;
for phase = 1:4
    nativeQ = nativeLogs.get(['q' num2str(phase)]).Values;
    rtlQ = rtlLogs.get(['q' num2str(phase)]).Values;
    [~, nq, rq] = alignSeries(nativeQ, rtlQ, 'previous');
    nq = nq > 0.5;
    rq = rq > 0.5;
    ab.q_mismatch_count = ab.q_mismatch_count + nnz(nq ~= rq);
end

internalNames = {'state', 'iave_adc', 'accumulator', 'set_bus'};
ab.internal_mismatch_count = 0;
ab.internal_mismatch_by_signal = struct();
for index = 1:numel(internalNames)
    name = internalNames{index};
    [~, nativeValue, rtlValue] = alignSeries( ...
        nativeLogs.get(name).Values, rtlLogs.get(name).Values, 'previous');
    mismatch = nnz(nativeValue ~= rtlValue);
    ab.internal_mismatch_by_signal.(name) = mismatch;
    ab.internal_mismatch_count = ab.internal_mismatch_count + mismatch;
    ab.nonfinite_value_count = ab.nonfinite_value_count + ...
        nnz(~isfinite(nativeValue)) + nnz(~isfinite(rtlValue));
end

ab.phase_current_max_abs_delta_A = 0;
ab.phase_current_rmse_delta_A = 0;
assert(nativeMetrics.current_adc_counts_per_A == ...
    rtlMetrics.current_adc_counts_per_A, ...
    'Native and RTL current ADC scales differ.');
currentScale = nativeMetrics.current_adc_counts_per_A;
for phase = 1:4
    name = ['il' num2str(phase) '_adc'];
    n = nativeLogs.get(name).Values;
    r = rtlLogs.get(name).Values;
    [~, nd, rd] = alignSeries(n, r, 'previous');
    d = (nd - rd) / currentScale;
    ab.phase_current_max_abs_delta_A = max( ...
        ab.phase_current_max_abs_delta_A, max(abs(d)));
    ab.phase_current_rmse_delta_A = max( ...
        ab.phase_current_rmse_delta_A, sqrt(mean(d.^2)));
end

nativeMeans = [nativeMetrics.plateaus.vout_mean_V];
rtlMeans = [rtlMetrics.plateaus.vout_mean_V];
nativeRipple = [nativeMetrics.plateaus.vout_ripple_pp_mV];
rtlRipple = [rtlMetrics.plateaus.vout_ripple_pp_mV];
nativeUnder = [nativeMetrics.events.undershoot_from_pre_mV];
rtlUnder = [rtlMetrics.events.undershoot_from_pre_mV];
nativeOver = [nativeMetrics.events.overshoot_from_pre_mV];
rtlOver = [rtlMetrics.events.overshoot_from_pre_mV];
ab.plateau_mean_max_delta_mV = 1e3 * max(abs(nativeMeans - rtlMeans));
ab.plateau_ripple_max_delta_mV = max(abs(nativeRipple - rtlRipple));
ab.event_undershoot_max_delta_mV = max(abs(nativeUnder - rtlUnder));
ab.event_overshoot_max_delta_mV = max(abs(nativeOver - rtlOver));
ab.pass_waveform_match = ...
    ab.q_mismatch_count == 0 && ...
    ab.internal_mismatch_count == 0 && ...
    ab.nonfinite_value_count == 0 && ...
    ab.vout_max_abs_delta_mV <= 0.5 && ...
    ab.vout_rmse_delta_mV <= 0.1 && ...
    ab.plateau_mean_max_delta_mV <= 0.1 && ...
    ab.plateau_ripple_max_delta_mV <= 0.2 && ...
    ab.event_undershoot_max_delta_mV <= 1.0 && ...
    ab.event_overshoot_max_delta_mV <= 1.0 && ...
    ab.phase_current_max_abs_delta_A <= 0.1 && ...
    ab.phase_current_rmse_delta_A <= 0.02;
end

function [time, firstData, secondData] = alignSeries( ...
        firstSeries, secondSeries, interpolationMethod)
firstTime = double(firstSeries.Time(:));
secondTime = double(secondSeries.Time(:));
firstDataRaw = squeeze(double(firstSeries.Data));
secondDataRaw = squeeze(double(secondSeries.Data));
firstDataRaw = firstDataRaw(:);
secondDataRaw = secondDataRaw(:);
[firstTime, firstIndex] = unique(firstTime, 'last');
[secondTime, secondIndex] = unique(secondTime, 'last');
firstDataRaw = firstDataRaw(firstIndex);
secondDataRaw = secondDataRaw(secondIndex);
overlapStart = max(firstTime(1), secondTime(1));
overlapStop = min(firstTime(end), secondTime(end));
assert(overlapStop >= overlapStart, 'Compared signals have no time overlap.');
firstMask = firstTime >= overlapStart & firstTime <= overlapStop;
secondMask = secondTime >= overlapStart & secondTime <= overlapStop;
time = unique([firstTime(firstMask); secondTime(secondMask)]);
firstData = interp1(firstTime, firstDataRaw, time, interpolationMethod);
secondData = interp1(secondTime, secondDataRaw, time, interpolationMethod);
end

function instrumentPort(blockPath, portNumber, signalName)
ports = get_param(blockPath, 'PortHandles');
portHandle = ports.Outport(portNumber);
lineHandle = get_param(portHandle, 'Line');
if lineHandle ~= -1
    set_param(lineHandle, 'Name', signalName);
end
Simulink.sdi.markSignalForStreaming(portHandle, 'on');
end

function clearStreamingMarks(modelName)
controller = [modelName '/DCOT_Verilog_Equivalent_4Phase'];
blocks = find_system(controller, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
for index = 1:numel(blocks)
    ports = get_param(blocks{index}, 'PortHandles');
    if isfield(ports, 'Outport')
        for portIndex = 1:numel(ports.Outport)
            Simulink.sdi.markSignalForStreaming( ...
                ports.Outport(portIndex), 'off');
        end
    end
end
end

function count = nonfiniteValueCount(logs, signalNames)
count = 0;
for index = 1:numel(signalNames)
    values = logs.get(signalNames{index}).Values;
    count = count + nnz(~isfinite(double(values.Time(:))));
    count = count + nnz(~isfinite(double(values.Data(:))));
end
end

function count = forbiddenFunctionCount(modelName)
wasLoaded = bdIsLoaded(modelName);
if ~wasLoaded
    projectRoot = fileparts(fileparts(mfilename('fullpath')));
    modelFile = fullfile(projectRoot, 'model', [modelName '.slx']);
    assert(isfile(modelFile), 'Missing model for static audit: %s', modelFile);
    load_system(modelFile);
    modelCleanup = onCleanup(@() close_system(modelName, 0));
end
blocks = find_system(modelName, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
count = 0;
for index = 1:numel(blocks)
    blockType = get_param(blocks{index}, 'BlockType');
    maskType = get_param(blocks{index}, 'MaskType');
    isHdlCosimulationBridge = ...
        contains(blocks{index}, 'RTL_HDL_Cosimulation') || ...
        contains(lower(maskType), 'hdl cosimulation');
    forbidden = strcmp(blockType, 'MATLABFunction') || ...
        strcmp(blockType, 'Fcn') || ...
        strcmp(blockType, 'MATLABSystem') || ...
        (strcmp(blockType, 'S-Function') && ~isHdlCosimulationBridge) || ...
        contains(lower(maskType), 'matlab function') || ...
        contains(lower(maskType), 'interpreted matlab');
    count = count + double(forbidden);
end
if ~wasLoaded
    clear modelCleanup;
end
end

function result = risingEdgeFrequency(logs, signalName, window)
series = logs.get(signalName).Values;
mask = series.Time >= window(1) & series.Time <= window(2);
t = double(series.Time(mask));
v = squeeze(double(series.Data(mask))) > 0.5;
edgeTimes = t(find(diff(v) > 0) + 1);
if numel(edgeTimes) < 2
    result = 0;
else
    result = (numel(edgeTimes) - 1) / (edgeTimes(end) - edgeTimes(1));
end
end

function detected = gateOverlapDetected(logs, phase, startTime)
qh = logs.get(['qh' num2str(phase)]).Values;
ql = logs.get(['ql' num2str(phase)]).Values;
t = unique([qh.Time(qh.Time >= startTime); ql.Time(ql.Time >= startTime)]);
qhValue = interp1(qh.Time, double(qh.Data), t, 'previous', 'extrap');
qlValue = interp1(ql.Time, double(ql.Data), t, 'previous', 'extrap');
detected = any(qhValue > 0.5 & qlValue > 0.5);
end

function p = emptyPlateau()
p = struct('name', '', 'vout_mean_V', NaN, 'vout_min_V', NaN, ...
    'vout_max_V', NaN, 'vout_ripple_pp_mV', NaN, ...
    'phase_frequency_kHz', zeros(1, 4), ...
    'phase_current_mean_A', zeros(1, 4), ...
    'phase_current_imbalance_A', NaN);
end

function e = emptyEvent()
e = struct('time_s', 0, 'from_A', 0, 'to_A', 0, ...
    'pre_vout_mean_V', NaN, 'min_V', NaN, 'max_V', NaN, ...
    'undershoot_from_pre_mV', NaN, 'overshoot_from_pre_mV', NaN);
end

function writeJson(path, value)
fileId = fopen(path, 'w');
assert(fileId ~= -1, 'Cannot open JSON output: %s', path);
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear fileCleanup;
end

function saveComparisonPlot(nativeLogs, rtlLogs, resultsFolder)
n = nativeLogs.get('vout').Values;
r = rtlLogs.get('vout').Values;
t = double(n.Time);
nv = squeeze(double(n.Data));
rv = interp1(double(r.Time), squeeze(double(r.Data)), t, 'linear', 'extrap');
loadSeries = nativeLogs.get('load_cmd').Values;
figureHandle = figure('Visible', 'off', 'Color', 'white', ...
    'Position', [100 100 1200 720]);
cleanup = onCleanup(@() close(figureHandle));
subplot(3, 1, 1);
plot(t * 1e3, nv, 'b', t * 1e3, rv, '--r');
ylabel('Vout (V)'); grid on; legend('Native', 'RTL');
title('Four-phase DCOT closed-loop A/B');
subplot(3, 1, 2);
plot(t * 1e3, (nv - rv) * 1e3, 'k');
ylabel('\DeltaVout (mV)'); grid on;
subplot(3, 1, 3);
plot(double(loadSeries.Time) * 1e3, double(loadSeries.Data), 'm');
xlabel('Time (ms)'); ylabel('Load (A)'); grid on;
exportgraphics(figureHandle, fullfile(resultsFolder, ...
    'closed_loop_ab.png'), 'Resolution', 160);
clear cleanup;
end
