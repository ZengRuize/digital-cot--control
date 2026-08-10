function report = build_post_trigger_observation_scan_i6b1(options)
%BUILD_POST_TRIGGER_OBSERVATION_SCAN_I6B1 Run one baseline trace per state.

arguments
    options.Smoke (1, 1) logical = false
    options.Force (1, 1) logical = false
    options.AggregateOnly (1, 1) logical = false
options.SmokeStateId (1, 1) string = ""
end

assert(~(options.Force && options.AggregateOnly), ...
    'i6b1:ObservationForceAggregateConflict', ...
    'Force and AggregateOnly cannot both be true.');

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
audit = audit_i6a_i6b0_protected_inputs_i6b1();
assert(strcmp(audit.execution_status, 'PASS'), ...
    'i6b1:ObservationProtectedGateFail', ...
    'Protected input audit must pass before observation scanning.');
runtime = prepare_i6b1_vivado_runtime();
assert(strcmp(runtime.execution_status, 'PASS'), ...
    'i6b1:ObservationVivadoRuntimeGateFail', ...
    'Verified Vivado runtime cache must pass before scanning.');
states = loadStateCatalog(paths, config);
if options.Smoke
    stateId = options.SmokeStateId;
    if strlength(stateId) == 0, stateId = string(config.smoke_state_id); end
    states = states(states.state_id == stateId, :);
    assert(height(states) == 1, 'i6b1:ObservationSmokeStateMissing', ...
        'Smoke state must select exactly one formal state.');
    suffix = '_smoke';
else
    assert(height(states) == config.expected_state_count, ...
        'i6b1:ObservationFormalStateCount', ...
        'Formal observation scan requires all 196 states.');
    suffix = '';
end

scriptHash = i6b1_sha256_file([mfilename('fullpath') '.m']);
configHash = i6b1_sha256_file(fullfile(paths.verification_dir, ...
    'ton_post_trigger_i6b1_config.m'));
modelHash = i6b1_sha256_file(paths.model_path);
runPayload = struct();
runPayload.schema_version = 'i6b1.observation_scan_run_key.v1';
runPayload.simulation_kernel = ...
    'real_vivado_baseline_mixed_causal_sampling.v3';
runPayload.simulation_stop_policy = 'I6A_FROZEN_EVALUATION_HORIZON';
runPayload.d0_phase_current_sampling = 'LINEAR_EXACT_EVENT_SAMPLE';
runPayload.positive_window_phase_current_sampling = 'PREVIOUS_ZOH';
runPayload.model_sha256 = modelHash;
runPayload.script_sha256 = scriptHash;
runPayload.config_sha256 = configHash;
runPayload.state_ids = cellstr(states.state_id);
runPayload.windows_ticks = config.observation_windows_ticks;
runPayload.baseline_nq = config.baseline_nq;
runPayload.smoke = options.Smoke;
runKey = sha256Text(jsonencode(runPayload));
bankRoot = fullfile(paths.case_bank_dir, ...
    ['observation_' runKey(1:16)]);
caseDir = fullfile(bankRoot, 'cases');
if ~isfolder(caseDir), mkdir(caseDir); end
progressPath = fullfile(bankRoot, 'progress.json');
featurePath = fullfile(paths.results_dir, ...
    ['post_trigger_observation_features' suffix '.csv']);
matPath = fullfile(paths.results_dir, ...
    ['post_trigger_observation_features' suffix '.mat']);
summaryPath = fullfile(paths.results_dir, ...
    ['post_trigger_observation_scan' suffix '.json']);
logPath = fullfile(paths.results_dir, ...
    ['xsim_post_trigger_observation_scan' suffix '.log']);

plan = buildPlan(states, modelHash, runKey, caseDir, config);
if options.Force
    plan.pending(:) = true;
end
initialPending = plan.pending;
pendingReport = struct('schema_version', ...
    'i6b1.observation_scan_progress.v1', ...
    'execution_status', 'IMPLEMENTATION_FAIL', ...
    'first_execution_failure', 'OBSERVATION_SCAN_NOT_COMPLETE', ...
    'run_key', runKey, 'state_count', height(states), ...
    'completed_trajectory_count', nnz(~plan.pending), ...
    'pass', false, 'updated_utc', utcNow());
i6b1_write_json(progressPath, pendingReport);

diary off;
diary(logPath);
cleanupDiary = onCleanup(@() diary('off'));
fprintf('I6B1_OBSERVATION_RUN_KEY=%s\n', runKey);
fprintf('I6B1_OBSERVATION_STATE_COUNT=%d\n', height(states));
modelBefore = fileIdentity(paths.simulation_model_path);
try
    if ~options.AggregateOnly && any(plan.pending)
        addpath(paths.runtime_model_dir);
        addpath(paths.i6a_verification_dir);
        i6a_prepare_vivado_environment(config.vivado_bin);
        hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
            'ToolPath', fullfile(config.vivado_bin, 'vivado.bat'));
        closeUnsaved(paths.model_name);
        open_system(paths.simulation_model_path);
        cleanupModel = onCleanup(@() closeUnsaved(paths.model_name));
        [handles, oldLogging] = instrumentSignals(paths.model_name);
        cleanupLogging = onCleanup(@() restoreLogging( ...
            handles, oldLogging));
        configureFileGeneration(paths, runKey);
        pending = find(plan.pending);
        for order = 1:numel(pending)
            location = pending(order);
            state = states(states.state_id == plan.state_id(location), :);
            input = makeObservationInput(paths.model_name, state, config);
            timer = tic;
            out = sim(input);
            elapsedS = toc(timer);
            features = analyzeObservation(out.logsout, state, config);
            record = struct();
            record.schema_version = 'i6b1.observation_case.v1';
            record.state_id = char(state.state_id);
            record.request_hash = char(plan.request_hash(location));
            record.model_sha256 = modelHash;
            record.run_key = runKey;
            record.baseline_nq = config.baseline_nq;
            record.event_time_s = state.event_start_absolute_s;
            record.feature_stop_time_s = state.event_start_absolute_s + ...
                max(config.observation_windows_ticks) * ...
                config.logic_sample_s;
            record.stop_time_s = state.simulation_stop_time_s;
            record.signal_schema = cellstr(requiredSignalNames());
            record.features = features;
            if options.Smoke
                record.event_time_alignment = eventTimeAlignment( ...
                    out.logsout, state.event_start_absolute_s);
            end
            record.elapsed_s = elapsedS;
            record.generated_utc = utcNow();
            recordForHash = record;
            recordForHash.features = table2struct(features);
            record.content_hash = sha256Text(jsonencode( ...
                orderfields(recordForHash)));
            atomicSave(plan.case_mat(location), struct('record', record));
            plan.pending(location) = false;
            pendingReport.completed_trajectory_count = nnz(~plan.pending);
            pendingReport.last_state_id = char(state.state_id);
            pendingReport.updated_utc = utcNow();
            i6b1_write_json(progressPath, pendingReport);
            fprintf('I6B1_OBSERVATION_COMPLETED=%d/%d %s\n', ...
                nnz(~plan.pending), height(plan), state.state_id);
            clear out input features record;
        end
    end
    assert(~any(plan.pending), 'i6b1:ObservationAggregateMissing', ...
        'Observation scan has missing case files.');
    features = aggregatePlan(plan, config);
    writetable(features, featurePath);
    i6b1_write_text(featurePath, fileread(featurePath));
    save(matPath, 'features', 'states', 'plan', 'runPayload', ...
        'config', '-v7.3');
    if options.Smoke
        d0ObservationPass = true;
        d0ObservationMismatchCount = NaN;
    else
        d0Audit = validate_observation_d0_equivalence_i6b1( ...
            AssertOnFailure=false);
        d0ObservationPass = d0Audit.pass;
        d0ObservationMismatchCount = d0Audit.mismatch_count;
    end
    modelAfter = fileIdentity(paths.simulation_model_path);
    modelUnchanged = identitiesEqual(modelBefore, modelAfter);
    executionPass = height(features) == height(states) * ...
        numel(config.observation_windows_ticks) && ...
        modelUnchanged && all(isfinite(features{:, ...
        cellstr(config.allowed_online_features)}), 'all') && ...
        all(features.trigger_mode == string(config.trigger_mode)) && ...
        d0ObservationPass;
    if executionPass
        firstExecutionFailure = 'NONE';
    elseif ~d0ObservationPass
        firstExecutionFailure = 'D0_CAUSAL_FEATURE_MISMATCH';
    else
        firstExecutionFailure = 'OBSERVATION_SCAN_GATE_FAIL';
    end
    report = struct();
    report.schema_version = 'i6b1.observation_scan.v1';
    report.execution_status = ternary(executionPass, ...
        'PASS', 'IMPLEMENTATION_FAIL');
    report.first_execution_failure = firstExecutionFailure;
    report.run_key = runKey;
    report.smoke = options.Smoke;
    report.trigger_mode = config.trigger_mode;
    report.state_count = height(states);
    report.window_count = numel(config.observation_windows_ticks);
    report.feature_row_count = height(features);
    report.baseline_trajectory_count = height(states);
    report.i6a_nq46_trace_reused = false;
    report.i6a_reuse_count = 0;
    report.i6b1_case_reuse_count = nnz(~initialPending);
    report.new_simulation_count = nnz(initialPending);
    report.model_sha256 = modelHash;
    report.model_identity_unchanged = modelUnchanged;
    report.windows_ticks = config.observation_windows_ticks;
    report.windows_ns = config.observation_windows_ticks * ...
        config.logic_sample_s * 1e9;
    report.replay_mode = 'FULL_FROM_ZERO';
    report.d0_phase_current_sampling = ...
        'LINEAR_EXACT_EVENT_SAMPLE';
    report.positive_window_phase_current_sampling = 'PREVIOUS_ZOH';
    report.d0_frozen_feature_equivalence_pass = d0ObservationPass;
    report.d0_frozen_feature_mismatch_count = ...
        d0ObservationMismatchCount;
    report.elapsed_s_total = sum(features.elapsed_s( ...
        features.window_ticks == 0));
    report.artifacts = struct('features_csv', fileIdentity(featurePath), ...
        'features_mat', fileIdentity(matPath));
    report.generated_utc = utcNow();
    report.pass = executionPass;
    i6b1_write_json(summaryPath, report);
    pendingReport.execution_status = report.execution_status;
    pendingReport.first_execution_failure = ...
        report.first_execution_failure;
    pendingReport.completed_trajectory_count = height(states);
    pendingReport.pass = executionPass;
    pendingReport.updated_utc = utcNow();
    i6b1_write_json(progressPath, pendingReport);
catch exception
    report = struct('schema_version', 'i6b1.observation_scan.v1', ...
        'execution_status', 'IMPLEMENTATION_FAIL', ...
        'first_execution_failure', 'OBSERVATION_SCAN_EXCEPTION', ...
        'error_identifier', exception.identifier, ...
        'error_report', getReport(exception, 'extended', ...
        'hyperlinks', 'off'), 'run_key', runKey, ...
        'smoke', options.Smoke, 'pass', false, ...
        'generated_utc', utcNow());
    i6b1_write_json(summaryPath, report);
    diary off;
    rethrow(exception)
end
fprintf('I6B1_OBSERVATION_SCAN_EXECUTION=%s\n', ...
    report.execution_status);
fprintf('I6B1_OBSERVATION_NEW_SIMULATIONS=%d\n', ...
    report.new_simulation_count);
assert(report.pass, 'i6b1:ObservationScanFail', ...
    'Post-trigger observation scan failed.');
end

function states = loadStateCatalog(paths, config)
states = readtable(paths.state_catalog, Delimiter=',', ...
    TextType='string', VariableNamingRule='preserve');
summary = readtable(paths.i6a_state_summary, Delimiter=',', ...
    TextType='string', VariableNamingRule='preserve');
states.state_id = string(states.state_id);
summary.state_id = string(summary.state_id);
splitTable = summary(:, {'state_id', 'split'});
states = outerjoin(states, splitTable, Keys='state_id', ...
    MergeKeys=true, Type='left');
assert(height(states) == config.expected_state_count && ...
    all(strlength(states.split) > 0), 'i6b1:StateCatalogMismatch', ...
    'Frozen state catalog or split join is incomplete.');
end

function plan = buildPlan(states, modelHash, runKey, caseDir, config)
rows = repmat(struct('state_id', "", 'request_hash', "", ...
    'case_mat', "", 'pending', true), height(states), 1);
for index = 1:height(states)
    state = states(index, :);
    request = struct('schema_version', ...
        'i6b1.observation_request.v1', 'run_key', runKey, ...
        'model_sha256', modelHash, 'state_id', char(state.state_id), ...
        'event_time_s', state.event_start_absolute_s, ...
        'feature_stop_time_s', state.event_start_absolute_s + ...
        max(config.observation_windows_ticks) * config.logic_sample_s, ...
        'stop_time_s', state.simulation_stop_time_s, ...
        'baseline_nq', config.baseline_nq, ...
        'windows_ticks', config.observation_windows_ticks, ...
        'trigger_mode', config.trigger_mode);
    requestHash = sha256Text(jsonencode(orderfields(request)));
    path = fullfile(caseDir, ['O_' requestHash(1:24) '.mat']);
    rows(index) = struct('state_id', state.state_id, ...
        'request_hash', string(requestHash), ...
        'case_mat', string(path), ...
        'pending', ~validCase(path, requestHash, modelHash, runKey));
end
plan = struct2table(rows, AsArray=true);
end

function valid = validCase(path, requestHash, modelHash, runKey)
valid = false;
if ~isfile(path), return; end
try
    loaded = load(path, 'record');
    if ~(isfield(loaded, 'record') && ...
        isfield(loaded.record, 'request_hash') && ...
        strcmp(loaded.record.request_hash, requestHash) && ...
        isfield(loaded.record, 'model_sha256') && ...
        strcmpi(loaded.record.model_sha256, modelHash) && ...
        isfield(loaded.record, 'run_key') && ...
        strcmp(loaded.record.run_key, runKey) && ...
        isfield(loaded.record, 'features') && ...
        height(loaded.record.features) == 4 && ...
        isfield(loaded.record, 'content_hash'))
        return
    end
    recordForHash = rmfield(loaded.record, 'content_hash');
    recordForHash.features = table2struct(recordForHash.features);
    expectedHash = sha256Text(jsonencode(orderfields(recordForHash)));
    valid = strcmpi(loaded.record.content_hash, expectedHash);
catch
    valid = false;
end
end

function input = makeObservationInput(modelName, state, config)
eventTime = state.event_start_absolute_s;
featureStopTime = eventTime + max(config.observation_windows_ticks) * ...
    config.logic_sample_s;
stopTime = state.simulation_stop_time_s;
assert(stopTime >= featureStopTime, ...
    'i6b1:ObservationFrozenStopTimeTooShort', ...
    'Frozen i6A stop time does not cover the largest observation window.');
time = unique([0; min(eventTime, stopTime); stopTime], 'stable');
enable = timeseries(logical(true(size(time))), time);
enable.Name = 'ton_override_enable';
enable.DataInfo.Interpolation = 'zoh';
command = timeseries(repmat(uint8(config.baseline_nq), ...
    numel(time), 1), time);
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
input = setInportInterpolation(input, modelName);
input = input.setModelParameter(StartTime='0', ...
    StopTime=sprintf('%.17g', stopTime), ...
    MaxStep=sprintf('%.17g', config.maximum_solver_step_s), ...
    SignalLogging='on', SignalLoggingName='logsout', ...
    SaveTime='off', SaveOutput='off', SaveState='off', ...
    SaveFinalState='off', SaveOperatingPoint='off', ...
    SaveCompleteFinalSimState='off', ReturnWorkspaceOutputs='on');
end

function input = setInportInterpolation(input, modelName)
rootInports = find_system(modelName, SearchDepth=1, BlockType='Inport');
names = string(get_param(rootInports, 'Name'));
for target = ["ton_override_enable", "ton_nq_cmd"]
    match = rootInports(names == target);
    assert(isscalar(match), 'i6b1:ObservationInportMissing', ...
        'Missing root Inport %s.', target);
    input = input.setBlockParameter(match{1}, Interpolate='off');
end
end

function features = analyzeObservation(logs, state, config)
windows = config.observation_windows_ticks;
rows = repmat(emptyFeatureRow(), numel(windows), 1);
eventTime = state.event_start_absolute_s;
base = decisionFeatures(logs, eventTime, config, 'linear');
for index = 1:numel(windows)
    ticks = windows(index);
    decisionTime = eventTime + ticks * config.logic_sample_s;
    if ticks == 0
        current = base;
    else
        current = decisionFeatures(logs, decisionTime, config, ...
            'previous');
    end
    events = windowEvents(logs, eventTime, decisionTime, ticks, config);
    [chargeDeficit, chargeExcess] = observationCharge( ...
        logs, eventTime, decisionTime);
    row = emptyFeatureRow();
    row.state_id = state.state_id;
    row.group_id = state.group_id;
    row.transition_group = state.transition_group;
    row.split = state.split;
    row.window_ticks = ticks;
    row.window_ns = ticks * config.logic_sample_s * 1e9;
    row.event_time_s = eventTime;
    row.decision_time_s = decisionTime;
    row.trigger_mode = string(config.trigger_mode);
    row.direction_code = sign(state.final_load_A - state.initial_load_A);
    row.operating_mode_code = current.operating_mode_code;
    row.causal_load_estimate_counts = current.causal_load_counts;
    row.Vout_error_counts_at_decision = current.vout_error_counts;
    row.iave_counts_at_decision = current.iave_counts;
    row.phase_current_max_counts_at_decision = current.phase_max_counts;
    row.phase_current_min_counts_at_decision = current.phase_min_counts;
    row.current_imbalance_counts_at_decision = current.imbalance_counts;
    row.Q_pattern_at_decision = current.q_pattern;
    row.Q_age_min_ticks_at_decision = min(current.q_age_ticks);
    row.Q_age_max_ticks_at_decision = max(current.q_age_ticks);
    row.Q_age_mean_ticks_at_decision = mean(current.q_age_ticks);
    row.trigger_feature_quality_pass = ...
        logical(state.trigger_feature_quality_pass);
    row.delta_Vout_error_counts = current.vout_error_counts - ...
        base.vout_error_counts;
    row.delta_iave_counts = current.iave_counts - base.iave_counts;
    row.delta_phase_current_max_counts = current.phase_max_counts - ...
        base.phase_max_counts;
    row.delta_phase_current_min_counts = current.phase_min_counts - ...
        base.phase_min_counts;
    row.delta_current_imbalance_counts = current.imbalance_counts - ...
        base.imbalance_counts;
    if ticks == 0
        row.delta_Vout_error_counts = 0;
        row.delta_iave_counts = 0;
        row.delta_phase_current_max_counts = 0;
        row.delta_phase_current_min_counts = 0;
        row.delta_current_imbalance_counts = 0;
        row.dVout_error_counts_per_tick = 0;
        row.diave_counts_per_tick = 0;
        row.dphase_current_max_counts_per_tick = 0;
        row.dcurrent_imbalance_counts_per_tick = 0;
    else
        row.dVout_error_counts_per_tick = ...
            row.delta_Vout_error_counts / ticks;
        row.diave_counts_per_tick = row.delta_iave_counts / ticks;
        row.dphase_current_max_counts_per_tick = ...
            row.delta_phase_current_max_counts / ticks;
        row.dcurrent_imbalance_counts_per_tick = ...
            row.delta_current_imbalance_counts / ticks;
    end
    row.q_rising_edge_count = events.q_rise;
    row.q_falling_edge_count = events.q_fall;
    row.phase_start_count = events.phase_start;
    row.first_q_event_latency_ticks = events.first_latency;
    row.last_q_event_latency_ticks = events.last_latency;
    row.Vout_at_decision = current.vout_V;
    row.Vout_delta_during_observation_mV = ...
        1e3 * (current.vout_V - base.vout_V);
    row.iave_delta_during_observation_A = ...
        row.delta_iave_counts / config.current_adc_counts_per_A;
    row.observation_window_charge_deficit_C = chargeDeficit;
    row.observation_window_charge_excess_C = chargeExcess;
    row.elapsed_s = NaN;
    rows(index) = row;
end
features = struct2table(rows, AsArray=true);
end

function value = decisionFeatures(logs, timestamp, config, currentMethod)
value = struct();
value.vout_V = sampleAt(logs.get('i6a_vout').Values, ...
    timestamp, 'linear');
phaseA = zeros(1, 4);
q = zeros(1, 4);
qAge = zeros(1, 4);
for phase = 1:4
    phaseA(phase) = sampleAt(logs.get(sprintf( ...
        'i6a_il%d', phase)).Values, timestamp, currentMethod);
    qSeries = logs.get(sprintf('dcot_q%d', phase)).Values;
    q(phase) = sampleAt(qSeries, timestamp, 'previous') > 0.5;
    [qTime, qValue] = cleanScalar(qSeries);
    transitions = qTime(qTime <= timestamp & ...
        [false; qValue(2:end) ~= qValue(1:end-1)]);
    if isempty(transitions)
        qAge(phase) = round(timestamp / config.logic_sample_s);
    else
        qAge(phase) = round((timestamp - transitions(end)) / ...
            config.logic_sample_s);
    end
end
phaseCounts = round(phaseA * config.current_adc_counts_per_A);
value.phase_counts = phaseCounts;
value.causal_load_counts = round(sum(phaseA) * ...
    config.current_adc_counts_per_A);
value.phase_max_counts = round(max(phaseA) * ...
    config.current_adc_counts_per_A);
value.phase_min_counts = round(min(phaseA) * ...
    config.current_adc_counts_per_A);
value.imbalance_counts = round((max(phaseA) - min(phaseA)) * ...
    config.current_adc_counts_per_A);
value.q_pattern = sum(q .* (2 .^ (0:3)));
value.q_age_ticks = qAge;
value.iave_counts = round(sampleAt(logs.get( ...
    'dcot_iave_mon').Values, timestamp, 'previous'));
adcVfb = round(sampleAt(logs.get('dcot_adc_vfb').Values, ...
    timestamp, 'previous'));
value.vout_error_counts = config.controller_vref_counts - adcVfb;
lookback = max(0, timestamp - 2e-6);
touchesZero = false(1, 4);
for phase = 1:4
    [time, current] = cleanScalar(logs.get(sprintf( ...
        'i6a_il%d', phase)).Values);
    mask = time >= lookback & time <= timestamp;
    touchesZero(phase) = min(current(mask)) <= 0.10;
end
if all(touchesZero)
    value.operating_mode_code = 1;
elseif ~any(touchesZero)
    value.operating_mode_code = 3;
else
    value.operating_mode_code = 2;
end
end

function events = windowEvents(logs, startTime, stopTime, ticks, config)
events = struct('q_rise', 0, 'q_fall', 0, 'phase_start', 0, ...
    'first_latency', config.no_q_event_latency_ticks, ...
    'last_latency', config.no_q_event_latency_ticks);
if ticks == 0
    events.first_latency = 0;
    events.last_latency = 0;
    return
end
allEvents = zeros(0, 1);
for phase = 1:4
    [time, q] = cleanScalar(logs.get(sprintf('dcot_q%d', phase)).Values);
    rise = time(find(q(1:end-1) <= 0.5 & q(2:end) > 0.5) + 1);
    fall = time(find(q(1:end-1) > 0.5 & q(2:end) <= 0.5) + 1);
    rise = rise(rise > startTime & rise <= stopTime);
    fall = fall(fall > startTime & fall <= stopTime);
    events.q_rise = events.q_rise + numel(rise);
    events.q_fall = events.q_fall + numel(fall);
    allEvents = [allEvents; rise; fall]; %#ok<AGROW>
end
[setTime, setBus] = cleanMatrix(logs.get('dcot_set_bus_mon').Values);
for phase = 1:size(setBus, 2)
    rise = setTime(find(setBus(1:end-1, phase) <= 0.5 & ...
        setBus(2:end, phase) > 0.5) + 1);
    events.phase_start = events.phase_start + nnz( ...
        rise > startTime & rise <= stopTime);
end
if ~isempty(allEvents)
    latency = round((sort(allEvents) - startTime) / ...
        config.logic_sample_s);
    events.first_latency = latency(1);
    events.last_latency = latency(end);
end
end

function [deficit, excess] = observationCharge(logs, startTime, stopTime)
if stopTime <= startTime
    deficit = 0;
    excess = 0;
    return
end
[loadTime, loadA] = cleanScalar(logs.get('i6a_physical_load').Values);
grid = loadTime(loadTime >= startTime & loadTime <= stopTime);
grid = unique([startTime; grid; stopTime]);
loadGrid = interp1(loadTime, loadA, grid, 'linear', 'extrap');
inductor = zeros(size(grid));
for phase = 1:4
    [time, current] = cleanScalar(logs.get(sprintf( ...
        'i6a_il%d', phase)).Values);
    inductor = inductor + interp1(time, current, grid, ...
        'linear', 'extrap');
end
shortfall = loadGrid - inductor;
deficit = trapz(grid, max(shortfall, 0));
excess = trapz(grid, max(-shortfall, 0));
end

function features = aggregatePlan(plan, config)
rows = cell(height(plan), 1);
for index = 1:height(plan)
    loaded = load(plan.case_mat(index), 'record');
    tablePart = loaded.record.features;
    tablePart.observation_request_hash(:) = plan.request_hash(index);
    tablePart.observation_case_sha256(:) = string( ...
        i6b1_sha256_file(plan.case_mat(index)));
    tablePart.elapsed_s(:) = loaded.record.elapsed_s;
    rows{index} = tablePart;
end
features = vertcat(rows{:});
features = sortrows(features, {'state_id', 'window_ticks'});
assert(all(groupsummary(features, 'state_id').GroupCount == ...
    numel(config.observation_windows_ticks)), ...
    'i6b1:ObservationWindowCoverage', ...
    'Every state must contain all four windows.');
end

function row = emptyFeatureRow()
row = struct('state_id', "", 'group_id', "", ...
    'transition_group', "", 'split', "", ...
    'window_ticks', 0, 'window_ns', 0, 'event_time_s', 0, ...
    'decision_time_s', 0, 'trigger_mode', "", ...
    'direction_code', 0, 'operating_mode_code', 0, ...
    'causal_load_estimate_counts', 0, ...
    'Vout_error_counts_at_decision', 0, ...
    'iave_counts_at_decision', 0, ...
    'phase_current_max_counts_at_decision', 0, ...
    'phase_current_min_counts_at_decision', 0, ...
    'current_imbalance_counts_at_decision', 0, ...
    'Q_pattern_at_decision', 0, ...
    'Q_age_min_ticks_at_decision', 0, ...
    'Q_age_max_ticks_at_decision', 0, ...
    'Q_age_mean_ticks_at_decision', 0, ...
    'trigger_feature_quality_pass', false, ...
    'delta_Vout_error_counts', 0, 'delta_iave_counts', 0, ...
    'delta_phase_current_max_counts', 0, ...
    'delta_phase_current_min_counts', 0, ...
    'delta_current_imbalance_counts', 0, ...
    'dVout_error_counts_per_tick', 0, ...
    'diave_counts_per_tick', 0, ...
    'dphase_current_max_counts_per_tick', 0, ...
    'dcurrent_imbalance_counts_per_tick', 0, ...
    'q_rising_edge_count', 0, 'q_falling_edge_count', 0, ...
    'phase_start_count', 0, 'first_q_event_latency_ticks', 0, ...
    'last_q_event_latency_ticks', 0, ...
    'Vout_at_decision', 0, ...
    'Vout_delta_during_observation_mV', 0, ...
    'iave_delta_during_observation_A', 0, ...
    'observation_window_charge_deficit_C', 0, ...
    'observation_window_charge_excess_C', 0, ...
    'observation_request_hash', "", ...
    'observation_case_sha256', "", 'elapsed_s', NaN);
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
        DataLoggingNameMode='Custom', ...
        DataLoggingName=specs{index, 3});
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

function configureFileGeneration(paths, runKey)
root = fullfile(paths.case_bank_dir, 'simulink_cache', ...
    ['observation_' runKey(1:16)]);
Simulink.fileGenControl('set', CacheFolder=fullfile(root, 'cache'), ...
    CodeGenFolder=fullfile(root, 'codegen'), createDir=true);
end

function names = requiredSignalNames()
names = ["i6a_vout", "i6a_il1", "i6a_il2", "i6a_il3", ...
    "i6a_il4", "i6a_physical_load", "dcot_q1", "dcot_q2", ...
    "dcot_q3", "dcot_q4", "dcot_iave_mon", ...
    "dcot_adc_vfb", "dcot_set_bus_mon"];
end

function diagnostics = eventTimeAlignment(logs, timestamp)
diagnostics = struct();
diagnostics.timestamp_s = timestamp;
diagnostics.phase_previous_A = zeros(1, 4);
diagnostics.phase_linear_A = zeros(1, 4);
diagnostics.phase_nearest_A = zeros(1, 4);
diagnostics.previous_time_delta_s = zeros(1, 4);
diagnostics.next_time_delta_s = zeros(1, 4);
for phase = 1:4
    series = logs.get(sprintf('i6a_il%d', phase)).Values;
    [time, data] = cleanScalar(series);
    previousIndex = find(time <= timestamp, 1, 'last');
    nextIndex = find(time >= timestamp, 1, 'first');
    assert(~isempty(previousIndex) && ~isempty(nextIndex), ...
        'i6b1:ObservationEventAlignmentBounds', ...
        'Event timestamp is outside a phase-current log.');
    [~, nearestIndex] = min(abs(time - timestamp));
    diagnostics.phase_previous_A(phase) = data(previousIndex);
    diagnostics.phase_linear_A(phase) = interp1(time, data, ...
        timestamp, 'linear', 'extrap');
    diagnostics.phase_nearest_A(phase) = data(nearestIndex);
    diagnostics.previous_time_delta_s(phase) = ...
        time(previousIndex) - timestamp;
    diagnostics.next_time_delta_s(phase) = ...
        time(nextIndex) - timestamp;
end
end

function value = sampleAt(series, timestamp, method)
[time, data] = cleanScalar(series);
value = interp1(time, data, timestamp, method, 'extrap');
end

function [time, value] = cleanScalar(series)
[time, matrix] = cleanMatrix(series);
assert(size(matrix, 2) == 1, 'i6b1:SignalNotScalar', ...
    'Expected a scalar logged signal.');
value = matrix(:, 1);
end

function [time, value] = cleanMatrix(series)
time = double(series.Time(:));
value = double(series.Data);
value = reshape(value, numel(time), []);
[time, indices] = unique(time, 'last');
value = value(indices, :);
assert(numel(time) >= 2 && all(diff(time) > 0), ...
    'i6b1:InvalidSignalTime', 'Logged signal time axis is invalid.');
end

function atomicSave(path, variables)
folder = fileparts(path);
if ~isfolder(folder), mkdir(folder); end
temporary = [char(path) '.tmp_' char(java.util.UUID.randomUUID())];
save(temporary, '-struct', 'variables', '-v7.3');
movefile(temporary, path, 'f');
end

function identity = fileIdentity(path)
info = dir(path);
identity = struct('path', char(path), ...
    'sha256', i6b1_sha256_file(path), 'bytes', info.bytes);
end

function pass = identitiesEqual(left, right)
pass = strcmpi(left.sha256, right.sha256) && ...
    left.bytes == right.bytes;
end

function digest = sha256Text(text)
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(typecast(unicode2native(char(text), 'UTF-8'), 'int8'));
raw = typecast(engine.digest(), 'uint8');
digest = lower(reshape(dec2hex(raw, 2).', 1, []));
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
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
