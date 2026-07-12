function metrics = verify_four_phase_dcot()
%VERIFY_FOUR_PHASE_DCOT Reproducible steady-state and load-step verification.

root = fileparts(mfilename("fullpath"));
run(fullfile(root, "init_four_phase_dcot.m"));

model = "four_phase_dcot";
modelFile = fullfile(root, model + ".slx");
if bdIsLoaded(model)
    close_system(model, 0);
end
open_system(modelFile);
modelCleanup = onCleanup(@() close_system(model, 0));

% Remove streaming marks left by older raw-polarity probes so each requested
% log name resolves to exactly one Signal rather than a nested Dataset.
unmarkPort(model, "348", 1);
unmarkPort(model, "350", 1);
unmarkPort(model, "641", 1);
unmarkPort(model, "642", 1);

signalSpecs = {
    "33",  1, "vout";
    "535", 1, "load_cmd";
    "643", 1, "il1_adc";
    "349", 1, "il2_adc";
    "644", 1, "il3_adc";
    "351", 1, "il4_adc";
    "519", 1, "q1";
    "519", 2, "q2";
    "519", 3, "q3";
    "519", 4, "q4";
    "519", 5, "state";
    "519", 6, "iave_adc";
    "519", 7, "accumulator";
    "519", 8, "set_bus";
    "78",  1, "qh1";
    "99",  1, "qh2";
    "120", 1, "qh3";
    "141", 1, "qh4";
    "633", 1, "ql1";
    "634", 1, "ql2";
    "635", 1, "ql3";
    "636", 1, "ql4";
};

for k = 1:size(signalSpecs, 1)
    instrumentPort(model, signalSpecs{k, 1}, signalSpecs{k, 2}, signalSpecs{k, 3});
end

in = Simulink.SimulationInput(model);
in = in.setModelParameter( ...
    "StopTime", num2str(load_stop_time, "%.15g"), ...
    "MaxStep", num2str(max_step_cont, "%.15g"), ...
    "SignalLogging", "on", ...
    "SignalLoggingName", "logsout", ...
    "ReturnWorkspaceOutputs", "on");
out = sim(in);

logs = out.logsout;
voutSeries = logs.get("vout").Values;
time = double(voutSeries.Time);
vout = squeeze(double(voutSeries.Data));

plateauNames = ["10A", "60A", "100A", "50A", "20A"];
plateauWindows = [
    0.90e-3, 1.19e-3;
    1.25e-3, 1.40e-3;
    1.45e-3, 1.60e-3;
    1.65e-3, 1.80e-3;
    1.85e-3, 2.05e-3];

metrics.model = char(modelFile);
metrics.stop_time_s = load_stop_time;
metrics.max_step_s = max_step_cont;
metrics.powergui_sample_s = powergui_Ts;
metrics.adc_sample_s = Ts_ctrl;
metrics.logic_clock_s = Ts_logic;
metrics.ton_ticks = DCOT_TON_TICKS;
metrics.ton_quantized_s = DCOT_TON_TICKS * Ts_logic;
metrics.min_off_ticks = DCOT_MIN_OFF_TICKS;
metrics.function_block_count = forbiddenFunctionCount(model);
metrics.plateaus = repmat(emptyPlateau(), 1, numel(plateauNames));

for k = 1:numel(plateauNames)
    mask = time >= plateauWindows(k, 1) & time <= plateauWindows(k, 2);
    metrics.plateaus(k).name = char(plateauNames(k));
    metrics.plateaus(k).start_s = plateauWindows(k, 1);
    metrics.plateaus(k).stop_s = plateauWindows(k, 2);
    metrics.plateaus(k).vout_mean_V = mean(vout(mask));
    metrics.plateaus(k).vout_min_V = min(vout(mask));
    metrics.plateaus(k).vout_max_V = max(vout(mask));
    metrics.plateaus(k).vout_ripple_pp_mV = 1e3 * peakToPeak(vout(mask));
    metrics.plateaus(k).phase_frequency_kHz = zeros(1, 4);
    metrics.plateaus(k).phase_current_mean_A = zeros(1, 4);
    for phase = 1:4
        metrics.plateaus(k).phase_frequency_kHz(phase) = ...
            risingEdgeFrequency(logs, "qh" + phase, plateauWindows(k, :)) / 1e3;
        currentSeries = logs.get("il" + phase + "_adc").Values;
        currentMask = currentSeries.Time >= plateauWindows(k, 1) & ...
            currentSeries.Time <= plateauWindows(k, 2);
        metrics.plateaus(k).phase_current_mean_A(phase) = ...
            mean(double(currentSeries.Data(currentMask))) / IL_adc_counts_per_A;
    end
    metrics.plateaus(k).phase_current_imbalance_A = ...
        peakToPeak(metrics.plateaus(k).phase_current_mean_A);
end

events = [
    load_t1, load_I1, load_I2;
    load_t2, load_I2, load_I3;
    load_t3, load_I3, load_I4;
    load_t4, load_I4, load_I5];
metrics.events = repmat(emptyEvent(), 1, size(events, 1));
for k = 1:size(events, 1)
    eventTime = events(k, 1);
    preMask = time >= eventTime - 20e-6 & time < eventTime;
    eventMask = time >= eventTime & time <= eventTime + 80e-6;
    preMean = mean(vout(preMask));
    metrics.events(k).time_s = eventTime;
    metrics.events(k).from_A = events(k, 2);
    metrics.events(k).to_A = events(k, 3);
    metrics.events(k).pre_vout_mean_V = preMean;
    metrics.events(k).min_V = min(vout(eventMask));
    metrics.events(k).max_V = max(vout(eventMask));
    metrics.events(k).undershoot_from_pre_mV = ...
        max(0, preMean - metrics.events(k).min_V) * 1e3;
    metrics.events(k).overshoot_from_pre_mV = ...
        max(0, metrics.events(k).max_V - preMean) * 1e3;
end

regulatedMask = time >= plateauWindows(1, 1);
metrics.vout_global_min_V = min(vout(regulatedMask));
metrics.vout_global_max_V = max(vout(regulatedMask));
metrics.vout_worst_abs_error_mV = ...
    1e3 * max(abs(vout(regulatedMask) - Vo_ref));
metrics.phase_current_min_A = zeros(1, 4);
metrics.phase_current_max_A = zeros(1, 4);
metrics.shootthrough_detected = false(1, 4);
for phase = 1:4
    currentSeries = logs.get("il" + phase + "_adc").Values;
    currentA = double(currentSeries.Data) / IL_adc_counts_per_A;
    metrics.phase_current_min_A(phase) = min(currentA);
    metrics.phase_current_max_A(phase) = max(currentA);
    metrics.shootthrough_detected(phase) = ...
        gateOverlapDetected(logs, phase, plateauWindows(1, 1));
end

plateauMeans = [metrics.plateaus.vout_mean_V];
metrics.pass_plateau_regulation = all(abs(plateauMeans - Vo_ref) <= 20e-3);
metrics.pass_global_regulation = metrics.vout_worst_abs_error_mV <= 50;
metrics.pass_no_shootthrough = ~any(metrics.shootthrough_detected);
metrics.pass_phase_balance = ...
    max([metrics.plateaus.phase_current_imbalance_A]) <= 2.0;
metrics.pass_no_function_blocks = metrics.function_block_count == 0;
metrics.pass = metrics.pass_plateau_regulation && ...
    metrics.pass_global_regulation && ...
    metrics.pass_no_shootthrough && ...
    metrics.pass_phase_balance && ...
    metrics.pass_no_function_blocks;

resultsFolder = fullfile(root, "..", "results");
if ~exist(resultsFolder, "dir")
    mkdir(resultsFolder);
end
resultsFolder = char(java.io.File(resultsFolder).getCanonicalPath());

jsonPath = fullfile(resultsFolder, "four_phase_dcot_metrics.json");
fileId = fopen(jsonPath, "w");
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, "%s\n", jsonencode(metrics, PrettyPrint=true));
clear fileCleanup;

save(fullfile(resultsFolder, "four_phase_dcot_metrics.mat"), "metrics");
savePlot(logs, time, vout, events, resultsFolder);

fprintf("DCOT_METRICS_JSON=%s\n", jsonencode(metrics));
fprintf("DCOT_VERIFICATION_PASS=%d\n", metrics.pass);
fprintf("DCOT_RESULTS_FOLDER=%s\n", resultsFolder);
end

function instrumentPort(model, sid, portNumber, signalName)
blockPath = Simulink.ID.getFullName(model + ":" + sid);
ports = get_param(blockPath, "PortHandles");
portHandle = ports.Outport(portNumber);
lineHandle = get_param(portHandle, "Line");
if lineHandle ~= -1
    set_param(lineHandle, "Name", signalName);
end
Simulink.sdi.markSignalForStreaming(portHandle, "on");
end

function unmarkPort(model, sid, portNumber)
blockPath = Simulink.ID.getFullName(model + ":" + sid);
ports = get_param(blockPath, "PortHandles");
Simulink.sdi.markSignalForStreaming(ports.Outport(portNumber), "off");
end

function count = forbiddenFunctionCount(model)
blocks = find_system(model, "LookUnderMasks", "all", "FollowLinks", "on", "Type", "Block");
count = 0;
for k = 1:numel(blocks)
    blockType = get_param(blocks{k}, "BlockType");
    maskType = get_param(blocks{k}, "MaskType");
    if strcmp(blockType, "MATLABFunction") || ...
            contains(lower(maskType), "matlab function") || ...
            contains(lower(maskType), "interpreted matlab")
        count = count + 1;
    end
end
end

function result = risingEdgeFrequency(logs, signalName, window)
series = logs.get(char(signalName)).Values;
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
qh = logs.get("qh" + phase).Values;
ql = logs.get("ql" + phase).Values;
t = unique([qh.Time(qh.Time >= startTime); ql.Time(ql.Time >= startTime)]);
qhValue = interp1(qh.Time, double(qh.Data), t, "previous", "extrap");
qlValue = interp1(ql.Time, double(ql.Data), t, "previous", "extrap");
detected = any(qhValue > 0.5 & qlValue > 0.5);
end

function p = emptyPlateau()
p = struct( ...
    "name", "", ...
    "start_s", 0, ...
    "stop_s", 0, ...
    "vout_mean_V", NaN, ...
    "vout_min_V", NaN, ...
    "vout_max_V", NaN, ...
    "vout_ripple_pp_mV", NaN, ...
    "phase_frequency_kHz", zeros(1, 4), ...
    "phase_current_mean_A", zeros(1, 4), ...
    "phase_current_imbalance_A", NaN);
end

function e = emptyEvent()
e = struct( ...
    "time_s", 0, ...
    "from_A", 0, ...
    "to_A", 0, ...
    "pre_vout_mean_V", NaN, ...
    "min_V", NaN, ...
    "max_V", NaN, ...
    "undershoot_from_pre_mV", NaN, ...
    "overshoot_from_pre_mV", NaN);
end

function value = peakToPeak(x)
value = max(x) - min(x);
end

function savePlot(logs, time, vout, events, resultsFolder)
figureHandle = figure(Visible="off", Position=[100, 100, 1280, 900]);
figureCleanup = onCleanup(@() close(figureHandle));
layout = tiledlayout(4, 1);
title(layout, "Four-phase digital COT: 10-60-100-50-20 A load transient");

nexttile;
plot(time * 1e3, vout, LineWidth=0.9);
hold on;
yline(1.0, "--");
for k = 1:size(events, 1)
    xline(events(k, 1) * 1e3, ":");
end
xlim([0.85, 2.05]);
ylabel("Vout (V)");
grid on;

nexttile;
loadSeries = logs.get("load_cmd").Values;
plot(loadSeries.Time * 1e3, loadSeries.Data, LineWidth=1.0);
xlim([0.85, 2.05]);
ylabel("Load (A)");
grid on;

nexttile;
hold on;
for phase = 1:4
    current = logs.get("il" + phase + "_adc").Values;
    stairs(current.Time * 1e3, double(current.Data) / 205, LineWidth=0.7);
end
xlim([0.85, 2.05]);
ylabel("IL (A)");
legend("IL1", "IL2", "IL3", "IL4", Location="best");
grid on;

nexttile;
hold on;
for phase = 1:4
    qh = logs.get("qh" + phase).Values;
    stairs(qh.Time * 1e3, double(qh.Data) + phase - 1, LineWidth=0.6);
end
xlim([1.39, 1.43]);
ylim([-0.2, 4.5]);
xlabel("Time (ms)");
ylabel("QH phase");
grid on;

exportgraphics(figureHandle, ...
    fullfile(resultsFolder, "four_phase_dcot_transient.png"), Resolution=180);
end
