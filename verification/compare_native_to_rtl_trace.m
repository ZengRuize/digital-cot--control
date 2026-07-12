function summary = compare_native_to_rtl_trace()
%COMPARE_NATIVE_TO_RTL_TRACE Zero-tolerance cycle comparison against RTL.
% ModelSim changes inputs on the falling edge and records outputs 1 ps after
% the following rising edge.  A Simulink Unit Delay therefore aligns as
% native sample k+1 versus RTL cycle k.  The OCP monitor is combinational and
% aligns at native sample k.  pwm_reset is intentionally reconstructed from
% its registered TON and same-cycle OCP components to avoid a false mismatch
% caused solely by root-input update ordering at a Simulink time hit.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
resultsFolder = fullfile(projectRoot, 'results', 'equivalence');
if ~isfolder(resultsFolder)
    mkdir(resultsFolder);
end

rtlPath = fullfile(projectRoot, 'results', 'rtl_equivalence_trace.csv');
modelFile = fullfile(projectRoot, 'model', ...
    'four_phase_dcot_logic_native.slx');
assert(isfile(rtlPath), 'Missing RTL trace: %s', rtlPath);
assert(isfile(modelFile), 'Missing native model: %s', modelFile);

rtl = readtable(rtlPath, VariableNamingRule='preserve');
cycleCount = height(rtl);
tsLogic = 1 / 240e6;
sampleTime = (0:cycleCount-1)' * tsLogic;

inputDataset = buildInputDataset(rtl, sampleTime);
modelName = 'four_phase_dcot_logic_native';
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
load_system(modelFile);
modelCleanup = onCleanup(@() close_system(modelName, 0));

corePath = [modelName '/DCOT_Logic_Native'];
corePortHandles = get_param(corePath, 'PortHandles');
for index = 1:12
    Simulink.sdi.markSignalForStreaming( ...
        corePortHandles.Outport(index), 'on');
end

simulationInput = Simulink.SimulationInput(modelName);
simulationInput = simulationInput.setExternalInput(inputDataset);
simulationInput = simulationInput.setModelParameter( ...
    'StopTime', num2str(cycleCount * tsLogic, '%.17g'), ...
    'FixedStep', num2str(tsLogic, '%.17g'), ...
    'SaveFormat', 'Dataset', ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'ReturnWorkspaceOutputs', 'on');
simulationOutput = sim(simulationInput);

registeredNativeNames = {
    'Q1', 'Q2', 'Q3', 'Q4', 'state_mon', 'iave_mon', ...
    'accumulator_mon', 'vtr_bus_mon', 'set_bus_mon', ...
    'ton_reset_bus_mon'};
registeredRtlNames = {
    'Q1', 'Q2', 'Q3', 'Q4', 'state', 'iave', ...
    'acc', 'vtr', 'set', 'ton_reset'};

aligned = table(double(rtl.cycle), 'VariableNames', {'cycle'});
signalRows = repmat(emptySignalResult(), ...
    1, numel(registeredNativeNames) + 2);
for index = 1:numel(registeredNativeNames)
    nativeAll = coreOutputData(simulationOutput, index);
    native = nativeAll(2:cycleCount + 1);
    reference = double(rtl.(registeredRtlNames{index}));
    aligned.(['native_' registeredRtlNames{index}]) = native;
    signalRows(index) = compareSignal( ...
        registeredNativeNames{index}, native, reference);
end

% Combinational OCP observes the input vector at the current Simulink time
% hit, so it must not be shifted with the registered state outputs.
ocpAll = coreOutputData(simulationOutput, 11);
ocpNative = ocpAll(1:cycleCount);
ocpReference = double(rtl.ocp);
aligned.native_ocp = ocpNative;
ocpResultIndex = numel(registeredNativeNames) + 1;
signalRows(ocpResultIndex) = compareSignal('ocp_bus_mon', ...
    ocpNative, ocpReference);

tonAll = coreOutputData(simulationOutput, 10);
tonAligned = tonAll(2:cycleCount + 1);
pwmNative = double(bitor(uint8(tonAligned), uint8(ocpNative)));
pwmReference = double(rtl.pwm_reset);
aligned.native_pwm_reset = pwmNative;
pwmResultIndex = numel(registeredNativeNames) + 2;
signalRows(pwmResultIndex) = compareSignal('pwm_reset_bus_mon', ...
    pwmNative, pwmReference);

summary.model = modelFile;
summary.rtl_trace = rtlPath;
summary.cycle_count = cycleCount;
summary.logic_sample_s = tsLogic;
summary.registered_alignment = 'native sample k+1 == RTL cycle k';
summary.combinational_ocp_alignment = 'native sample k == RTL cycle k';
summary.signals = signalRows;
summary.total_mismatches = sum([signalRows.mismatch_count]);
summary.unknown_count = sum([signalRows.unknown_count]);
summary.fractional_integer_signal_count = ...
    sum([signalRows.fractional_count]);
summary.forbidden_function_block_count = forbiddenBlockCount(modelName);
summary.pass = summary.total_mismatches == 0 && ...
    summary.unknown_count == 0 && ...
    summary.fractional_integer_signal_count == 0 && ...
    summary.forbidden_function_block_count == 0;

writetable(aligned, fullfile(resultsFolder, 'native_outputs.csv'));
writeJson(fullfile(resultsFolder, 'equivalence_summary.json'), summary);

if ~summary.pass
    writeMismatchContext(resultsFolder, rtl, aligned, signalRows);
end

fprintf('NATIVE_RTL_TOTAL_MISMATCH=%d\n', summary.total_mismatches);
fprintf('NATIVE_RTL_UNKNOWN_COUNT=%d\n', summary.unknown_count);
fprintf('NATIVE_RTL_FORBIDDEN_BLOCKS=%d\n', ...
    summary.forbidden_function_block_count);
fprintf('NATIVE_RTL_EQUIVALENCE_PASS=%d\n', summary.pass);
assert(summary.pass, 'Native Simulink and RTL are not cycle equivalent.');

clear modelCleanup;
end

function dataset = buildInputDataset(rtl, sampleTime)
inputNames = {'rst', 'V_FB', 'iL1', 'iL2', 'iL3', 'iL4'};
dataset = Simulink.SimulationData.Dataset;
for index = 1:numel(inputNames)
    name = inputNames{index};
    signal = Simulink.SimulationData.Signal;
    signal.Name = name;
    values = rtl.(name);
    if strcmp(name, 'rst')
        data = boolean(values);
    else
        data = fi(values, true, 14, 0);
    end
    signal.Values = timeseries(data, sampleTime);
    dataset = dataset.addElement(signal);
end
end

function data = coreOutputData(simulationOutput, portIndex)
for index = 1:simulationOutput.logsout.numElements
    element = simulationOutput.logsout.getElement(index);
    block = char(element.BlockPath.getBlock(1));
    if element.PortIndex == portIndex && ...
            endsWith(block, '/DCOT_Logic_Native')
        data = squeeze(double(element.Values.Data));
        data = data(:);
        return;
    end
end
error('Missing logged native core output port %d.', portIndex);
end

function result = compareSignal(name, native, reference)
native = native(:);
reference = reference(:);
mismatch = native ~= reference;
first = find(mismatch, 1, 'first');
result = emptySignalResult();
result.name = name;
result.mismatch_count = nnz(mismatch);
result.unknown_count = nnz(~isfinite(native));
result.fractional_count = nnz(native ~= fix(native));
if isempty(first)
    result.first_mismatch_cycle = -1;
    result.first_native_value = NaN;
    result.first_rtl_value = NaN;
else
    result.first_mismatch_cycle = first - 1;
    result.first_native_value = native(first);
    result.first_rtl_value = reference(first);
end
end

function result = emptySignalResult()
result = struct( ...
    'name', '', ...
    'mismatch_count', 0, ...
    'unknown_count', 0, ...
    'fractional_count', 0, ...
    'first_mismatch_cycle', -1, ...
    'first_native_value', NaN, ...
    'first_rtl_value', NaN);
end

function count = forbiddenBlockCount(modelName)
blocks = find_system(modelName, ...
    'LookUnderMasks', 'all', 'FollowLinks', 'on', 'Type', 'Block');
count = 0;
for index = 1:numel(blocks)
    blockType = get_param(blocks{index}, 'BlockType');
    maskType = get_param(blocks{index}, 'MaskType');
    forbidden = strcmp(blockType, 'MATLABFunction') || ...
        strcmp(blockType, 'Fcn') || ...
        strcmp(blockType, 'S-Function') || ...
        contains(lower(maskType), 'matlab function') || ...
        contains(lower(maskType), 'interpreted matlab');
    count = count + double(forbidden);
end
end

function writeJson(path, value)
fileId = fopen(path, 'w');
assert(fileId ~= -1, 'Cannot open JSON output: %s', path);
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear fileCleanup;
end

function writeMismatchContext(resultsFolder, rtl, aligned, signalRows)
failed = signalRows([signalRows.mismatch_count] > 0);
if isempty(failed)
    return;
end
firstCycle = min([failed.first_mismatch_cycle]);
rowStart = max(1, firstCycle + 1 - 10);
rowStop = min(height(rtl), firstCycle + 1 + 10);
context = [rtl(rowStart:rowStop, :), ...
    aligned(rowStart:rowStop, 2:end)];
writetable(context, fullfile(resultsFolder, 'mismatch_context.csv'));
end
