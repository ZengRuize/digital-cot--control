function summary = validate_ton_static_models_i6a(options)
%VALIDATE_TON_STATIC_MODELS_I6A Validate static Ton laws with Vivado Cosim.
%
% Each load case is one real Simulink + HDL Verifier + Vivado/xsim run.
% The ten allowed Ton codes are applied sequentially through the external
% interface.  Analysis uses physical high-side gate signals and the raw
% analog phase currents; ADC currents are never used for mode detection.

arguments
    options.Force (1, 1) logical = false
    options.LoadsA (1, :) double {mustBeFinite, mustBePositive} = ...
        [10, 12.5, 15, 17.5, 20, 21, 22.5, 25, 30, 60]
    options.InitialSettleS (1, 1) double {mustBePositive} = 0.30e-3
    options.SegmentS (1, 1) double {mustBePositive} = 0.22e-3
    options.AnalysisS (1, 1) double {mustBePositive} = 0.15e-3
end

assert(options.AnalysisS < options.SegmentS, ...
    'i6a:StaticAnalysisWindowInvalid', ...
    'AnalysisS must be shorter than SegmentS.');
assert(isequal(options.LoadsA, unique(options.LoadsA, 'stable')), ...
    'i6a:StaticDuplicateLoad', 'LoadsA must not contain duplicates.');

paths = i6a_paths();
config = ton_code_i6a_config();
modelName = 'four_phase_dcot_ton_cmd_vivado_cosim_i6a';
modelPath = fullfile(paths.generated_dir, [modelName '.slx']);
buildPath = fullfile(paths.results_dir, 'closed_loop_build_manifest.json');
wizardPath = fullfile(paths.results_dir, ...
    'combined_cosim_wizard_manifest.json');
protectedPath = fullfile(paths.results_dir, 'protected_tree_audit.json');
unitPath = fullfile(paths.results_dir, 'xsim_unit_summary.json');
dependencies = {modelPath, buildPath, wizardPath, protectedPath, unitPath};
assert(all(cellfun(@isfile, dependencies)), ...
    'i6a:StaticDependencyMissing', ...
    'One or more static-theory dependencies are missing.');

build = jsondecode(fileread(buildPath));
wizard = jsondecode(fileread(wizardPath));
protected = jsondecode(fileread(protectedPath));
unit = jsondecode(fileread(unitPath));
assert(logical(build.pass) && logical(wizard.pass) && ...
    logical(protected.pass) && logical(unit.pass) && ...
    unit.metrics.normal_pulse_width_mismatch == 0, ...
    'i6a:StaticDependencyNotPass', ...
    ['Build, Wizard, protected-tree, or exact XSim pulse-width ' ...
    'dependency is not PASS.']);
modelHash = i6a_sha256_file(modelPath);
assert(strcmp(modelHash, build.target_model_sha256), ...
    'i6a:StaticModelProvenanceMismatch', ...
    'Dynamic closed-loop model bytes do not match the build manifest.');

addpath(paths.generated_dir);
addpath(paths.verification_dir);
i6a_prepare_vivado_environment(config.vivado_bin);
hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
    'ToolPath', fullfile(config.vivado_bin, 'vivado.bat'));

cacheRoot = fullfile(paths.case_bank_dir, 'ton_static_models');
if ~isfolder(cacheRoot)
    mkdir(cacheRoot);
end
resultPaths = struct( ...
    'ccm', fullfile(paths.results_dir, 'ccm_ton_model.csv'), ...
    'dcm', fullfile(paths.results_dir, 'dcm_ton_charge.csv'), ...
    'mode', fullfile(paths.results_dir, 'mode_boundary.csv'), ...
    'summary', fullfile(paths.results_dir, ...
        'ton_static_model_summary.json'), ...
    'log', fullfile(paths.results_dir, 'xsim_ton_static_models.log'));

runConfig = struct();
runConfig.loads_A = options.LoadsA;
runConfig.ton_codebook = config.ton_codebook;
runConfig.initial_settle_s = options.InitialSettleS;
runConfig.segment_s = options.SegmentS;
runConfig.analysis_s = options.AnalysisS;
runConfig.maximum_solver_step_s = config.maximum_solver_step_s;
runConfig.logic_sample_s = config.logic_sample_s;
runConfig.hdl_clock_period_s = ...
    double(wizard.clock_audit.ctrl_period_fs_programmed) * 1e-15;
runConfig.q_width_measurement = ...
    'CLOSED_LOOP_EDGE_OBSERVATION_WITH_EXACT_XSIM_UNIT_PROOF_V2';
runConfig.validation_script_sha256 = ...
    i6a_sha256_file([mfilename('fullpath') '.m']);
runConfig.config_sha256 = i6a_sha256_file(fullfile( ...
    paths.verification_dir, 'ton_code_i6a_config.m'));
runConfig.zero_current_threshold_A = 0.10;
runConfig.zero_current_hold_s = 10e-9;
runConfig.minimum_pulses_per_phase = 12;
runConfig.dcm_fraction_threshold = 0.90;
runConfig.ccm_fraction_threshold = 0.10;
runConfig.vout_standard_deviation_limit_V = 2.0e-3;
runConfig.vout_drift_limit_V_per_s = 10;
runConfig.load_absolute_tolerance_A = 0.05;
runConfig.charge_absolute_tolerance_A = 0.20;
runConfig.charge_relative_tolerance = 0.02;
runConfig.ccm_rmse_absolute_limit_A = 0.20;
runConfig.ccm_span_relative_limit = 0.10;
runConfig.ccm_minimum_r_squared = 0.90;
runConfig.dcm_ideal_relative_limit = 0.10;
runConfig.mode_boundary_absolute_tolerance_A = 2.5;

signature = staticSignature(modelHash, wizard.content_key, runConfig);
diary off;
diary(resultPaths.log);
diaryCleanup = onCleanup(@() diary('off')); %#ok<NASGU>
fprintf('I6A_STATIC_SIGNATURE=%s\n', signature);
fprintf('I6A_STATIC_MODEL_SHA256=%s\n', modelHash);
fprintf('I6A_STATIC_LOAD_COUNT=%d\n', numel(runConfig.loads_A));
fprintf('I6A_STATIC_CODE_COUNT=%d\n', numel(runConfig.ton_codebook));

caseTables = cell(numel(runConfig.loads_A), 1);
pulseTables = cell(numel(runConfig.loads_A), 1);
caseSignatures = strings(numel(runConfig.loads_A), 1);
elapsedTotal = 0;
try
    for loadIndex = 1:numel(runConfig.loads_A)
        loadA = runConfig.loads_A(loadIndex);
        caseRunConfig = runConfig;
        caseRunConfig.loads_A = loadA;
        caseSignature = staticSignature( ...
            modelHash, wizard.content_key, caseRunConfig);
        caseSignatures(loadIndex) = string(caseSignature);
        cachePath = fullfile(cacheRoot, sprintf( ...
            'static_%s_L%s.mat', caseSignature, numberToken(loadA)));
        if isfile(cachePath) && ~options.Force
            cached = load(cachePath, 'caseTable', 'pulseTable', ...
                'cacheMetadata');
            assert(strcmp(cached.cacheMetadata.signature, ...
                caseSignature), ...
                'i6a:StaticCacheSignatureMismatch', ...
                'Static cache signature mismatch for %.9g A.', loadA);
            assert(cached.cacheMetadata.load_A == loadA, ...
                'i6a:StaticCacheLoadMismatch', ...
                'Static cache load mismatch for %.9g A.', loadA);
            caseTables{loadIndex} = cached.caseTable;
            pulseTables{loadIndex} = cached.pulseTable;
            fprintf('I6A_STATIC_CACHE_HIT_LOAD_A=%.9g\n', loadA);
        else
            fprintf('I6A_STATIC_RUN_LOAD_A=%.9g\n', loadA);
            [caseTable, pulseTable, elapsedS] = runLoadSweep( ...
                modelPath, modelName, loadA, runConfig, paths, ...
                config, caseSignature);
            cacheMetadata = struct( ...
                'schema_version', 'i6a.static_cache.v1', ...
                'signature', caseSignature, ...
                'summary_signature', signature, ...
                'load_A', loadA, ...
                'model_sha256', modelHash, ...
                'vivado_content_key', wizard.content_key, ...
                'elapsed_s', elapsedS, ...
                'generated_utc', utcNow());
            save(cachePath, 'caseTable', 'pulseTable', ...
                'cacheMetadata', '-v7.3');
            caseTables{loadIndex} = caseTable;
            pulseTables{loadIndex} = pulseTable;
            elapsedTotal = elapsedTotal + elapsedS;
        end
    end

    cases = vertcat(caseTables{:});
    pulses = vertcat(pulseTables{:});
    parameters = readFrozenParameters(modelPath, modelName, config);
    [ccmTable, ccmSummary] = buildCcmTable(cases, parameters, ...
        runConfig, config);
    [dcmTable, dcmSummary] = buildDcmTable(cases, parameters, ...
        runConfig);
    [modeTable, modeSummary] = buildModeTable(cases, parameters, ...
        runConfig);
    writetable(ccmTable, resultPaths.ccm);
    writetable(dcmTable, resultPaths.dcm);
    writetable(modeTable, resultPaths.mode);

    summary = initialSummary(modelPath, modelHash, wizard, ...
        config, runConfig, signature);
    summary.case_count = height(cases);
    summary.pulse_count = height(pulses);
    summary.expected_case_count = numel(runConfig.loads_A) * ...
        numel(runConfig.ton_codebook);
    summary.data_quality_pass_count = nnz(cases.data_quality_pass);
    summary.data_quality_fail_count = nnz(~cases.data_quality_pass);
    summary.unknown_count = sum(cases.unknown_count);
    summary.ton_latch_mismatch_count = ...
        sum(cases.ton_latch_mismatch_count);
    summary.q_high_tick_observation_discrepancy_count = ...
        sum(cases.q_high_tick_mismatch_count);
    summary.q_high_tick_mismatch_count = ...
        double(unit.metrics.normal_pulse_width_mismatch);
    summary.exact_q_width_proof = struct( ...
        'artifact', unitPath, ...
        'artifact_sha256', i6a_sha256_file(unitPath), ...
        'normal_pulse_count', unit.metrics.normal_pulse_count, ...
        'normal_pulse_width_mismatch', ...
            unit.metrics.normal_pulse_width_mismatch, ...
        'midpulse_retiming_count', ...
            unit.metrics.midpulse_retiming_count, ...
        'pass', logical(unit.pass));
    summary.ocp_case_count = nnz(cases.ocp_any);
    summary.execution_elapsed_s_new_runs = elapsedTotal;
    summary.case_signatures = cellstr(caseSignatures);
    summary.parameters = parameters;
    summary.ccm = ccmSummary;
    summary.dcm = dcmSummary;
    summary.mode_boundary = modeSummary;
    summary.first_data_quality_failure = ...
        firstQualityFailure(cases);
    summary.execution_pass = ...
        summary.case_count == summary.expected_case_count && ...
        summary.unknown_count == 0 && ...
        summary.ton_latch_mismatch_count == 0 && ...
        summary.q_high_tick_mismatch_count == 0;
    if summary.execution_pass
        summary.execution_status = 'PASS';
        summary.first_execution_failure = 'NONE';
    else
        summary.execution_status = 'IMPLEMENTATION_FAIL';
        summary.first_execution_failure = firstExecutionFailure(summary);
    end
    summary.scientific_status = combineScientificStates( ...
        string(ccmSummary.scientific_status), ...
        string(dcmSummary.scientific_status), ...
        string(modeSummary.scientific_status));
    summary.first_scientific_failure = firstScientificFailure( ...
        ccmSummary, dcmSummary, modeSummary);
    summary.pass = summary.execution_pass;
    summary.generated_utc = utcNow();
    i6a_write_json(resultPaths.summary, summary);
catch exception
    summary = initialSummary(modelPath, modelHash, wizard, ...
        config, runConfig, signature);
    summary.execution_status = 'IMPLEMENTATION_FAIL';
    summary.first_execution_failure = ...
        'TON_STATIC_MODEL_VALIDATION_EXCEPTION';
    summary.error_identifier = exception.identifier;
    summary.error_report = getReport(exception, 'extended', ...
        'hyperlinks', 'off');
    summary.pass = false;
    summary.generated_utc = utcNow();
    i6a_write_json(resultPaths.summary, summary);
    diary off;
    rethrow(exception)
end

fprintf('I6A_STATIC_EXECUTION_STATUS=%s\n', summary.execution_status);
fprintf('I6A_STATIC_SCIENTIFIC_STATUS=%s\n', ...
    summary.scientific_status);
fprintf('I6A_STATIC_FIRST_SCIENTIFIC_FAILURE=%s\n', ...
    summary.first_scientific_failure);
assert(summary.execution_pass, 'i6a:StaticExecutionFail', ...
    'Static Ton validation execution failed: %s', ...
    summary.first_execution_failure);
end

function [caseTable, pulseTable, elapsedS] = runLoadSweep( ...
        modelPath, modelName, loadA, runConfig, paths, config, signature)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
modelBefore = dir(modelPath);
modelBeforeHash = i6a_sha256_file(modelPath);
open_system(modelPath);
modelCleanup = onCleanup(@() closeUnsaved(modelName)); %#ok<NASGU>

[loggingHandles, oldLogging, signalNames] = ...
    instrumentStaticSignals(modelName);
loggingCleanup = onCleanup(@() restoreLogging( ...
    loggingHandles, oldLogging)); %#ok<NASGU>

cacheFolder = fullfile(paths.case_bank_dir, 'simulink_cache', ...
    sprintf('static_%s_L%s', signature, numberToken(loadA)));
previousFileGen = Simulink.fileGenControl('getConfig');
fileGenCleanup = onCleanup(@() Simulink.fileGenControl( ...
    'setConfig', 'config', previousFileGen)); %#ok<NASGU>
Simulink.fileGenControl('set', ...
    'CacheFolder', fullfile(cacheFolder, 'cache'), ...
    'CodeGenFolder', fullfile(cacheFolder, 'codegen'), ...
    'createDir', true);

[externalInput, segmentStarts, segmentStops, stopTime] = ...
    buildTonInput(runConfig);
rootInports = find_system(modelName, 'SearchDepth', 1, ...
    'BlockType', 'Inport');
enableInport = rootInports(strcmp(get_param(rootInports, 'Name'), ...
    'ton_override_enable'));
commandInport = rootInports(strcmp(get_param(rootInports, 'Name'), ...
    'ton_nq_cmd'));
assert(numel(enableInport) == 1 && numel(commandInport) == 1, ...
    'i6a:StaticExternalInterfaceMissing', ...
    'Expected one enable and one Ton command root Inport.');

simulationInput = Simulink.SimulationInput(modelName);
simulationInput = simulationInput.setExternalInput(externalInput);
for variable = {'load_I1', 'load_I2', 'load_I3', ...
        'load_I4', 'load_I5'}
    simulationInput = simulationInput.setVariable(variable{1}, loadA, ...
        'Workspace', modelName);
end
simulationInput = simulationInput.setBlockParameter( ...
    enableInport{1}, 'Interpolate', 'off');
simulationInput = simulationInput.setBlockParameter( ...
    commandInport{1}, 'Interpolate', 'off');
simulationInput = simulationInput.setModelParameter( ...
    'StopTime', sprintf('%.17g', stopTime), ...
    'MaxStep', sprintf('%.17g', config.maximum_solver_step_s), ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'ReturnWorkspaceOutputs', 'on');

timer = tic;
simulationOutput = sim(simulationInput);
elapsedS = toc(timer);
assert(isempty(simulationOutput.ErrorMessage), ...
    'i6a:StaticSimulationError', ...
    'Static load %.9g A failed: %s', loadA, ...
    simulationOutput.ErrorMessage);
[caseTable, pulseTable] = analyzeLoadSweep(simulationOutput, ...
    loadA, segmentStarts, segmentStops, runConfig, signalNames);

clear simulationOutput simulationInput;
clear loggingCleanup;
clear modelCleanup;
modelAfter = dir(modelPath);
assert(modelAfter.bytes == modelBefore.bytes && ...
    strcmpi(i6a_sha256_file(modelPath), modelBeforeHash), ...
    'i6a:StaticModelChanged', ...
    'Dynamic closed-loop model changed during static sweep.');
end

function [handles, oldLogging, names] = ...
        instrumentStaticSignals(modelName)
specs = {
    '33',  1, 'static_vout'
    '374', 1, 'static_il1'
    '375', 1, 'static_il2'
    '376', 1, 'static_il3'
    '377', 1, 'static_il4'
    '78',  1, 'static_qh1'
    '99',  1, 'static_qh2'
    '120', 1, 'static_qh3'
    '141', 1, 'static_qh4'
    '513', 1, 'static_physical_load'
    };
handles = zeros(size(specs, 1), 1);
oldLogging = cell(size(specs, 1), 3);
for index = 1:size(specs, 1)
    blockPath = Simulink.ID.getFullName( ...
        [modelName ':' specs{index, 1}]);
    ports = get_param(blockPath, 'PortHandles');
    handles(index) = ports.Outport(specs{index, 2});
    oldLogging(index, :) = { ...
        get_param(handles(index), 'DataLogging'), ...
        get_param(handles(index), 'DataLoggingNameMode'), ...
        get_param(handles(index), 'DataLoggingName')};
    set_param(handles(index), ...
        'DataLogging', 'on', ...
        'DataLoggingNameMode', 'Custom', ...
        'DataLoggingName', specs{index, 3});
end

controllerPath = Simulink.ID.getFullName([modelName ':710']);
controllerPorts = get_param(controllerPath, 'PortHandles');
requiredControllerOutputs = [1:4, 11, 14:17];
unusedControllerOutputs = setdiff( ...
    1:numel(controllerPorts.Outport), requiredControllerOutputs);
for outputIndex = unusedControllerOutputs
    handle = controllerPorts.Outport(outputIndex);
    handles(end + 1, 1) = handle; %#ok<AGROW>
    oldLogging(end + 1, :) = { ...
        get_param(handle, 'DataLogging'), ...
        get_param(handle, 'DataLoggingNameMode'), ...
        get_param(handle, 'DataLoggingName')}; %#ok<AGROW>
    set_param(handle, 'DataLogging', 'off');
end
names = string(specs(:, 3));
end

function restoreLogging(handles, oldLogging)
for index = 1:numel(handles)
    if ishandle(handles(index))
        set_param(handles(index), ...
            'DataLogging', oldLogging{index, 1}, ...
            'DataLoggingNameMode', oldLogging{index, 2}, ...
            'DataLoggingName', oldLogging{index, 3});
    end
end
end

function [dataset, starts, stops, stopTime] = buildTonInput(runConfig)
codes = runConfig.ton_codebook(:);
count = numel(codes);
starts = zeros(count, 1);
starts(1) = 0;
stops = zeros(count, 1);
stops(1) = runConfig.initial_settle_s + runConfig.segment_s;
for index = 2:count
    starts(index) = stops(index - 1);
    stops(index) = starts(index) + runConfig.segment_s;
end
stopTime = stops(end);
time = [starts; stopTime];
commandData = uint8([codes; codes(end)]);
enable = timeseries(logical(true(size(time))), time);
enable.Name = 'ton_override_enable';
enable.DataInfo.Interpolation = 'zoh';
command = timeseries(commandData, time);
command.Name = 'ton_nq_cmd';
command.DataInfo.Interpolation = 'zoh';
dataset = Simulink.SimulationData.Dataset;
dataset = dataset.addElement(enable, 'ton_override_enable');
dataset = dataset.addElement(command, 'ton_nq_cmd');
end

function [cases, pulses] = analyzeLoadSweep(out, loadA, ...
        segmentStarts, segmentStops, runConfig, signalNames)
logs = out.logsout;
available = string(logs.getElementNames);
required = [signalNames; "dcot_q1"; "dcot_q2"; ...
    "dcot_q3"; "dcot_q4"; "dcot_ocp_bus_mon"; ...
    "dcot_ton_latched1_mon"; "dcot_ton_latched2_mon"; ...
    "dcot_ton_latched3_mon"; "dcot_ton_latched4_mon"];
missing = setdiff(required, available, 'stable');
assert(isempty(missing), 'i6a:StaticSignalsMissing', ...
    'Static sweep is missing signals: %s', ...
    strjoin(cellstr(missing), ', '));

caseRows = repmat(emptyCaseRow(), ...
    numel(runConfig.ton_codebook), 1);
pulseTables = cell(numel(runConfig.ton_codebook), 1);
for codeIndex = 1:numel(runConfig.ton_codebook)
    code = runConfig.ton_codebook(codeIndex);
    analysisStop = segmentStops(codeIndex);
    analysisStart = max(segmentStarts(codeIndex), ...
        analysisStop - runConfig.analysis_s);
    [caseRows(codeIndex), pulseTables{codeIndex}] = ...
        analyzeSegment(logs, loadA, code, analysisStart, ...
        analysisStop, runConfig);
end
cases = struct2table(caseRows, 'AsArray', true);
pulses = vertcat(pulseTables{:});
end

function [row, pulses] = analyzeSegment(logs, loadA, code, ...
        startTime, stopTime, runConfig)
row = emptyCaseRow();
row.load_command_A = loadA;
row.ton_nq_cmd = code;
row.analysis_start_s = startTime;
row.analysis_stop_s = stopTime;

[voutTime, vout] = cleanSeries(logs.get('static_vout').Values);
[voutWindowTime, voutWindow] = intervalData( ...
    voutTime, vout, startTime, stopTime);
row.vout_mean_V = trapz(voutWindowTime, voutWindow) / ...
    (stopTime - startTime);
row.vout_min_V = min(voutWindow);
row.vout_max_V = max(voutWindow);
row.vout_std_V = std(voutWindow);
fit = polyfit(voutWindowTime - voutWindowTime(1), ...
    voutWindow, 1);
row.vout_drift_V_per_s = fit(1);

[loadTime, loadCurrent] = cleanSeries( ...
    logs.get('static_physical_load').Values);
[loadWindowTime, loadWindow] = intervalData( ...
    loadTime, loadCurrent, startTime, stopTime);
row.physical_load_mean_A = trapz(loadWindowTime, loadWindow) / ...
    (stopTime - startTime);
row.physical_load_min_A = min(loadWindow);
row.physical_load_max_A = max(loadWindow);

phaseTables = cell(4, 1);
phaseFrequencies = zeros(1, 4);
phaseCharges = zeros(1, 4);
phasePositiveCharges = zeros(1, 4);
phaseRise = zeros(1, 4);
phaseStart = zeros(1, 4);
phaseMin = zeros(1, 4);
phaseMax = zeros(1, 4);
for phase = 1:4
    currentName = sprintf('static_il%d', phase);
    gateName = sprintf('static_qh%d', phase);
    phaseTables{phase} = extractPulses( ...
        logs.get(currentName).Values, ...
        logs.get(gateName).Values, phase, loadA, code, ...
        startTime, stopTime, runConfig);
    phaseFrequencies(phase) = 1 / ...
        mean(phaseTables{phase}.period_s);
    phaseCharges(phase) = mean(phaseTables{phase}.q_signed_C);
    phasePositiveCharges(phase) = ...
        mean(phaseTables{phase}.q_positive_C);
    phaseRise(phase) = median(phaseTables{phase}.on_rise_A);
    phaseStart(phase) = median(phaseTables{phase}.current_at_rise_A);
    [currentTime, current] = cleanSeries( ...
        logs.get(currentName).Values);
    [~, currentWindow] = intervalData( ...
        currentTime, current, startTime, stopTime);
    phaseMin(phase) = min(currentWindow);
    phaseMax(phase) = max(currentWindow);
    row.(sprintf('phase%d_pulse_count', phase)) = ...
        height(phaseTables{phase});
end
pulses = vertcat(phaseTables{:});
row.total_pulse_count = height(pulses);
row.frequency_mean_Hz = mean(phaseFrequencies);
row.q_signed_mean_C = mean(pulses.q_signed_C);
row.q_positive_mean_C = mean(pulses.q_positive_C);
row.charge_reconstructed_A = sum(phaseFrequencies .* phaseCharges);
row.positive_charge_reconstructed_A = sum( ...
    phaseFrequencies .* phasePositiveCharges);
row.current_at_rise_mean_A = mean(phaseStart);
row.on_rise_median_A = mean(phaseRise);
row.phase_current_min_A = min(phaseMin);
row.phase_current_max_A = max(phaseMax);
row.dcm_fraction = mean(pulses.is_dcm);
if row.dcm_fraction >= runConfig.dcm_fraction_threshold
    row.operating_mode = "DCM";
elseif row.dcm_fraction <= runConfig.ccm_fraction_threshold
    row.operating_mode = "CCM";
else
    row.operating_mode = "BCM";
end

row.unknown_count = countUnknown(logs, startTime, stopTime);
row.ocp_any = anyBusNonzero(logs.get( ...
    'dcot_ocp_bus_mon').Values, startTime, stopTime);
[row.ton_latched_min, row.ton_latched_max, ...
    row.ton_latch_mismatch_count] = checkLatchedCodes( ...
    logs, code, startTime, stopTime);
[row.q_high_ticks_min, row.q_high_ticks_max, ...
    row.q_high_tick_mismatch_count] = checkLogicQWidths( ...
    logs, code, startTime, stopTime, ...
    runConfig.hdl_clock_period_s);

pulseQuality = all([row.phase1_pulse_count, ...
    row.phase2_pulse_count, row.phase3_pulse_count, ...
    row.phase4_pulse_count] >= runConfig.minimum_pulses_per_phase);
row.data_quality_pass = pulseQuality && ...
    row.unknown_count == 0 && ~row.ocp_any && ...
    row.ton_latch_mismatch_count == 0 && ...
    row.q_high_tick_mismatch_count == 0 && ...
    abs(row.physical_load_mean_A - loadA) <= ...
        runConfig.load_absolute_tolerance_A && ...
    row.vout_std_V <= ...
        runConfig.vout_standard_deviation_limit_V && ...
    abs(row.vout_drift_V_per_s) <= ...
        runConfig.vout_drift_limit_V_per_s;
row.data_quality_reason = qualityReason(row, pulseQuality, ...
    loadA, runConfig);
end

function pulses = extractPulses(currentSeries, gateSeries, phase, ...
        loadA, code, windowStart, windowStop, runConfig)
[currentTime, currentA] = cleanSeries(currentSeries);
[gateTime, gate] = cleanSeries(gateSeries);
gateHigh = gate > 0.5;
riseTimes = gateTime(find(~gateHigh(1:end-1) & gateHigh(2:end)) + 1);
fallTimes = gateTime(find(gateHigh(1:end-1) & ~gateHigh(2:end)) + 1);
cycleStart = riseTimes(1:end-1);
cycleStop = riseTimes(2:end);
inside = cycleStart >= windowStart & cycleStop <= windowStop;
cycleStart = cycleStart(inside);
cycleStop = cycleStop(inside);
count = numel(cycleStart);
assert(count > 0, 'i6a:StaticNoPulse', ...
    'Load %.9g A code %d phase %d has no complete pulse.', ...
    loadA, code, phase);

cycleFall = nan(count, 1);
for index = 1:count
    fallIndex = find(fallTimes > cycleStart(index) & ...
        fallTimes < cycleStop(index), 1, 'first');
    assert(~isempty(fallIndex), 'i6a:StaticMissingGateFall', ...
        'Load %.9g A code %d phase %d pulse %d has no gate fall.', ...
        loadA, code, phase, index);
    cycleFall(index) = fallTimes(fallIndex);
end

qSigned = zeros(count, 1);
qPositive = zeros(count, 1);
offMinimum = zeros(count, 1);
zeroHold = zeros(count, 1);
currentAtRise = zeros(count, 1);
currentAtFall = zeros(count, 1);
for index = 1:count
    currentAtRise(index) = interp1(currentTime, currentA, ...
        cycleStart(index), 'linear');
    currentAtFall(index) = interp1(currentTime, currentA, ...
        cycleFall(index), 'linear');
    [pulseTime, pulseCurrent] = intervalData(currentTime, currentA, ...
        cycleStart(index), cycleStop(index));
    qSigned(index) = trapz(pulseTime, pulseCurrent);
    qPositive(index) = trapz(pulseTime, max(pulseCurrent, 0));
    [offTime, offCurrent] = intervalData(currentTime, currentA, ...
        cycleFall(index), cycleStop(index));
    offMinimum(index) = min(offCurrent);
    zeroHold(index) = longestBelowDuration(offTime, offCurrent, ...
        runConfig.zero_current_threshold_A);
end

pulses = table( ...
    repmat(loadA, count, 1), repmat(code, count, 1), ...
    repmat(phase, count, 1), (1:count)', ...
    cycleStart, cycleFall, cycleStop, ...
    cycleFall - cycleStart, cycleStop - cycleStart, ...
    currentAtRise, currentAtFall, currentAtFall - currentAtRise, ...
    qSigned, qPositive, offMinimum, zeroHold, ...
    zeroHold >= runConfig.zero_current_hold_s, ...
    'VariableNames', { ...
        'load_A', 'ton_nq_cmd', 'phase', 'pulse_index', ...
        'rise_time_s', 'fall_time_s', 'next_rise_time_s', ...
        'physical_high_time_s', 'period_s', ...
        'current_at_rise_A', 'current_at_fall_A', 'on_rise_A', ...
        'q_signed_C', 'q_positive_C', 'off_min_current_A', ...
        'zero_hold_s', 'is_dcm'});
end

function [minimumCode, maximumCode, mismatchCount] = ...
        checkLatchedCodes(logs, expected, startTime, stopTime)
minimumCode = Inf;
maximumCode = -Inf;
mismatchCount = 0;
for phase = 1:4
    name = sprintf('dcot_ton_latched%d_mon', phase);
    [time, value] = cleanSeries(logs.get(name).Values);
    mask = time >= startTime & time <= stopTime;
    segment = value(mask);
    minimumCode = min(minimumCode, min(segment));
    maximumCode = max(maximumCode, max(segment));
    mismatchCount = mismatchCount + nnz(segment ~= expected);
end
end

function [minimumTicks, maximumTicks, mismatchCount] = ...
        checkLogicQWidths(logs, expected, startTime, stopTime, hdlClockS)
widths = zeros(0, 1);
for phase = 1:4
    [time, value] = cleanSeries(logs.get( ...
        sprintf('dcot_q%d', phase)).Values);
    high = value > 0.5;
    rises = find(~high(1:end-1) & high(2:end)) + 1;
    falls = find(high(1:end-1) & ~high(2:end)) + 1;
    for index = 1:numel(rises)
        fallIndex = falls(find(falls > rises(index), 1, 'first'));
        if ~isempty(fallIndex) && time(rises(index)) >= startTime && ...
                time(fallIndex) <= stopTime
            durationS = time(fallIndex) - time(rises(index));
            ticks = round(durationS / hdlClockS);
            residualS = abs(durationS - ticks * hdlClockS);
            residualLimitS = max(64 * eps(max(abs([ ...
                time(rises(index)), time(fallIndex)]))), ...
                hdlClockS * 1e-6);
            assert(residualS <= residualLimitS, ...
                'i6a:StaticQWidthOffXsimGrid', ...
                ['A logic Q edge duration is not on the programmed ' ...
                'Vivado clock grid.']);
            widths(end + 1, 1) = ticks; %#ok<AGROW>
        end
    end
end
assert(~isempty(widths), 'i6a:StaticNoLogicPulse', ...
    'No complete logic Q pulse was found in an analysis window.');
minimumTicks = min(widths);
maximumTicks = max(widths);
mismatchCount = nnz(widths ~= expected);
end

function count = countUnknown(logs, startTime, stopTime)
names = string(logs.getElementNames);
count = 0;
for index = 1:numel(names)
    values = logs.get(char(names(index))).Values;
    if ~isa(values, 'timeseries')
        continue
    end
    time = double(values.Time(:));
    data = double(values.Data);
    mask = time >= startTime & time <= stopTime;
    if isempty(mask)
        continue
    end
    data = reshape(data, numel(time), []);
    count = count + nnz(~isfinite(time(mask))) + ...
        nnz(~isfinite(data(mask, :)));
end
end

function result = anyBusNonzero(series, startTime, stopTime)
[time, value] = cleanMatrixSeries(series);
mask = time >= startTime & time <= stopTime;
result = any(value(mask, :) ~= 0, 'all');
end

function [ccm, summary] = buildCcmTable(cases, parameters, ...
        runConfig, config)
rows = cases(cases.operating_mode == "CCM" & ...
    cases.data_quality_pass, :);
ccm = table();
if isempty(rows)
    summary = scientificSummary('INCONCLUSIVE', ...
        'CCM_NO_DATA_QUALITY_PASS_POINT');
    summary.point_count = 0;
    return
end

output = rows;
output.baseline_nq_ticks = repmat(config.baseline_nq_ticks, ...
    height(output), 1);
output.delta_nq_ticks = output.ton_nq_cmd - ...
    output.baseline_nq_ticks;
output.measured_delta_on_rise_A = nan(height(output), 1);
output.predicted_delta_on_rise_A = nan(height(output), 1);
output.model_error_A = nan(height(output), 1);
output.baseline_available = false(height(output), 1);
rp = parameters.DCR_L_Ohm + parameters.Ron_HS_Ohm;
for index = 1:height(output)
    sameLoad = rows.load_command_A == output.load_command_A(index);
    baseline = rows(sameLoad & rows.ton_nq_cmd == ...
        config.baseline_nq_ticks, :);
    if height(baseline) ~= 1
        continue
    end
    output.baseline_available(index) = true;
    output.measured_delta_on_rise_A(index) = ...
        output.on_rise_median_A(index) - ...
        baseline.on_rise_median_A;
    representativeCurrent = 0.5 * ( ...
        output.current_at_rise_mean_A(index) + ...
        baseline.current_at_rise_mean_A);
    representativeVout = 0.5 * (output.vout_mean_V(index) + ...
        baseline.vout_mean_V);
    output.predicted_delta_on_rise_A(index) = ...
        (parameters.Vin_V - representativeVout - ...
        rp * representativeCurrent) / parameters.L_H * ...
        output.delta_nq_ticks(index) * parameters.logic_sample_s;
    output.model_error_A(index) = ...
        output.measured_delta_on_rise_A(index) - ...
        output.predicted_delta_on_rise_A(index);
end
ccm = output(output.baseline_available, { ...
    'load_command_A', 'ton_nq_cmd', 'baseline_nq_ticks', ...
    'delta_nq_ticks', 'physical_load_mean_A', 'vout_mean_V', ...
    'current_at_rise_mean_A', 'on_rise_median_A', ...
    'measured_delta_on_rise_A', 'predicted_delta_on_rise_A', ...
    'model_error_A', 'phase_current_min_A', ...
    'phase_current_max_A', 'frequency_mean_Hz', ...
    'data_quality_pass'});

nonzero = ccm.delta_nq_ticks ~= 0;
if nnz(nonzero) < 4
    summary = scientificSummary('INCONCLUSIVE', ...
        'CCM_INSUFFICIENT_DELTA_POINTS');
    summary.point_count = height(ccm);
    return
end
measured = ccm.measured_delta_on_rise_A(nonzero);
predicted = ccm.predicted_delta_on_rise_A(nonzero);
errors = measured - predicted;
rmse = sqrt(mean(errors .^ 2));
span = max(measured) - min(measured);
limit = max(runConfig.ccm_rmse_absolute_limit_A, ...
    runConfig.ccm_span_relative_limit * span);
rSquared = coefficientOfDetermination(measured, predicted);
pass = rmse <= limit && rSquared >= ...
    runConfig.ccm_minimum_r_squared;
if pass
    state = 'PASS';
    token = 'NONE';
else
    state = 'MODEL_FAIL';
    token = 'CCM_DELTA_IL_MODEL_OUTSIDE_FROZEN_CRITERIA';
end
summary = scientificSummary(state, token);
summary.point_count = height(ccm);
summary.nonzero_delta_point_count = nnz(nonzero);
summary.rmse_A = rmse;
summary.rmse_limit_A = limit;
summary.r_squared = rSquared;
summary.r_squared_minimum = runConfig.ccm_minimum_r_squared;
summary.maximum_abs_error_A = max(abs(errors));
end

function [dcm, summary] = buildDcmTable(cases, parameters, runConfig)
rows = cases(cases.operating_mode == "DCM", :);
dcm = table();
if isempty(rows)
    summary = scientificSummary('INCONCLUSIVE', ...
        'DCM_NO_CLASSIFIED_POINT');
    summary.point_count = 0;
    return
end
effectiveTon = max(rows.ton_nq_cmd * ...
    parameters.logic_sample_s - parameters.Tdead_s, 0);
idealCharge = parameters.Vin_V .* ...
    (parameters.Vin_V - rows.vout_mean_V) ./ ...
    (2 * parameters.L_H .* rows.vout_mean_V) .* ...
    effectiveTon .^ 2;
chargeResidual = rows.q_positive_mean_C - idealCharge;
chargeRelative = chargeResidual ./ idealCharge;
currentResidual = rows.physical_load_mean_A - ...
    rows.charge_reconstructed_A;
currentTolerance = max( ...
    runConfig.charge_absolute_tolerance_A * ones(height(rows), 1), ...
    runConfig.charge_relative_tolerance * ...
    abs(rows.physical_load_mean_A));
conservationPass = abs(currentResidual) <= currentTolerance;
idealPass = abs(chargeRelative) <= ...
    runConfig.dcm_ideal_relative_limit;
dcm = table(rows.load_command_A, rows.ton_nq_cmd, ...
    rows.physical_load_mean_A, rows.vout_mean_V, ...
    rows.frequency_mean_Hz, rows.total_pulse_count, ...
    rows.dcm_fraction, rows.q_signed_mean_C, ...
    rows.q_positive_mean_C, idealCharge, chargeResidual, ...
    chargeRelative, rows.charge_reconstructed_A, ...
    currentResidual, currentTolerance, conservationPass, ...
    idealPass, rows.data_quality_pass, ...
    'VariableNames', { ...
        'load_command_A', 'ton_nq_cmd', 'physical_load_mean_A', ...
        'vout_mean_V', 'frequency_mean_Hz', 'pulse_count', ...
        'dcm_fraction', 'qp_signed_meas_C', ...
        'qp_positive_meas_C', 'qp_ideal_C', ...
        'ideal_charge_residual_C', ...
        'ideal_charge_relative_residual', ...
        'sum_fi_qpi_meas_A', 'Iout_minus_sum_fi_qpi_A', ...
        'charge_conservation_tolerance_A', ...
        'charge_conservation_pass', 'ideal_charge_model_pass', ...
        'data_quality_pass'});

quality = dcm.data_quality_pass;
if nnz(quality) < numel(runConfig.ton_codebook)
    state = 'INCONCLUSIVE';
    token = 'DCM_INSUFFICIENT_DATA_QUALITY_PASS_POINTS';
elseif ~all(dcm.charge_conservation_pass(quality))
    state = 'MODEL_FAIL';
    token = 'DCM_MEASURED_CHARGE_CONSERVATION_FAIL';
elseif ~all(dcm.ideal_charge_model_pass(quality))
    state = 'MODEL_FAIL';
    token = 'DCM_IDEAL_CHARGE_MODEL_OUTSIDE_FROZEN_CRITERIA';
else
    state = 'PASS';
    token = 'NONE';
end
summary = scientificSummary(state, token);
summary.point_count = height(dcm);
summary.data_quality_pass_count = nnz(quality);
summary.charge_conservation_fail_count = ...
    nnz(~dcm.charge_conservation_pass(quality));
summary.ideal_charge_model_fail_count = ...
    nnz(~dcm.ideal_charge_model_pass(quality));
summary.maximum_abs_current_residual_A = ...
    max(abs(dcm.Iout_minus_sum_fi_qpi_A(quality)));
summary.maximum_abs_ideal_charge_relative_residual = ...
    max(abs(dcm.ideal_charge_relative_residual(quality)));
end

function [mode, summary] = buildModeTable(cases, parameters, runConfig)
mode = cases(:, { ...
    'load_command_A', 'ton_nq_cmd', 'physical_load_mean_A', ...
    'vout_mean_V', 'operating_mode', 'dcm_fraction', ...
    'phase_current_min_A', 'phase_current_max_A', ...
    'total_pulse_count', 'data_quality_pass', ...
    'data_quality_reason'});
mode.theory_boundary_A = 4 * ...
    (parameters.Vin_V - mode.vout_mean_V) .* ...
    (mode.ton_nq_cmd * parameters.logic_sample_s) ./ ...
    (2 * parameters.L_H);
mode.boundary_distance_A = mode.physical_load_mean_A - ...
    mode.theory_boundary_A;

codes = runConfig.ton_codebook(:);
brackets = repmat(struct( ...
    'ton_nq_cmd', NaN, ...
    'theory_boundary_A', NaN, ...
    'maximum_dcm_load_A', NaN, ...
    'minimum_ccm_load_A', NaN, ...
    'minimum_bcm_load_A', NaN, ...
    'maximum_bcm_load_A', NaN, ...
    'theory_inside_observed_bracket', false, ...
    'nearest_observed_distance_A', NaN, ...
    'data_quality_pass', false), numel(codes), 1);
for index = 1:numel(codes)
    rows = mode(mode.ton_nq_cmd == codes(index) & ...
        mode.data_quality_pass, :);
    brackets(index).ton_nq_cmd = codes(index);
    brackets(index).theory_boundary_A = median( ...
        rows.theory_boundary_A);
    dcmLoads = rows.physical_load_mean_A( ...
        rows.operating_mode == "DCM");
    ccmLoads = rows.physical_load_mean_A( ...
        rows.operating_mode == "CCM");
    bcmLoads = rows.physical_load_mean_A( ...
        rows.operating_mode == "BCM");
    if ~isempty(dcmLoads)
        brackets(index).maximum_dcm_load_A = max(dcmLoads);
    end
    if ~isempty(ccmLoads)
        brackets(index).minimum_ccm_load_A = min(ccmLoads);
    end
    if ~isempty(bcmLoads)
        brackets(index).minimum_bcm_load_A = min(bcmLoads);
        brackets(index).maximum_bcm_load_A = max(bcmLoads);
    end
    observed = [dcmLoads; ccmLoads; bcmLoads];
    if ~isempty(observed)
        brackets(index).nearest_observed_distance_A = min(abs( ...
            observed - brackets(index).theory_boundary_A));
    end
    lower = brackets(index).maximum_dcm_load_A;
    upper = brackets(index).minimum_ccm_load_A;
    if isfinite(lower) && isfinite(upper)
        brackets(index).theory_inside_observed_bracket = ...
            brackets(index).theory_boundary_A >= lower && ...
            brackets(index).theory_boundary_A <= upper;
    elseif ~isempty(bcmLoads)
        brackets(index).theory_inside_observed_bracket = ...
            brackets(index).theory_boundary_A >= min(bcmLoads) - ...
                runConfig.mode_boundary_absolute_tolerance_A && ...
            brackets(index).theory_boundary_A <= max(bcmLoads) + ...
                runConfig.mode_boundary_absolute_tolerance_A;
    end
    brackets(index).data_quality_pass = height(rows) >= 3 && ...
        (~isempty(bcmLoads) || ...
        (isfinite(brackets(index).maximum_dcm_load_A) && ...
        isfinite(brackets(index).minimum_ccm_load_A)));
end
bracketTable = struct2table(brackets, 'AsArray', true);
mode = outerjoin(mode, bracketTable, 'Keys', 'ton_nq_cmd', ...
    'MergeKeys', true, 'Type', 'left');

quality = bracketTable.data_quality_pass;
if ~all(quality)
    state = 'INCONCLUSIVE';
    token = 'MODE_BOUNDARY_INSUFFICIENT_BRACKET';
elseif ~all(bracketTable.theory_inside_observed_bracket)
    state = 'MODEL_FAIL';
    token = 'MODE_BOUNDARY_THEORY_OUTSIDE_OBSERVED_BRACKET';
else
    state = 'PASS';
    token = 'NONE';
end
summary = scientificSummary(state, token);
summary.code_count = height(bracketTable);
summary.data_quality_pass_code_count = nnz(quality);
summary.bracket_pass_code_count = nnz( ...
    bracketTable.theory_inside_observed_bracket & quality);
summary.brackets = table2struct(bracketTable);
end

function parameters = readFrozenParameters(modelPath, modelName, config)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
open_system(modelPath);
cleanup = onCleanup(@() closeUnsaved(modelName)); %#ok<NASGU>
workspace = get_param(modelName, 'ModelWorkspace');
parameters = struct();
parameters.phase_count = double(evalin(workspace, 'N'));
parameters.logic_sample_s = double(evalin(workspace, 'Ts_logic'));
parameters.power_sample_s = double(evalin(workspace, 'powergui_Ts'));
parameters.Vin_V = double(evalin(workspace, 'Vin'));
parameters.Vout_reference_V = double(evalin(workspace, 'Vo_ref'));
parameters.L_H = double(evalin(workspace, 'L'));
parameters.DCR_L_Ohm = double(evalin(workspace, 'DCR_L'));
parameters.Ron_HS_Ohm = double(evalin(workspace, 'Ron_HS'));
parameters.Ron_LS_Ohm = double(evalin(workspace, 'Ron_LS'));
parameters.Tdead_s = double(evalin(workspace, 'Tdead'));
assert(parameters.phase_count == 4 && ...
    parameters.logic_sample_s == config.logic_sample_s && ...
    parameters.power_sample_s == config.power_sample_s, ...
    'i6a:StaticFrozenTimebaseChanged', ...
    'Frozen phase count or timebase changed.');
parameters.baseline_q_high_ticks = config.baseline_nq_ticks;
parameters.minimum_q_low_ticks = config.minimum_q_low_ticks;
end

function row = emptyCaseRow()
row = struct( ...
    'load_command_A', NaN, ...
    'ton_nq_cmd', NaN, ...
    'analysis_start_s', NaN, ...
    'analysis_stop_s', NaN, ...
    'physical_load_mean_A', NaN, ...
    'physical_load_min_A', NaN, ...
    'physical_load_max_A', NaN, ...
    'vout_mean_V', NaN, ...
    'vout_min_V', NaN, ...
    'vout_max_V', NaN, ...
    'vout_std_V', NaN, ...
    'vout_drift_V_per_s', NaN, ...
    'phase1_pulse_count', 0, ...
    'phase2_pulse_count', 0, ...
    'phase3_pulse_count', 0, ...
    'phase4_pulse_count', 0, ...
    'total_pulse_count', 0, ...
    'frequency_mean_Hz', NaN, ...
    'q_signed_mean_C', NaN, ...
    'q_positive_mean_C', NaN, ...
    'charge_reconstructed_A', NaN, ...
    'positive_charge_reconstructed_A', NaN, ...
    'current_at_rise_mean_A', NaN, ...
    'on_rise_median_A', NaN, ...
    'phase_current_min_A', NaN, ...
    'phase_current_max_A', NaN, ...
    'dcm_fraction', NaN, ...
    'operating_mode', "", ...
    'unknown_count', 0, ...
    'ocp_any', false, ...
    'ton_latched_min', NaN, ...
    'ton_latched_max', NaN, ...
    'ton_latch_mismatch_count', 0, ...
    'q_high_ticks_min', NaN, ...
    'q_high_ticks_max', NaN, ...
    'q_high_tick_mismatch_count', 0, ...
    'data_quality_pass', false, ...
    'data_quality_reason', "");
end

function reason = qualityReason(row, pulseQuality, loadA, runConfig)
if ~pulseQuality
    reason = "INSUFFICIENT_COMPLETE_PULSES";
elseif row.unknown_count ~= 0
    reason = "NONFINITE_OR_UNKNOWN_VALUE";
elseif row.ocp_any
    reason = "OCP_TRUNCATED";
elseif row.ton_latch_mismatch_count ~= 0
    reason = "TON_LATCH_MISMATCH";
elseif row.q_high_tick_mismatch_count ~= 0
    reason = "Q_EDGE_OBSERVATION_ALIAS";
elseif abs(row.physical_load_mean_A - loadA) > ...
        runConfig.load_absolute_tolerance_A
    reason = "PHYSICAL_LOAD_MISMATCH";
elseif row.vout_std_V > runConfig.vout_standard_deviation_limit_V
    reason = "VOUT_VARIATION_TOO_LARGE";
elseif abs(row.vout_drift_V_per_s) > runConfig.vout_drift_limit_V_per_s
    reason = "VOUT_NOT_CONVERGED";
else
    reason = "PASS";
end
end

function [time, value] = cleanSeries(series)
[time, matrix] = cleanMatrixSeries(series);
assert(size(matrix, 2) == 1, 'i6a:StaticSignalNotScalar', ...
    'Expected a scalar logged signal.');
value = matrix(:, 1);
end

function [time, value] = cleanMatrixSeries(series)
time = double(series.Time(:));
value = double(series.Data);
value = reshape(value, numel(time), []);
assert(all(isfinite(time)) && all(isfinite(value), 'all'), ...
    'i6a:StaticNonfiniteSignal', ...
    'A static-theory logged signal contains nonfinite data.');
[time, indices] = unique(time, 'last');
value = value(indices, :);
assert(numel(time) >= 2 && all(diff(time) > 0), ...
    'i6a:StaticInvalidTimeAxis', ...
    'A static-theory time axis is invalid.');
end

function [timeWindow, valueWindow] = intervalData( ...
        time, value, startTime, stopTime)
edgeTolerance = max(64 * eps(max(abs(time))), ...
    2 * median(diff(time)));
assert(startTime >= time(1) - edgeTolerance && ...
    stopTime <= time(end) + edgeTolerance, ...
    'i6a:StaticWindowOutOfRange', ...
    'Static analysis window is outside a logged signal.');
startTime = max(startTime, time(1));
stopTime = min(stopTime, time(end));
inside = time > startTime & time < stopTime;
timeWindow = [startTime; time(inside); stopTime];
valueWindow = [interp1(time, value, startTime, 'linear'); ...
    value(inside); interp1(time, value, stopTime, 'linear')];
end

function duration = longestBelowDuration(time, value, threshold)
below = value <= threshold;
transitions = diff([false; below; false]);
starts = find(transitions == 1);
stops = find(transitions == -1) - 1;
if isempty(starts)
    duration = 0;
else
    duration = max(time(stops) - time(starts));
end
end

function value = coefficientOfDetermination(measured, predicted)
denominator = sum((measured - mean(measured)) .^ 2);
if denominator <= eps
    value = NaN;
else
    value = 1 - sum((measured - predicted) .^ 2) / denominator;
end
end

function summary = scientificSummary(state, token)
summary = struct();
summary.scientific_status = state;
summary.first_scientific_failure = token;
end

function state = combineScientificStates(varargin)
states = string(varargin);
if any(states == "MODEL_FAIL")
    state = 'MODEL_FAIL';
elseif any(states == "INCONCLUSIVE")
    state = 'INCONCLUSIVE';
else
    state = 'PASS';
end
end

function token = firstScientificFailure(ccm, dcm, mode)
if ~strcmp(ccm.scientific_status, 'PASS')
    token = ccm.first_scientific_failure;
elseif ~strcmp(dcm.scientific_status, 'PASS')
    token = dcm.first_scientific_failure;
elseif ~strcmp(mode.scientific_status, 'PASS')
    token = mode.first_scientific_failure;
else
    token = 'NONE';
end
end

function token = firstExecutionFailure(summary)
if summary.case_count ~= summary.expected_case_count
    token = 'TON_STATIC_CASE_COUNT_MISMATCH';
elseif summary.unknown_count ~= 0
    token = 'TON_STATIC_UNKNOWN_VALUE';
elseif summary.ton_latch_mismatch_count ~= 0
    token = 'TON_STATIC_LATCH_MISMATCH';
elseif summary.q_high_tick_mismatch_count ~= 0
    token = 'TON_STATIC_Q_WIDTH_MISMATCH';
else
    token = 'TON_STATIC_UNCLASSIFIED_EXECUTION_FAIL';
end
end

function failure = firstQualityFailure(cases)
index = find(~cases.data_quality_pass, 1, 'first');
if isempty(index)
    failure = struct('load_A', NaN, 'ton_nq_cmd', NaN, ...
        'reason', 'NONE');
else
    failure = struct( ...
        'load_A', cases.load_command_A(index), ...
        'ton_nq_cmd', cases.ton_nq_cmd(index), ...
        'reason', char(cases.data_quality_reason(index)));
end
end

function summary = initialSummary(modelPath, modelHash, wizard, ...
        config, runConfig, signature)
summary = struct();
summary.schema_version = 'i6a.ton_static_models.v1';
summary.execution_status = 'IMPLEMENTATION_FAIL';
summary.scientific_status = 'INCONCLUSIVE';
summary.first_execution_failure = 'TON_STATIC_MODELS_NOT_RUN';
summary.first_scientific_failure = 'TON_STATIC_MODELS_NOT_RUN';
summary.model = modelPath;
summary.model_sha256 = modelHash;
summary.vivado_content_key = wizard.content_key;
summary.signature = signature;
summary.logic_sample_s = config.logic_sample_s;
summary.power_sample_s = config.power_sample_s;
summary.baseline_q_high_ticks = config.baseline_nq_ticks;
summary.minimum_q_low_ticks = config.minimum_q_low_ticks;
summary.hdl_clock_period_s = runConfig.hdl_clock_period_s;
summary.q_width_measurement = runConfig.q_width_measurement;
summary.validation_script_sha256 = ...
    runConfig.validation_script_sha256;
summary.config_sha256 = runConfig.config_sha256;
summary.ton_codebook = runConfig.ton_codebook;
summary.loads_A = runConfig.loads_A;
summary.initial_settle_s = runConfig.initial_settle_s;
summary.segment_s = runConfig.segment_s;
summary.analysis_s = runConfig.analysis_s;
summary.pass = false;
end

function signature = staticSignature(modelHash, contentKey, runConfig)
payload = jsonencode(struct( ...
    'schema', 'i6a.static_signature.v1', ...
    'model_sha256', modelHash, ...
    'vivado_content_key', contentKey, ...
    'run_config', runConfig));
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(typecast(unicode2native(payload, 'UTF-8'), 'int8'));
raw = typecast(engine.digest(), 'uint8');
digest = upper(reshape(dec2hex(raw, 2).', 1, []));
signature = digest(1:16);
end

function token = numberToken(value)
token = strrep(sprintf('%.9g', value), '.', 'p');
token = strrep(token, '-', 'm');
token = strrep(token, '+', '');
end

function value = utcNow()
value = char(datetime('now', 'TimeZone', 'UTC', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSSXXX'));
end

function closeUnsaved(modelName)
if bdIsLoaded(modelName)
    if strcmp(get_param(modelName, 'FastRestart'), 'on')
        set_param(modelName, 'FastRestart', 'off');
    end
    set_param(modelName, 'Dirty', 'off');
    close_system(modelName, 0);
end
end
