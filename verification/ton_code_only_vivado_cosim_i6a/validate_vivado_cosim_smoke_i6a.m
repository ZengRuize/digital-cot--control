function summary = validate_vivado_cosim_smoke_i6a(stopTime)
%VALIDATE_VIVADO_COSIM_SMOKE_I6A Run the first closed-loop XSI simulation.

arguments
    stopTime (1, 1) double {mustBePositive} = 5e-6
end

paths = i6a_paths();
config = ton_code_i6a_config();
modelName = 'four_phase_dcot_ton_cmd_vivado_cosim_i6a';
modelPath = fullfile(paths.generated_dir, [modelName '.slx']);
logPath = fullfile(paths.results_dir, 'xsim_cosim.log');
summaryPath = fullfile(paths.results_dir, ...
    'vivado_cosim_smoke.json');

assert(isfile(modelPath), 'i6a:ClosedLoopModelMissing', ...
    'Closed-loop model is missing: %s', modelPath);
addpath(paths.generated_dir);
i6a_prepare_vivado_environment(config.vivado_bin);
hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
    'ToolPath', fullfile(config.vivado_bin, 'vivado.bat'));

preserveFailureEvidence(summaryPath, logPath, paths.results_dir);
summary = initialSummary(modelPath, stopTime, config);
combinedModelPath = fullfile(paths.generated_dir, ...
    'vivado_combined_cosim_block.slx');
combinedManifestPath = fullfile(paths.results_dir, ...
    'combined_cosim_wizard_manifest.json');
closedLoopManifestPath = fullfile(paths.results_dir, ...
    'closed_loop_build_manifest.json');
assert(isfile(combinedModelPath), 'i6a:CombinedCosimModelMissing', ...
    'Combined Cosim reference model is missing: %s', ...
    combinedModelPath);
assert(isfile(combinedManifestPath) && ...
    isfile(closedLoopManifestPath), ...
    'i6a:SmokeProvenanceManifestMissing', ...
    'Combined or closed-loop build provenance manifest is missing.');
combinedManifest = jsondecode(fileread(combinedManifestPath));
closedLoopManifest = jsondecode(fileread(closedLoopManifestPath));
summary.closed_loop_model_sha256 = summary.model_sha256;
summary.combined_model_path = combinedModelPath;
summary.combined_model_sha256 = ...
    i6a_sha256_file(combinedModelPath);
summary.combined_content_key = ...
    char(combinedManifest.content_key);
assert(strcmp(summary.closed_loop_model_sha256, ...
    closedLoopManifest.target_model_sha256) && ...
    strcmp(summary.combined_model_sha256, ...
    closedLoopManifest.combined_model_sha256) && ...
    strcmp(summary.combined_content_key, ...
    closedLoopManifest.combined_content_key), ...
    'i6a:SmokeProvenanceMismatch', ...
    'Smoke model bytes do not match the closed-loop build provenance.');
cacheKey = i6a_content_key({modelPath, combinedModelPath});
cacheRoot = fullfile(paths.results_dir, 'case_bank', ...
    'simulink_cache', ['smoke_' cacheKey]);
previousFileGen = Simulink.fileGenControl('getConfig');
fileGenCleanup = onCleanup(@() Simulink.fileGenControl( ...
    'setConfig', 'config', previousFileGen)); %#ok<NASGU>
Simulink.fileGenControl('set', ...
    'CacheFolder', fullfile(cacheRoot, 'cache'), ...
    'CodeGenFolder', fullfile(cacheRoot, 'codegen'), ...
    'createDir', true);
summary.simulink_cache_content_key = cacheKey;
summary.simulink_cache_root = cacheRoot;
diary off;
diary(logPath);
diaryCleanup = onCleanup(@() diary('off')); %#ok<NASGU>

try
    fprintf('I6A_COSIM_SMOKE_MODEL=%s\n', modelPath);
    fprintf('I6A_COSIM_SMOKE_STOP_S=%.17g\n', stopTime);
    open_system(modelPath);
    modelCleanup = onCleanup(@() close_system(modelName, 0)); %#ok<NASGU>

    externalInputs = makeExternalInputs(stopTime);
    simulationInput = Simulink.SimulationInput(modelName);
    simulationInput = simulationInput.setExternalInput(externalInputs);
    simulationInput = simulationInput.setModelParameter( ...
        'StopTime', sprintf('%.17g', stopTime));
    simulationOutput = sim(simulationInput);

    logs = simulationOutput.logsout;
    requiredSignals = [
        "dcot_q1", "dcot_q2", "dcot_q3", "dcot_q4", ...
        "dcot_state_mon", "dcot_accumulator_mon", ...
        "dcot_set_bus_mon", "dcot_ton_cmd_clipped_mon", ...
        "dcot_ton_latched1_mon", "dcot_ton_latched2_mon", ...
        "dcot_ton_latched3_mon", "dcot_ton_latched4_mon", ...
        "vout", "il1", "il2", "il3", "il4", "load_cmd"];
    availableSignals = string(logs.getElementNames);
    summary.required_signal_count = numel(requiredSignals);
    summary.available_signal_count = numel(availableSignals);
    summary.missing_signals = cellstr(setdiff( ...
        requiredSignals, availableSignals, 'stable'));
    summary.signal_logging_pass = isempty(summary.missing_signals);
    assert(summary.signal_logging_pass, 'i6a:SmokeSignalsMissing', ...
        'Missing smoke-test signals: %s', ...
        strjoin(summary.missing_signals, ', '));

    qSignals = ["dcot_q1", "dcot_q2", "dcot_q3", "dcot_q4"];
    qRiseCount = zeros(1, 4);
    unknownCount = 0;
    for phase = 1:4
        q = signalData(logs, qSignals(phase));
        unknownCount = unknownCount + sum(~isfinite(q));
        qRiseCount(phase) = sum(diff(q > 0) == 1);
    end
    summary.q_rise_count = qRiseCount;
    summary.unknown_count = unknownCount;
    summary.q_activity_pass = all(qRiseCount > 0);

    clipped = signalData(logs, 'dcot_ton_cmd_clipped_mon');
    latched = zeros(1, 4);
    for phase = 1:4
        data = signalData(logs, ...
            sprintf('dcot_ton_latched%d_mon', phase));
        latched(phase) = data(end);
        unknownCount = unknownCount + sum(~isfinite(data));
    end
    summary.unknown_count = unknownCount + ...
        sum(~isfinite(clipped));
    summary.final_ton_cmd_clipped = clipped(end);
    summary.final_ton_latched = latched;
    summary.disabled_ton_pass = clipped(end) == ...
        config.baseline_nq_ticks && ...
        all(latched == config.baseline_nq_ticks);

    vout = signalData(logs, 'vout');
    summary.vout_initial_V = vout(1);
    summary.vout_final_V = vout(end);
    summary.vout_min_V = min(vout);
    summary.vout_max_V = max(vout);
    summary.vout_finite_pass = all(isfinite(vout));
    summary.stop_time_actual_s = ...
        simulationOutput.tout(end);
    summary.timebase_pass = abs(summary.stop_time_actual_s - ...
        stopTime) <= max(config.power_sample_s, eps(stopTime));

    summary.execution_status = 'PASS';
    summary.first_execution_failure = 'NONE';
    summary.pass = summary.signal_logging_pass && ...
        summary.q_activity_pass && summary.unknown_count == 0 && ...
        summary.disabled_ton_pass && summary.vout_finite_pass && ...
        summary.timebase_pass;
    if ~summary.pass
        summary.execution_status = 'IMPLEMENTATION_FAIL';
        summary.first_execution_failure = ...
            firstFailure(summary);
    end
catch exception
    summary.execution_status = 'IMPLEMENTATION_FAIL';
    summary.first_execution_failure = 'VIVADO_COSIM_SMOKE_EXCEPTION';
    summary.error_identifier = exception.identifier;
    summary.error_report = getReport(exception, 'extended', ...
        'hyperlinks', 'off');
    summary.pass = false;
    i6a_write_json(summaryPath, summary);
    diary off;
    rethrow(exception)
end

i6a_write_json(summaryPath, summary);
fprintf('I6A_COSIM_Q_RISE_COUNT=%s\n', ...
    mat2str(summary.q_rise_count));
fprintf('I6A_COSIM_UNKNOWN_COUNT=%d\n', summary.unknown_count);
fprintf('I6A_COSIM_FINAL_TON=%d\n', ...
    summary.final_ton_cmd_clipped);
fprintf('I6A_COSIM_VOUT_FINAL_V=%.9f\n', summary.vout_final_V);
fprintf('I6A_VIVADO_COSIM_SMOKE_STATE=%s\n', ...
    summary.execution_status);
assert(summary.pass, 'i6a:VivadoCosimSmokeFail', ...
    'Vivado Cosim smoke failed: %s', ...
    summary.first_execution_failure);
end

function preserveFailureEvidence(summaryPath, logPath, resultsDir)
if ~isfile(summaryPath)
    return
end
previous = jsondecode(fileread(summaryPath));
if ~isfield(previous, 'execution_status') || ...
        ~strcmp(previous.execution_status, 'IMPLEMENTATION_FAIL')
    return
end
failureDir = fullfile(resultsDir, 'logs');
if ~isfolder(failureDir)
    mkdir(failureDir);
end
summaryArchive = fullfile(failureDir, ...
    'vivado_cosim_smoke_first_failure.json');
logArchive = fullfile(failureDir, ...
    'xsim_cosim_first_failure.log');
if ~isfile(summaryArchive)
    copyfile(summaryPath, summaryArchive);
end
if isfile(logPath) && ~isfile(logArchive)
    copyfile(logPath, logArchive);
end
failureToken = regexprep(upper(char( ...
    previous.first_execution_failure)), '[^A-Z0-9_]', '_');
summarySha = i6a_sha256_file(summaryPath);
evidenceStem = sprintf('vivado_cosim_smoke_%s_%s', ...
    lower(failureToken), summarySha(1:16));
summaryEvidence = fullfile(failureDir, ...
    [evidenceStem '.json']);
logEvidence = fullfile(failureDir, ...
    [evidenceStem '.log']);
if ~isfile(summaryEvidence)
    copyfile(summaryPath, summaryEvidence);
end
if isfile(logPath) && ~isfile(logEvidence)
    copyfile(logPath, logEvidence);
end
end

function summary = initialSummary(modelPath, stopTime, config)
summary = struct();
summary.schema_version = 'i6a.vivado_cosim_smoke.v2';
summary.execution_status = 'IMPLEMENTATION_FAIL';
summary.first_execution_failure = 'VIVADO_COSIM_SMOKE_NOT_RUN';
summary.model_path = modelPath;
summary.model_sha256 = i6a_sha256_file(modelPath);
summary.stop_time_requested_s = stopTime;
summary.logic_sample_s = config.logic_sample_s;
summary.power_sample_s = config.power_sample_s;
summary.maximum_solver_step_s = config.maximum_solver_step_s;
summary.ton_override_enable = false;
summary.ton_nq_cmd = config.baseline_nq_ticks;
summary.pass = false;
end

function dataset = makeExternalInputs(stopTime)
time = [0; stopTime];
enable = timeseries(logical([0; 0]), time);
enable.Name = 'ton_override_enable';
enable.DataInfo.Interpolation = 'zoh';
command = timeseries(uint8([46; 46]), time);
command.Name = 'ton_nq_cmd';
command.DataInfo.Interpolation = 'zoh';
dataset = Simulink.SimulationData.Dataset;
dataset = dataset.addElement(enable, 'ton_override_enable');
dataset = dataset.addElement(command, 'ton_nq_cmd');
end

function data = signalData(logs, name)
element = logs.get(char(name));
assert(~isempty(element), 'i6a:LoggedSignalMissing', ...
    'Logged signal is missing: %s', name);
data = double(element.Values.Data(:));
assert(~isempty(data), 'i6a:LoggedSignalEmpty', ...
    'Logged signal is empty: %s', name);
end

function token = firstFailure(summary)
if ~summary.signal_logging_pass
    token = 'VIVADO_COSIM_SIGNAL_LOGGING_FAIL';
elseif ~summary.q_activity_pass
    token = 'VIVADO_COSIM_NO_Q_ACTIVITY';
elseif summary.unknown_count ~= 0
    token = 'VIVADO_COSIM_UNKNOWN_VALUE';
elseif ~summary.disabled_ton_pass
    token = 'VIVADO_COSIM_DISABLED_TON_MISMATCH';
elseif ~summary.vout_finite_pass
    token = 'VIVADO_COSIM_NONFINITE_VOUT';
elseif ~summary.timebase_pass
    token = 'VIVADO_COSIM_TIMEBASE_MISMATCH';
else
    token = 'VIVADO_COSIM_UNCLASSIFIED_FAIL';
end
end
