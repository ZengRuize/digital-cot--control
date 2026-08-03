function summary = validate_disabled_closed_loop_equivalence_i6a(stopTime)
%VALIDATE_DISABLED_CLOSED_LOOP_EQUIVALENCE_I6A Compare two Vivado plants.
%
% The independent fixed TON_COUNT_MAX=44 design is compared against the
% dynamic-NQ design with override disabled.  Both simulations use the same
% copied power stage, 2 ns maximum step, ADC chain, and load trajectory.

arguments
    stopTime (1, 1) double = NaN
end
assert(isnan(stopTime) || stopTime > 0, ...
    'i6a:DisabledClosedLoopStopTimeInvalid', ...
    'stopTime must be positive when explicitly provided.');

paths = i6a_paths();
config = ton_code_i6a_config();
fixedName = 'four_phase_dcot_fixed_ref_vivado_cosim_i6a';
dynamicName = 'four_phase_dcot_ton_cmd_vivado_cosim_i6a';
fixedPath = fullfile(paths.generated_dir, [fixedName '.slx']);
dynamicPath = fullfile(paths.generated_dir, [dynamicName '.slx']);
fixedBuildPath = fullfile(paths.results_dir, ...
    'fixed_reference_closed_loop_build_manifest.json');
dynamicBuildPath = fullfile(paths.results_dir, ...
    'closed_loop_build_manifest.json');
fixedWizardPath = fullfile(paths.results_dir, ...
    'fixed_reference_cosim_wizard_manifest.json');
dynamicWizardPath = fullfile(paths.results_dir, ...
    'combined_cosim_wizard_manifest.json');

dependencies = {fixedPath, dynamicPath, fixedBuildPath, ...
    dynamicBuildPath, fixedWizardPath, dynamicWizardPath};
assert(all(cellfun(@isfile, dependencies)), ...
    'i6a:DisabledClosedLoopDependencyMissing', ...
    'One or more disabled closed-loop dependencies are missing.');

fixedBuild = jsondecode(fileread(fixedBuildPath));
dynamicBuild = jsondecode(fileread(dynamicBuildPath));
fixedWizard = jsondecode(fileread(fixedWizardPath));
dynamicWizard = jsondecode(fileread(dynamicWizardPath));
assert(logical(fixedBuild.pass) && logical(dynamicBuild.pass) && ...
    logical(fixedWizard.pass) && logical(dynamicWizard.pass), ...
    'i6a:DisabledClosedLoopDependencyNotPass', ...
    'One or more closed-loop build dependencies are not PASS.');
assert(strcmp(i6a_sha256_file(fixedPath), ...
    fixedBuild.target_model_sha256) && ...
    strcmp(i6a_sha256_file(dynamicPath), ...
    dynamicBuild.target_model_sha256), ...
    'i6a:DisabledClosedLoopModelProvenanceMismatch', ...
    'Closed-loop model bytes do not match their build manifests.');

addpath(paths.generated_dir);
addpath(paths.verification_dir);
i6a_prepare_vivado_environment(config.vivado_bin);
hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
    'ToolPath', fullfile(config.vivado_bin, 'vivado.bat'));

fullStopTime = readFullStopTime(dynamicPath, dynamicName);
if isnan(stopTime)
    stopTime = fullStopTime;
end
isFullProfile = abs(stopTime - fullStopTime) <= ...
    max(config.power_sample_s, eps(fullStopTime));
if isFullProfile
    summaryPath = fullfile(paths.results_dir, ...
        'disabled_closed_loop_equivalence.json');
    windowPath = fullfile(paths.results_dir, ...
        'disabled_closed_loop_equivalence_windows.csv');
    logPath = fullfile(paths.results_dir, ...
        'xsim_disabled_closed_loop_equivalence.log');
else
    smokeDir = fullfile(paths.case_bank_dir, ...
        'disabled_closed_loop_equivalence_smoke');
    if ~isfolder(smokeDir)
        mkdir(smokeDir);
    end
    summaryPath = fullfile(smokeDir, ...
        'disabled_closed_loop_equivalence_smoke.json');
    windowPath = fullfile(smokeDir, ...
        'disabled_closed_loop_equivalence_smoke_windows.csv');
    logPath = fullfile(smokeDir, ...
        'xsim_disabled_closed_loop_equivalence_smoke.log');
end

summary = initialSummary(config, stopTime, fullStopTime, ...
    isFullProfile, fixedPath, dynamicPath, fixedBuild, ...
    dynamicBuild, fixedWizard, dynamicWizard);
diary off;
diary(logPath);
diaryCleanup = onCleanup(@() diary('off')); %#ok<NASGU>
fprintf('I6A_DISABLED_CLOSED_LOOP_STOP_S=%.17g\n', stopTime);
fprintf('I6A_DISABLED_CLOSED_LOOP_FULL_PROFILE=%d\n', ...
    isFullProfile);

try
    externalInputs = makeExternalInputs(stopTime, config);
    signalNames = monitoredSignals();
    fixedTrace = runOneModel(fixedPath, fixedName, ...
        stopTime, externalInputs, signalNames, paths, config);
    dynamicTrace = runOneModel(dynamicPath, dynamicName, ...
        stopTime, externalInputs, signalNames, paths, config);

    [comparison, firstDivergence] = compareTraces( ...
        fixedTrace, dynamicTrace, signalNames);
    windows = buildWindows(dynamicPath, dynamicName, ...
        stopTime, isFullProfile);
    windowTable = compareWindows(fixedTrace, dynamicTrace, ...
        windows);
    writetable(windowTable, windowPath);

    summary.signal_count = numel(signalNames);
    summary.signal_names = cellstr(signalNames);
    summary.fixed_elapsed_s = fixedTrace.elapsed_s;
    summary.dynamic_elapsed_s = dynamicTrace.elapsed_s;
    summary.fixed_stop_time_actual_s = fixedTrace.stop_time_actual_s;
    summary.dynamic_stop_time_actual_s = ...
        dynamicTrace.stop_time_actual_s;
    summary.timebase_match = comparison.timebase_match;
    summary.q_mismatch_count = comparison.q_mismatch_count;
    summary.internal_mismatch_count = ...
        comparison.internal_mismatch_count;
    summary.all_monitored_mismatch_count = ...
        comparison.all_monitored_mismatch_count;
    summary.vout_max_abs_delta_mV = ...
        comparison.vout_max_abs_delta_mV;
    summary.phase_current_max_abs_delta_A = ...
        comparison.phase_current_max_abs_delta_A;
    summary.load_command_max_abs_delta_A = ...
        comparison.load_command_max_abs_delta_A;
    summary.fixed_unknown_count = fixedTrace.unknown_count;
    summary.dynamic_unknown_count = dynamicTrace.unknown_count;
    summary.first_divergence = firstDivergence;
    summary.window_count = height(windowTable);
    summary.window_fail_count = sum(~windowTable.pass);
    summary.minimum_q_high_ticks_expected = ...
        config.baseline_nq_ticks;
    summary.minimum_q_low_ticks_expected = ...
        config.minimum_q_low_ticks;
    summary.pass_waveform_match = ...
        comparison.timebase_match && ...
        comparison.all_monitored_mismatch_count == 0 && ...
        comparison.vout_max_abs_delta_mV == 0 && ...
        comparison.phase_current_max_abs_delta_A == 0 && ...
        comparison.load_command_max_abs_delta_A == 0;
    summary.pass = summary.pass_waveform_match && ...
        summary.fixed_unknown_count == 0 && ...
        summary.dynamic_unknown_count == 0 && ...
        summary.window_fail_count == 0;
    if summary.pass
        summary.execution_status = 'PASS';
        summary.first_execution_failure = 'NONE';
    else
        summary.execution_status = 'IMPLEMENTATION_FAIL';
        summary.first_execution_failure = ...
            firstFailure(summary);
    end
catch exception
    summary.execution_status = 'IMPLEMENTATION_FAIL';
    summary.first_execution_failure = ...
        'DISABLED_CLOSED_LOOP_EQUIVALENCE_EXCEPTION';
    summary.error_identifier = exception.identifier;
    summary.error_report = getReport(exception, 'extended', ...
        'hyperlinks', 'off');
    summary.pass = false;
    i6a_write_json(summaryPath, summary);
    diary off;
    rethrow(exception)
end

i6a_write_json(summaryPath, summary);
fprintf('I6A_DISABLED_CLOSED_LOOP_Q_MISMATCH=%d\n', ...
    summary.q_mismatch_count);
fprintf('I6A_DISABLED_CLOSED_LOOP_INTERNAL_MISMATCH=%d\n', ...
    summary.internal_mismatch_count);
fprintf('I6A_DISABLED_CLOSED_LOOP_DV_MV=%.17g\n', ...
    summary.vout_max_abs_delta_mV);
fprintf('I6A_DISABLED_CLOSED_LOOP_DI_A=%.17g\n', ...
    summary.phase_current_max_abs_delta_A);
fprintf('I6A_DISABLED_CLOSED_LOOP_STATE=%s\n', ...
    summary.execution_status);
assert(summary.pass, 'i6a:DisabledClosedLoopEquivalenceFail', ...
    'Disabled closed-loop equivalence failed: %s', ...
    summary.first_execution_failure);
end

function trace = runOneModel(modelPath, modelName, stopTime, ...
        externalInputs, signalNames, paths, config)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
open_system(modelPath);
modelCleanup = onCleanup(@() closeIfLoaded(modelName)); %#ok<NASGU>

cacheKey = i6a_content_key({modelPath});
cacheRoot = fullfile(paths.case_bank_dir, ...
    'simulink_cache', ['disabled_' cacheKey]);
previousFileGen = Simulink.fileGenControl('getConfig');
fileGenCleanup = onCleanup(@() Simulink.fileGenControl( ...
    'setConfig', 'config', previousFileGen)); %#ok<NASGU>
Simulink.fileGenControl('set', ...
    'CacheFolder', fullfile(cacheRoot, 'cache'), ...
    'CodeGenFolder', fullfile(cacheRoot, 'codegen'), ...
    'createDir', true);

simulationInput = Simulink.SimulationInput(modelName);
simulationInput = simulationInput.setExternalInput(externalInputs);
simulationInput = simulationInput.setModelParameter( ...
    'StopTime', sprintf('%.17g', stopTime), ...
    'MaxStep', sprintf('%.17g', config.maximum_solver_step_s), ...
    'SignalLogging', 'on', 'SignalLoggingName', 'logsout', ...
    'ReturnWorkspaceOutputs', 'on');
timer = tic;
simulationOutput = sim(simulationInput);
elapsed = toc(timer);
logs = simulationOutput.logsout;
available = string(logs.getElementNames);
missing = setdiff(signalNames, available, 'stable');
assert(isempty(missing), 'i6a:DisabledClosedLoopSignalsMissing', ...
    'Model %s is missing signals: %s', modelName, ...
    strjoin(cellstr(missing), ', '));

trace = struct();
trace.model = modelPath;
trace.model_sha256 = i6a_sha256_file(modelPath);
trace.elapsed_s = elapsed;
trace.stop_time_actual_s = double(simulationOutput.tout(end));
trace.unknown_count = 0;
trace.signals = struct();
for index = 1:numel(signalNames)
    element = logs.get(char(signalNames(index)));
    values = element.Values;
    entry = struct();
    entry.time = double(values.Time(:));
    entry.data = double(values.Data);
    entry.data = reshape(entry.data, numel(entry.time), []);
    trace.unknown_count = trace.unknown_count + ...
        sum(~isfinite(entry.time), 'all') + ...
        sum(~isfinite(entry.data), 'all');
    trace.signals.(char(signalNames(index))) = entry;
end
end

function [comparison, firstDivergence] = compareTraces( ...
        fixedTrace, dynamicTrace, signalNames)
comparison = struct();
comparison.timebase_match = true;
comparison.q_mismatch_count = 0;
comparison.internal_mismatch_count = 0;
comparison.all_monitored_mismatch_count = 0;
comparison.vout_max_abs_delta_mV = 0;
comparison.phase_current_max_abs_delta_A = 0;
comparison.load_command_max_abs_delta_A = 0;
firstDivergence = noneDivergence();

qNames = ["dcot_q1", "dcot_q2", "dcot_q3", "dcot_q4"];
plantNames = ["vout", "il1", "il2", "il3", "il4", ...
    "load_cmd"];
for index = 1:numel(signalNames)
    name = signalNames(index);
    fixed = fixedTrace.signals.(char(name));
    dynamic = dynamicTrace.signals.(char(name));
    timeMatch = isequal(fixed.time, dynamic.time);
    shapeMatch = isequal(size(fixed.data), size(dynamic.data));
    comparison.timebase_match = comparison.timebase_match && ...
        timeMatch && shapeMatch;
    if timeMatch && shapeMatch
        mismatchMask = fixed.data ~= dynamic.data;
        mismatchCount = sum(mismatchMask, 'all');
        delta = abs(fixed.data - dynamic.data);
        maximumDelta = max(delta, [], 'all');
    else
        mismatchCount = max(numel(fixed.data), ...
            numel(dynamic.data));
        maximumDelta = Inf;
        mismatchMask = true(size(fixed.data));
    end

    if any(name == qNames)
        comparison.q_mismatch_count = ...
            comparison.q_mismatch_count + mismatchCount;
    elseif ~any(name == plantNames)
        comparison.internal_mismatch_count = ...
            comparison.internal_mismatch_count + mismatchCount;
    end
    comparison.all_monitored_mismatch_count = ...
        comparison.all_monitored_mismatch_count + mismatchCount;
    if name == "vout"
        comparison.vout_max_abs_delta_mV = ...
            1e3 * maximumDelta;
    elseif any(name == ["il1", "il2", "il3", "il4"])
        comparison.phase_current_max_abs_delta_A = max( ...
            comparison.phase_current_max_abs_delta_A, ...
            maximumDelta);
    elseif name == "load_cmd"
        comparison.load_command_max_abs_delta_A = ...
            maximumDelta;
    end

    if strcmp(firstDivergence.signal, 'NONE') && ...
            (~timeMatch || ~shapeMatch || mismatchCount > 0)
        firstDivergence = makeDivergence(name, fixed, dynamic, ...
            timeMatch, shapeMatch, mismatchMask);
    end
end
end

function windows = buildWindows(modelPath, modelName, stopTime, ...
        isFullProfile)
if ~isFullProfile
    windows = table("smoke_full", 0, stopTime, ...
        VariableNames={'name', 'start_s', 'end_s'});
    return
end
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
open_system(modelPath);
cleanup = onCleanup(@() closeIfLoaded(modelName)); %#ok<NASGU>
workspace = get_param(modelName, 'ModelWorkspace');
events = zeros(1, 4);
for index = 1:4
    events(index) = evalin(workspace, ...
        sprintf('load_t%d', index));
end
names = [
    "startup"
    "pre_event_1"
    "event_1"
    "between_1_2"
    "pre_event_2"
    "event_2"
    "between_2_3"
    "pre_event_3"
    "event_3"
    "between_3_4"
    "pre_event_4"
    "event_4"
    "tail"
    "full_profile"
    ];
startTimes = [
    0
    max(0, events(1) - 100e-6)
    events(1)
    events(1) + 80e-6
    max(events(1), events(2) - 100e-6)
    events(2)
    events(2) + 80e-6
    max(events(2), events(3) - 100e-6)
    events(3)
    events(3) + 80e-6
    max(events(3), events(4) - 100e-6)
    events(4)
    events(4) + 80e-6
    0
    ];
endTimes = [
    min(stopTime, 100e-6)
    events(1)
    min(stopTime, events(1) + 80e-6)
    events(2)
    events(2)
    min(stopTime, events(2) + 80e-6)
    events(3)
    events(3)
    min(stopTime, events(3) + 80e-6)
    events(4)
    events(4)
    min(stopTime, events(4) + 80e-6)
    stopTime
    stopTime
    ];
valid = endTimes > startTimes;
windows = table(names(valid), startTimes(valid), ...
    endTimes(valid), VariableNames={'name', 'start_s', 'end_s'});
end

function output = compareWindows(fixedTrace, dynamicTrace, windows)
count = height(windows);
qMismatch = zeros(count, 1);
internalMismatch = zeros(count, 1);
voutDelta = zeros(count, 1);
currentDelta = zeros(count, 1);
for windowIndex = 1:count
    startTime = windows.start_s(windowIndex);
    endTime = windows.end_s(windowIndex);
    names = string(fieldnames(fixedTrace.signals));
    for signalIndex = 1:numel(names)
        name = names(signalIndex);
        fixed = fixedTrace.signals.(char(name));
        dynamic = dynamicTrace.signals.(char(name));
        if ~isequal(fixed.time, dynamic.time) || ...
                ~isequal(size(fixed.data), size(dynamic.data))
            qMismatch(windowIndex) = Inf;
            internalMismatch(windowIndex) = Inf;
            voutDelta(windowIndex) = Inf;
            currentDelta(windowIndex) = Inf;
            continue
        end
        mask = fixed.time >= startTime & fixed.time <= endTime;
        mismatch = sum(fixed.data(mask, :) ~= ...
            dynamic.data(mask, :), 'all');
        if any(name == ["dcot_q1", "dcot_q2", ...
                "dcot_q3", "dcot_q4"])
            qMismatch(windowIndex) = ...
                qMismatch(windowIndex) + mismatch;
        elseif ~any(name == ["vout", "il1", "il2", ...
                "il3", "il4", "load_cmd"])
            internalMismatch(windowIndex) = ...
                internalMismatch(windowIndex) + mismatch;
        end
        if name == "vout"
            voutDelta(windowIndex) = 1e3 * max(abs( ...
                fixed.data(mask, :) - dynamic.data(mask, :)), ...
                [], 'all');
        elseif any(name == ["il1", "il2", "il3", "il4"])
            currentDelta(windowIndex) = max( ...
                currentDelta(windowIndex), max(abs( ...
                fixed.data(mask, :) - dynamic.data(mask, :)), ...
                [], 'all'));
        end
    end
end
pass = qMismatch == 0 & internalMismatch == 0 & ...
    voutDelta == 0 & currentDelta == 0;
output = [windows, table(qMismatch, internalMismatch, ...
    voutDelta, currentDelta, pass, ...
    VariableNames={'q_mismatch_count', ...
    'internal_mismatch_count', 'vout_max_abs_delta_mV', ...
    'phase_current_max_abs_delta_A', 'pass'})];
end

function names = monitoredSignals()
names = [
    "dcot_q1"
    "dcot_q2"
    "dcot_q3"
    "dcot_q4"
    "dcot_iave_mon"
    "dcot_state_mon"
    "dcot_accumulator_mon"
    "dcot_vtr_bus_mon"
    "dcot_set_bus_mon"
    "dcot_ton_reset_bus_mon"
    "dcot_ocp_bus_mon"
    "dcot_pwm_reset_bus_mon"
    "dcot_ton_cmd_clipped_mon"
    "dcot_ton_latched1_mon"
    "dcot_ton_latched2_mon"
    "dcot_ton_latched3_mon"
    "dcot_ton_latched4_mon"
    "dcot_ton_counter1_mon"
    "dcot_ton_counter2_mon"
    "dcot_ton_counter3_mon"
    "dcot_ton_counter4_mon"
    "dcot_off_counter1_mon"
    "dcot_off_counter2_mon"
    "dcot_off_counter3_mon"
    "dcot_off_counter4_mon"
    "dcot_pi_integral_mon"
    "dcot_pi_error_mon"
    "dcot_pi_iramp_mon"
    "dcot_adc_clock_bus"
    "dcot_adc_sample_valid_bus"
    "dcot_adc_update_raw"
    "dcot_adc_ready_raw"
    "dcot_adc_vfb"
    "dcot_adc_il1"
    "dcot_adc_il2"
    "dcot_adc_il3"
    "dcot_adc_il4"
    "dcot_adc_aux"
    "vout"
    "il1"
    "il2"
    "il3"
    "il4"
    "load_cmd"
    ];
end

function dataset = makeExternalInputs(stopTime, config)
time = [0; stopTime];
enable = timeseries(logical([0; 0]), time);
enable.Name = 'ton_override_enable';
enable.DataInfo.Interpolation = 'zoh';
command = timeseries(uint8([config.baseline_nq_ticks; ...
    config.baseline_nq_ticks]), time);
command.Name = 'ton_nq_cmd';
command.DataInfo.Interpolation = 'zoh';
dataset = Simulink.SimulationData.Dataset;
dataset = dataset.addElement(enable, 'ton_override_enable');
dataset = dataset.addElement(command, 'ton_nq_cmd');
end

function stopTime = readFullStopTime(modelPath, modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
open_system(modelPath);
cleanup = onCleanup(@() closeIfLoaded(modelName)); %#ok<NASGU>
workspace = get_param(modelName, 'ModelWorkspace');
stopTime = evalin(workspace, 'load_stop_time');
end

function summary = initialSummary(config, stopTime, fullStopTime, ...
        isFullProfile, fixedPath, dynamicPath, fixedBuild, ...
        dynamicBuild, fixedWizard, dynamicWizard)
summary = struct();
summary.schema_version = ...
    'i6a.disabled_closed_loop_equivalence.v1';
summary.execution_status = 'IMPLEMENTATION_FAIL';
summary.first_execution_failure = ...
    'DISABLED_CLOSED_LOOP_EQUIVALENCE_NOT_RUN';
summary.stop_time_requested_s = stopTime;
summary.full_profile_stop_time_s = fullStopTime;
summary.full_profile = isFullProfile;
summary.logic_sample_s = config.logic_sample_s;
summary.power_sample_s = config.power_sample_s;
summary.maximum_solver_step_s = config.maximum_solver_step_s;
summary.fixed_model = fixedPath;
summary.fixed_model_sha256 = i6a_sha256_file(fixedPath);
summary.dynamic_model = dynamicPath;
summary.dynamic_model_sha256 = i6a_sha256_file(dynamicPath);
summary.fixed_block_sha256 = ...
    fixedBuild.fixed_reference_block_sha256;
summary.dynamic_block_sha256 = ...
    dynamicBuild.combined_model_sha256;
summary.fixed_content_key = fixedWizard.content_key;
summary.dynamic_content_key = dynamicWizard.content_key;
summary.fixed_timing_scale_factor = '1';
summary.dynamic_timing_scale_factor = '1';
summary.ton_override_enable = false;
summary.ton_nq_cmd = config.baseline_nq_ticks;
summary.baseline_actual_q_high_ticks = ...
    config.baseline_nq_ticks;
summary.actual_minimum_q_low_ticks = ...
    config.minimum_q_low_ticks;
summary.pass = false;
end

function divergence = noneDivergence()
divergence = struct('signal', 'NONE', 'sample_index', NaN, ...
    'time_s', NaN, 'fixed_value', NaN, ...
    'dynamic_value', NaN, 'reason', 'NONE');
end

function divergence = makeDivergence(name, fixed, dynamic, ...
        timeMatch, shapeMatch, mismatchMask)
divergence = noneDivergence();
divergence.signal = char(name);
if ~timeMatch
    divergence.reason = 'TIME_VECTOR_MISMATCH';
    count = min(numel(fixed.time), numel(dynamic.time));
    index = find(fixed.time(1:count) ~= ...
        dynamic.time(1:count), 1);
    if isempty(index)
        index = count + 1;
    end
    divergence.sample_index = index;
elseif ~shapeMatch
    divergence.reason = 'DATA_SHAPE_MISMATCH';
    divergence.sample_index = 1;
else
    divergence.reason = 'DATA_MISMATCH';
    linearIndex = find(mismatchMask, 1);
    [row, ~] = ind2sub(size(mismatchMask), linearIndex);
    divergence.sample_index = row;
    divergence.time_s = fixed.time(row);
    divergence.fixed_value = fixed.data(linearIndex);
    divergence.dynamic_value = dynamic.data(linearIndex);
end
end

function token = firstFailure(summary)
if ~summary.timebase_match
    token = 'DISABLED_CLOSED_LOOP_TIMEBASE_MISMATCH';
elseif summary.q_mismatch_count ~= 0
    token = 'DISABLED_CLOSED_LOOP_Q_MISMATCH';
elseif summary.internal_mismatch_count ~= 0
    token = 'DISABLED_CLOSED_LOOP_INTERNAL_MISMATCH';
elseif summary.vout_max_abs_delta_mV ~= 0
    token = 'DISABLED_CLOSED_LOOP_VOUT_MISMATCH';
elseif summary.phase_current_max_abs_delta_A ~= 0
    token = 'DISABLED_CLOSED_LOOP_CURRENT_MISMATCH';
elseif summary.fixed_unknown_count ~= 0 || ...
        summary.dynamic_unknown_count ~= 0
    token = 'DISABLED_CLOSED_LOOP_UNKNOWN_VALUE';
elseif summary.window_fail_count ~= 0
    token = 'DISABLED_CLOSED_LOOP_WINDOW_MISMATCH';
else
    token = 'DISABLED_CLOSED_LOOP_UNCLASSIFIED_FAIL';
end
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
