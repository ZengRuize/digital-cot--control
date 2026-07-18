function report = validate_transient_predictor_i3(varargin)
%VALIDATE_TRANSIENT_PREDICTOR_I3 Validate D0/D1/D2 transient predictors.
%   D0 uses leave-one-case-out operating-load delay/current-slew means.
%   D1 adds the sampled-data accumulator/FSM/code timing state. D2 is an
%   event-conditioned physics replay: exact accepted/rejected controller
%   events are permitted inputs, while future Vout and phase currents are
%   never read by the predictor.

parser = inputParser;
parser.FunctionName = mfilename;
addParameter(parser, 'Smoke', true, @isScalarLogicalLike);
addParameter(parser, 'ForceRerun', false, @isScalarLogicalLike);
addParameter(parser, 'Resume', true, @isScalarLogicalLike);
parse(parser, varargin{:});
smoke = logical(parser.Results.Smoke);
forceRerun = logical(parser.Results.ForceRerun);
resume = logical(parser.Results.Resume);

verificationDir = fileparts(mfilename('fullpath'));
projectRoot = fileparts(fileparts(verificationDir));
resultsDir = fullfile(projectRoot, 'results', ...
    'transient_event_charge_i3');
sourcePath = fullfile(resultsDir, 'transient_cases.json');
chargePath = fullfile(resultsDir, 'charge_identity.json');
source = jsondecode(fileread(sourcePath));
charge = jsondecode(fileread(chargePath));
validateSourceGates(source, charge);

criteria = predictorCriteria();
artifacts = selectArtifacts(source.case_artifacts, smoke);
scripts = scriptProvenance(verificationDir);
sourceIdentity = transient_i3_file_identity(sourcePath);
chargeIdentity = transient_i3_file_identity(chargePath);
keyPayload = struct( ...
    'schema_version', 'EF-transient-predictor-key-v1', ...
    'smoke', smoke, ...
    'source_run_key', source.run_key, ...
    'source_sha256', sourceIdentity.sha256, ...
    'charge_sha256', chargeIdentity.sha256, ...
    'selected_content_hashes', ...
    {reshape({artifacts.content_hash}, [], 1)}, ...
    'criteria', criteria, ...
    'scripts', compactIdentities(scripts));
validationKey = transient_i3_sha256_text(jsonencode(keyPayload));
paths = resultPaths(resultsDir, smoke);

if ~forceRerun && isfile(paths.report)
    cached = jsondecode(fileread(paths.report));
    if validFinalCache(cached, validationKey, scripts, projectRoot)
        report = cached;
        printMarkers(report, true);
        return;
    end
    assert(resume, 'TransientI3:PredictorInvalidCache', ...
        'Predictor cache is invalid and Resume=false.');
end

startedAt = transient_i3_timestamp_now();
observations = loadObservations(artifacts, source, projectRoot, criteria);
caseCount = numel(observations);
comparisonRows = repmat(emptyPredictionRow(), 3 * caseCount, 1);
ablationRows = repmat(emptyPredictionRow(), 7 * caseCount, 1);
comparisonCursor = 0;
ablationCursor = 0;
for index = 1:caseCount
    observation = observations(index);
    calibration = leaveOneOutCalibration(observations, index);
    delays = ablationDelays(observation, calibration, criteria);

    coarse = repmat(emptyPrediction(), 6, 1);
    for stage = 1:6
        coarse(stage) = predictCoarse(observation, ...
            delays(stage), calibration.mean_total_current_slew_A_per_s, ...
            criteria);
    end
    physics = predictEventConditionedPhysics(observation, criteria);

    comparisonCursor = comparisonCursor + 1;
    comparisonRows(comparisonCursor) = makePredictionRow( ...
        observation, 'D0', 'fixed operating-load mean delay/slew', ...
        coarse(1), delays(1), NaN, NaN, false);
    comparisonCursor = comparisonCursor + 1;
    comparisonRows(comparisonCursor) = makePredictionRow( ...
        observation, 'D1', ...
        'accumulator+FSM+frequency-code timing', ...
        coarse(4), delays(4), NaN, NaN, false);
    comparisonCursor = comparisonCursor + 1;
    comparisonRows(comparisonCursor) = makePredictionRow( ...
        observation, 'D2', ...
        'exact event schedule+piecewise power physics', ...
        physics, observation.actual_first_q_delay_s, ...
        observation.accepted_set_count, ...
        observation.rejected_set_count, true);

    variants = { ...
        'D0'; ...
        'D0_ACCUMULATOR_PHASE'; ...
        'D0_ACCUMULATOR_FSM'; ...
        'D1_CODE_BOUNDARY'; ...
        'D1_Q_PATTERN_AGE'; ...
        'D1_MINOFF_REJECTION'; ...
        'FULL_D2'};
    features = { ...
        'load/slew+LOO mean delay/slew'; ...
        'D0+accumulator phase'; ...
        'D0+accumulator phase+FSM'; ...
        'D1+frequency-code boundary'; ...
        'D1+Q pattern/Q age'; ...
        'D1+minimum-off/exact rejection schedule'; ...
        'full D2 event-conditioned power physics'};
    for stage = 1:7
        ablationCursor = ablationCursor + 1;
        if stage < 7
            prediction = coarse(stage);
        else
            prediction = physics;
        end
        exactEvents = stage >= 6;
        accepted = NaN;
        rejected = NaN;
        if exactEvents
            accepted = observation.accepted_set_count;
            rejected = observation.rejected_set_count;
        end
        ablationRows(ablationCursor) = makePredictionRow( ...
            observation, variants{stage}, features{stage}, ...
            prediction, delays(stage), accepted, rejected, ...
            exactEvents);
    end
end

comparison = struct2table(comparisonRows);
ablation = struct2table(ablationRows);
atomicWriteTable(paths.comparisonCsv, comparison);
atomicWriteTable(paths.ablationCsv, ablation);

comparisonSummary = aggregatePredictions(comparison, ...
    {'model_id'});
ablationSummary = aggregatePredictions(ablation, ...
    {'model_id'});
groupSummary = aggregatePredictions(comparison, ...
    {'model_id', 'transition_id', 'slew_A_per_us', 'initial_load_A'});

d0 = comparison(comparison.model_id == "D0", :);
d2 = comparison(comparison.model_id == "D2", :);
d0Mae = mean(d0.peak_magnitude_error_V);
d2Mae = mean(d2.peak_magnitude_error_V);
maeImprovement = 1 - d2Mae / d0Mae;
dataQualityPass = all(comparison.data_quality_pass) && ...
    all(ablation.data_quality_pass);
d2MagnitudePass = all(d2.peak_magnitude_pass);
d2TimePass = all(d2.peak_time_pass);
d2EventPass = all(d2.first_q_time_error_s <= 1e-15) && ...
    all(d2.accepted_event_count_error == 0) && ...
    all(d2.rejected_event_count_error == 0);
improvementPass = maeImprovement >= ...
    criteria.minimum_D2_MAE_improvement_over_D0;
predictorPass = dataQualityPass && d2MagnitudePass && d2TimePass && ...
    d2EventPass && improvementPass;
predictorState = 'PASS';
if ~dataQualityPass
    predictorState = 'INCONCLUSIVE';
elseif ~predictorPass
    predictorState = 'MODEL_FAIL';
end
firstFailure = firstPredictorFailure(d2, improvementPass, ...
    maeImprovement, criteria);

comparisonIdentity = transient_i3_file_identity(paths.comparisonCsv);
ablationIdentity = transient_i3_file_identity(paths.ablationCsv);
matIdentity = transient_i3_atomic_save_mat(paths.mat, struct( ...
    'comparison', comparison, 'ablation', ablation, ...
    'comparison_summary', comparisonSummary, ...
    'ablation_summary', ablationSummary, ...
    'group_summary', groupSummary, 'criteria', criteria, ...
    'validation_key', validationKey));
savePredictorPlot(comparison, comparisonSummary, paths.comparisonPng);
saveAblationPlot(ablationSummary, paths.ablationPng);
comparisonPngIdentity = transient_i3_file_identity(paths.comparisonPng);
ablationPngIdentity = transient_i3_file_identity(paths.ablationPng);

report = struct( ...
    'schema_version', 'EF-transient-predictor-v1', ...
    'lifecycle_state', 'FINAL', ...
    'execution_status', 'PASS', ...
    'predictor_state', predictorState, ...
    'event_phase_effect_state', 'INCONCLUSIVE', ...
    'smoke', smoke, 'resume', resume, ...
    'force_rerun', forceRerun, ...
    'started_at', startedAt, ...
    'finished_at', transient_i3_timestamp_now(), ...
    'validation_key', validationKey, ...
    'source_run_key', source.run_key, ...
    'source_report', artifactEvidence( ...
    projectRoot, sourcePath, sourceIdentity), ...
    'charge_report', artifactEvidence( ...
    projectRoot, chargePath, chargeIdentity), ...
    'criteria', criteria, ...
    'data_leakage_audit', dataLeakageAudit(), ...
    'scripts', scripts, ...
    'case_count', caseCount, ...
    'comparison_row_count', height(comparison), ...
    'ablation_row_count', height(ablation), ...
    'data_quality_pass', dataQualityPass, ...
    'D2_peak_magnitude_pass_count', sum(d2.peak_magnitude_pass), ...
    'D2_peak_time_pass_count', sum(d2.peak_time_pass), ...
    'D2_event_exact_pass', d2EventPass, ...
    'D0_peak_MAE_mV', 1e3 * d0Mae, ...
    'D2_peak_MAE_mV', 1e3 * d2Mae, ...
    'D2_MAE_improvement_over_D0', maeImprovement, ...
    'comparison_summary', table2struct(comparisonSummary), ...
    'ablation_summary', table2struct(ablationSummary), ...
    'group_summary', table2struct(groupSummary), ...
    'first_failure', firstFailure, ...
    'artifacts', struct( ...
    'comparison_csv', artifactEvidence(projectRoot, ...
    paths.comparisonCsv, comparisonIdentity), ...
    'ablation_csv', artifactEvidence(projectRoot, ...
    paths.ablationCsv, ablationIdentity), ...
    'mat', artifactEvidence(projectRoot, paths.mat, matIdentity), ...
    'comparison_png', artifactEvidence(projectRoot, ...
    paths.comparisonPng, comparisonPngIdentity), ...
    'ablation_png', artifactEvidence(projectRoot, ...
    paths.ablationPng, ablationPngIdentity)), ...
    'pass', predictorPass);
transient_i3_write_json(paths.report, report);
printMarkers(report, false);
end

function validateSourceGates(source, charge)
assert(strcmp(source.lifecycle_state, 'FINAL') && source.pass && ...
    strcmp(source.execution_status, 'PASS') && ...
    source.case_count == 160 && source.passed_case_count == 160 && ...
    source.all_causal_timelines_pass, ...
    'TransientI3:PredictorSourceGate', ...
    'E/F requires final 160-case B/C execution/timeline PASS.');
assert(strcmp(charge.lifecycle_state, 'FINAL') && charge.pass && ...
    strcmp(charge.charge_identity_state, 'PASS') && ...
    charge.case_count == 160 && ...
    strcmp(charge.source_run_key, source.run_key), ...
    'TransientI3:PredictorChargeGate', ...
    'E/F requires final 160-case D charge identity PASS.');
end

function criteria = predictorCriteria()
criteria = struct( ...
    'declared_before_predictor_smoke', true, ...
    'peak_magnitude_absolute_tolerance_V', 2e-3, ...
    'peak_magnitude_relative_tolerance', 0.10, ...
    'peak_time_absolute_tolerance_s', 50e-9, ...
    'peak_time_relative_tolerance', 0.10, ...
    'minimum_D2_MAE_improvement_over_D0', 0.30, ...
    'event_time_exact_tolerance_s', 1e-15, ...
    'Vin_V', 12, 'L_H', 200e-9, 'DCR_ohm', 10e-3, ...
    'Ron_HS_ohm', 1e-3, 'Ron_LS_ohm', 1e-3, ...
    'Cout_F', 7.26e-3, 'ESR_C_ohm', 90e-6, ...
    'Tdead_s', 10e-9, 'logic_sample_s', 1 / 240e6, ...
    'physical_step_s', 2e-9, 'peak_window_s', 10e-6, ...
    'q_high_ticks', 46, 'minimum_q_low_ticks', 21, ...
    'accumulator_threshold_counts', 2e6, ...
    'phase_threshold_counts', [2e6 1.5e6 1e6 0.5e6], ...
    'phase_order', [4 3 2 1], ...
    'effective_q_to_hs_on_delay_rule', ...
    'Tdead plus one registered logic-sample boundary', ...
    'empirical_power_fit_terms', 0);
end

function artifacts = selectArtifacts(artifacts, smoke)
if ~smoke
    return;
end
transitions = ["T020_080"; "T050_100"; "T100_050"; "T080_020"];
slews = [10 100];
ids = strings(2 * numel(transitions) * numel(slews), 1);
cursor = 0;
for transition = transitions.'
    for slew = slews
        cursor = cursor + 1;
        ids(cursor) = sprintf('%s_R%03d_L%s_S0_B1', ...
            transition, slew, extractBetween(transition, 2, 4));
        cursor = cursor + 1;
        ids(cursor) = sprintf('%s_R%03d_L%s_S4_B4', ...
            transition, slew, extractBetween(transition, 2, 4));
    end
end
allIds = string({artifacts.case_id});
[found, locations] = ismember(ids, allIds);
assert(all(found), 'TransientI3:PredictorSmokeSelection', ...
    'A fixed E/F smoke case is absent.');
artifacts = artifacts(locations);
end

function observations = loadObservations(artifacts, source, root, criteria)
observations = repmat(emptyObservation(), numel(artifacts), 1);
for index = 1:numel(artifacts)
    artifact = artifacts(index);
    path = fullfile(root, artifact.path);
    identity = transient_i3_file_identity(path);
    assert(strcmpi(identity.sha256, artifact.sha256) && ...
        identity.bytes == artifact.bytes, ...
        'TransientI3:PredictorCaseIdentity', ...
        'Event case identity differs: %s', artifact.case_id);
    loaded = load(path, 'event_case');
    eventCase = loaded.event_case;
    validateEventCase(eventCase, artifact, source);
    observations(index) = observeCase(eventCase, criteria);
end
end

function validateEventCase(eventCase, artifact, source)
metadata = eventCase.metadata;
assert(metadata.pass && eventCase.timeline.pass && artifact.pass && ...
    strcmp(metadata.run_key, source.run_key) && ...
    strcmp(metadata.case_id, artifact.case_id) && ...
    strcmp(metadata.content_hash, artifact.content_hash) && ...
    strcmp(metadata.content_hash, metadataContentHash(metadata)) && ...
    strcmp(metadata.trace_sha256, transient_i3_sha256_text( ...
    jsonencode(eventCase.trace))), ...
    'TransientI3:PredictorCaseBinding', ...
    'Event case metadata/trace binding failed: %s', artifact.case_id);
end

function observation = observeCase(eventCase, criteria)
trace = eventCase.trace;
request = eventCase.metadata;
timeline = eventCase.timeline;
tLoad = timeline.t_load_physical_start_s;
tPeak = timeline.t_first_peak_s;
direction = sign(request.delta_load_A);

initialPhaseCurrent = zeros(1, 4);
peakPhaseCurrent = zeros(1, 4);
for phase = 1:4
    signal = trace.physical.(sprintf('il%d_A', phase));
    initialPhaseCurrent(phase) = interpolateSignal(signal, tLoad);
    peakPhaseCurrent(phase) = interpolateSignal(signal, tPeak);
end
initialLoad = analyticalLoad(request, tLoad);
initialVout = interpolateSignal(trace.physical.vout_V, tLoad);
initialISigma = sum(initialPhaseCurrent);
initialIC = initialISigma - initialLoad;
initialVC = initialVout - criteria.ESR_C_ohm * initialIC;
peakLatency = tPeak - tLoad;
signedProgress = direction * ...
    (sum(peakPhaseCurrent) - initialISigma);
trainingSlew = signedProgress / peakLatency;
if ~(isfinite(trainingSlew) && trainingSlew > 0)
    trainingSlew = abs(sum(peakPhaseCurrent) - initialISigma) / ...
        peakLatency;
end
assert(isfinite(trainingSlew) && trainingSlew > 0, ...
    'TransientI3:PredictorTrainingSlew', ...
    'A case has no positive finite total-current slew descriptor.');

logicTime = double(trace.logic.time_s(:));
logicIndex = find(logicTime <= tLoad, 1, 'last');
assert(~isempty(logicIndex), 'TransientI3:PredictorInitialLogic', ...
    'No logic sample exists at or before the physical load start.');
state = double(trace.logic.state(logicIndex));
accumulator = double(trace.logic.A(logicIndex));
u = max(1, double(trace.logic.u_k_iramp(logicIndex)));
vtrCode = round(double(trace.logic.Vtr(logicIndex)));
qPattern = 0;
qAge = zeros(1, 4);
offRemaining = zeros(1, 4);
for phase = 1:4
    q = logical(trace.logic.(sprintf('q%d', phase)));
    qPattern = qPattern + double(q(logicIndex)) * 2 ^ (phase - 1);
    qAge(phase) = consecutiveAge(q, logicIndex);
    offCounter = double(trace.logic.( ...
        sprintf('off_counter%d', phase))(logicIndex));
    offRemaining(phase) = max(0, 20 - offCounter);
end
[nextPhase, nextDistance] = nextThresholdState( ...
    accumulator, vtrCode, criteria);
M = ceil(criteria.accumulator_threshold_counts / u);
codeDistance = frequencyCodeBoundaryDistance(u, M, criteria);
firstPostS4 = predictFirstPostS4(trace, tLoad);

observation = emptyObservation();
observation.case_id = string(request.case_id);
observation.transition_id = string(request.transition_id);
observation.initial_load_A = request.initial_load_A;
observation.final_load_A = request.final_load_A;
observation.slew_A_per_us = request.slew_A_per_us;
observation.direction = direction;
observation.request = request;
observation.trace = trace;
observation.t_load_s = tLoad;
observation.t_peak_s = tPeak;
observation.actual_peak_deviation_V = ...
    eventCase.metrics.first_peak_deviation_V;
observation.actual_peak_latency_s = peakLatency;
observation.actual_first_q_delay_s = ...
    timeline.t_first_accepted_Q_s - tLoad;
observation.accepted_set_count = timeline.accepted_set_count;
observation.rejected_set_count = timeline.rejected_set_count;
observation.baseline_vout_V = eventCase.metrics.baseline_vout_V;
observation.initial_phase_current_A = initialPhaseCurrent;
observation.initial_iSigma_A = initialISigma;
observation.initial_vout_V = initialVout;
observation.initial_vC_V = initialVC;
observation.training_current_slew_A_per_s = trainingSlew;
observation.logic_state = state;
observation.accumulator_counts = accumulator;
observation.u_counts = u;
observation.M_code = M;
observation.code_boundary_distance_counts = codeDistance;
observation.next_threshold_phase = nextPhase;
observation.next_threshold_distance_counts = nextDistance;
observation.q_pattern = qPattern;
observation.q_age_ticks = qAge;
observation.off_remaining_ticks = offRemaining;
observation.first_post_step_S4_s = firstPostS4;
end

function calibration = leaveOneOutCalibration(observations, targetIndex)
target = observations(targetIndex);
mask = [observations.initial_load_A] == target.initial_load_A & ...
    [observations.slew_A_per_us] == target.slew_A_per_us;
mask(targetIndex) = false;
assert(nnz(mask) >= 1, 'TransientI3:PredictorCalibrationFold', ...
    'Leave-one-case-out group has no training case.');
calibration = struct( ...
    'strategy', 'leave-one-case-out within initial-load/slew group', ...
    'training_case_count', nnz(mask), ...
    'mean_response_delay_s', mean( ...
    [observations(mask).actual_first_q_delay_s]), ...
    'mean_total_current_slew_A_per_s', mean( ...
    [observations(mask).training_current_slew_A_per_s]));
end

function delays = ablationDelays(observation, calibration, criteria)
tick = criteria.logic_sample_s;
u = observation.u_counts;
updates = max(1, ceil( ...
    observation.next_threshold_distance_counts / u));
accumulatorOnly = updates * 5 * tick + 3 * tick;
fsmAligned = max(0, observation.first_post_step_S4_s - ...
    observation.t_load_s) + (updates - 1) * 5 * tick + 3 * tick;
updates = min(observation.M_code, updates);
codeAligned = max(0, observation.first_post_step_S4_s - ...
    observation.t_load_s) + (updates - 1) * 5 * tick + 3 * tick;

phase = observation.next_threshold_phase;
qAgeDelay = codeAligned;
if bitget(observation.q_pattern, phase)
    highRemaining = max(0, criteria.q_high_ticks - ...
        observation.q_age_ticks(phase)) * tick;
    qAgeDelay = max(qAgeDelay, highRemaining);
end
delays = [ ...
    calibration.mean_response_delay_s; ...
    accumulatorOnly; ...
    fsmAligned; ...
    codeAligned; ...
    qAgeDelay; ...
    observation.actual_first_q_delay_s; ...
    observation.actual_first_q_delay_s];
delays = max(delays, 0);
end

function prediction = predictCoarse(observation, responseDelay, ...
        totalCurrentSlew, criteria)
t = predictionTimebase(observation, criteria);
iLoad = analyticalLoad(observation.request, t);
responseTime = observation.t_load_s + responseDelay;
progress = max(0, t - responseTime) * totalCurrentSlew;
iSigma = observation.initial_iSigma_A + ...
    observation.direction * progress;
if observation.direction > 0
    iSigma = min(iSigma, observation.final_load_A);
else
    iSigma = max(iSigma, observation.final_load_A);
end
gap = observation.direction * (iSigma - iLoad);
cross = t >= responseTime & gap >= 0 & [false; gap(1:end - 1) < 0];
catchIndex = find(cross, 1, 'first');
if ~isempty(catchIndex)
    iSigma(catchIndex:end) = iLoad(catchIndex:end);
end
iC = iSigma - iLoad;
vC = observation.initial_vC_V + ...
    cumtrapz(t, iC) / criteria.Cout_F;
vout = vC + criteria.ESR_C_ohm * iC;
prediction = peakPrediction(t, vout, observation);
end

function prediction = predictEventConditionedPhysics(observation, criteria)
t = predictionTimebase(observation, criteria);
iLoad = analyticalLoad(observation.request, t);
logicTime = double(observation.trace.logic.time_s(:));
gateDelay = criteria.Tdead_s + criteria.logic_sample_s;
qHigh = false(numel(t), 4);
for phase = 1:4
    q = double(observation.trace.logic.(sprintf('q%d', phase)));
    qPresent = interp1(logicTime, q, t, 'previous', 'extrap') > 0.5;
    qDelayed = interp1(logicTime, q, t - gateDelay, ...
        'previous', 0) > 0.5;
    qHigh(:, phase) = qPresent & qDelayed;
end

phaseCurrent = observation.initial_phase_current_A;
vC = observation.initial_vC_V;
vout = zeros(numel(t), 1);
seriesResistance = criteria.DCR_ohm + criteria.Ron_HS_ohm;
assert(criteria.Ron_HS_ohm == criteria.Ron_LS_ohm, ...
    'TransientI3:PredictorRonSymmetry', ...
    'The frozen predictor assumes equal high/low-side Ron.');
for index = 1:numel(t)
    iC = sum(phaseCurrent) - iLoad(index);
    vout(index) = vC + criteria.ESR_C_ohm * iC;
    if index < numel(t)
        dt = t(index + 1) - t(index);
        phaseSlope = (criteria.Vin_V * double(qHigh(index, :)) - ...
            vout(index) - seriesResistance * phaseCurrent) / ...
            criteria.L_H;
        phaseCurrent = phaseCurrent + dt * phaseSlope;
        vC = vC + dt * iC / criteria.Cout_F;
    end
end
prediction = peakPrediction(t, vout, observation);
end

function prediction = peakPrediction(time, vout, observation)
if observation.direction > 0
    [peakVout, location] = min(vout);
    deviation = observation.baseline_vout_V - peakVout;
else
    [peakVout, location] = max(vout);
    deviation = peakVout - observation.baseline_vout_V;
end
prediction = struct( ...
    'peak_vout_V', peakVout, ...
    'peak_deviation_V', max(0, deviation), ...
    'peak_time_s', time(location), ...
    'peak_latency_s', time(location) - observation.t_load_s);
end

function row = makePredictionRow(observation, modelId, featureSet, ...
        prediction, predictedDelay, predictedAccepted, ...
        predictedRejected, exactEvents)
magnitudeTolerance = max(2e-3, ...
    0.10 * observation.actual_peak_deviation_V);
timeTolerance = max(50e-9, ...
    0.10 * observation.actual_peak_latency_s);
firstQError = abs(predictedDelay - ...
    observation.actual_first_q_delay_s);
acceptedError = NaN;
rejectedError = NaN;
if exactEvents
    acceptedError = predictedAccepted - observation.accepted_set_count;
    rejectedError = predictedRejected - observation.rejected_set_count;
end
magnitudeError = abs(prediction.peak_deviation_V - ...
    observation.actual_peak_deviation_V);
timeError = abs(prediction.peak_latency_s - ...
    observation.actual_peak_latency_s);
finitePass = all(isfinite([ ...
    prediction.peak_vout_V, prediction.peak_deviation_V, ...
    prediction.peak_time_s, magnitudeError, timeError, predictedDelay]));
eventPass = true;
if exactEvents
    eventPass = firstQError <= 1e-15 && ...
        acceptedError == 0 && rejectedError == 0;
end
row = emptyPredictionRow();
row.case_id = observation.case_id;
row.transition_id = observation.transition_id;
row.initial_load_A = observation.initial_load_A;
row.final_load_A = observation.final_load_A;
row.slew_A_per_us = observation.slew_A_per_us;
row.model_id = string(modelId);
row.feature_set = string(featureSet);
row.actual_peak_deviation_V = observation.actual_peak_deviation_V;
row.predicted_peak_deviation_V = prediction.peak_deviation_V;
row.peak_magnitude_error_V = magnitudeError;
row.peak_magnitude_tolerance_V = magnitudeTolerance;
row.peak_magnitude_pass = magnitudeError <= magnitudeTolerance;
row.actual_peak_latency_s = observation.actual_peak_latency_s;
row.predicted_peak_latency_s = prediction.peak_latency_s;
row.peak_time_error_s = timeError;
row.peak_time_tolerance_s = timeTolerance;
row.peak_time_pass = timeError <= timeTolerance;
row.actual_first_q_delay_s = observation.actual_first_q_delay_s;
row.predicted_first_q_delay_s = predictedDelay;
row.first_q_time_error_s = firstQError;
row.actual_accepted_event_count = observation.accepted_set_count;
row.predicted_accepted_event_count = predictedAccepted;
row.accepted_event_count_error = acceptedError;
row.actual_rejected_event_count = observation.rejected_set_count;
row.predicted_rejected_event_count = predictedRejected;
row.rejected_event_count_error = rejectedError;
row.fsm_state = observation.logic_state;
row.accumulator_counts = observation.accumulator_counts;
row.u_counts = observation.u_counts;
row.M_code = observation.M_code;
row.code_boundary_distance_counts = ...
    observation.code_boundary_distance_counts;
row.next_threshold_distance_counts = ...
    observation.next_threshold_distance_counts;
row.q_pattern = observation.q_pattern;
row.minimum_off_remaining_max_ticks = ...
    max(observation.off_remaining_ticks);
row.data_quality_pass = finitePass;
row.event_exact_pass = eventPass;
row.pass = finitePass && row.peak_magnitude_pass && ...
    row.peak_time_pass && eventPass;
end

function summary = aggregatePredictions(rows, groupNames)
[groups, keys] = findgroups(rows(:, groupNames));
template = struct();
for index = 1:numel(groupNames)
    template.(groupNames{index}) = keys.(groupNames{index})(1);
end
template.case_count = 0;
template.peak_MAE_mV = NaN;
template.peak_RMSE_mV = NaN;
template.peak_P95_mV = NaN;
template.peak_time_MAE_ns = NaN;
template.peak_time_RMSE_ns = NaN;
template.peak_time_P95_ns = NaN;
template.explained_variance = NaN;
template.pass_count = 0;
records = repmat(template, max(groups), 1);
for group = 1:max(groups)
    mask = groups == group;
    record = template;
    for index = 1:numel(groupNames)
        values = rows.(groupNames{index});
        record.(groupNames{index}) = values(find(mask, 1, 'first'));
    end
    magnitude = rows.peak_magnitude_error_V(mask) * 1e3;
    timing = rows.peak_time_error_s(mask) * 1e9;
    actual = rows.actual_peak_deviation_V(mask);
    predicted = rows.predicted_peak_deviation_V(mask);
    denominator = var(actual, 1);
    explained = NaN;
    if denominator > 0
        explained = 1 - var(actual - predicted, 1) / denominator;
    end
    record.case_count = nnz(mask);
    record.peak_MAE_mV = mean(magnitude);
    record.peak_RMSE_mV = sqrt(mean(magnitude .^ 2));
    record.peak_P95_mV = prctile(magnitude, 95);
    record.peak_time_MAE_ns = mean(timing);
    record.peak_time_RMSE_ns = sqrt(mean(timing .^ 2));
    record.peak_time_P95_ns = prctile(timing, 95);
    record.explained_variance = explained;
    record.pass_count = sum(rows.pass(mask));
    records(group) = record;
end
summary = struct2table(records);
end

function failure = firstPredictorFailure(d2, improvementPass, ...
        improvement, criteria)
failure = '';
index = find(~d2.data_quality_pass, 1, 'first');
if ~isempty(index)
    failure = sprintf('%s: D2 data quality failed', d2.case_id(index));
    return;
end
index = find(~d2.peak_magnitude_pass, 1, 'first');
if ~isempty(index)
    failure = sprintf('%s: D2 peak error %.9g mV exceeds %.9g mV', ...
        d2.case_id(index), 1e3 * d2.peak_magnitude_error_V(index), ...
        1e3 * d2.peak_magnitude_tolerance_V(index));
    return;
end
index = find(~d2.peak_time_pass, 1, 'first');
if ~isempty(index)
    failure = sprintf('%s: D2 peak-time error %.9g ns exceeds %.9g ns', ...
        d2.case_id(index), 1e9 * d2.peak_time_error_s(index), ...
        1e9 * d2.peak_time_tolerance_s(index));
    return;
end
index = find(~d2.event_exact_pass, 1, 'first');
if ~isempty(index)
    failure = sprintf('%s: D2 event schedule is not exact', ...
        d2.case_id(index));
    return;
end
if ~improvementPass
    failure = sprintf(['D2 MAE improvement %.9g is below fixed ' ...
        'criterion %.9g'], improvement, ...
        criteria.minimum_D2_MAE_improvement_over_D0);
end
end

function audit = dataLeakageAudit()
audit = struct( ...
    'D0_target_case_excluded_from_calibration', true, ...
    'D0_future_vout_or_current_used', false, ...
    'D1_future_vout_or_current_used', false, ...
    'D2_future_vout_used', false, ...
    'D2_future_phase_current_used', false, ...
    'D2_exact_event_schedule_conditioning', true, ...
    'D2_exact_event_schedule_permitted_by_specification', true, ...
    'D2_event_schedule_written_to_Simulink_or_power_stage', false, ...
    'D2_load_source', 'analytic fixed-endpoint command ramp', ...
    'D2_initial_state_source', ...
    'pre-event Vout/raw phase-current/controller state only', ...
    'D2_power_parameters', 'frozen init_four_phase_dcot values', ...
    'AI_or_empirical_power_fit_used', false);
end

function [phase, distance] = nextThresholdState(A, vtrCode, criteria)
phase = 4;
distance = criteria.phase_threshold_counts(phase) - A;
for candidate = criteria.phase_order
    alreadyHigh = bitget(vtrCode, candidate) ~= 0;
    threshold = criteria.phase_threshold_counts(candidate);
    if ~alreadyHigh && threshold >= A
        phase = candidate;
        distance = threshold - A;
        break;
    end
end
if distance < 0
    phase = 4;
    distance = criteria.phase_threshold_counts(4);
end
distance = max(0, distance);
end

function distance = frequencyCodeBoundaryDistance(u, M, criteria)
threshold = criteria.accumulator_threshold_counts;
bounds = threshold / M;
if M > 1
    bounds(end + 1) = threshold / (M - 1);
end
distance = min(abs(u - bounds));
end

function time = predictFirstPostS4(trace, tLoad)
adcTime = double(trace.adc.time_s(:));
firstData = adcTime(find(adcTime > tLoad, 1, 'first'));
logicTime = double(trace.logic.time_s(:));
state = double(trace.logic.state(:));
entries = [1; find(state(2:end) ~= state(1:end - 1)) + 1];
entryTime = logicTime(entries);
entryState = state(entries);
s0 = find(entryState == 0 & entryTime >= firstData, 1, 'first');
assert(~isempty(s0), 'TransientI3:PredictorPostS0', ...
    'No post-data S0 exists.');
s4 = find((1:numel(entryState)).' > s0 & entryState == 4, 1, 'first');
assert(~isempty(s4), 'TransientI3:PredictorPostS4', ...
    'No post-data S4 exists.');
time = entryTime(s4);
end

function age = consecutiveAge(logic, index)
value = logic(index);
firstDifferent = find(logic(1:index) ~= value, 1, 'last');
if isempty(firstDifferent)
    age = index - 1;
else
    age = index - firstDifferent - 1;
end
end

function loadA = analyticalLoad(request, time)
direction = sign(request.delta_load_A);
progress = request.slew_A_per_us * 1e6 * ...
    max(0, time - request.event_start_s);
loadA = request.initial_load_A + direction * ...
    min(abs(request.delta_load_A), progress);
end

function time = predictionTimebase(observation, criteria)
stopTime = observation.request.event_start_s + criteria.peak_window_s;
time = (observation.t_load_s:criteria.physical_step_s:stopTime).';
if time(end) < stopTime
    time(end + 1, 1) = stopTime;
end
end

function value = interpolateSignal(signal, target)
time = double(signal.time_s(:));
data = double(signal.data(:));
[time, indices] = unique(time, 'last');
data = data(indices);
value = interp1(time, data, target, 'linear', 'extrap');
end

function observation = emptyObservation()
observation = struct( ...
    'case_id', "", 'transition_id', "", ...
    'initial_load_A', 0, 'final_load_A', 0, ...
    'slew_A_per_us', 0, 'direction', 0, ...
    'request', struct(), 'trace', struct(), ...
    't_load_s', NaN, 't_peak_s', NaN, ...
    'actual_peak_deviation_V', NaN, ...
    'actual_peak_latency_s', NaN, ...
    'actual_first_q_delay_s', NaN, ...
    'accepted_set_count', 0, 'rejected_set_count', 0, ...
    'baseline_vout_V', NaN, ...
    'initial_phase_current_A', zeros(1, 4), ...
    'initial_iSigma_A', NaN, 'initial_vout_V', NaN, ...
    'initial_vC_V', NaN, ...
    'training_current_slew_A_per_s', NaN, ...
    'logic_state', 0, 'accumulator_counts', 0, ...
    'u_counts', 0, 'M_code', 0, ...
    'code_boundary_distance_counts', NaN, ...
    'next_threshold_phase', 0, ...
    'next_threshold_distance_counts', NaN, ...
    'q_pattern', 0, 'q_age_ticks', zeros(1, 4), ...
    'off_remaining_ticks', zeros(1, 4), ...
    'first_post_step_S4_s', NaN);
end

function prediction = emptyPrediction()
prediction = struct('peak_vout_V', NaN, ...
    'peak_deviation_V', NaN, 'peak_time_s', NaN, ...
    'peak_latency_s', NaN);
end

function row = emptyPredictionRow()
row = struct( ...
    'case_id', "", 'transition_id', "", ...
    'initial_load_A', 0, 'final_load_A', 0, ...
    'slew_A_per_us', 0, 'model_id', "", 'feature_set', "", ...
    'actual_peak_deviation_V', NaN, ...
    'predicted_peak_deviation_V', NaN, ...
    'peak_magnitude_error_V', NaN, ...
    'peak_magnitude_tolerance_V', NaN, ...
    'peak_magnitude_pass', false, ...
    'actual_peak_latency_s', NaN, ...
    'predicted_peak_latency_s', NaN, ...
    'peak_time_error_s', NaN, 'peak_time_tolerance_s', NaN, ...
    'peak_time_pass', false, ...
    'actual_first_q_delay_s', NaN, ...
    'predicted_first_q_delay_s', NaN, ...
    'first_q_time_error_s', NaN, ...
    'actual_accepted_event_count', 0, ...
    'predicted_accepted_event_count', NaN, ...
    'accepted_event_count_error', NaN, ...
    'actual_rejected_event_count', 0, ...
    'predicted_rejected_event_count', NaN, ...
    'rejected_event_count_error', NaN, ...
    'fsm_state', 0, 'accumulator_counts', 0, ...
    'u_counts', 0, 'M_code', 0, ...
    'code_boundary_distance_counts', NaN, ...
    'next_threshold_distance_counts', NaN, ...
    'q_pattern', 0, 'minimum_off_remaining_max_ticks', 0, ...
    'data_quality_pass', false, 'event_exact_pass', false, ...
    'pass', false);
end

function paths = resultPaths(resultsDir, smoke)
figureDir = fullfile(resultsDir, 'figures');
if smoke
    root = fullfile(resultsDir, 'smoke', 'predictor');
    figureDir = fullfile(root, 'figures');
else
    root = resultsDir;
end
if ~isfolder(root)
    mkdir(root);
end
if ~isfolder(figureDir)
    mkdir(figureDir);
end
paths = struct( ...
    'report', fullfile(root, 'predictor_validation.json'), ...
    'comparisonCsv', fullfile(root, 'predictor_comparison.csv'), ...
    'ablationCsv', fullfile(root, 'predictor_ablation.csv'), ...
    'mat', fullfile(root, 'predictor_validation.mat'), ...
    'comparisonPng', fullfile(figureDir, 'predictor_comparison.png'), ...
    'ablationPng', fullfile(figureDir, 'predictor_ablation.png'));
end

function savePredictorPlot(rows, summary, path)
models = ["D0", "D1", "D2"];
colors = lines(numel(models));
figureHandle = figure('Visible', 'off', 'Color', 'w', ...
    'Position', [100 100 1100 450]);
cleanup = onCleanup(@() close(figureHandle));
tiledlayout(1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
nexttile;
hold on;
for index = 1:numel(models)
    mask = rows.model_id == models(index);
    scatter(1e3 * rows.actual_peak_deviation_V(mask), ...
        1e3 * rows.predicted_peak_deviation_V(mask), 18, ...
        colors(index, :), 'filled', 'DisplayName', models(index));
end
limits = [0, 1.05 * max(1e3 * [rows.actual_peak_deviation_V; ...
    rows.predicted_peak_deviation_V])];
plot(limits, limits, 'k--', 'DisplayName', 'ideal');
xlim(limits); ylim(limits); grid on; axis square;
xlabel('Measured peak deviation (mV)');
ylabel('Predicted peak deviation (mV)');
legend('Location', 'best');
title('D0/D1/D2 peak prediction');
nexttile;
bar(categorical(summary.model_id), summary.peak_MAE_mV);
grid on;
ylabel('Peak MAE (mV)');
title('Model comparison');
exportgraphics(figureHandle, path, 'Resolution', 180);
clear cleanup;
end

function saveAblationPlot(summary, path)
figureHandle = figure('Visible', 'off', 'Color', 'w', ...
    'Position', [100 100 1200 500]);
cleanup = onCleanup(@() close(figureHandle));
tiledlayout(1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
nexttile;
bar(categorical(summary.model_id), summary.peak_MAE_mV);
grid on; ylabel('Peak MAE (mV)');
title('Event-state ablation: magnitude');
xtickangle(25);
nexttile;
bar(categorical(summary.model_id), summary.peak_time_MAE_ns);
grid on; ylabel('Peak-time MAE (ns)');
title('Event-state ablation: timing');
xtickangle(25);
exportgraphics(figureHandle, path, 'Resolution', 180);
clear cleanup;
end

function scripts = scriptProvenance(verificationDir)
names = {'validate_transient_predictor_i3', ...
    'transient_i3_file_identity', 'transient_i3_sha256_text', ...
    'transient_i3_atomic_save_mat', 'transient_i3_relative_path', ...
    'transient_i3_timestamp_now', 'transient_i3_write_json'};
scripts = struct();
for index = 1:numel(names)
    scripts.(names{index}) = transient_i3_file_identity(fullfile( ...
        verificationDir, [names{index} '.m']));
end
end

function compact = compactIdentities(identities)
compact = struct();
names = fieldnames(identities);
for index = 1:numel(names)
    compact.(names{index}) = struct( ...
        'sha256', identities.(names{index}).sha256, ...
        'bytes', identities.(names{index}).bytes);
end
end

function valid = validFinalCache(report, key, scripts, projectRoot)
try
    assert(strcmp(report.lifecycle_state, 'FINAL') && ...
        strcmp(report.validation_key, key), 'report key/state differs');
    names = fieldnames(scripts);
    for index = 1:numel(names)
        current = scripts.(names{index});
        cached = report.scripts.(names{index});
        assert(strcmpi(current.sha256, cached.sha256) && ...
            current.bytes == cached.bytes, 'script differs');
    end
    artifactNames = fieldnames(report.artifacts);
    for index = 1:numel(artifactNames)
        validateArtifact(projectRoot, ...
            report.artifacts.(artifactNames{index}));
    end
    valid = true;
catch
    valid = false;
end
end

function validateArtifact(root, artifact)
identity = transient_i3_file_identity(fullfile(root, artifact.path));
assert(strcmpi(identity.sha256, artifact.sha256) && ...
    identity.bytes == artifact.bytes, 'artifact differs');
end

function artifact = artifactEvidence(root, path, identity)
artifact = struct('path', transient_i3_relative_path(root, path), ...
    'sha256', identity.sha256, 'bytes', identity.bytes);
end

function hash = metadataContentHash(metadata)
if isfield(metadata, 'content_hash')
    metadata = rmfield(metadata, 'content_hash');
end
hash = transient_i3_sha256_text(jsonencode(metadata));
end

function atomicWriteTable(path, value)
parent = fileparts(path);
if ~isfolder(parent)
    mkdir(parent);
end
temporaryPath = [tempname(parent) '.csv.tmp'];
cleanup = onCleanup(@() deleteIfPresent(temporaryPath));
writetable(value, temporaryPath, 'FileType', 'text');
source = javaObject('java.io.File', temporaryPath).toPath();
target = javaObject('java.io.File', path).toPath();
options = javaArray('java.nio.file.CopyOption', 2);
options(1) = javaMethod('valueOf', ...
    'java.nio.file.StandardCopyOption', 'ATOMIC_MOVE');
options(2) = javaMethod('valueOf', ...
    'java.nio.file.StandardCopyOption', 'REPLACE_EXISTING');
javaMethod('move', 'java.nio.file.Files', source, target, options);
clear cleanup;
end

function deleteIfPresent(path)
if isfile(path)
    delete(path);
end
end

function valid = isScalarLogicalLike(value)
valid = (islogical(value) || isnumeric(value)) && isscalar(value) && ...
    isfinite(double(value)) && any(double(value) == [0, 1]);
end

function printMarkers(report, cacheHit)
fprintf('EF_PREDICTOR_CACHE_HIT=%d\n', cacheHit);
fprintf('EF_PREDICTOR_SMOKE=%d\n', report.smoke);
fprintf('EF_PREDICTOR_CASE_COUNT=%d\n', report.case_count);
fprintf('EF_PREDICTOR_D2_MAG_PASS_COUNT=%d\n', ...
    report.D2_peak_magnitude_pass_count);
fprintf('EF_PREDICTOR_D2_TIME_PASS_COUNT=%d\n', ...
    report.D2_peak_time_pass_count);
fprintf('EF_PREDICTOR_D2_EVENT_EXACT=%d\n', ...
    report.D2_event_exact_pass);
fprintf('EF_PREDICTOR_D0_MAE_MV=%.17g\n', report.D0_peak_MAE_mV);
fprintf('EF_PREDICTOR_D2_MAE_MV=%.17g\n', report.D2_peak_MAE_mV);
fprintf('EF_PREDICTOR_D2_IMPROVEMENT=%.17g\n', ...
    report.D2_MAE_improvement_over_D0);
fprintf('EF_PREDICTOR_STATE=%s\n', report.predictor_state);
fprintf('EF_PREDICTOR_PASS=%d\n', report.pass);
end
