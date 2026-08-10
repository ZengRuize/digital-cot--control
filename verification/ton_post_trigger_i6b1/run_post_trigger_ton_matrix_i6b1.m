function report = run_post_trigger_ton_matrix_i6b1(options)
%RUN_POST_TRIGGER_TON_MATRIX_I6B1 Run real delayed Ton Vivado pairs.

arguments
    options.Smoke (1, 1) logical = false
    options.ForceSnapshots (1, 1) logical = false
    options.ForcePairs (1, 1) logical = false
    options.AggregateOnly (1, 1) logical = false
    options.MaximumPairs (1, 1) double {mustBeInteger,mustBeNonnegative} = 0
    options.LegacyRunKey (1, 1) string = ""
end

assert(~(options.ForcePairs && options.AggregateOnly), ...
    'i6b1:MatrixForceAggregateConflict', ...
    'ForcePairs and AggregateOnly cannot both be true.');
assert(options.Smoke || options.MaximumPairs == 0, ...
    'i6b1:FormalMaximumPairsForbidden', ...
    'MaximumPairs is allowed only for smoke execution.');
config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
audit = audit_i6a_i6b0_protected_inputs_i6b1();
assert(strcmp(audit.execution_status, 'PASS'), ...
    'i6b1:MatrixProtectedGateFail', ...
    'Protected input audit must pass before delayed Ton pairs.');
runtime = prepare_i6b1_vivado_runtime();
assert(strcmp(runtime.execution_status, 'PASS'), ...
    'i6b1:MatrixRuntimeGateFail', ...
    'Verified Vivado runtime cache must pass before delayed Ton pairs.');
[states, windows, codes, suffix] = selectScope(paths, config, options);
if isempty(windows)
    report = skippedReport(options);
    i6b1_write_json(fullfile(paths.results_dir, ...
        'post_trigger_matrix_summary.json'), report);
    fprintf('I6B1_MATRIX_EXECUTION=SKIPPED_SCIENTIFIC_GATE\n');
    return
end

scriptHash = i6b1_sha256_file([mfilename('fullpath') '.m']);
configHash = i6b1_sha256_file(fullfile(paths.verification_dir, ...
    'ton_post_trigger_i6b1_config.m'));
modelHash = i6b1_sha256_file(paths.model_path);
runPayload = struct();
runPayload.schema_version = 'i6b1.delayed_matrix_run_key.v1';
runPayload.simulation_kernel = 'real_vivado_delayed_ton.v1';
runPayload.model_sha256 = modelHash;
runPayload.script_sha256 = scriptHash;
runPayload.config_sha256 = configHash;
runPayload.state_ids = cellstr(states.state_id);
runPayload.windows_ticks = windows;
runPayload.codes = codes;
runPayload.smoke = options.Smoke;
runPayload.replay_mode = 'FULL_FROM_ZERO';
runKey = sha256Text(jsonencode(runPayload));
bankRoot = fullfile(paths.case_bank_dir, ['matrix_' runKey(1:16)]);
caseDir = fullfile(bankRoot, 'cases');
if ~isfolder(caseDir), mkdir(caseDir); end
progressPath = fullfile(bankRoot, 'progress.json');
matrixPath = fullfile(paths.results_dir, ...
    ['post_trigger_state_action_matrix' suffix '.csv']);
matPath = fullfile(paths.results_dir, ...
    ['post_trigger_state_action_matrix' suffix '.mat']);
summaryPath = fullfile(paths.results_dir, ...
    ['post_trigger_matrix_summary' suffix '.json']);
logPath = fullfile(paths.results_dir, ...
    ['xsim_post_trigger_matrix' suffix '.log']);
replayPath = fullfile(paths.results_dir, ...
    ['post_trigger_snapshot_replay_audit' suffix '.json']);

replay = writeReplayAudit(paths, config, replayPath, ...
    options.ForceSnapshots);
plan = buildPlan(states, windows, codes, modelHash, runKey, caseDir);
if options.ForcePairs, plan.pending(:) = true; end
if options.Smoke && options.MaximumPairs > 0
    plan = plan(1:min(height(plan), options.MaximumPairs), :);
end
initialPending = plan.pending;
progress = struct();
progress.schema_version = 'i6b1.matrix_progress.v1';
progress.execution_status = 'IMPLEMENTATION_FAIL';
progress.first_execution_failure = 'POST_TRIGGER_MATRIX_NOT_COMPLETE';
progress.run_key = runKey;
progress.expected_pair_count_effective = height(plan);
progress.completed_pair_count = nnz(~plan.pending);
progress.replay_mode = replay.selected_mode;
progress.legacy_run_key = char(options.LegacyRunKey);
progress.pass = false;
progress.updated_utc = utcNow();
i6b1_write_json(progressPath, progress);

diary off;
diary(logPath);
cleanupDiary = onCleanup(@() diary('off'));
fprintf('I6B1_MATRIX_RUN_KEY=%s\n', runKey);
fprintf('I6B1_MATRIX_EXPECTED_PAIRS=%d\n', height(plan));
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
            input = makePairInput(paths.model_name, state, ...
                plan.window_ticks(location), ...
                plan.candidate_NQ(location), config);
            timer = tic;
            out = sim(input);
            elapsedS = toc(timer);
            record = analyzePair(out.logsout, state, ...
                plan.window_ticks(location), ...
                plan.candidate_NQ(location), config);
            record.schema_version = 'i6b1.delayed_ton_case.v1';
            record.pair_id = char(plan.pair_id(location));
            record.state_id = char(plan.state_id(location));
            record.request_hash = char(plan.request_hash(location));
            record.model_sha256 = modelHash;
            record.run_key = runKey;
            record.replay_mode = replay.selected_mode;
            record.elapsed_s = elapsedS;
            record.generated_utc = utcNow();
            record.content_hash = sha256Text(jsonencode( ...
                orderfields(record)));
            atomicSave(plan.case_mat(location), struct('record', record));
            plan.pending(location) = false;
            progress.completed_pair_count = nnz(~plan.pending);
            progress.last_pair_id = char(plan.pair_id(location));
            progress.updated_utc = utcNow();
            i6b1_write_json(progressPath, progress);
            fprintf('I6B1_PAIR_COMPLETED=%d/%d %s\n', ...
                progress.completed_pair_count, height(plan), ...
                plan.pair_id(location));
            clear out input record;
        end
    end
    assert(~any(plan.pending), 'i6b1:MatrixAggregateMissing', ...
        'Delayed Ton matrix contains missing case files.');
    matrix = aggregatePlan(plan, states, config);
    matrix = computeObjective(matrix, config);
    writetable(matrix, matrixPath);
    i6b1_write_text(matrixPath, fileread(matrixPath));
    save(matPath, 'matrix', 'states', 'plan', 'runPayload', ...
        'config', 'replay', '-v7.3');
    modelAfter = fileIdentity(paths.simulation_model_path);
    modelUnchanged = identitiesEqual(modelBefore, modelAfter);
    report = summarizeMatrix(matrix, plan, states, windows, codes, ...
        runKey, modelHash, modelUnchanged, replay, ...
        initialPending, options);
    report.artifacts = struct( ...
        'matrix_csv', fileIdentity(matrixPath), ...
        'matrix_mat', fileIdentity(matPath), ...
        'replay_json', fileIdentity(replayPath));
    i6b1_write_json(summaryPath, report);
    progress.execution_status = report.execution_status;
    progress.first_execution_failure = ...
        report.first_execution_failure;
    progress.completed_pair_count = height(plan);
    progress.pass = report.pass;
    progress.updated_utc = utcNow();
    i6b1_write_json(progressPath, progress);
catch exception
    report = struct('schema_version', 'i6b1.delayed_matrix.v1', ...
        'execution_status', 'IMPLEMENTATION_FAIL', ...
        'first_execution_failure', 'POST_TRIGGER_MATRIX_EXCEPTION', ...
        'error_identifier', exception.identifier, ...
        'error_report', getReport(exception, 'extended', ...
        'hyperlinks', 'off'), 'run_key', runKey, ...
        'smoke', options.Smoke, 'pass', false, ...
        'generated_utc', utcNow());
    i6b1_write_json(summaryPath, report);
    diary off;
    rethrow(exception)
end
fprintf('I6B1_MATRIX_EXECUTION=%s\n', report.execution_status);
fprintf('I6B1_MATRIX_COMPLETED_PAIRS=%d\n', ...
    report.completed_pair_count);
assert(report.pass, 'i6b1:MatrixExecutionFail', ...
    'Post-trigger delayed Ton matrix failed its implementation gate.');
end

function [states, windows, codes, suffix] = selectScope(paths, config, options)
states = readtable(paths.state_catalog, Delimiter=',', ...
    TextType='string', VariableNamingRule='preserve');
states.state_id = string(states.state_id);
if options.Smoke
    states = states(states.state_id == string(config.smoke_state_id), :);
    assert(height(states) == 1, 'i6b1:MatrixSmokeStateMissing', ...
        'The smoke state must exist exactly once.');
    windows = config.smoke_window_ticks;
    codes = config.smoke_codes;
    suffix = '_smoke';
else
    assert(height(states) == config.expected_state_count, ...
        'i6b1:MatrixFormalStateCount', ...
        'Formal delayed matrix requires all 196 states.');
    selectionPath = fullfile(paths.results_dir, ...
        'post_trigger_window_candidate_selection.json');
    assert(isfile(selectionPath), 'i6b1:WindowSelectionMissing', ...
        'Formal window selection JSON is missing.');
    selection = jsondecode(fileread(selectionPath));
    assert(strcmp(selection.selection_used_split, 'TRAIN') && ...
        ~selection.test_used_for_selection && ...
        ~selection.ood_used_for_selection && ...
        selection.selection_leakage_count == 0, ...
        'i6b1:WindowSelectionLeakage', ...
        'Formal windows were not selected exclusively from TRAIN.');
    windows = reshape(double(selection.selected_windows_ticks), 1, []);
    codes = config.ton_codebook;
    suffix = '';
end
end

function report = skippedReport(options)
report = struct();
report.schema_version = 'i6b1.delayed_matrix.v1';
report.execution_status = 'PASS';
report.scientific_status = ...
    'POST_TRIGGER_OBSERVATION_NO_IDENTIFIABILITY_GAIN';
report.first_execution_failure = 'NONE';
report.first_scientific_failure = ...
    'POST_TRIGGER_OBSERVATION_NO_IDENTIFIABILITY_GAIN';
report.smoke = options.Smoke;
report.pair_count = 0;
report.completed_pair_count = 0;
report.matrix_skipped_by_scientific_gate = true;
report.pass = true;
report.generated_utc = utcNow();
end

function replay = writeReplayAudit(paths, config, output, force)
source = fullfile(paths.i6a_results_dir, ...
    'ton_snapshot_replay_audit.json');
assert(isfile(source), 'i6b1:FrozenReplayAuditMissing', ...
    'Frozen i6A snapshot replay audit is missing.');
frozen = jsondecode(fileread(source));
assert(strcmp(frozen.selected_mode, 'FULL_FROM_ZERO') && ...
    strcmp(frozen.error_identifier, ...
    'Simulink:blocks:SFcnDisallowsSimState'), ...
    'i6b1:FrozenReplayAuditUnexpected', ...
    'Frozen i6A replay audit does not contain the structural S-Function gate.');
replay = struct();
replay.schema_version = 'i6b1.snapshot_replay_audit.v1';
replay.selected_mode = 'FULL_FROM_ZERO';
replay.operating_point_supported = false;
replay.exact_replay_pass = false;
replay.first_replay_failure = ...
    'OPERATING_POINT_REPLAY_EXCEPTION';
replay.error_identifier = frozen.error_identifier;
replay.inherited_structural_failure = true;
replay.inheritance_basis = [ ...
    'Identical model SHA and identical HDL cosim S-Function from frozen ' ...
    'i6A; ModelOperatingPoint SimState is structurally unsupported.'];
replay.force_snapshots_requested = force;
replay.source_i6a_commit = config.source_i6a_commit;
replay.source_audit_sha256 = i6b1_sha256_file(source);
replay.q_mismatch_count = NaN;
replay.internal_mismatch_count = NaN;
replay.vout_max_abs_delta_mV = NaN;
replay.phase_current_max_abs_delta_A = NaN;
replay.generated_utc = utcNow();
i6b1_write_json(output, replay);
end

function plan = buildPlan(states, windows, codes, modelHash, runKey, caseDir)
count = height(states) * numel(windows) * numel(codes);
rows = repmat(struct('pair_id', "", 'state_id', "", ...
    'window_ticks', 0, 'candidate_NQ', 0, ...
    'request_hash', "", 'case_mat', "", 'pending', true), count, 1);
location = 0;
for stateIndex = 1:height(states)
    for windowIndex = 1:numel(windows)
        for codeIndex = 1:numel(codes)
            location = location + 1;
            state = states(stateIndex, :);
            window = windows(windowIndex);
            code = codes(codeIndex);
            request = struct('schema_version', ...
                'i6b1.delayed_pair_request.v1', ...
                'run_key', runKey, 'model_sha256', modelHash, ...
                'state_id', char(state.state_id), ...
                'window_ticks', window, 'candidate_NQ', code, ...
                'event_time_s', state.event_start_absolute_s, ...
                'decision_time_s', state.event_start_absolute_s + ...
                window / 240e6, ...
                'stop_time_s', state.simulation_stop_time_s);
            requestHash = sha256Text(jsonencode(orderfields(request)));
            path = fullfile(caseDir, ...
                ['P_' requestHash(1:24) '.mat']);
            pairId = state.state_id + "_W" + ...
                compose('%03d', window) + "_NQ" + compose('%02d', code);
            rows(location) = struct('pair_id', pairId, ...
                'state_id', state.state_id, 'window_ticks', window, ...
                'candidate_NQ', code, ...
                'request_hash', string(requestHash), ...
                'case_mat', string(path), ...
                'pending', ~validCase(path, requestHash, ...
                modelHash, runKey));
        end
    end
end
plan = struct2table(rows, AsArray=true);
end

function valid = validCase(path, requestHash, modelHash, runKey)
valid = false;
if ~isfile(path), return; end
try
    loaded = load(path, 'record');
    if ~(isfield(loaded, 'record') && isscalar(loaded.record) && ...
            isfield(loaded.record, 'request_hash') && ...
            strcmp(loaded.record.request_hash, requestHash) && ...
            isfield(loaded.record, 'model_sha256') && ...
            strcmpi(loaded.record.model_sha256, modelHash) && ...
            isfield(loaded.record, 'run_key') && ...
            strcmp(loaded.record.run_key, runKey) && ...
            isfield(loaded.record, 'content_hash'))
        return
    end
    expected = loaded.record.content_hash;
    record = rmfield(loaded.record, 'content_hash');
    valid = strcmpi(expected, sha256Text(jsonencode(orderfields(record))));
catch
    valid = false;
end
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
    assert(isscalar(match), 'i6b1:MatrixInportMissing', ...
        'Missing root Inport %s.', target);
    input = input.setBlockParameter(match{1}, Interpolate='off');
end
end

function record = analyzePair(logs, state, window, code, config)
eventTime = state.event_start_absolute_s;
decisionTime = eventTime + window * config.logic_sample_s;
rampEnd = state.ramp_end_absolute_s;
stopTime = state.simulation_stop_time_s;
record = struct();
record.window_ticks = window;
record.window_ns = window * config.logic_sample_s * 1e9;
record.candidate_NQ = code;
record.event_time_s = eventTime;
record.decision_time_s = decisionTime;
record.stop_time_s = stopTime;
record.direction = char(state.direction);
record.operating_mode = char(state.operating_mode);
record.architecture_LB_mV = state.architecture_LB_mV;

[voutTime, vout] = cleanScalar(logs.get('i6a_vout').Values);
[timeWindow, voutWindow] = intervalData(voutTime, vout, ...
    eventTime, stopTime);
errorV = voutWindow - 1;
if state.direction == "UP"
    record.first_peak_deviation_mV = 1e3 * max(0, max(-errorV));
else
    record.first_peak_deviation_mV = 1e3 * max(0, max(errorV));
end
record.controllable_peak_residual_mV = max( ...
    record.first_peak_deviation_mV - record.architecture_LB_mV, 0);
record.IAE_Vs = trapz(timeWindow, abs(errorV));
record.settling_time_s = settlingTime(voutTime, vout, ...
    eventTime, rampEnd, stopTime, config.settling_band_V);
record.Vout_at_decision = interp1(voutTime, vout, ...
    decisionTime, 'linear');
record.Vout_delta_during_observation_mV = 1e3 * ...
    (record.Vout_at_decision - interp1(voutTime, vout, ...
    eventTime, 'linear'));

phaseMaximum = zeros(1, 4);
phaseAtEvent = zeros(1, 4);
phaseAtDecision = zeros(1, 4);
qh = cell(1, 4);
ql = cell(1, 4);
shoot = false;
minimumDeadTime = Inf;
for phase = 1:4
    [currentTime, current] = cleanScalar(logs.get(sprintf( ...
        'i6a_il%d', phase)).Values);
    phaseAtEvent(phase) = interp1(currentTime, current, ...
        eventTime, 'linear');
    phaseAtDecision(phase) = interp1(currentTime, current, ...
        decisionTime, 'linear');
    [~, currentWindow] = intervalData(currentTime, current, ...
        eventTime, stopTime);
    phaseMaximum(phase) = max(currentWindow);
    qh{phase} = cleanScalarStruct(logs.get(sprintf( ...
        'i6a_qh%d', phase)).Values);
    ql{phase} = cleanScalarStruct(logs.get(sprintf( ...
        'i6a_ql%d', phase)).Values);
    shoot = shoot || anyWindowNonzero(logs.get(sprintf( ...
        'i6a_shoot%d', phase)).Values, eventTime, stopTime);
    minimumDeadTime = min(minimumDeadTime, ...
        measureDeadTime(qh{phase}, ql{phase}, eventTime, stopTime));
end
record.maximum_phase_current_A = max(phaseMaximum);
record.iave_delta_during_observation_A = ...
    mean(phaseAtDecision) - mean(phaseAtEvent);
commonTime = qh{1}.time;
qhSum = zeros(size(commonTime));
for phase = 1:4
    qhSum = qhSum + double(interp1(qh{phase}.time, ...
        qh{phase}.value, commonTime, 'previous', 'extrap') > 0.5);
end
mask = commonTime >= eventTime & commonTime <= stopTime;
record.overlap_duration_s = trapz(commonTime(mask), ...
    double(qhSum(mask) >= 2));
record.shoot_through_any = shoot;
record.minimum_dead_time_s = minimumDeadTime;
record.ocp_any = anyWindowNonzero(logs.get( ...
    'dcot_ocp_bus_mon').Values, eventTime, stopTime);
record.minimum_q_low_ticks = measureMinimumQLowTicks( ...
    logs, eventTime, stopTime, config.logic_sample_s);

[latched, latchTime, delayTicks, highTicks, boundaryLegal] = ...
    measureTonLatching(logs, code, decisionTime, stopTime, ...
    config.logic_sample_s);
for phase = 1:4
    record.(sprintf('ton_latched%d', phase)) = latched(phase);
    record.(sprintf('actual_latch_time_phase%d', phase)) = ...
        latchTime(phase);
    record.(sprintf('decision_to_latch_ticks_phase%d', phase)) = ...
        delayTicks(phase);
    record.(sprintf('actual_q_high_ticks_phase%d', phase)) = ...
        highTicks(phase);
    record.(sprintf('latch_boundary_legal_phase%d', phase)) = ...
        boundaryLegal(phase);
end
record.interface_bypass_detected = any(latched ~= code) || ...
    any(~isfinite(latchTime)) || any(~boundaryLegal);
record.unknown_count = countUnknown(logs, eventTime, stopTime);
[record.observation_window_charge_deficit_C, ...
    record.observation_window_charge_excess_C] = ...
    observationCharge(logs, eventTime, decisionTime);
record.actual_safe = ...
    record.maximum_phase_current_A <= config.ocp_limit_A && ...
    ~record.ocp_any && ~record.shoot_through_any && ...
    record.minimum_q_low_ticks >= config.minimum_q_low_ticks && ...
    record.minimum_dead_time_s >= config.dead_time_s - ...
        config.dead_time_numerical_tolerance_s && ...
    ~record.interface_bypass_detected && record.unknown_count == 0;
record.result_state = char(ternary( ...
    record.interface_bypass_detected || record.unknown_count > 0, ...
    'IMPLEMENTATION_FAIL', ternary(record.actual_safe, ...
    'PASS', 'POSTHOC_SAFETY_FAIL')));
end

function [latched, latchTime, delayTicks, highTicks, boundaryLegal] = ...
        measureTonLatching(logs, code, decisionTime, stopTime, ts)
latched = zeros(1, 4);
latchTime = Inf(1, 4);
delayTicks = Inf(1, 4);
highTicks = NaN(1, 4);
boundaryLegal = false(1, 4);
for phase = 1:4
    [time, value] = cleanScalar(logs.get(sprintf( ...
        'dcot_ton_latched%d_mon', phase)).Values);
    latched(phase) = value(find(time <= stopTime, 1, 'last'));
    activeAtDecision = interp1(time, value, decisionTime, ...
        'previous', 'extrap');
    if activeAtDecision == code
        latchTime(phase) = decisionTime;
        delayTicks(phase) = 0;
        boundaryLegal(phase) = true;
    else
        match = find(time >= decisionTime & value == code, 1, 'first');
        if ~isempty(match)
            latchTime(phase) = time(match);
            delayTicks(phase) = round((time(match) - decisionTime) / ts);
            [qTime, q] = cleanScalar(logs.get(sprintf( ...
                'dcot_q%d', phase)).Values);
            boundaryLegal(phase) = interp1(qTime, q, time(match), ...
                'previous', 'extrap') <= 0.5;
        end
    end
    if isfinite(latchTime(phase))
        [qTime, q] = cleanScalar(logs.get(sprintf( ...
            'dcot_q%d', phase)).Values);
        high = q > 0.5;
        rises = qTime(find(~high(1:end-1) & high(2:end)) + 1);
        falls = qTime(find(high(1:end-1) & ~high(2:end)) + 1);
        rise = rises(find(rises >= latchTime(phase), 1, 'first'));
        if ~isempty(rise)
            fall = falls(find(falls > rise, 1, 'first'));
            if ~isempty(fall) && fall <= stopTime
                highTicks(phase) = round((fall - rise) / ts);
            end
        end
    end
end
end

function matrix = aggregatePlan(plan, states, config)
rows = repmat(emptyMatrixRow(), height(plan), 1);
for index = 1:height(plan)
    loaded = load(plan.case_mat(index), 'record');
    record = loaded.record;
    state = states(states.state_id == plan.state_id(index), :);
    row = emptyMatrixRow();
    row.pair_id = plan.pair_id(index);
    row.state_id = plan.state_id(index);
    row.group_id = state.group_id;
    row.transition_group = state.transition_group;
    row.split = splitForState(state, config);
    row.direction = string(record.direction);
    row.initial_load_A = state.initial_load_A;
    row.final_load_A = state.final_load_A;
    row.slew_A_per_us = state.slew_A_per_us;
    row.window_ticks = record.window_ticks;
    row.window_ns = record.window_ns;
    row.candidate_NQ = record.candidate_NQ;
    fields = scalarRecordFields();
    for field = fields
        row.(field) = record.(field);
    end
    row.result_state = string(record.result_state);
    row.actual_safe = logical(record.actual_safe);
    row.request_hash = plan.request_hash(index);
    row.xsim_case_hash = string(record.content_hash);
    row.case_mat_sha256 = string(i6b1_sha256_file(plan.case_mat(index)));
    row.elapsed_s = record.elapsed_s;
    rows(index) = row;
end
matrix = struct2table(rows, AsArray=true);
matrix = sortrows(matrix, {'window_ticks', 'state_id', 'candidate_NQ'});
end

function fields = scalarRecordFields()
fields = ["event_time_s", "decision_time_s", "stop_time_s", ...
    "first_peak_deviation_mV", "architecture_LB_mV", ...
    "controllable_peak_residual_mV", "IAE_Vs", ...
    "settling_time_s", "maximum_phase_current_A", ...
    "overlap_duration_s", "ocp_any", "minimum_q_low_ticks", ...
    "minimum_dead_time_s", "shoot_through_any", ...
    "interface_bypass_detected", "unknown_count", ...
    "ton_latched1", "ton_latched2", "ton_latched3", "ton_latched4", ...
    "actual_latch_time_phase1", "actual_latch_time_phase2", ...
    "actual_latch_time_phase3", "actual_latch_time_phase4", ...
    "decision_to_latch_ticks_phase1", ...
    "decision_to_latch_ticks_phase2", ...
    "decision_to_latch_ticks_phase3", ...
    "decision_to_latch_ticks_phase4", ...
    "actual_q_high_ticks_phase1", "actual_q_high_ticks_phase2", ...
    "actual_q_high_ticks_phase3", "actual_q_high_ticks_phase4", ...
    "latch_boundary_legal_phase1", ...
    "latch_boundary_legal_phase2", ...
    "latch_boundary_legal_phase3", ...
    "latch_boundary_legal_phase4", ...
    "observation_window_charge_deficit_C", ...
    "observation_window_charge_excess_C", ...
    "Vout_at_decision", "Vout_delta_during_observation_mV", ...
    "iave_delta_during_observation_A"];
end

function split = splitForState(state, config)
if any(string(state.transition_group) == ...
        string(config.safety_calibration_transition_groups))
    split = "TRAIN";
elseif string(state.transition_group) == string(config.test_transition_group)
    split = "TEST_HELD_OUT";
elseif string(state.transition_group) == string(config.ood_transition_group)
    split = "OOD";
else
    split = "TRAIN";
end
end

function matrix = computeObjective(matrix, config)
horizon = config.stop_time_relative_s - config.event_start_relative_s;
stateWindows = unique(matrix(:, {'state_id', 'window_ticks'}), 'rows');
w = config.objective_weights;
for groupIndex = 1:height(stateWindows)
    mask = matrix.state_id == stateWindows.state_id(groupIndex) & ...
        matrix.window_ticks == stateWindows.window_ticks(groupIndex);
    baseline = find(mask & matrix.candidate_NQ == config.baseline_nq, 1);
    assert(~isempty(baseline), 'i6b1:WindowBaseline46Missing', ...
        'Each state/window matrix must contain NQ=46.');
    peakDen = max(matrix.controllable_peak_residual_mV(baseline), ...
        config.minimum_peak_residual_normalizer_mV);
    iaeDen = max(matrix.IAE_Vs(baseline), ...
        config.minimum_IAE_normalizer_Vs);
    settleBase = matrix.settling_time_s(baseline);
    if ~isfinite(settleBase), settleBase = horizon; end
    settleDen = max(settleBase, config.minimum_settling_normalizer_s);
    locations = find(mask);
    for index = locations.'
        settling = matrix.settling_time_s(index);
        if ~isfinite(settling), settling = horizon; end
        effort = ((matrix.candidate_NQ(index) - config.baseline_nq) / ...
            (config.ton_max - config.ton_min)) ^ 2;
        matrix.objective_peak_component(index) = w.peak_residual * ...
            matrix.controllable_peak_residual_mV(index) / peakDen;
        matrix.objective_IAE_component(index) = w.IAE * ...
            matrix.IAE_Vs(index) / iaeDen;
        matrix.objective_settling_component(index) = w.settling * ...
            settling / settleDen;
        matrix.objective_peak_current_component(index) = ...
            w.peak_current * matrix.maximum_phase_current_A(index) / ...
            config.projected_peak_limit_A;
        matrix.objective_overlap_component(index) = w.overlap * ...
            matrix.overlap_duration_s(index) / horizon;
        matrix.objective_action_effort_component(index) = ...
            w.action_effort * effort;
        if matrix.actual_safe(index)
            matrix.objective_score(index) = ...
                matrix.objective_peak_component(index) + ...
                matrix.objective_IAE_component(index) + ...
                matrix.objective_settling_component(index) + ...
                matrix.objective_peak_current_component(index) + ...
                matrix.objective_overlap_component(index) + ...
                matrix.objective_action_effort_component(index);
        else
            matrix.objective_score(index) = Inf;
        end
    end
end
end

function report = summarizeMatrix(matrix, plan, states, windows, codes, ...
        runKey, modelHash, modelUnchanged, replay, initialPending, options)
implementationFailure = nnz(matrix.result_state == "IMPLEMENTATION_FAIL");
interfaceBypass = nnz(matrix.interface_bypass_detected);
unknown = sum(matrix.unknown_count);
minOffViolation = nnz(~isfinite(matrix.minimum_q_low_ticks) | ...
    matrix.minimum_q_low_ticks < 21);
deadTimeViolation = nnz(~isfinite(matrix.minimum_dead_time_s) | ...
    matrix.minimum_dead_time_s < 8e-9);
shootThrough = nnz(matrix.shoot_through_any);
nonOcpWidthMismatch = 0;
for phase = 1:4
    width = matrix.(sprintf('actual_q_high_ticks_phase%d', phase));
    nonOcpWidthMismatch = nonOcpWidthMismatch + nnz(~matrix.ocp_any & ...
        (~isfinite(width) | width ~= matrix.candidate_NQ));
end
executionPass = height(matrix) == height(plan) && ...
    implementationFailure == 0 && interfaceBypass == 0 && ...
    unknown == 0 && minOffViolation == 0 && ...
    deadTimeViolation == 0 && shootThrough == 0 && ...
    nonOcpWidthMismatch == 0 && modelUnchanged;
report = struct();
report.schema_version = 'i6b1.delayed_matrix.v1';
report.execution_status = ternary(executionPass, ...
    'PASS', 'IMPLEMENTATION_FAIL');
report.scientific_status = 'PENDING_SAFETY_AND_POLICY_ANALYSIS';
report.first_execution_failure = firstMatrixFailure( ...
    height(matrix), height(plan), implementationFailure, ...
    interfaceBypass, unknown, minOffViolation, deadTimeViolation, ...
    shootThrough, nonOcpWidthMismatch, modelUnchanged);
report.first_scientific_failure = 'NONE';
report.smoke = options.Smoke;
report.run_key = runKey;
report.replay_mode = replay.selected_mode;
report.state_count = height(states);
report.windows_ticks = windows;
report.candidate_codes = codes;
report.pair_count = height(plan);
report.completed_pair_count = height(matrix);
report.i6b1_case_reuse_count = nnz(~initialPending);
report.new_simulation_count = nnz(initialPending);
report.elapsed_s_total = sum(matrix.elapsed_s);
report.implementation_failure_count = implementationFailure;
report.posthoc_safety_failure_count = nnz(~matrix.actual_safe);
report.interface_bypass_count = interfaceBypass;
report.unknown_count = unknown;
report.ocp_pair_count = nnz(matrix.ocp_any);
report.shoot_through_count = shootThrough;
report.min_off_violation_count = minOffViolation;
report.dead_time_violation_count = deadTimeViolation;
report.non_ocp_q_high_width_mismatch_count = nonOcpWidthMismatch;
report.minimum_q_low_ticks_observed = min(matrix.minimum_q_low_ticks);
report.minimum_dead_time_s_observed = min(matrix.minimum_dead_time_s);
delayFields = "decision_to_latch_ticks_phase" + string(1:4);
delays = matrix{:, cellstr(delayFields)};
report.decision_to_latch_ticks_min = min(delays, [], 'all');
report.decision_to_latch_ticks_median = median(delays, 'all');
report.decision_to_latch_ticks_max = max(delays, [], 'all');
report.model_sha256 = modelHash;
report.model_identity_unchanged = modelUnchanged;
report.generated_utc = utcNow();
report.pass = executionPass;
end

function token = firstMatrixFailure(actual, expected, implementation, ...
        bypass, unknown, off, dead, shoot, width, model)
if actual ~= expected
    token = 'POST_TRIGGER_PAIR_COUNT_MISMATCH';
elseif implementation > 0
    token = 'POST_TRIGGER_PAIR_IMPLEMENTATION_FAILURE';
elseif bypass > 0
    token = 'POST_TRIGGER_INTERFACE_BYPASS';
elseif unknown > 0
    token = 'POST_TRIGGER_UNKNOWN_VALUE';
elseif off > 0
    token = 'POST_TRIGGER_MINIMUM_OFF_VIOLATION';
elseif dead > 0
    token = 'POST_TRIGGER_DEAD_TIME_VIOLATION';
elseif shoot > 0
    token = 'POST_TRIGGER_SHOOT_THROUGH';
elseif width > 0
    token = 'POST_TRIGGER_Q_HIGH_WIDTH_MISMATCH';
elseif ~model
    token = 'FROZEN_MODEL_IDENTITY_CHANGED';
else
    token = 'NONE';
end
end

function row = emptyMatrixRow()
row = struct('pair_id', "", 'state_id', "", 'group_id', "", ...
    'transition_group', "", 'split', "", 'direction', "", ...
    'initial_load_A', 0, 'final_load_A', 0, 'slew_A_per_us', 0, ...
    'window_ticks', 0, 'window_ns', 0, 'candidate_NQ', 0, ...
    'event_time_s', 0, 'decision_time_s', 0, 'stop_time_s', 0, ...
    'first_peak_deviation_mV', 0, 'architecture_LB_mV', 0, ...
    'controllable_peak_residual_mV', 0, 'IAE_Vs', 0, ...
    'settling_time_s', NaN, 'maximum_phase_current_A', 0, ...
    'overlap_duration_s', 0, 'ocp_any', false, ...
    'minimum_q_low_ticks', NaN, 'minimum_dead_time_s', NaN, ...
    'shoot_through_any', false, 'interface_bypass_detected', false, ...
    'unknown_count', 0, 'ton_latched1', NaN, 'ton_latched2', NaN, ...
    'ton_latched3', NaN, 'ton_latched4', NaN, ...
    'actual_latch_time_phase1', NaN, ...
    'actual_latch_time_phase2', NaN, ...
    'actual_latch_time_phase3', NaN, ...
    'actual_latch_time_phase4', NaN, ...
    'decision_to_latch_ticks_phase1', NaN, ...
    'decision_to_latch_ticks_phase2', NaN, ...
    'decision_to_latch_ticks_phase3', NaN, ...
    'decision_to_latch_ticks_phase4', NaN, ...
    'actual_q_high_ticks_phase1', NaN, ...
    'actual_q_high_ticks_phase2', NaN, ...
    'actual_q_high_ticks_phase3', NaN, ...
    'actual_q_high_ticks_phase4', NaN, ...
    'latch_boundary_legal_phase1', false, ...
    'latch_boundary_legal_phase2', false, ...
    'latch_boundary_legal_phase3', false, ...
    'latch_boundary_legal_phase4', false, ...
    'observation_window_charge_deficit_C', 0, ...
    'observation_window_charge_excess_C', 0, ...
    'Vout_at_decision', 0, ...
    'Vout_delta_during_observation_mV', 0, ...
    'iave_delta_during_observation_A', 0, ...
    'actual_safe', false, 'result_state', "", ...
    'objective_peak_component', NaN, ...
    'objective_IAE_component', NaN, ...
    'objective_settling_component', NaN, ...
    'objective_peak_current_component', NaN, ...
    'objective_overlap_component', NaN, ...
    'objective_action_effort_component', NaN, ...
    'objective_score', NaN, 'request_hash', "", ...
    'xsim_case_hash', "", 'case_mat_sha256', "", 'elapsed_s', NaN);
end

function [deficit, excess] = observationCharge(logs, startTime, stopTime)
if stopTime <= startTime
    deficit = 0;
    excess = 0;
    return
end
[loadTime, loadA] = cleanScalar(logs.get('i6a_physical_load').Values);
grid = unique([startTime; loadTime(loadTime >= startTime & ...
    loadTime <= stopTime); stopTime]);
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

function value = measureMinimumQLowTicks(logs, startTime, stopTime, ts)
widths = zeros(0, 1);
for phase = 1:4
    [time, q] = cleanScalar(logs.get(sprintf('dcot_q%d', phase)).Values);
    high = q > 0.5;
    falls = time(find(high(1:end-1) & ~high(2:end)) + 1);
    rises = time(find(~high(1:end-1) & high(2:end)) + 1);
    for index = 1:numel(falls)
        nextRise = rises(find(rises > falls(index), 1, 'first'));
        if ~isempty(nextRise) && falls(index) >= startTime && ...
                nextRise <= stopTime
            widths(end + 1, 1) = round((nextRise - falls(index)) / ts); %#ok<AGROW>
        end
    end
end
if isempty(widths), value = NaN; else, value = min(widths); end
end

function value = measureDeadTime(qh, ql, startTime, stopTime)
qhHigh = qh.value > 0.5;
qlHigh = ql.value > 0.5;
qhRise = qh.time(find(~qhHigh(1:end-1) & qhHigh(2:end)) + 1);
qhFall = qh.time(find(qhHigh(1:end-1) & ~qhHigh(2:end)) + 1);
qlRise = ql.time(find(~qlHigh(1:end-1) & qlHigh(2:end)) + 1);
qlFall = ql.time(find(qlHigh(1:end-1) & ~qlHigh(2:end)) + 1);
gaps = zeros(0, 1);
for time = qhFall.'
    next = qlRise(find(qlRise >= time, 1, 'first'));
    if ~isempty(next) && time >= startTime && next <= stopTime
        gaps(end + 1, 1) = next - time; %#ok<AGROW>
    end
end
for time = qlFall.'
    next = qhRise(find(qhRise >= time, 1, 'first'));
    if ~isempty(next) && time >= startTime && next <= stopTime
        gaps(end + 1, 1) = next - time; %#ok<AGROW>
    end
end
if isempty(gaps), value = NaN; else, value = min(gaps); end
end

function result = anyWindowNonzero(series, startTime, stopTime)
[time, value] = cleanMatrix(series);
mask = time >= startTime & time <= stopTime;
result = any(value(mask, :) ~= 0, 'all');
end

function count = countUnknown(logs, startTime, stopTime)
names = string(logs.getElementNames);
count = 0;
for name = names.'
    values = logs.get(char(name)).Values;
    if ~isa(values, 'timeseries'), continue; end
    [time, value] = cleanMatrix(values);
    mask = time >= startTime & time <= stopTime;
    count = count + nnz(~isfinite(value(mask, :)));
end
end

function value = settlingTime(time, signal, eventTime, rampEnd, stopTime, band)
mask = time >= rampEnd & time <= stopTime;
localTime = time(mask);
localSignal = signal(mask);
outside = find(abs(localSignal - 1) > band, 1, 'last');
if isempty(outside)
    value = max(0, rampEnd - eventTime);
elseif outside < numel(localTime)
    value = localTime(outside + 1) - eventTime;
else
    value = NaN;
end
end

function [timeWindow, valueWindow] = intervalData(time, value, startTime, stopTime)
tolerance = max(64 * eps(max(abs(time))), 2 * median(diff(time)));
assert(startTime >= time(1) - tolerance && ...
    stopTime <= time(end) + tolerance, ...
    'i6b1:MatrixWindowOutOfRange', ...
    'Transient analysis window lies outside a logged signal.');
startTime = max(startTime, time(1));
stopTime = min(stopTime, time(end));
inside = time > startTime & time < stopTime;
timeWindow = [startTime; time(inside); stopTime];
valueWindow = [interp1(time, value, startTime, 'linear'); ...
    value(inside); interp1(time, value, stopTime, 'linear')];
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

function configureFileGeneration(paths, runKey)
root = fullfile(paths.case_bank_dir, 'simulink_cache', ...
    ['matrix_' runKey(1:16)]);
Simulink.fileGenControl('set', CacheFolder=fullfile(root, 'cache'), ...
    CodeGenFolder=fullfile(root, 'codegen'), createDir=true);
end

function output = cleanScalarStruct(series)
[output.time, output.value] = cleanScalar(series);
end

function [time, value] = cleanScalar(series)
[time, matrix] = cleanMatrix(series);
assert(size(matrix, 2) == 1, 'i6b1:MatrixSignalNotScalar', ...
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
    'i6b1:MatrixInvalidTimeAxis', ...
    'A logged signal has an invalid time axis.');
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
pass = strcmpi(left.sha256, right.sha256) && left.bytes == right.bytes;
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
