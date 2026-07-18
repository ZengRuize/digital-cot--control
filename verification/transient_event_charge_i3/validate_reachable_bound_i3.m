function report = validate_reachable_bound_i3(varargin)
%VALIDATE_REACHABLE_BOUND_I3 Validate physical/architecture peak bounds.
%   The physics bound applies the earliest favourable phase-current slew.
%   The architecture bound retains the recorded exact DCOT event schedule,
%   46/21 tick semantics, OCP projection, gate dead time and power stage.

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
predictorPath = fullfile(resultsDir, 'predictor_validation.json');
source = jsondecode(fileread(sourcePath));
charge = jsondecode(fileread(chargePath));
predictor = jsondecode(fileread(predictorPath));
validateSourceGates(source, charge, predictor);

criteria = boundCriteria();
artifacts = selectArtifacts(source.case_artifacts, smoke);
scripts = scriptProvenance(verificationDir);
sourceIdentity = transient_i3_file_identity(sourcePath);
chargeIdentity = transient_i3_file_identity(chargePath);
predictorIdentity = transient_i3_file_identity(predictorPath);
keyPayload = struct( ...
    'schema_version', 'G-reachable-bound-key-v1', ...
    'smoke', smoke, 'source_run_key', source.run_key, ...
    'source_sha256', sourceIdentity.sha256, ...
    'charge_sha256', chargeIdentity.sha256, ...
    'predictor_sha256', predictorIdentity.sha256, ...
    'selected_content_hashes', ...
    {reshape({artifacts.content_hash}, [], 1)}, ...
    'criteria', criteria, 'scripts', compactIdentities(scripts));
validationKey = transient_i3_sha256_text(jsonencode(keyPayload));
paths = resultPaths(resultsDir, smoke);

if ~forceRerun && isfile(paths.report)
    cached = jsondecode(fileread(paths.report));
    if validFinalCache(cached, validationKey, scripts, projectRoot)
        report = cached;
        printMarkers(report, true);
        return;
    end
    assert(resume, 'TransientI3:BoundInvalidCache', ...
        'Reachable-bound cache is invalid and Resume=false.');
end

startedAt = transient_i3_timestamp_now();
rows = repmat(emptyRow(), numel(artifacts), 1);
for index = 1:numel(artifacts)
    artifact = artifacts(index);
    path = fullfile(projectRoot, artifact.path);
    identity = transient_i3_file_identity(path);
    assert(strcmpi(identity.sha256, artifact.sha256) && ...
        identity.bytes == artifact.bytes, ...
        'TransientI3:BoundCaseIdentity', ...
        'Event case identity differs: %s', artifact.case_id);
    loaded = load(path, 'event_case');
    eventCase = loaded.event_case;
    validateEventCase(eventCase, artifact, source);
    rows(index) = evaluateBound(eventCase, criteria);
end
summary = struct2table(rows);
atomicWriteTable(paths.csv, summary);
csvIdentity = transient_i3_file_identity(paths.csv);
matIdentity = transient_i3_atomic_save_mat(paths.mat, struct( ...
    'summary', summary, 'criteria', criteria, ...
    'validation_key', validationKey));
saveBoundPlot(summary, paths.png);
pngIdentity = transient_i3_file_identity(paths.png);

dataQualityPass = all(summary.data_quality_pass);
orderingPass = dataQualityPass && all(summary.ordering_pass);
reachableState = 'PASS';
if ~dataQualityPass
    reachableState = 'INCONCLUSIVE';
elseif ~orderingPass
    reachableState = 'MODEL_FAIL';
end
firstFailure = '';
failureIndex = find(~summary.ordering_pass, 1, 'first');
if ~isempty(failureIndex)
    firstFailure = sprintf([ ...
        '%s: physics=%.9g mV architecture=%.9g mV ' ...
        'actual=%.9g mV'], summary.case_id(failureIndex), ...
        summary.physics_LB_mV(failureIndex), ...
        summary.architecture_LB_mV(failureIndex), ...
        summary.actual_peak_mV(failureIndex));
end
groupSummary = aggregateBounds(summary);

report = struct( ...
    'schema_version', 'G-reachable-bound-v1', ...
    'lifecycle_state', 'FINAL', 'execution_status', 'PASS', ...
    'reachable_bound_state', reachableState, ...
    'smoke', smoke, 'resume', resume, ...
    'force_rerun', forceRerun, ...
    'started_at', startedAt, ...
    'finished_at', transient_i3_timestamp_now(), ...
    'validation_key', validationKey, ...
    'source_run_key', source.run_key, ...
    'criteria', criteria, 'scripts', scripts, ...
    'case_count', height(summary), ...
    'data_quality_pass_count', sum(summary.data_quality_pass), ...
    'ordering_pass_count', sum(summary.ordering_pass), ...
    'raw_architecture_above_actual_count', ...
    sum(summary.architecture_above_actual_raw), ...
    'maximum_raw_architecture_excess_mV', ...
    max(summary.architecture_minus_actual_mV), ...
    'minimum_controllable_residual_mV', ...
    min(summary.controllable_residual_mV), ...
    'maximum_controllable_residual_mV', ...
    max(summary.controllable_residual_mV), ...
    'group_summary', table2struct(groupSummary), ...
    'first_failure', firstFailure, ...
    'artifacts', struct( ...
    'csv', artifactEvidence(projectRoot, paths.csv, csvIdentity), ...
    'mat', artifactEvidence(projectRoot, paths.mat, matIdentity), ...
    'png', artifactEvidence(projectRoot, paths.png, pngIdentity)), ...
    'pass', orderingPass);
transient_i3_write_json(paths.report, report);
printMarkers(report, false);
end

function validateSourceGates(source, charge, predictor)
assert(strcmp(source.lifecycle_state, 'FINAL') && source.pass && ...
    source.case_count == 160 && source.all_causal_timelines_pass, ...
    'TransientI3:BoundSourceGate', ...
    'G requires final 160-case B/C PASS.');
assert(strcmp(charge.charge_identity_state, 'PASS') && charge.pass && ...
    charge.case_count == 160, 'TransientI3:BoundChargeGate', ...
    'G requires final 160-case charge identity PASS.');
assert(strcmp(predictor.predictor_state, 'PASS') && predictor.pass && ...
    predictor.case_count == 160, 'TransientI3:BoundPredictorGate', ...
    'G requires final 160-case predictor PASS.');
end

function criteria = boundCriteria()
criteria = struct( ...
    'declared_before_bound_smoke', true, ...
    'ordering_tolerance_V', 0.35e-3, ...
    'Vin_V', 12, 'L_H', 200e-9, 'DCR_ohm', 10e-3, ...
    'Ron_HS_ohm', 1e-3, 'Ron_LS_ohm', 1e-3, ...
    'Rd_body_ohm', 0.1, 'Vfd_body_V', 0, ...
    'Cout_F', 7.26e-3, 'ESR_C_ohm', 90e-6, ...
    'Tdead_s', 10e-9, 'physical_step_s', 2e-9, ...
    'peak_window_s', 10e-6, ...
    'OCP_limit_A', 35, 'OCP_margin_A', 0.5, ...
    'maximum_bound_phase_current_A', 34.5, ...
    'q_high_ticks', 46, 'minimum_q_low_ticks', 21, ...
    'physics_bound_control', ...
    ['earliest favourable all-phase slew followed by ideal load tracking; ' ...
    'per-phase current projected below OCP margin'], ...
    'architecture_bound_control', ...
    ['exact recorded accepted/rejected DCOT Q schedule with frozen gate ' ...
    'driver/dead-time/body-diode paths and OCP projection'], ...
    'future_vout_or_phase_current_used', false, ...
    'empirical_fit_terms', 0);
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
assert(all(found), 'TransientI3:BoundSmokeSelection', ...
    'A fixed G smoke case is absent.');
artifacts = artifacts(locations);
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
    'TransientI3:BoundCaseBinding', ...
    'Event case metadata/trace binding failed: %s', artifact.case_id);
end

function row = evaluateBound(eventCase, criteria)
trace = eventCase.trace;
request = eventCase.metadata;
direction = sign(request.delta_load_A);
tLoad = eventCase.timeline.t_load_physical_start_s;
t = (tLoad:criteria.physical_step_s: ...
    request.event_start_s + criteria.peak_window_s).';
iLoad = analyticalLoad(request, t);

initialPhaseCurrent = zeros(1, 4);
for phase = 1:4
    initialPhaseCurrent(phase) = interpolateSignal( ...
        trace.physical.(sprintf('il%d_A', phase)), t(1));
end
initialVout = interpolateSignal(trace.physical.vout_V, t(1));
initialVC = initialVout - criteria.ESR_C_ohm * ...
    (sum(initialPhaseCurrent) - iLoad(1));

physics = simulatePhysicsBound(t, iLoad, initialPhaseCurrent, ...
    initialVC, direction, criteria);
architecture = simulateArchitectureBound(t, iLoad, ...
    initialPhaseCurrent, initialVC, trace, direction, criteria);
physicsPeak = boundPeak(physics, eventCase.metrics.baseline_vout_V, ...
    direction);
architecturePeak = boundPeak(architecture, ...
    eventCase.metrics.baseline_vout_V, direction);
actualPeak = eventCase.metrics.first_peak_deviation_V;
tolerance = criteria.ordering_tolerance_V;
physicsArchitecturePass = physicsPeak.deviation_V <= ...
    architecturePeak.deviation_V + tolerance;
architectureActualPass = architecturePeak.deviation_V <= ...
    actualPeak + tolerance;
finitePass = all(isfinite([physics.vout_V; architecture.vout_V; ...
    physics.iSigma_A; architecture.iSigma_A])) && ...
    all(diff(t) > 0);

row = emptyRow();
row.case_id = string(request.case_id);
row.transition_id = string(request.transition_id);
row.initial_load_A = request.initial_load_A;
row.final_load_A = request.final_load_A;
row.slew_A_per_us = request.slew_A_per_us;
row.physics_LB_mV = 1e3 * physicsPeak.deviation_V;
row.architecture_LB_mV = 1e3 * architecturePeak.deviation_V;
row.actual_peak_mV = 1e3 * actualPeak;
row.physics_peak_time_s = physicsPeak.time_s;
row.architecture_peak_time_s = architecturePeak.time_s;
row.actual_peak_time_s = eventCase.timeline.t_first_peak_s;
row.controllable_residual_mV = 1e3 * max(0, ...
    actualPeak - architecturePeak.deviation_V);
row.signed_controllable_residual_mV = 1e3 * ...
    (actualPeak - architecturePeak.deviation_V);
row.architecture_minus_actual_mV = 1e3 * ...
    (architecturePeak.deviation_V - actualPeak);
row.q_def_LB_C = physicsPeak.charge_gap_C;
row.physics_max_phase_current_A = physics.max_phase_current_A;
row.architecture_max_phase_current_A = ...
    architecture.max_phase_current_A;
row.OCP_projection_limit_A = ...
    criteria.maximum_bound_phase_current_A;
row.physics_le_architecture_pass = physicsArchitecturePass;
row.architecture_le_actual_pass = architectureActualPass;
row.architecture_above_actual_raw = ...
    architecturePeak.deviation_V > actualPeak;
row.data_quality_pass = finitePass;
row.ordering_pass = finitePass && physicsArchitecturePass && ...
    architectureActualPass;
end

function result = simulatePhysicsBound(time, iLoad, phaseCurrent, ...
        vC, direction, criteria)
vout = zeros(numel(time), 1);
iSigma = zeros(numel(time), 1);
phaseMaximum = max(phaseCurrent);
caught = false;
for index = 1:numel(time)
    gap = direction * (sum(phaseCurrent) - iLoad(index));
    if ~caught && gap >= 0
        caught = true;
    end
    if caught
        phaseCurrent = phaseCurrent + ...
            (iLoad(index) - sum(phaseCurrent)) / 4;
    end
    iC = sum(phaseCurrent) - iLoad(index);
    iSigma(index) = sum(phaseCurrent);
    vout(index) = vC + criteria.ESR_C_ohm * iC;
    phaseMaximum = max(phaseMaximum, max(phaseCurrent));
    if index < numel(time)
        dt = time(index + 1) - time(index);
        if direction > 0
            source = criteria.Vin_V * ones(1, 4);
            resistance = (criteria.DCR_ohm + ...
                criteria.Ron_HS_ohm) * ones(1, 4);
        else
            source = zeros(1, 4);
            resistance = (criteria.DCR_ohm + ...
                criteria.Rd_body_ohm) * ones(1, 4);
        end
        slope = (source - vout(index) - ...
            resistance .* phaseCurrent) / criteria.L_H;
        candidate = phaseCurrent + dt * slope;
        candidate = min(candidate, ...
            criteria.maximum_bound_phase_current_A);
        if ~caught
            phaseCurrent = candidate;
        end
        vC = vC + dt * iC / criteria.Cout_F;
    end
end
result = struct('time_s', time, 'vout_V', vout, ...
    'iSigma_A', iSigma, 'iLoad_A', iLoad, ...
    'max_phase_current_A', phaseMaximum);
end

function result = simulateArchitectureBound(time, iLoad, phaseCurrent, ...
        vC, trace, ~, criteria)
logicTime = double(trace.logic.time_s(:));
qHigh = false(numel(time), 4);
qLow = false(numel(time), 4);
for phase = 1:4
    q = double(trace.logic.(sprintf('q%d', phase)));
    present = interp1(logicTime, q, time, ...
        'previous', 'extrap') > 0.5;
    delayed = interp1(logicTime, q, time - criteria.Tdead_s, ...
        'previous', 0) > 0.5;
    qHigh(:, phase) = present & delayed;
    qLow(:, phase) = ~present & ~delayed;
end

vout = zeros(numel(time), 1);
iSigma = zeros(numel(time), 1);
phaseMaximum = max(phaseCurrent);
for index = 1:numel(time)
    iC = sum(phaseCurrent) - iLoad(index);
    iSigma(index) = sum(phaseCurrent);
    vout(index) = vC + criteria.ESR_C_ohm * iC;
    phaseMaximum = max(phaseMaximum, max(phaseCurrent));
    if index < numel(time)
        dt = time(index + 1) - time(index);
        dead = ~qHigh(index, :) & ~qLow(index, :);
        switchResistance = criteria.Ron_HS_ohm * ...
            double(qHigh(index, :)) + criteria.Ron_LS_ohm * ...
            double(qLow(index, :)) + criteria.Rd_body_ohm * ...
            double(dead);
        slope = (criteria.Vin_V * double(qHigh(index, :)) - ...
            vout(index) - (criteria.DCR_ohm + switchResistance) .* ...
            phaseCurrent) / criteria.L_H;
        phaseCurrent = phaseCurrent + dt * slope;
        phaseCurrent = min(phaseCurrent, ...
            criteria.maximum_bound_phase_current_A);
        vC = vC + dt * iC / criteria.Cout_F;
    end
end
result = struct('time_s', time, 'vout_V', vout, ...
    'iSigma_A', iSigma, 'iLoad_A', iLoad, ...
    'max_phase_current_A', phaseMaximum);
end

function peak = boundPeak(result, baselineVout, direction)
if direction > 0
    [peakVout, location] = min(result.vout_V);
    deviation = baselineVout - peakVout;
else
    [peakVout, location] = max(result.vout_V);
    deviation = peakVout - baselineVout;
end
gap = direction * (result.iLoad_A - result.iSigma_A);
mask = 1:location;
if numel(mask) < 2
    charge = 0;
else
    charge = trapz(result.time_s(mask), max(gap(mask), 0));
end
peak = struct('deviation_V', max(0, deviation), ...
    'time_s', result.time_s(location), 'charge_gap_C', charge);
end

function groups = aggregateBounds(summary)
[group, transition, slew] = findgroups( ...
    summary.transition_id, summary.slew_A_per_us);
physicsMean = splitapply(@mean, summary.physics_LB_mV, group);
architectureMean = splitapply(@mean, ...
    summary.architecture_LB_mV, group);
actualMean = splitapply(@mean, summary.actual_peak_mV, group);
residualMean = splitapply(@mean, ...
    summary.controllable_residual_mV, group);
passCount = splitapply(@sum, summary.ordering_pass, group);
caseCount = splitapply(@numel, summary.ordering_pass, group);
groups = table(transition, slew, caseCount, physicsMean, ...
    architectureMean, actualMean, residualMean, passCount, ...
    'VariableNames', {'transition_id', 'slew_A_per_us', 'case_count', ...
    'physics_LB_mean_mV', 'architecture_LB_mean_mV', ...
    'actual_peak_mean_mV', 'controllable_residual_mean_mV', ...
    'ordering_pass_count'});
end

function loadA = analyticalLoad(request, time)
direction = sign(request.delta_load_A);
progress = request.slew_A_per_us * 1e6 * ...
    max(0, time - request.event_start_s);
loadA = request.initial_load_A + direction * ...
    min(abs(request.delta_load_A), progress);
end

function value = interpolateSignal(signal, target)
time = double(signal.time_s(:));
data = double(signal.data(:));
[time, indices] = unique(time, 'last');
data = data(indices);
value = interp1(time, data, target, 'linear', 'extrap');
end

function row = emptyRow()
row = struct( ...
    'case_id', "", 'transition_id', "", ...
    'initial_load_A', 0, 'final_load_A', 0, ...
    'slew_A_per_us', 0, ...
    'physics_LB_mV', NaN, 'architecture_LB_mV', NaN, ...
    'actual_peak_mV', NaN, ...
    'physics_peak_time_s', NaN, ...
    'architecture_peak_time_s', NaN, ...
    'actual_peak_time_s', NaN, ...
    'controllable_residual_mV', NaN, ...
    'signed_controllable_residual_mV', NaN, ...
    'architecture_minus_actual_mV', NaN, ...
    'q_def_LB_C', NaN, ...
    'physics_max_phase_current_A', NaN, ...
    'architecture_max_phase_current_A', NaN, ...
    'OCP_projection_limit_A', NaN, ...
    'physics_le_architecture_pass', false, ...
    'architecture_le_actual_pass', false, ...
    'architecture_above_actual_raw', false, ...
    'data_quality_pass', false, 'ordering_pass', false);
end

function paths = resultPaths(resultsDir, smoke)
if smoke
    root = fullfile(resultsDir, 'smoke', 'reachable_bound');
    figureDir = fullfile(root, 'figures');
else
    root = resultsDir;
    figureDir = fullfile(resultsDir, 'figures');
end
if ~isfolder(root)
    mkdir(root);
end
if ~isfolder(figureDir)
    mkdir(figureDir);
end
paths = struct( ...
    'report', fullfile(root, 'reachable_bounds.json'), ...
    'csv', fullfile(root, 'reachable_bounds.csv'), ...
    'mat', fullfile(root, 'reachable_bounds.mat'), ...
    'png', fullfile(figureDir, 'reachable_bounds.png'));
end

function saveBoundPlot(summary, path)
figureHandle = figure('Visible', 'off', 'Color', 'w', ...
    'Position', [100 100 1000 450]);
cleanup = onCleanup(@() close(figureHandle));
tiledlayout(1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
nexttile;
scatter(summary.actual_peak_mV, summary.physics_LB_mV, ...
    20, 'filled', 'DisplayName', 'physics LB');
hold on;
scatter(summary.actual_peak_mV, summary.architecture_LB_mV, ...
    20, 'filled', 'DisplayName', 'architecture LB');
limit = 1.05 * max(summary.actual_peak_mV);
plot([0 limit], [0 limit], 'k--', 'DisplayName', 'actual');
xlim([0 limit]); ylim([0 limit]); axis square; grid on;
xlabel('Actual peak deviation (mV)');
ylabel('Bound peak deviation (mV)');
legend('Location', 'best');
title('Reachable bound ordering');
nexttile;
histogram(summary.controllable_residual_mV, 20);
grid on;
xlabel('Actual - architecture LB (mV)');
ylabel('Case count');
title('Controllable residual');
exportgraphics(figureHandle, path, 'Resolution', 180);
clear cleanup;
end

function scripts = scriptProvenance(verificationDir)
names = {'validate_reachable_bound_i3', ...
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

function valid = validFinalCache(report, key, scripts, root)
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
        validateArtifact(root, report.artifacts.(artifactNames{index}));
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
fprintf('G_BOUND_CACHE_HIT=%d\n', cacheHit);
fprintf('G_BOUND_SMOKE=%d\n', report.smoke);
fprintf('G_BOUND_CASE_COUNT=%d\n', report.case_count);
fprintf('G_BOUND_ORDERING_PASS_COUNT=%d\n', ...
    report.ordering_pass_count);
fprintf('G_BOUND_RAW_ARCH_ABOVE_ACTUAL_COUNT=%d\n', ...
    report.raw_architecture_above_actual_count);
fprintf('G_BOUND_MAX_RAW_ARCH_EXCESS_MV=%.17g\n', ...
    report.maximum_raw_architecture_excess_mV);
fprintf('G_BOUND_STATE=%s\n', report.reachable_bound_state);
fprintf('G_BOUND_PASS=%d\n', report.pass);
end
