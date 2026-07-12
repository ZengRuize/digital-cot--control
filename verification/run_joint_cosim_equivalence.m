function summary = run_joint_cosim_equivalence()
%RUN_JOINT_COSIM_EQUIVALENCE Compare native blocks and live ModelSim RTL.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
resultsFolder = fullfile(projectRoot, 'results', 'equivalence');
if ~isfolder(resultsFolder)
    mkdir(resultsFolder);
end

rtlTracePath = fullfile(projectRoot, 'results', ...
    'rtl_equivalence_trace.csv');
modelFile = fullfile(projectRoot, 'model', ...
    'four_phase_dcot_logic_equiv.slx');
assert(isfile(rtlTracePath), 'Missing RTL input trace: %s', rtlTracePath);
assert(isfile(modelFile), 'Missing joint model: %s', modelFile);

rtlTrace = readtable(rtlTracePath, VariableNamingRule='preserve');
cycleCount = height(rtlTrace);
tsLogic = 1 / 240e6;
inputDataset = buildInputDataset(rtlTrace, tsLogic);

addpath(fullfile(projectRoot, 'verification'));
launch_modelsim_cosim_batch();
pause(6);

modelName = 'four_phase_dcot_logic_equiv';
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
load_system(modelFile);
modelCleanup = onCleanup(@() close_system(modelName, 0));

cosimPath = [modelName '/RTL_HDL_Cosimulation'];
portHandles = get_param(cosimPath, 'PortHandles');
for index = 1:12
    Simulink.sdi.markSignalForStreaming(portHandles.Outport(index), 'on');
end

simulationInput = Simulink.SimulationInput(modelName);
simulationInput = simulationInput.setExternalInput(inputDataset);
% The mask otherwise serializes 4.166666... ns as 4.1667 ns.  Applying the
% expression through SimulationInput preserves the exact model-workspace
% value without changing the physical discrete sampling.
simulationInput = simulationInput.setBlockParameter(cosimPath, ...
    'PortTimes', '[-ones(1,6),Ts_logic*ones(1,12)]');
simulationInput = simulationInput.setBlockParameter(cosimPath, ...
    'TimingScaleFactor', '0.99999984');
simulationInput = simulationInput.setModelParameter( ...
    'StopTime', num2str(cycleCount * tsLogic, '%.17g'), ...
    'FixedStep', num2str(tsLogic, '%.17g'), ...
    'SaveFormat', 'Dataset', ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'ReturnWorkspaceOutputs', 'on');
simulationOutput = sim(simulationInput);

nativeNames = {'Q1', 'Q2', 'Q3', 'Q4', 'iave_mon', 'state_mon', ...
    'accumulator_mon', 'vtr_bus_mon', 'set_bus_mon', ...
    'ton_reset_bus_mon', 'ocp_bus_mon', 'pwm_reset_bus_mon'};
nativeOutputIndices = [1, 2, 3, 4, 6, 5, 7, 8, 9, 10, 11, 12];
signalResults = repmat(emptySignalResult(), 1, numel(nativeNames));
alignedTable = table(double((0:cycleCount)'), ...
    'VariableNames', {'sample'});

for index = 1:numel(nativeNames)
    nativeElement = simulationOutput.yout.getElement( ...
        nativeOutputIndices(index));
    rtlElement = simulationOutput.logsout.getElement( ...
        ['rtl_' nativeNames{index}]);
    native = squeeze(double(nativeElement.Values.Data));
    rtl = squeeze(double(rtlElement.Values.Data));
    native = native(:);
    rtl = rtl(:);
    if numel(rtl) ~= numel(native) || ...
            any(double(rtlElement.Values.Time) ~= ...
            double(nativeElement.Values.Time))
        rtl = interp1(double(rtlElement.Values.Time), rtl, ...
            double(nativeElement.Values.Time), 'previous', 'extrap');
        rtl = rtl(:);
    end
    signalResults(index) = compareSignal(nativeNames{index}, native, rtl);
    alignedTable.(['native_' nativeNames{index}]) = native;
    alignedTable.(['rtl_' nativeNames{index}]) = rtl;
end

summary.model = modelFile;
summary.cycle_count = cycleCount;
summary.logic_sample_s = tsLogic;
summary.hdl_clock_period_fs = 4166666;
summary.timing_scale_factor = 0.99999984;
summary.signals = signalResults;
summary.total_mismatches = sum([signalResults.mismatch_count]);
summary.unknown_count = sum([signalResults.unknown_count]);
summary.pass = summary.total_mismatches == 0 && summary.unknown_count == 0;

writetable(alignedTable, fullfile(resultsFolder, ...
    'joint_cosim_outputs.csv'));
save(fullfile(resultsFolder, 'joint_cosim_output.mat'), ...
    'simulationOutput', '-v7.3');
writeJson(fullfile(resultsFolder, ...
    'joint_cosim_summary.json'), summary);

fprintf('JOINT_COSIM_TOTAL_MISMATCH=%d\n', summary.total_mismatches);
fprintf('JOINT_COSIM_UNKNOWN_COUNT=%d\n', summary.unknown_count);
fprintf('JOINT_COSIM_EQUIVALENCE_PASS=%d\n', summary.pass);
assert(summary.pass, 'Live ModelSim joint cosimulation diverged.');

clear modelCleanup;
end

function dataset = buildInputDataset(rtlTrace, tsLogic)
cycleCount = height(rtlTrace);
sampleTime = (0:cycleCount-1)' * tsLogic;
inputNames = {'rst', 'V_FB', 'iL1', 'iL2', 'iL3', 'iL4'};
dataset = Simulink.SimulationData.Dataset;
for index = 1:numel(inputNames)
    signal = Simulink.SimulationData.Signal;
    signal.Name = inputNames{index};
    values = rtlTrace.(inputNames{index});
    if strcmp(inputNames{index}, 'rst')
        data = boolean(values);
    else
        data = fi(values, true, 14, 0);
    end
    signal.Values = timeseries(data, sampleTime);
    dataset = dataset.addElement(signal);
end
end

function result = compareSignal(name, native, rtl)
mismatch = native ~= rtl;
first = find(mismatch, 1, 'first');
result = emptySignalResult();
result.name = name;
result.mismatch_count = nnz(mismatch);
result.unknown_count = nnz(~isfinite(native)) + nnz(~isfinite(rtl));
if ~isempty(first)
    result.first_mismatch_sample = first - 1;
    result.first_native_value = native(first);
    result.first_rtl_value = rtl(first);
end
end

function result = emptySignalResult()
result = struct( ...
    'name', '', ...
    'mismatch_count', 0, ...
    'unknown_count', 0, ...
    'first_mismatch_sample', -1, ...
    'first_native_value', NaN, ...
    'first_rtl_value', NaN);
end

function writeJson(path, value)
fileId = fopen(path, 'w');
assert(fileId ~= -1, 'Cannot open JSON output: %s', path);
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear fileCleanup;
end
