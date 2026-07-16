function analysis = ccm_frf_diag_analyse_static( ...
        logs, metadata, caseId, config, parameters)
%CCM_FRF_DIAG_ANALYSE_STATIC Analyse one constant-load operating point.
%   Quality gates are declared before looking at results.  A failed gate
%   keeps the raw evidence but makes the operating point INCONCLUSIVE.

limits = staticQualityLimits(config);
[voutTime, vout, voutSamplesFinite] = ccm_frf_diag_series( ...
    logs, 'frf_vout', metadata.measure_start_s, metadata.measure_stop_s);
[loadTime, physical, loadSamplesFinite] = ccm_frf_diag_series( ...
    logs, 'frf_load_measured', metadata.measure_start_s, ...
    metadata.measure_stop_s);

phaseMin = zeros(1, 4);
phaseMax = zeros(1, 4);
phaseSamplesFinite = false(1, 4);
for phase = 1:4
    [~, current, phaseSamplesFinite(phase)] = ccm_frf_diag_series( ...
        logs, sprintf('frf_il%d_raw', phase), ...
        metadata.measure_start_s, metadata.measure_stop_s);
    phaseMin(phase) = min(current);
    phaseMax(phase) = max(current);
end
[~, ocpBus, ocpSamplesFinite] = ccm_frf_diag_series( ...
    logs, 'frf_ocp_latched', metadata.measure_start_s, ...
    metadata.measure_stop_s);
[~, ~, uSamplesFinite] = ccm_frf_diag_series( ...
    logs, 'frf_u_counts', metadata.measure_start_s, ...
    metadata.measure_stop_s);
[~, ~, accumulatorSamplesFinite] = ccm_frf_diag_series( ...
    logs, 'frf_accumulator', metadata.measure_start_s, ...
    metadata.measure_stop_s);

traceError = "";
try
    trace = ccm_frf_diag_extract_code_trace( ...
        logs, metadata, caseId, config);
catch exception
    if isExpectedCodeDataError(exception.identifier)
        trace = emptyCodeTrace();
        traceError = string(exception.identifier);
    else
        rethrow(exception);
    end
end

midTime = mean([metadata.measure_start_s, metadata.measure_stop_s]);
[voutMean, voutStandardError, voutCi95, voutBlockCount] = ...
    timeBlockStatistics(voutTime, vout, metadata.measure_start_s, ...
    metadata.measure_stop_s, limits.block_count);
voutFirst = timeAverage(voutTime, vout, ...
    metadata.measure_start_s, midTime);
voutSecond = timeAverage(voutTime, vout, ...
    midTime, metadata.measure_stop_s);
[physicalMean, physicalStandardError, physicalCi95, ~] = ...
    timeBlockStatistics(loadTime, physical, metadata.measure_start_s, ...
    metadata.measure_stop_s, limits.block_count);

event = eventStatistics(trace, midTime, parameters, limits.block_count);
km0 = parameters.effective_q_high_s / ...
    (parameters.update_period_s * parameters.accumulator_threshold);
km1Secant = event.D_occupancy_duty / event.u_time_mean_counts;
uDriftLimitCounts = max(limits.u_half_drift_floor_counts, ...
    limits.u_half_drift_fraction_max * abs(event.u_time_mean_counts));

rawSamplesFinite = voutSamplesFinite && loadSamplesFinite && ...
    all(phaseSamplesFinite) && ocpSamplesFinite && uSamplesFinite && ...
    accumulatorSamplesFinite;
ccmPass = all(phaseMin > limits.ccm_phase_current_min_A);
ocpDetected = any(ocpBus ~= 0);
derivedFinite = all(isfinite([voutMean, voutStandardError, voutCi95, ...
    voutFirst, voutSecond, physicalMean, physicalStandardError, ...
    physicalCi95, phaseMin, phaseMax, event.critical_values, ...
    km0, km1Secant, uDriftLimitCounts]));
eventCountPass = event.count >= limits.minimum_complete_events;
halfEventCountPass = event.first_half_count >= ...
    limits.minimum_events_per_half && event.second_half_count >= ...
    limits.minimum_events_per_half;
voutDriftPass = isfinite(voutFirst) && isfinite(voutSecond) && ...
    abs(1e6 * (voutSecond - voutFirst)) <= ...
    limits.vout_half_drift_max_uV;
uDriftPass = isfinite(event.u_half_drift_counts) && ...
    abs(event.u_half_drift_counts) <= uDriftLimitCounts;
mDriftPass = isfinite(event.M_half_drift_ticks) && ...
    abs(event.M_half_drift_ticks) <= limits.M_half_drift_max_ticks;
frequencyDriftPass = isfinite(event.frequency_half_drift_ppm) && ...
    abs(event.frequency_half_drift_ppm) <= ...
    limits.frequency_half_drift_max_ppm;
tracePass = strlength(traceError) == 0;

gateNames = ["nonfinite_raw_samples", "nonfinite_derived", ...
    "trace_extraction", "insufficient_complete_events", ...
    "insufficient_half_events", "not_ccm", "ocp", ...
    "vout_half_drift", "u_half_drift", "M_half_drift", ...
    "frequency_half_drift"];
gatePass = [rawSamplesFinite, derivedFinite, tracePass, ...
    eventCountPass, halfEventCountPass, ccmPass, ~ocpDetected, ...
    voutDriftPass, uDriftPass, mDriftPass, frequencyDriftPass];
staticQualityPass = all(gatePass);
qualityReason = failedGateReason(gateNames, gatePass);
if ~tracePass
    qualityReason = qualityReason + ":" + traceError;
end

row = struct();
row.case_id = caseId;
row.load_command_A = metadata.load_A;
row.physical_load_mean_A = physicalMean;
row.physical_load_mean_standard_error_A = physicalStandardError;
row.physical_load_mean_ci95_A = physicalCi95;
row.vout_mean_V = voutMean;
row.vout_mean_standard_error_V = voutStandardError;
row.vout_mean_ci95_uV = 1e6 * voutCi95;
row.vout_mean_block_count = voutBlockCount;
row.vout_first_half_mean_V = voutFirst;
row.vout_second_half_mean_V = voutSecond;
row.vout_half_drift_uV = 1e6 * (voutSecond - voutFirst);
row.vout_ripple_pp_mV = 1e3 * (max(vout) - min(vout));
row.minimum_raw_phase_current_A = min(phaseMin);
row.maximum_raw_phase_current_A = max(phaseMax);
row.ccm_pass = ccmPass;
row.ocp_detected = ocpDetected;
row.raw_logged_samples_finite_pass = rawSamplesFinite;
row.vout_samples_finite_pass = voutSamplesFinite;
row.physical_load_samples_finite_pass = loadSamplesFinite;
row.phase_current_samples_finite_pass = all(phaseSamplesFinite);
row.ocp_samples_finite_pass = ocpSamplesFinite;
row.u_samples_finite_pass = uSamplesFinite;
row.accumulator_samples_finite_pass = accumulatorSamplesFinite;
row.derived_values_finite_pass = derivedFinite;
row.trace_extraction_pass = tracePass;
row.trace_extraction_error = traceError;
row.event_count = event.count;
row.first_half_event_count = event.first_half_count;
row.second_half_event_count = event.second_half_count;
row.u_time_weighted_mean_counts = event.u_time_mean_counts;
row.u_time_weighted_mean_standard_error_counts = event.u_standard_error;
row.u_time_weighted_mean_ci95_counts = event.u_ci95;
row.u_event_start_mean_counts = event.u_start_mean_counts;
row.u_first_half_mean_counts = event.u_first_half_mean_counts;
row.u_second_half_mean_counts = event.u_second_half_mean_counts;
row.u_half_drift_counts = event.u_half_drift_counts;
row.M_observed_mean = event.M_mean;
row.M_observed_standard_error = event.M_standard_error;
row.M_observed_ci95 = event.M_ci95;
row.M_first_half_mean = event.M_first_half_mean;
row.M_second_half_mean = event.M_second_half_mean;
row.M_half_drift_ticks = event.M_half_drift_ticks;
row.M_observed_mode = event.M_mode;
row.M_observed_min = event.M_min;
row.M_observed_max = event.M_max;
row.M_predicted_mode = event.M_predicted_mode;
row.M_prediction_exact_fraction = event.M_prediction_exact_fraction;
row.code_boundary_distance_min_counts = event.boundary_min_counts;
row.code_boundary_distance_median_counts = event.boundary_median_counts;
row.D_occupancy_duty = event.D_occupancy_duty;
row.D_occupancy_standard_error = event.D_standard_error;
row.D_occupancy_ci95 = event.D_ci95;
row.frequency_from_event_occupancy_Hz = event.frequency_occupancy_Hz;
row.frequency_from_event_times_Hz = event.frequency_times_Hz;
row.frequency_first_half_occupancy_Hz = ...
    event.frequency_first_half_Hz;
row.frequency_second_half_occupancy_Hz = ...
    event.frequency_second_half_Hz;
row.frequency_half_drift_ppm = event.frequency_half_drift_ppm;
row.frequency_crosscheck_error_ppm = ...
    event.frequency_crosscheck_error_ppm;
row.Km_M0_duty_per_count = km0;
row.Km_M1_secant_duty_per_count = km1Secant;
row.Km_M1_secant_over_M0 = km1Secant / km0;
% Retain the historical spelling for downstream readers and provenance.
row.Km_M1_over_M0 = km1Secant / km0;
row.static_quality_pass = staticQualityPass;
row.static_quality_state = stateFromPass(staticQualityPass);
row.static_quality_reason = qualityReason;
row.static_quality_min_complete_events = ...
    limits.minimum_complete_events;
row.static_quality_min_events_per_half = ...
    limits.minimum_events_per_half;
row.static_quality_block_count = limits.block_count;
row.static_quality_ccm_phase_current_min_A = ...
    limits.ccm_phase_current_min_A;
row.static_quality_vout_half_drift_max_uV = ...
    limits.vout_half_drift_max_uV;
row.static_quality_u_half_drift_max_counts = uDriftLimitCounts;
row.static_quality_u_half_drift_floor_counts = ...
    limits.u_half_drift_floor_counts;
row.static_quality_u_half_drift_fraction_max = ...
    limits.u_half_drift_fraction_max;
row.static_quality_M_half_drift_max_ticks = ...
    limits.M_half_drift_max_ticks;
row.static_quality_frequency_half_drift_max_ppm = ...
    limits.frequency_half_drift_max_ppm;

analysis.row = row;
analysis.code_trace = trace;
analysis.quality_limits = limits;
end

function limits = staticQualityLimits(config)
% Values are frozen in the experiment configuration before simulation.
assert(isfield(config, 'static_quality') && ...
    isstruct(config.static_quality), 'FRFDiag:StaticQualityConfig', ...
    'The a-priori static quality configuration is missing.');
limits = config.static_quality;
required = {'minimum_complete_events', 'minimum_events_per_half', ...
    'block_count', 'ccm_phase_current_min_A', ...
    'vout_half_drift_max_uV', 'u_half_drift_floor_counts', ...
    'u_half_drift_fraction_max', 'M_half_drift_max_ticks', ...
    'frequency_half_drift_max_ppm'};
assert(all(isfield(limits, required)), 'FRFDiag:StaticQualityConfig', ...
    'The a-priori static quality configuration is incomplete.');
values = cellfun(@(name) limits.(name), required);
assert(all(isfinite(values) & values > 0) && ...
    limits.minimum_complete_events >= ...
    2 * limits.minimum_events_per_half && ...
    limits.block_count >= 2 && ...
    fix(limits.block_count) == limits.block_count, ...
    'FRFDiag:StaticQualityConfig', ...
    'The a-priori static quality configuration is invalid.');
end

function event = eventStatistics(trace, midTime, parameters, blockTarget)
event = emptyEventStatistics();
event.count = height(trace);
if isempty(trace)
    return;
end
firstMask = trace.event_time_s <= midTime;
secondMask = trace.event_time_s > midTime;
event.first_half_count = nnz(firstMask);
event.second_half_count = nnz(secondMask);
event.u_time_mean_counts = weightedUMean(trace);
event.u_start_mean_counts = mean(trace.u_start_counts);
event.u_first_half_mean_counts = weightedUMean(trace(firstMask, :));
event.u_second_half_mean_counts = weightedUMean(trace(secondMask, :));
event.u_half_drift_counts = event.u_second_half_mean_counts - ...
    event.u_first_half_mean_counts;
event.M_mean = mean(trace.M_observed);
event.M_first_half_mean = meanOrNan(trace.M_observed(firstMask));
event.M_second_half_mean = meanOrNan(trace.M_observed(secondMask));
event.M_half_drift_ticks = event.M_second_half_mean - ...
    event.M_first_half_mean;
event.M_mode = mode(trace.M_observed);
event.M_min = min(trace.M_observed);
event.M_max = max(trace.M_observed);
event.M_predicted_mode = mode(trace.M_predicted_from_u_start);
event.M_prediction_exact_fraction = mean( ...
    trace.M_observed == trace.M_predicted_from_u_start);
event.boundary_min_counts = min(trace.code_boundary_distance_counts);
event.boundary_median_counts = ...
    median(trace.code_boundary_distance_counts);
event.D_occupancy_duty = parameters.effective_q_high_s / ...
    (parameters.update_period_s * event.M_mean);
event.frequency_occupancy_Hz = 1 / ...
    (parameters.update_period_s * event.M_mean);
event.frequency_times_Hz = eventFrequencyFromTimes(trace.event_time_s);
event.frequency_crosscheck_error_ppm = 1e6 * ...
    (event.frequency_occupancy_Hz / event.frequency_times_Hz - 1);
event.frequency_first_half_Hz = occupancyFrequency( ...
    trace.M_observed(firstMask), parameters.update_period_s);
event.frequency_second_half_Hz = occupancyFrequency( ...
    trace.M_observed(secondMask), parameters.update_period_s);
event.frequency_half_drift_ppm = 1e6 * ...
    (event.frequency_second_half_Hz / ...
    event.frequency_first_half_Hz - 1);

[uBlock, mBlock, dBlock] = eventBlockValues( ...
    trace, parameters, blockTarget);
[event.u_standard_error, event.u_ci95] = ...
    standardErrorAndCi(uBlock);
[event.M_standard_error, event.M_ci95] = ...
    standardErrorAndCi(mBlock);
[event.D_standard_error, event.D_ci95] = ...
    standardErrorAndCi(dBlock);
event.critical_values = [event.u_time_mean_counts, ...
    event.u_start_mean_counts, event.u_first_half_mean_counts, ...
    event.u_second_half_mean_counts, event.u_half_drift_counts, ...
    event.M_mean, event.M_first_half_mean, event.M_second_half_mean, ...
    event.M_half_drift_ticks, event.M_mode, event.M_min, event.M_max, ...
    event.M_predicted_mode, event.M_prediction_exact_fraction, ...
    event.boundary_min_counts, event.boundary_median_counts, ...
    event.D_occupancy_duty, event.frequency_occupancy_Hz, ...
    event.frequency_times_Hz, event.frequency_crosscheck_error_ppm, ...
    event.frequency_first_half_Hz, event.frequency_second_half_Hz, ...
    event.frequency_half_drift_ppm, event.u_standard_error, ...
    event.u_ci95, event.M_standard_error, event.M_ci95, ...
    event.D_standard_error, event.D_ci95];
end

function event = emptyEventStatistics()
names = {'u_time_mean_counts', 'u_start_mean_counts', ...
    'u_first_half_mean_counts', 'u_second_half_mean_counts', ...
    'u_half_drift_counts', 'M_mean', 'M_first_half_mean', ...
    'M_second_half_mean', 'M_half_drift_ticks', 'M_mode', 'M_min', ...
    'M_max', 'M_predicted_mode', 'M_prediction_exact_fraction', ...
    'boundary_min_counts', 'boundary_median_counts', ...
    'D_occupancy_duty', 'D_standard_error', 'D_ci95', ...
    'frequency_occupancy_Hz', 'frequency_times_Hz', ...
    'frequency_first_half_Hz', 'frequency_second_half_Hz', ...
    'frequency_half_drift_ppm', 'frequency_crosscheck_error_ppm', ...
    'u_standard_error', 'u_ci95', 'M_standard_error', 'M_ci95'};
event = struct();
event.count = 0;
event.first_half_count = 0;
event.second_half_count = 0;
for index = 1:numel(names)
    event.(names{index}) = NaN;
end
event.critical_values = NaN;
end

function meanValue = weightedUMean(trace)
if isempty(trace) || sum(trace.M_observed) <= 0
    meanValue = NaN;
else
    meanValue = sum(trace.u_mean_counts .* trace.M_observed) / ...
        sum(trace.M_observed);
end
end

function frequencyHz = occupancyFrequency(mCodes, updatePeriodS)
if isempty(mCodes) || ~all(isfinite(mCodes)) || mean(mCodes) <= 0
    frequencyHz = NaN;
else
    frequencyHz = 1 / (updatePeriodS * mean(mCodes));
end
end

function frequencyHz = eventFrequencyFromTimes(eventTime)
if numel(eventTime) < 2 || eventTime(end) <= eventTime(1)
    frequencyHz = NaN;
else
    frequencyHz = (numel(eventTime) - 1) / ...
        (eventTime(end) - eventTime(1));
end
end

function [uBlock, mBlock, dBlock] = eventBlockValues( ...
        trace, parameters, blockTarget)
blockCount = min(blockTarget, height(trace));
if blockCount < 2
    uBlock = NaN;
    mBlock = NaN;
    dBlock = NaN;
    return;
end
edges = round(linspace(0, height(trace), blockCount + 1));
uBlock = zeros(blockCount, 1);
mBlock = zeros(blockCount, 1);
dBlock = zeros(blockCount, 1);
for blockIndex = 1:blockCount
    indices = (edges(blockIndex) + 1):edges(blockIndex + 1);
    block = trace(indices, :);
    uBlock(blockIndex) = weightedUMean(block);
    mBlock(blockIndex) = mean(block.M_observed);
    dBlock(blockIndex) = parameters.effective_q_high_s / ...
        (parameters.update_period_s * mBlock(blockIndex));
end
end

function [meanValue, standardError, ci95, blockCount] = ...
        timeBlockStatistics(time, values, startTime, stopTime, targetCount)
meanValue = timeAverage(time, values, startTime, stopTime);
blockCount = targetCount;
edges = linspace(startTime, stopTime, blockCount + 1);
blockMeans = zeros(blockCount, 1);
for blockIndex = 1:blockCount
    blockMeans(blockIndex) = timeAverage(time, values, ...
        edges(blockIndex), edges(blockIndex + 1));
end
[standardError, ci95] = standardErrorAndCi(blockMeans);
end

function [standardError, ci95] = standardErrorAndCi(values)
values = values(isfinite(values));
if numel(values) < 2
    standardError = NaN;
    ci95 = NaN;
else
    standardError = std(values, 0) / sqrt(numel(values));
    ci95 = tCritical95(numel(values) - 1) * standardError;
end
end

function critical = tCritical95(degreesFreedom)
% Exact two-sided 95%% critical values used by the eight-block analysis.
lookup = [12.706204736, 4.302652730, 3.182446305, ...
    2.776445105, 2.570581836, 2.446911851, 2.364624252, ...
    2.306004135, 2.262157163, 2.228138852, 2.200985160, ...
    2.178812830, 2.160368656, 2.144786688, 2.131449546, ...
    2.119905299, 2.109815578, 2.100922040, 2.093024054, ...
    2.085963447, 2.079613845, 2.073873068, 2.068657610, ...
    2.063898562, 2.059538553, 2.055529439, 2.051830516, ...
    2.048407142, 2.045229642, 2.042272456];
if degreesFreedom <= numel(lookup)
    critical = lookup(degreesFreedom);
else
    critical = 1.959963985;
end
end

function average = timeAverage(time, values, startTime, stopTime)
inside = time > startTime & time < stopTime;
windowTime = [startTime; time(inside); stopTime];
windowValue = [interp1(time, values, startTime, 'linear'); ...
    values(inside); interp1(time, values, stopTime, 'linear')];
average = trapz(windowTime, windowValue) / (stopTime - startTime);
end

function value = meanOrNan(values)
if isempty(values)
    value = NaN;
else
    value = mean(values);
end
end

function reason = failedGateReason(names, pass)
failed = names(~pass);
if isempty(failed)
    reason = "accepted";
else
    reason = strjoin(failed, '+');
end
end

function state = stateFromPass(pass)
if pass
    state = "PASS";
else
    state = "INCONCLUSIVE";
end
end

function expected = isExpectedCodeDataError(identifier)
expectedIdentifiers = [ ...
    "FRFDiag:NonfiniteCodeTrace", ...
    "FRFDiag:CodeExtent", ...
    "FRFDiag:CodeWindow", ...
    "FRFDiag:CodeTimebase", ...
    "FRFDiag:CodeStatePhase", ...
    "FRFDiag:NonuniformCodeTimebase", ...
    "FRFDiag:NonintegerCodeTrace", ...
    "FRFDiag:InvalidU", ...
    "FRFDiag:InvalidInstantCode", ...
    "FRFDiag:CodeEvents", ...
    "FRFDiag:EventIntervalTimebase", ...
    "FRFDiag:InvalidRawCodeTrace"];
expected = any(string(identifier) == expectedIdentifiers);
end

function trace = emptyCodeTrace()
names = {'case_id', 'load_A', 'frequency_Hz', ...
    'amplitude_peak_A', 'event_index', 'event_time_s', ...
    'perturbation_cycle_index', 'u_start_counts', 'u_mean_counts', ...
    'M_event', 'M_observed', 'M_predicted_from_u_start', ...
    'observed_event_interval_s', 'predicted_event_interval_s', ...
    'interval_error_updates', 'code_boundary_distance_counts'};
types = [{'string'}, repmat({'double'}, 1, numel(names) - 1)];
trace = table('Size', [0, numel(names)], 'VariableTypes', types, ...
    'VariableNames', names);
end
