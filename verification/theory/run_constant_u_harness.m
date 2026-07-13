function harness = run_constant_u_harness(forceRerun)
%RUN_CONSTANT_U_HARNESS Sweep exact constant-u codes through native + RTL.
%
% A single composite input trace covers M=70:220.  Every case begins with
% an eight-clock reset and then runs for more than two complete accumulator
% periods.  The exact same integer inputs drive the published native block
% model and the existing live ModelSim wrapper in
% four_phase_dcot_logic_equiv.slx.  No SLX or RTL artifact is edited.
%
% The cache is reusable only while all source evidence signatures match.

if nargin < 1
    forceRerun = false;
end
validateattributes(forceRerun, {'logical', 'numeric'}, ...
    {'scalar'}, mfilename, 'forceRerun');
forceRerun = logical(forceRerun);

paths = theory_logic_paths();
addpath(fullfile(paths.project, 'verification'));
addpath(fullfile(paths.project, 'model'));
addpath(paths.theory);

assert(isfile(paths.model), 'TheoryLogic:MissingJointModel', ...
    'Missing native/RTL joint model: %s', paths.model);
assert(isfile(paths.native_model), 'TheoryLogic:MissingNativeModel', ...
    'Missing native model: %s', paths.native_model);
assert(isfile(paths.wrapper), 'TheoryLogic:MissingWrapper', ...
    'Missing live-cosim RTL wrapper: %s', paths.wrapper);

schemaVersion = 4;
sourceSignature = theory_logic_source_signature(paths);
if ~forceRerun && isfile(paths.cache)
    cached = load(paths.cache, 'harness');
    if isfield(cached, 'harness') && ...
            cached.harness.schema_version == schemaVersion && ...
            isequaln(cached.harness.source_signature, sourceSignature) && ...
            cached.harness.pass
        harness = cached.harness;
        fprintf('CONSTANT_U_CACHE_REUSED=1\n');
        fprintf('CONSTANT_U_TOTAL_MISMATCH=%d\n', ...
            harness.equivalence.total_mismatches);
        fprintf('CONSTANT_U_PASS=%d\n', harness.pass);
        return;
    end
end

TsLogic = 1 / 240e6;
Tu = 5 * TsLogic;
AT = 2000000;
MTarget = (70:220)';
u = ceil(AT ./ MTarget);
e = ceil(u / 128);
r = 128 * e - u;
VFB = 4081 - e;
iLEach = 4 * r;
MFormula = ceil(AT ./ u);
encodingPass = MFormula == MTarget & ...
    u == 128 .* (4081 - VFB) - iLEach ./ 4;
assert(all(encodingPass), 'TheoryLogic:InputEncodingFailed', ...
    'The exact constant-u ADC encoding failed before simulation.');

caseCount = numel(MTarget);
resetTicks = 8;
tailTicks = 25;
% Four full accumulator cycles provide four set rises per phase and three
% independent adjacent-period measurements for every M.
runTicks = 20 .* MTarget + tailTicks;
segmentTicks = resetTicks + runTicks;
totalInputSamples = sum(segmentTicks);

rst = false(totalInputSamples, 1);
VFBTrace = zeros(totalInputSamples, 1, 'int16');
iLTrace = zeros(totalInputSamples, 1, 'int16');
sampleStart = zeros(caseCount, 1);
resetRelease = zeros(caseCount, 1);
sampleStop = zeros(caseCount, 1);
cursor = 0;
for caseIndex = 1:caseCount
    sampleStart(caseIndex) = cursor;
    resetRelease(caseIndex) = cursor + resetTicks;
    sampleStop(caseIndex) = cursor + segmentTicks(caseIndex) - 1;
    matlabRows = (cursor + 1):(cursor + segmentTicks(caseIndex));
    resetRows = matlabRows(1:resetTicks);
    rst(resetRows) = true;
    VFBTrace(matlabRows) = int16(VFB(caseIndex));
    iLTrace(matlabRows) = int16(iLEach(caseIndex));
    cursor = cursor + segmentTicks(caseIndex);
end
assert(cursor == totalInputSamples, 'TheoryLogic:TraceLengthError', ...
    'Composite trace construction did not fill the preallocated arrays.');

cases = table(MTarget, u, e, r, VFB, iLEach, MFormula, encodingPass, ...
    'VariableNames', {'M_target', 'u', 'e', 'r', 'V_FB', ...
    'iL_each', 'M_formula', 'encoding_pass'});
segments = table(MTarget, sampleStart, resetRelease, sampleStop, ...
    segmentTicks, runTicks, ...
    'VariableNames', {'M_target', 'sample_start', ...
    'reset_release_sample', 'sample_stop', 'segment_ticks', ...
    'run_ticks'});

sampleTime = (0:totalInputSamples-1)' * TsLogic;
inputDataset = theory_logic_input_dataset( ...
    sampleTime, rst, VFBTrace, iLTrace);

modelName = 'four_phase_dcot_logic_equiv';
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end

% This compiles the current published RTL and starts the existing
% shared-memory ModelSim server.  It does not generate or rewrite a model.
launch_modelsim_cosim_batch();
pause(6);
load_system(paths.model);
modelCleanup = onCleanup(@() close_system(modelName, 0));

cosimPath = [modelName '/RTL_HDL_Cosimulation'];
cosimPorts = get_param(cosimPath, 'PortHandles');
for portIndex = 1:12
    Simulink.sdi.markSignalForStreaming( ...
        cosimPorts.Outport(portIndex), 'on');
end

in = Simulink.SimulationInput(modelName);
in = in.setExternalInput(inputDataset);
in = in.setBlockParameter(cosimPath, ...
    'PortTimes', '[-ones(1,6),Ts_logic*ones(1,12)]');
in = in.setBlockParameter(cosimPath, ...
    'TimingScaleFactor', '0.99999984');
in = in.setModelParameter( ...
    'StopTime', num2str(totalInputSamples * TsLogic, '%.17g'), ...
    'FixedStep', num2str(TsLogic, '%.17g'), ...
    'SaveFormat', 'Dataset', ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'ReturnWorkspaceOutputs', 'on');

runStart = tic;
out = sim(in);
elapsedSeconds = toc(runStart);

signalNames = {'Q1', 'Q2', 'Q3', 'Q4', 'state_mon', ...
    'iave_mon', 'accumulator_mon', 'vtr_bus_mon', 'set_bus_mon', ...
    'ton_reset_bus_mon', 'ocp_bus_mon', 'pwm_reset_bus_mon'};
rtlNames = {'rtl_Q1', 'rtl_Q2', 'rtl_Q3', 'rtl_Q4', ...
    'rtl_state_mon', 'rtl_iave_mon', 'rtl_accumulator_mon', ...
    'rtl_vtr_bus_mon', 'rtl_set_bus_mon', ...
    'rtl_ton_reset_bus_mon', 'rtl_ocp_bus_mon', ...
    'rtl_pwm_reset_bus_mon'};

[native, rtl, outputTime, timeAlignment] = ...
    theory_logic_extract_outputs(out, signalNames, rtlNames);
expectedOutputSamples = totalInputSamples + 1;
assert(size(native, 1) == expectedOutputSamples, ...
    'TheoryLogic:UnexpectedOutputLength', ...
    'Got %d output samples; expected %d.', ...
    size(native, 1), expectedOutputSamples);

[signalComparisons, firstDifference] = ...
    theory_logic_compare_outputs(native, rtl, signalNames, segments);
totalMismatches = sum([signalComparisons.mismatch_count]);
unknownCount = sum([signalComparisons.unknown_count]);
fractionalCount = sum([signalComparisons.fractional_count]);
forbiddenCount = theory_logic_forbidden_count( ...
    [modelName '/DCOT_Logic_Native']);

harness = struct();
harness.schema_version = schemaVersion;
harness.test = 'constant-u native/live-RTL composite harness';
harness.repository_version = strtrim(fileread(paths.version));
harness.git_head = theory_logic_git_head(paths.project);
harness.source_signature = sourceSignature;
harness.constants = struct( ...
    'Ts_logic_s', TsLogic, ...
    'Tu_s', Tu, ...
    'AT', AT, ...
    'reset_ticks_per_case', resetTicks, ...
    'tail_ticks_per_case', tailTicks, ...
    'M_min', MTarget(1), ...
    'M_max', MTarget(end));
harness.cases = cases;
harness.segments = segments;
harness.signal_names = signalNames;
harness.sample = uint32((0:expectedOutputSamples-1)');
harness.output_time_s = outputTime;
harness.native = int32(native);
harness.rtl = int32(rtl);
harness.time_alignment = timeAlignment;
harness.equivalence = struct( ...
    'signals', signalComparisons, ...
    'total_mismatches', totalMismatches, ...
    'unknown_count', unknownCount, ...
    'fractional_integer_count', fractionalCount, ...
    'first_difference', firstDifference, ...
    'forbidden_function_block_count', forbiddenCount, ...
    'interpolation_used', false, ...
    'resampling_used', false);
harness.simulation = struct( ...
    'input_sample_count', totalInputSamples, ...
    'output_sample_count', expectedOutputSamples, ...
    'case_count', caseCount, ...
    'elapsed_seconds', elapsedSeconds, ...
    'model', paths.model, ...
    'live_rtl_wrapper', paths.wrapper, ...
    'timing_scale_factor', 0.99999984, ...
    'hdl_clock_period_fs', 4166666);
harness.pass = all(encodingPass) && totalMismatches == 0 && ...
    unknownCount == 0 && fractionalCount == 0 && ...
    forbiddenCount == 0 && timeAlignment.pass;

% Save evidence before raising an error so a failing live-cosim run is
% never discarded.
save(paths.cache, 'harness', '-v7.3');

fprintf('CONSTANT_U_CASES=%d\n', caseCount);
fprintf('CONSTANT_U_OUTPUT_SAMPLES=%d\n', expectedOutputSamples);
fprintf('CONSTANT_U_TOTAL_MISMATCH=%d\n', totalMismatches);
fprintf('CONSTANT_U_UNKNOWN_COUNT=%d\n', unknownCount);
fprintf('CONSTANT_U_FORBIDDEN_BLOCKS=%d\n', forbiddenCount);
fprintf('CONSTANT_U_ELAPSED_S=%.3f\n', elapsedSeconds);
fprintf('CONSTANT_U_PASS=%d\n', harness.pass);

clear modelCleanup;
assert(harness.pass, 'TheoryLogic:ConstantUHarnessFailed', ...
    ['Constant-u native/live-RTL harness failed; first sample=%d, ' ...
    'signal=%s. Evidence retained in %s'], ...
    firstDifference.sample, firstDifference.signal, paths.cache);
end

function dataset = theory_logic_input_dataset(sampleTime, rst, VFB, iL)
names = {'rst', 'V_FB', 'iL1', 'iL2', 'iL3', 'iL4'};
values = {rst, VFB, iL, iL, iL, iL};
dataset = Simulink.SimulationData.Dataset;
for index = 1:numel(names)
    signal = Simulink.SimulationData.Signal;
    signal.Name = names{index};
    if index == 1
        data = boolean(values{index});
    else
        data = fi(values{index}, true, 14, 0);
    end
    signal.Values = timeseries(data, sampleTime);
    dataset = dataset.addElement(signal);
end
end

function [native, rtl, outputTime, alignment] = ...
        theory_logic_extract_outputs(out, signalNames, rtlNames)
signalCount = numel(signalNames);
firstNativeElement = out.yout.getElement(1);
firstSampleCount = numel(firstNativeElement.Values.Data);
native = zeros(firstSampleCount, signalCount);
rtl = zeros(firstSampleCount, signalCount);
outputTime = [];
maxTimeError = 0;
for index = 1:signalCount
    nativeElement = out.yout.getElement(index);
    rtlElement = out.logsout.getElement(rtlNames{index});
    nativeData = squeeze(double(nativeElement.Values.Data));
    rtlData = squeeze(double(rtlElement.Values.Data));
    nativeData = nativeData(:);
    rtlData = rtlData(:);
    nativeTime = double(nativeElement.Values.Time(:));
    rtlTime = double(rtlElement.Values.Time(:));
    assert(numel(nativeData) == numel(rtlData), ...
        'TheoryLogic:OutputLengthMismatch', ...
        '%s native/RTL lengths differ (%d versus %d).', ...
        signalNames{index}, numel(nativeData), numel(rtlData));
    assert(numel(nativeTime) == numel(rtlTime), ...
        'TheoryLogic:TimeLengthMismatch', ...
        '%s native/RTL time lengths differ.', signalNames{index});
    timeError = max(abs(nativeTime - rtlTime));
    tolerance = 64 * eps(max(1, max(abs(nativeTime))));
    assert(timeError <= tolerance, 'TheoryLogic:TimeAxisMismatch', ...
        '%s time axes differ by %.17g s.', ...
        signalNames{index}, timeError);
    maxTimeError = max(maxTimeError, timeError);
    if index == 1
        outputTime = nativeTime;
    else
        assert(isequal(nativeTime, outputTime), ...
            'TheoryLogic:NativeTimeAxisChanged', ...
            'Native output %s is not on the common sample axis.', ...
            signalNames{index});
    end
    native(:, index) = nativeData;
    rtl(:, index) = rtlData;
end
alignment = struct( ...
    'index_aligned', true, ...
    'max_native_rtl_time_error_s', maxTimeError, ...
    'sample_count_equal', size(native, 1) == size(rtl, 1), ...
    'pass', size(native, 1) == size(rtl, 1) && maxTimeError == 0);
end

function [comparisons, first] = theory_logic_compare_outputs( ...
        native, rtl, signalNames, segments)
empty = struct( ...
    'name', '', ...
    'mismatch_count', 0, ...
    'unknown_count', 0, ...
    'fractional_count', 0, ...
    'first_mismatch_sample', -1, ...
    'first_native_value', NaN, ...
    'first_rtl_value', NaN);
comparisons = repmat(empty, 1, numel(signalNames));
first = struct('sample', -1, 'M_target', -1, 'signal', '', ...
    'native_value', NaN, 'rtl_value', NaN);
for index = 1:numel(signalNames)
    unknown = ~isfinite(native(:, index)) | ~isfinite(rtl(:, index));
    mismatch = native(:, index) ~= rtl(:, index);
    fractional = native(:, index) ~= fix(native(:, index)) | ...
        rtl(:, index) ~= fix(rtl(:, index));
    row = find(mismatch | unknown, 1, 'first');
    comparisons(index) = empty;
    comparisons(index).name = signalNames{index};
    comparisons(index).mismatch_count = nnz(mismatch);
    comparisons(index).unknown_count = nnz(unknown);
    comparisons(index).fractional_count = nnz(fractional);
    if ~isempty(row)
        sample = row - 1;
        comparisons(index).first_mismatch_sample = sample;
        comparisons(index).first_native_value = native(row, index);
        comparisons(index).first_rtl_value = rtl(row, index);
        if first.sample < 0 || sample < first.sample
            first.sample = sample;
            first.M_target = theory_logic_case_at_sample( ...
                sample, segments);
            first.signal = signalNames{index};
            first.native_value = native(row, index);
            first.rtl_value = rtl(row, index);
        end
    end
end
end

function M = theory_logic_case_at_sample(sample, segments)
row = find(sample >= segments.sample_start & ...
    sample <= segments.sample_stop, 1, 'first');
if isempty(row)
    M = -1;
else
    M = segments.M_target(row);
end
end

function count = theory_logic_forbidden_count(scope)
blocks = find_system(scope, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
count = 0;
for index = 1:numel(blocks)
    blockType = string(get_param(blocks{index}, 'BlockType'));
    maskType = string(get_param(blocks{index}, 'MaskType'));
    referenceBlock = string(get_param(blocks{index}, 'ReferenceBlock'));
    fingerprint = lower(blockType + " " + maskType + " " + referenceBlock);
    forbidden = any(blockType == [ ...
        "Fcn", "MATLABFcn", "MATLABFunction", "S-Function"]) || ...
        contains(fingerprint, "matlab function") || ...
        contains(fingerprint, "interpreted matlab");
    count = count + double(forbidden);
end
end

function signature = theory_logic_source_signature(paths)
relativeFiles = {
    fullfile('verification', 'theory', 'run_constant_u_harness.m')
    fullfile('model', 'four_phase_dcot_logic_equiv.slx')
    fullfile('model', 'four_phase_dcot_logic_native.slx')
    fullfile('rtl', 'dcot_state_5cycle.v')
    fullfile('rtl', 'dcot_average_current_4phase.v')
    fullfile('rtl', 'dcot_control_4phase.v')
    fullfile('rtl', 'dcot_pulse_gen.v')
    fullfile('rtl', 'dcot_ton_gen.v')
    fullfile('rtl', 'dcot_pwm_latch.v')
    fullfile('rtl', 'dcot_4phase_top.v')
    fullfile('rtl', 'dcot_4phase_cosim_wrapper.v')
    };
entry = struct('relative_path', '', 'bytes', 0, 'datenum', 0);
signature = repmat(entry, numel(relativeFiles), 1);
for index = 1:numel(relativeFiles)
    absolutePath = fullfile(paths.project, relativeFiles{index});
    info = dir(absolutePath);
    assert(~isempty(info), 'TheoryLogic:MissingSource', ...
        'Missing source evidence: %s', absolutePath);
    signature(index).relative_path = ...
        strrep(relativeFiles{index}, '\', '/');
    signature(index).bytes = info.bytes;
    signature(index).datenum = info.datenum;
end
end

function head = theory_logic_git_head(projectRoot)
oldFolder = pwd;
folderCleanup = onCleanup(@() cd(oldFolder));
cd(projectRoot);
[status, output] = system('git rev-parse HEAD');
assert(status == 0, 'TheoryLogic:GitHeadFailed', ...
    'Cannot determine repository HEAD.');
head = strtrim(output);
clear folderCleanup;
end
