function analysis = ccm_frf_diag_analyse_dynamic( ...
        logs, metadata, caseId, config, includeCodeTrace)
%CCM_FRF_DIAG_ANALYSE_DYNAMIC Analyse one sine-perturbed simulation.

arguments
    logs
    metadata (1, 1) struct
    caseId (1, 1) string
    config (1, 1) struct
    includeCodeTrace (1, 1) logical = false
end

frequencyHz = metadata.frequency_Hz;
assert(frequencyHz > 0, 'FRFDiag:DynamicFrequency', ...
    'Dynamic analysis requires a positive perturbation frequency.');

[voutTime, vout, voutFinite] = ccm_frf_diag_series(logs, 'frf_vout', ...
    metadata.measure_start_s, metadata.measure_stop_s);
[commandTime, command, commandFinite] = ccm_frf_diag_series(logs, ...
    'frf_load_command', metadata.measure_start_s, metadata.measure_stop_s);
[physicalTime, physical, physicalFinite] = ccm_frf_diag_series(logs, ...
    'frf_load_measured', metadata.measure_start_s, metadata.measure_stop_s);
voutFit = ccm_frf_diag_harmonic_fit(voutTime, vout, frequencyHz, 10);
commandFit = ccm_frf_diag_harmonic_fit( ...
    commandTime, command, frequencyHz, 10);
physicalFit = ccm_frf_diag_harmonic_fit( ...
    physicalTime, physical, frequencyHz, 10);

cycleCount = metadata.measure_cycles;
cycleIndex = (1:cycleCount).';
voutPhasor = complex(zeros(cycleCount, 1));
commandPhasor = complex(zeros(cycleCount, 1));
physicalPhasor = complex(zeros(cycleCount, 1));
for cycle = 1:cycleCount
    cycleStart = metadata.measure_start_s + (cycle - 1) / frequencyHz;
    cycleStop = cycleStart + 1 / frequencyHz;
    [cycleVTime, cycleVout] = ccm_frf_diag_series( ...
        logs, 'frf_vout', cycleStart, cycleStop);
    [cycleCTime, cycleCommand] = ccm_frf_diag_series( ...
        logs, 'frf_load_command', cycleStart, cycleStop);
    [cyclePTime, cyclePhysical] = ccm_frf_diag_series( ...
        logs, 'frf_load_measured', cycleStart, cycleStop);
    cycleVFit = ccm_frf_diag_harmonic_fit( ...
        cycleVTime, cycleVout, frequencyHz, 3);
    cycleCFit = ccm_frf_diag_harmonic_fit( ...
        cycleCTime, cycleCommand, frequencyHz, 3);
    cyclePFit = ccm_frf_diag_harmonic_fit( ...
        cyclePTime, cyclePhysical, frequencyHz, 3);
    voutPhasor(cycle) = cycleVFit.fundamental;
    commandPhasor(cycle) = cycleCFit.fundamental;
    physicalPhasor(cycle) = cyclePFit.fundamental;
end
cycles = table( ...
    repmat(caseId, cycleCount, 1), cycleIndex, ...
    real(voutPhasor), imag(voutPhasor), ...
    real(commandPhasor), imag(commandPhasor), ...
    real(physicalPhasor), imag(physicalPhasor), ...
    'VariableNames', {'case_id', 'cycle_index', ...
    'vout_real_V', 'vout_imag_V', ...
    'command_real_A', 'command_imag_A', ...
    'physical_real_A', 'physical_imag_A'});

commandStats = ccm_frf_diag_response_stats( ...
    cycles, cycleCount, "command");
physicalStats = ccm_frf_diag_response_stats( ...
    cycles, cycleCount, "physical");

phaseMin = zeros(1, 4);
phaseMax = zeros(1, 4);
phaseFinite = false(1, 4);
for phase = 1:4
    [~, current, phaseFinite(phase)] = ccm_frf_diag_series(logs, ...
        sprintf('frf_il%d_raw', phase), ...
        metadata.measure_start_s, metadata.measure_stop_s);
    phaseMin(phase) = min(current);
    phaseMax(phase) = max(current);
end
[~, ocpBus, ocpFinite] = ccm_frf_diag_series(logs, ...
    'frf_ocp_latched', ...
    metadata.measure_start_s, metadata.measure_stop_s);

if includeCodeTrace
    try
        [trace, updateTrace] = ccm_frf_diag_extract_code_trace( ...
            logs, metadata, caseId, config);
        codeTraceQualityPass = true;
        codeTraceQualityReason = "accepted";
    catch exception
        if ~isExpectedCodeDataError(exception.identifier)
            rethrow(exception);
        end
        trace = emptyEventTrace();
        updateTrace = emptyUpdateTrace(metadata, caseId, config);
        codeTraceQualityPass = false;
        codeTraceQualityReason = string(exception.identifier);
    end
    if codeTraceQualityPass
        eventFrequencyHz = height(trace) / ...
            sum(trace.observed_event_interval_s);
        if height(trace) >= 2
            eventFrequencyFromTimesHz = (height(trace) - 1) / ...
                (trace.event_time_s(end) - trace.event_time_s(1));
        else
            eventFrequencyFromTimesHz = NaN;
        end
    else
        eventFrequencyHz = NaN;
        eventFrequencyFromTimesHz = NaN;
    end
else
    trace = emptyEventTrace();
    updateTrace = emptyUpdateTrace(metadata, caseId, config);
    codeTraceQualityPass = false;
    codeTraceQualityReason = "not_requested";
    eventFrequencyHz = NaN;
    eventFrequencyFromTimesHz = NaN;
end
eventCount = height(trace);
if eventCount >= 2
    eventSpanS = trace.event_time_s(end) - trace.event_time_s(1);
else
    eventSpanS = 0;
end
measurementSpanS = metadata.measure_stop_s - metadata.measure_start_s;
eventSpanFraction = eventSpanS / measurementSpanS;
if isfinite(eventFrequencyHz) && eventFrequencyHz > 0 && ...
        isfinite(eventFrequencyFromTimesHz) && ...
        eventFrequencyFromTimesHz > 0
    frequencyCrosscheckErrorPpm = 1e6 * abs( ...
        eventFrequencyHz / eventFrequencyFromTimesHz - 1);
else
    frequencyCrosscheckErrorPpm = NaN;
end
eventCountPass = eventCount >= ...
    config.dynamic_frequency.minimum_complete_events;
eventSpanPass = isfinite(eventSpanFraction) && eventSpanFraction >= ...
    config.dynamic_frequency.minimum_span_fraction;
frequencyCrosscheckPass = isfinite(frequencyCrosscheckErrorPpm) && ...
    frequencyCrosscheckErrorPpm <= ...
        config.dynamic_frequency.crosscheck_error_ppm_max;
dynamicFrequencyQualityPass = codeTraceQualityPass && eventCountPass && ...
    eventSpanPass && frequencyCrosscheckPass && ...
    isfinite(eventFrequencyHz) && eventFrequencyHz > 0 && ...
    isfinite(eventFrequencyFromTimesHz) && ...
    eventFrequencyFromTimesHz > 0;
if dynamicFrequencyQualityPass
    dynamicFrequencyQualityReason = "accepted";
elseif ~codeTraceQualityPass
    dynamicFrequencyQualityReason = codeTraceQualityReason;
elseif ~eventCountPass
    dynamicFrequencyQualityReason = "insufficient_complete_event_count";
elseif ~eventSpanPass
    dynamicFrequencyQualityReason = "insufficient_measurement_span_coverage";
elseif ~frequencyCrosscheckPass
    dynamicFrequencyQualityReason = "event_frequency_crosscheck";
else
    dynamicFrequencyQualityReason = "invalid_event_frequency";
end

run = struct();
run.case_id = caseId;
run.load_A = metadata.load_A;
run.frequency_Hz = frequencyHz;
run.frequency_kHz = frequencyHz / 1e3;
run.amplitude_peak_A = metadata.amplitude_peak_A;
run.discard_cycles = metadata.discard_cycles;
run.measure_cycles = metadata.measure_cycles;
run.measurement_start_s = metadata.measure_start_s;
run.measurement_stop_s = metadata.measure_stop_s;
run.command_mean_A = mean(command);
run.physical_load_mean_A = mean(physical);
run.vout_mean_V = mean(vout);
run.command_fundamental_peak_A = commandFit.peak;
run.physical_fundamental_peak_A = physicalFit.peak;
run.vout_fundamental_peak_mV = 1e3 * voutFit.peak;
run.command_input_THD_2_10_percent = 100 * commandFit.thd;
run.physical_input_THD_2_10_percent = 100 * physicalFit.thd;
run.vout_THD_2_3_percent = 100 * voutFit.thd_2_3;
run.vout_THD_2_10_percent = 100 * voutFit.thd;
run.vout_thd_pass = voutFit.thd <= config.quality.vout_thd_max;
run.vout_fit_residual_uV_rms = 1e6 * voutFit.residual_rms;
run.zout_command_magnitude_mOhm = ...
    commandStats.zout_magnitude_mOhm;
run.zout_command_phase_deg = commandStats.zout_phase_deg;
run.zout_command_magnitude_ci95_dB = ...
    commandStats.magnitude_ci95_dB;
run.zout_command_phase_ci95_deg = commandStats.phase_ci95_deg;
run.command_cycle_phasor_coherence = ...
    commandStats.cycle_phasor_coherence;
run.zout_physical_magnitude_mOhm = ...
    physicalStats.zout_magnitude_mOhm;
run.zout_physical_phase_deg = physicalStats.zout_phase_deg;
run.zout_physical_magnitude_ci95_dB = ...
    physicalStats.magnitude_ci95_dB;
run.zout_physical_phase_ci95_deg = physicalStats.phase_ci95_deg;
run.physical_cycle_phasor_coherence = ...
    physicalStats.cycle_phasor_coherence;
run.command_physical_magnitude_difference_dB = 20 * log10( ...
    commandStats.zout_magnitude_mOhm / ...
    physicalStats.zout_magnitude_mOhm);
run.command_physical_phase_difference_deg = ...
    ccm_frf_diag_wrap_degrees(commandStats.zout_phase_deg - ...
    physicalStats.zout_phase_deg);
run.minimum_raw_phase_current_A = min(phaseMin);
run.maximum_raw_phase_current_A = max(phaseMax);
run.ccm_pass = all(phaseMin > 0.1);
run.ocp_detected = any(ocpBus ~= 0);
run.finite_pass = voutFinite && commandFinite && physicalFinite && ...
    all(phaseFinite) && ocpFinite;
run.load_tracking_pass = ...
    abs(commandFit.peak - metadata.amplitude_peak_A) <= ...
        0.01 * max(metadata.amplitude_peak_A, eps) && ...
    abs(physicalFit.peak - commandFit.peak) <= ...
        0.02 * max(metadata.amplitude_peak_A, eps) && ...
    abs(mean(physical) - metadata.load_A) <= 0.2;
run.dynamic_event_frequency_Hz = eventFrequencyHz;
run.dynamic_event_frequency_from_times_Hz = ...
    eventFrequencyFromTimesHz;
run.code_trace_quality_pass = codeTraceQualityPass;
run.code_trace_quality_reason = codeTraceQualityReason;
run.dynamic_event_frequency_quality_pass = ...
    dynamicFrequencyQualityPass;
run.dynamic_event_frequency_quality_reason = ...
    dynamicFrequencyQualityReason;
run.dynamic_event_span_s = eventSpanS;
run.dynamic_event_span_fraction = eventSpanFraction;
run.dynamic_event_count_quality_pass = eventCountPass;
run.dynamic_event_span_quality_pass = eventSpanPass;
run.dynamic_frequency_crosscheck_quality_pass = frequencyCrosscheckPass;
run.dynamic_event_count_minimum = ...
    config.dynamic_frequency.minimum_complete_events;
run.dynamic_event_span_fraction_minimum = ...
    config.dynamic_frequency.minimum_span_fraction;
run.dynamic_frequency_crosscheck_error_ppm_maximum = ...
    config.dynamic_frequency.crosscheck_error_ppm_max;
run.S4_alignment_pass = codeTraceQualityPass && ...
    updateTrace.S4_alignment_pass;
run.code_logged_state_phase = double(updateTrace.logged_state_phase);
run.code_timestamp_correction_ticks = ...
    double(updateTrace.timestamp_correction_ticks);
run.code_registered_update_state_phase = ...
    double(updateTrace.registered_update_state_phase);
run.S4_alignment_max_error_s = ...
    double(updateTrace.S4_alignment_max_error_s);
run.S4_alignment_tolerance_s = ...
    double(updateTrace.S4_alignment_tolerance_s);
if includeCodeTrace && codeTraceQualityPass
    run.dynamic_event_count = height(trace);
    run.dynamic_M_event_mean = mean(trace.M_event);
    run.dynamic_M_event_mode = mode(trace.M_event);
    run.dynamic_M_event_min = min(trace.M_event);
    run.dynamic_M_event_max = max(trace.M_event);
    run.dynamic_frequency_crosscheck_error_ppm = ...
        frequencyCrosscheckErrorPpm;
    run.dynamic_update_period_s = updateTrace.update_period_s;
    run.dynamic_u_update_mean_counts = ...
        mean(double(updateTrace.u_counts));
    run.dynamic_u_update_min_counts = ...
        double(min(updateTrace.u_counts));
    run.dynamic_u_update_max_counts = ...
        double(max(updateTrace.u_counts));
    run.dynamic_M_inst_mean = mean(double(updateTrace.M_inst));
    run.dynamic_M_inst_mode = double(mode(updateTrace.M_inst));
    run.dynamic_M_inst_min = double(min(updateTrace.M_inst));
    run.dynamic_M_inst_max = double(max(updateTrace.M_inst));
    run.dynamic_M_inst_unique_count = ...
        numel(unique(updateTrace.M_inst));
    run.dynamic_M_inst_switch_count = ...
        double(updateTrace.instantaneous_switch_count);
else
    run.dynamic_event_count = 0;
    run.dynamic_M_event_mean = NaN;
    run.dynamic_M_event_mode = NaN;
    run.dynamic_M_event_min = NaN;
    run.dynamic_M_event_max = NaN;
    run.dynamic_frequency_crosscheck_error_ppm = NaN;
    run.dynamic_update_period_s = NaN;
    run.dynamic_u_update_mean_counts = NaN;
    run.dynamic_u_update_min_counts = NaN;
    run.dynamic_u_update_max_counts = NaN;
    run.dynamic_M_inst_mean = NaN;
    run.dynamic_M_inst_mode = NaN;
    run.dynamic_M_inst_min = NaN;
    run.dynamic_M_inst_max = NaN;
    run.dynamic_M_inst_unique_count = 0;
    run.dynamic_M_inst_switch_count = 0;
end
analysis.run = run;
analysis.cycles = cycles;
analysis.code_trace = trace;
analysis.update_trace = updateTrace;
end

function expected = isExpectedCodeDataError(identifier)
expectedIdentifiers = [ ...
    "FRFDiag:NonfiniteCodeTrace", ...
    "FRFDiag:CodeExtent", ...
    "FRFDiag:CodeWindow", ...
    "FRFDiag:CodeTimebase", ...
    "FRFDiag:CodeStatePhase", ...
    "FRFDiag:S4Alignment", ...
    "FRFDiag:NonuniformCodeTimebase", ...
    "FRFDiag:NonintegerCodeTrace", ...
    "FRFDiag:InvalidU", ...
    "FRFDiag:InvalidInstantCode", ...
    "FRFDiag:CodeEvents", ...
    "FRFDiag:EventIntervalTimebase", ...
    "FRFDiag:InvalidRawCodeTrace"];
expected = any(string(identifier) == expectedIdentifiers);
end

function trace = emptyEventTrace()
trace = table(strings(0, 1), zeros(0, 1), zeros(0, 1), ...
    zeros(0, 1), zeros(0, 1), zeros(0, 1), zeros(0, 1), ...
    zeros(0, 1), zeros(0, 1), zeros(0, 1), zeros(0, 1), ...
    zeros(0, 1), zeros(0, 1), zeros(0, 1), zeros(0, 1), ...
    zeros(0, 1), ...
    'VariableNames', {'case_id', 'load_A', 'frequency_Hz', ...
    'amplitude_peak_A', 'event_index', 'event_time_s', ...
    'perturbation_cycle_index', 'u_start_counts', 'u_mean_counts', ...
    'M_event', 'M_observed', 'M_predicted_from_u_start', ...
    'observed_event_interval_s', 'predicted_event_interval_s', ...
    'interval_error_updates', 'code_boundary_distance_counts'});
end

function trace = emptyUpdateTrace(metadata, caseId, config)
trace = struct();
trace.schema_version = uint32(4);
trace.case_id = caseId;
trace.load_A = metadata.load_A;
trace.frequency_Hz = metadata.frequency_Hz;
trace.amplitude_peak_A = metadata.amplitude_peak_A;
trace.measurement_start_s = metadata.measure_start_s;
trace.measurement_stop_s = metadata.measure_stop_s;
trace.first_update_time_s = NaN;
trace.last_update_time_s = NaN;
trace.update_period_s = NaN;
trace.logged_state_phase = uint8(0);
trace.timestamp_correction_ticks = uint8(0);
trace.registered_update_state_phase = uint8(0);
trace.expected_update_period_s = NaN;
trace.S4_alignment_max_error_s = NaN;
trace.S4_alignment_tolerance_s = NaN;
trace.S4_alignment_pass = false;
trace.update_count = uint64(0);
trace.u_counts = zeros(0, 1, 'uint32');
trace.M_inst = zeros(0, 1, 'uint16');
trace.cycle_index = zeros(0, 1, 'uint16');
trace.cycle_first_update_index = zeros(0, 1, 'uint32');
trace.cycle_last_update_index = zeros(0, 1, 'uint32');
trace.previous_M_inst = NaN;
trace.instantaneous_switch_update_index = zeros(0, 1, 'uint32');
trace.instantaneous_switch_time_s = zeros(0, 1);
trace.instantaneous_switch_cycle_index = zeros(0, 1, 'uint16');
trace.instantaneous_switch_count = uint64(0);
trace.time_vector_storage = ...
    "implicit_uniform_first_time_plus_index_times_period";
trace.M_inst_definition = "ceil(accumulator_threshold/u[k])";
trace.sample_hold_definition = "unavailable";
trace.timestamp_alignment_definition = "unavailable";
trace.accumulator_threshold = config.accumulator_threshold;
end
