function manifest = capture_representative_waveforms_i6b2(options)
%CAPTURE_REPRESENTATIVE_WAVEFORMS_I6B2 Capture a small set of real xsim traces.
% This script does not alter the frozen model or the i6A/i6B-1 evidence.

arguments
    options.Force (1, 1) logical = false
end

verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
resultsDir = fullfile(repoRoot, 'results', 'ton_results_report_i6b2');
if ~isfolder(resultsDir), mkdir(resultsDir); end
outputMat = fullfile(resultsDir, 'representative_waveforms.mat');
outputCsv = fullfile(resultsDir, 'representative_waveform_manifest.csv');
summaryJson = fullfile(resultsDir, 'representative_waveform_capture.json');
existingTraces = repmat(emptyTrace(), 0, 1);
existingPlan = table();
if isfile(outputMat) && isfile(outputCsv) && ~options.Force
    loaded = load(outputMat, 'traces', 'plan');
    existingTraces = loaded.traces;
    existingPlan = loaded.plan;
    assert(numel(existingTraces) == height(existingPlan), ...
        'i6b2:WaveformCacheCountMismatch', ...
        'Cached waveform trace count does not match the manifest.');
end

addpath(fullfile(repoRoot, 'verification', 'ton_post_trigger_i6b1'));
addpath(fullfile(repoRoot, 'verification', ...
    'ton_code_only_vivado_cosim_i6a'));
config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
assert(isfile(paths.simulation_model_path), ...
    'i6b2:FrozenRuntimeModelMissing', ...
    'The verified i6B-1 Vivado runtime model is missing.');

states = readtable(paths.state_catalog, TextType='string', ...
    VariableNamingRule='preserve');
states.state_id = string(states.state_id);
pair16 = readtable(fullfile(paths.results_dir, ...
    'post_trigger_decision_pairs.csv'), TextType='string', ...
    VariableNamingRule='preserve');
pair0 = readtable(paths.i6a_decision_pairs, TextType='string', ...
    VariableNamingRule='preserve');
pair16.state_id = string(pair16.state_id);
pair16.split = string(pair16.split);
pair16.safe_mask = logical(pair16.safe_mask);
pair0.state_id = string(pair0.state_id);
pair0.safe_mask = logical(pair0.safe_mask);

plan = buildCapturePlan(pair0, pair16);
writetable(plan, outputCsv);
traces = repmat(emptyTrace(), height(plan), 1);
pending = true(height(plan), 1);
if ~isempty(existingPlan)
    for index = 1:height(plan)
        match = existingPlan.scenario == plan.scenario(index) & ...
            existingPlan.state_id == plan.state_id(index) & ...
            existingPlan.window_ticks == plan.window_ticks(index) & ...
            existingPlan.candidate_NQ == plan.candidate_NQ(index);
        if any(match)
            traces(index) = compactTrace(existingTraces(find(match, 1)));
            pending(index) = false;
        end
    end
end
if ~any(pending)
    save(outputMat, 'traces', 'plan', 'config', '-v7.3');
    writeCaptureSummary(summaryJson, outputMat, outputCsv, traces, ...
        paths, config);
    manifest = plan;
    fprintf('I6B2_WAVEFORM_CAPTURE_REUSED=%d\n', height(plan));
    return
end

i6a_prepare_vivado_environment(config.vivado_bin);
hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
    'ToolPath', fullfile(config.vivado_bin, 'vivado.bat'));
addpath(paths.runtime_model_dir);
closeUnsaved(paths.model_name);
open_system(paths.simulation_model_path);
cleanupModel = onCleanup(@() closeUnsaved(paths.model_name)); %#ok<NASGU>
[handles, oldLogging] = instrumentSignals(paths.model_name);
cleanupLogging = onCleanup(@() restoreLogging(handles, oldLogging)); %#ok<NASGU>
cacheRoot = 'E:\DigitalCOTCache\i6b2\simulink_cache';
Simulink.fileGenControl('set', ...
    CacheFolder=fullfile(cacheRoot, 'cache'), ...
    CodeGenFolder=fullfile(cacheRoot, 'codegen'), createDir=true);

for index = find(pending).'
    state = states(states.state_id == plan.state_id(index), :);
    assert(height(state) == 1, 'i6b2:WaveformStateMissing', ...
        'Representative state %s is not unique.', plan.state_id(index));
    input = makePairInput(paths.model_name, state, ...
        plan.window_ticks(index), plan.candidate_NQ(index), config);
    timer = tic;
    output = sim(input);
    elapsedS = toc(timer);
traces(index) = extractTrace(output.logsout, state, ...
        plan(index, :), config, elapsedS);
    pending(index) = false;
    fprintf('I6B2_WAVEFORM_CAPTURED=%d/%d %s\n', ...
        nnz(~pending), ...
        height(plan), plan.scenario(index));
    clear output input;
end
save(outputMat, 'traces', 'plan', 'config', '-v7.3');
writeCaptureSummary(summaryJson, outputMat, outputCsv, traces, ...
    paths, config);
manifest = plan;
fprintf('I6B2_WAVEFORM_CAPTURE=PASS\n');
end

function plan = buildCapturePlan(pair0, pair16)
testRows = pair16(pair16.split == "TEST_HELD_OUT", :);
states = unique(testRows.state_id);
bestGain = -Inf;
representative = "";
best16 = NaN;
for state = states.'
    rows = testRows(testRows.state_id == state, :);
    safe = rows(logical(rows.safe_mask) & isfinite(rows.objective_score), :);
    fixed = rows(rows.candidate_NQ == 46, :);
    if isempty(safe) || isempty(fixed) || ~isfinite(fixed.objective_score(1))
        continue
    end
    [bestObjective, location] = min(safe.objective_score);
    gain = fixed.objective_score(1) - bestObjective;
    if gain > bestGain
        bestGain = gain;
        representative = state;
        best16 = safe.candidate_NQ(location);
    end
end
assert(strlength(representative) > 0, ...
    'i6b2:WaveformRepresentativeMissing', ...
    'No held-out representative state was found.');
rows0 = pair0(pair0.state_id == representative & ...
    logical(pair0.safe_mask) & isfinite(pair0.objective_score), :);
[~, location0] = min(rows0.objective_score);
best0 = rows0.candidate_NQ(location0);

scenario = ["FIXED46_W16"; "BEST_W16"; "BEST_W0"];
stateId = repmat(representative, 3, 1);
window = [16; 16; 0];
code = [46; best16; best0];
formalObjective = [objectiveFor(pair16, representative, 16, 46); ...
    objectiveFor(pair16, representative, 16, best16); ...
    objectiveFor(pair0, representative, 0, best0)];
source = ["i6B-1 delayed matrix"; "i6B-1 delayed matrix"; ...
    "i6A d=0 matrix"];

focusStates = ["STATE_T080_020_R010_L080_S0_B2"; ...
    "STATE_T080_020_R050_L080_S0_B2"; ...
    "STATE_T080_020_R100_L080_S0_B2"];
for index = 1:numel(focusStates)
    rows = pair0(pair0.state_id == focusStates(index) & ...
        logical(pair0.safe_mask) & isfinite(pair0.objective_score), :);
    assert(~isempty(rows), 'i6b2:WaveformFocusStateMissing', ...
        'Missing frozen d=0 rows for %s.', focusStates(index));
    [value, location] = min(rows.objective_score);
    scenario(end + 1, 1) = "T080_ORACLE_" + ...
        extractBetween(focusStates(index), "_R", "_L"); %#ok<AGROW>
    stateId(end + 1, 1) = focusStates(index); %#ok<AGROW>
    window(end + 1, 1) = 0; %#ok<AGROW>
    code(end + 1, 1) = rows.candidate_NQ(location); %#ok<AGROW>
    formalObjective(end + 1, 1) = value; %#ok<AGROW>
    source(end + 1, 1) = "i6A d=0 matrix"; %#ok<AGROW>
    scenario(end + 1, 1) = "T080_FIXED46_" + ...
        extractBetween(focusStates(index), "_R", "_L"); %#ok<AGROW>
    stateId(end + 1, 1) = focusStates(index); %#ok<AGROW>
    window(end + 1, 1) = 0; %#ok<AGROW>
    code(end + 1, 1) = 46; %#ok<AGROW>
    formalObjective(end + 1, 1) = ...
        objectiveFor(pair0, focusStates(index), 0, 46); %#ok<AGROW>
    source(end + 1, 1) = "i6A d=0 fixed46 baseline"; %#ok<AGROW>
end
plan = table(scenario, stateId, window, code, formalObjective, source, ...
    VariableNames={'scenario', 'state_id', 'window_ticks', ...
    'candidate_NQ', 'formal_objective_score', 'formal_source'});
end

function value = objectiveFor(rows, state, window, code)
match = rows(rows.state_id == state & rows.candidate_NQ == code, :);
if ismember('window_ticks', rows.Properties.VariableNames)
    match = match(match.window_ticks == window, :);
end
assert(height(match) == 1, 'i6b2:WaveformObjectiveLookup', ...
    'Formal objective lookup was not unique.');
value = match.objective_score;
end

function input = makePairInput(modelName, state, window, code, config)
eventTime = state.event_start_absolute_s;
decisionTime = eventTime + window * config.logic_sample_s;
stopTime = state.simulation_stop_time_s;
time = unique([0; eventTime; decisionTime; stopTime], 'stable');
commandData = repmat(uint8(config.baseline_nq), numel(time), 1);
commandData(time >= decisionTime) = uint8(code);
enable = timeseries(logical(true(size(time))), time);
enable.Name = 'ton_override_enable';
enable.DataInfo.Interpolation = 'zoh';
command = timeseries(commandData, time);
command.Name = 'ton_nq_cmd';
command.DataInfo.Interpolation = 'zoh';
dataset = Simulink.SimulationData.Dataset;
dataset = dataset.addElement(enable, 'ton_override_enable');
dataset = dataset.addElement(command, 'ton_nq_cmd');
input = Simulink.SimulationInput(modelName);
variables = i6a_load_profile_variables(state.initial_load_A, ...
    state.final_load_A, eventTime, state.slew_A_per_us * 1e6, ...
    stopTime, config);
names = fieldnames(variables);
for index = 1:numel(names)
    input = input.setVariable(names{index}, variables.(names{index}), ...
        Workspace=modelName);
end
input = input.setExternalInput(dataset);
rootInports = find_system(modelName, SearchDepth=1, BlockType='Inport');
inportNames = string(get_param(rootInports, 'Name'));
for target = ["ton_override_enable", "ton_nq_cmd"]
    match = rootInports(inportNames == target);
    assert(isscalar(match), 'i6b2:WaveformInportMissing', ...
        'Missing root Inport %s.', target);
    input = input.setBlockParameter(match{1}, Interpolate='off');
end
input = input.setModelParameter(StartTime='0', ...
    StopTime=sprintf('%.17g', stopTime), ...
    MaxStep=sprintf('%.17g', config.maximum_solver_step_s), ...
    SignalLogging='on', SignalLoggingName='logsout', ...
    SaveTime='off', SaveOutput='off', SaveState='off', ...
    SaveFinalState='off', SaveOperatingPoint='off', ...
    SaveCompleteFinalSimState='off', ReturnWorkspaceOutputs='on');
end

function trace = extractTrace(logs, state, planRow, config, elapsedS)
trace = emptyTrace();
trace.scenario = char(planRow.scenario);
trace.state_id = char(planRow.state_id);
trace.window_ticks = planRow.window_ticks;
trace.candidate_NQ = planRow.candidate_NQ;
trace.formal_objective_score = planRow.formal_objective_score;
trace.formal_source = char(planRow.formal_source);
trace.event_time_s = state.event_start_absolute_s;
trace.decision_time_s = trace.event_time_s + ...
    trace.window_ticks * config.logic_sample_s;
trace.stop_time_s = state.simulation_stop_time_s;
trace.initial_load_A = state.initial_load_A;
trace.final_load_A = state.final_load_A;
trace.slew_A_per_us = state.slew_A_per_us;
trace.direction = char(state.direction);
trace.elapsed_s = elapsedS;
[trace.vout_time_s, trace.vout_V] = ...
    cleanScalar(logs.get('i6a_vout').Values);
[trace.load_time_s, trace.load_A] = ...
    cleanScalar(logs.get('i6a_physical_load').Values);
trace.il_time_s = cell(1, 4);
trace.il_A = cell(1, 4);
trace.q_time_s = cell(1, 4);
trace.q = cell(1, 4);
trace.ton_latched_time_s = cell(1, 4);
trace.ton_latched_nq = cell(1, 4);
trace.actual_latch_time_s = NaN(1, 4);
trace.decision_to_latch_ticks = NaN(1, 4);
for phase = 1:4
    [trace.il_time_s{phase}, trace.il_A{phase}] = ...
        cleanScalar(logs.get(sprintf('i6a_il%d', phase)).Values);
    [trace.q_time_s{phase}, trace.q{phase}] = ...
        cleanScalar(logs.get(sprintf('dcot_q%d', phase)).Values);
    [trace.ton_latched_time_s{phase}, trace.ton_latched_nq{phase}] = ...
        cleanScalar(logs.get(sprintf( ...
        'dcot_ton_latched%d_mon', phase)).Values);
    active = interp1(trace.ton_latched_time_s{phase}, ...
        trace.ton_latched_nq{phase}, trace.decision_time_s, ...
        'previous', 'extrap');
    if active == trace.candidate_NQ
        trace.actual_latch_time_s(phase) = trace.decision_time_s;
        trace.decision_to_latch_ticks(phase) = 0;
    else
        location = find(trace.ton_latched_time_s{phase} >= ...
            trace.decision_time_s & ...
            trace.ton_latched_nq{phase} == trace.candidate_NQ, ...
            1, 'first');
        if ~isempty(location)
            trace.actual_latch_time_s(phase) = ...
                trace.ton_latched_time_s{phase}(location);
            trace.decision_to_latch_ticks(phase) = round(( ...
                trace.actual_latch_time_s(phase) - ...
                trace.decision_time_s) / config.logic_sample_s);
        end
    end
end
trace.command_time_s = [0; trace.event_time_s; ...
    trace.decision_time_s; trace.stop_time_s];
trace.command_nq = [config.baseline_nq; config.baseline_nq; ...
    trace.candidate_NQ; trace.candidate_NQ];
trace.generated_utc = utcNow();
trace = compactTrace(trace);
end

function trace = compactTrace(trace)
windowStart = trace.event_time_s - 2e-6;
windowStop = trace.event_time_s + 32e-6;
[trace.vout_time_s, trace.vout_V] = cropSeries( ...
    trace.vout_time_s, trace.vout_V, windowStart, windowStop);
[trace.load_time_s, trace.load_A] = cropSeries( ...
    trace.load_time_s, trace.load_A, windowStart, windowStop);
for phase = 1:4
    [trace.il_time_s{phase}, trace.il_A{phase}] = cropSeries( ...
        trace.il_time_s{phase}, trace.il_A{phase}, windowStart, windowStop);
    [trace.q_time_s{phase}, trace.q{phase}] = cropSeries( ...
        trace.q_time_s{phase}, trace.q{phase}, windowStart, windowStop);
    [trace.ton_latched_time_s{phase}, trace.ton_latched_nq{phase}] = ...
        cropSeries(trace.ton_latched_time_s{phase}, ...
        trace.ton_latched_nq{phase}, windowStart, windowStop);
end
[trace.command_time_s, trace.command_nq] = cropSeries( ...
    trace.command_time_s, trace.command_nq, windowStart, windowStop);
end

function [time, value] = cropSeries(time, value, windowStart, windowStop)
time = time(:); value = value(:);
inside = find(time >= windowStart & time <= windowStop);
before = find(time < windowStart, 1, 'last');
after = find(time > windowStop, 1, 'first');
indices = unique([before; inside; after]);
assert(~isempty(indices), 'i6b2:WaveformCropEmpty', ...
    'The representative waveform does not cover the requested event window.');
time = time(indices); value = value(indices);
end

function writeCaptureSummary(summaryJson, outputMat, outputCsv, traces, ...
        paths, config)
summary = struct();
summary.schema_version = 'i6b2.representative_waveforms.v1';
summary.execution_status = 'PASS';
summary.real_vivado_cosim = true;
summary.trace_count = numel(traces);
summary.crop_window_relative_us = [-2, 32];
summary.model_sha256 = i6b1_sha256_file(paths.model_path);
summary.runtime_model_sha256 = i6b1_sha256_file(paths.simulation_model_path);
summary.logic_clock_hz = config.logic_clock_hz;
summary.power_sample_s = config.power_sample_s;
summary.trigger_mode = config.trigger_mode;
summary.deployable_trigger_proven = false;
summary.output_mat_sha256 = i6b1_sha256_file(outputMat);
summary.output_csv_sha256 = i6b1_sha256_file(outputCsv);
summary.first_execution_failure = 'NONE';
summary.generated_utc = utcNow();
summary.pass = true;
writeJson(summaryJson, summary);
end

function [handles, oldLogging] = instrumentSignals(modelName)
specs = cell(0, 3);
specs(end + 1, :) = {'33', 1, 'i6a_vout'};
for phase = 1:4
    specs(end + 1, :) = {sprintf('%d', 373 + phase), 1, ...
        sprintf('i6a_il%d', phase)}; %#ok<AGROW>
end
gateSids = {'78', '99', '120', '141'};
for phase = 1:4
    specs(end + 1, :) = {gateSids{phase}, 1, ...
        sprintf('i6a_qh%d', phase)}; %#ok<AGROW>
    specs(end + 1, :) = {gateSids{phase}, 2, ...
        sprintf('i6a_ql%d', phase)}; %#ok<AGROW>
    specs(end + 1, :) = {gateSids{phase}, 3, ...
        sprintf('i6a_shoot%d', phase)}; %#ok<AGROW>
end
specs(end + 1, :) = {'513', 1, 'i6a_physical_load'};
handles = zeros(size(specs, 1), 1);
oldLogging = cell(size(specs, 1), 3);
for index = 1:size(specs, 1)
    blockPath = Simulink.ID.getFullName([modelName ':' specs{index, 1}]);
    ports = get_param(blockPath, 'PortHandles');
    handles(index) = ports.Outport(specs{index, 2});
    oldLogging(index, :) = {get_param(handles(index), 'DataLogging'), ...
        get_param(handles(index), 'DataLoggingNameMode'), ...
        get_param(handles(index), 'DataLoggingName')};
    set_param(handles(index), DataLogging='on', ...
        DataLoggingNameMode='Custom', DataLoggingName=specs{index, 3});
end
end

function restoreLogging(handles, oldLogging)
for index = 1:numel(handles)
    if ishandle(handles(index))
        set_param(handles(index), DataLogging=oldLogging{index, 1}, ...
            DataLoggingNameMode=oldLogging{index, 2}, ...
            DataLoggingName=oldLogging{index, 3});
    end
end
end

function [time, value] = cleanScalar(series)
time = double(series.Time(:));
value = double(series.Data);
value = reshape(value, numel(time), []);
assert(size(value, 2) == 1, 'i6b2:WaveformSignalNotScalar', ...
    'Expected a scalar logged signal.');
[time, indices] = unique(time, 'last');
value = value(indices, 1);
end

function trace = emptyTrace()
trace = struct('scenario', '', 'state_id', '', 'window_ticks', NaN, ...
    'candidate_NQ', NaN, 'formal_objective_score', NaN, ...
    'formal_source', '', 'event_time_s', NaN, ...
    'decision_time_s', NaN, 'stop_time_s', NaN, ...
    'initial_load_A', NaN, 'final_load_A', NaN, ...
    'slew_A_per_us', NaN, 'direction', '', 'elapsed_s', NaN, ...
    'vout_time_s', [], 'vout_V', [], 'load_time_s', [], ...
    'load_A', [], 'il_time_s', {cell(1, 4)}, 'il_A', {cell(1, 4)}, ...
    'q_time_s', {cell(1, 4)}, 'q', {cell(1, 4)}, ...
    'ton_latched_time_s', {cell(1, 4)}, ...
    'ton_latched_nq', {cell(1, 4)}, ...
    'actual_latch_time_s', NaN(1, 4), ...
    'decision_to_latch_ticks', NaN(1, 4), ...
    'command_time_s', [], 'command_nq', [], 'generated_utc', '');
end

function writeJson(path, value)
text = jsonencode(value, PrettyPrint=true);
fid = fopen(path, 'w', 'n', 'UTF-8');
assert(fid >= 0, 'i6b2:JsonOpen', 'Cannot open %s.', path);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid, '%s\n', text);
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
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
