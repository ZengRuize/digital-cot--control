function summary = validate_frf_three_state_i2()
%VALIDATE_FRF_THREE_STATE_I2 Reclassify the immutable b5b3fc1 FRF evidence.
%   Historical files are read only. New three-state evidence is written to
%   the i2 diagnostics result folder without changing M0 history.

config = ccm_frf_diag_config();
ensureFolders(config);
historicalPath = fullfile(config.project_root, 'results', ...
    'theory_validation', 'ccm_frf.csv');
assert(isfile(historicalPath), 'FRFDiag:MissingHistoricalFRF', ...
    'Missing b5b3fc1 CCM FRF evidence: %s', historicalPath);
historical = readtable(historicalPath, 'TextType', 'string');
assert(height(historical) == 40, 'FRFDiag:HistoricalPointCount', ...
    'Expected exactly 40 historical CCM FRF points.');

qualityPass = historical.data_quality_pass;
domainPass = historical.time_scale_pass & ...
    historical.frequency_Hz <= config.acceptance.frequency_cap_Hz;
linearityPass = historical.vout_harmonics_le_minus20dBc;
eligible = qualityPass & domainPass & linearityPass;
magnitudePass = abs(historical.magnitude_error_dB) + ...
    historical.magnitude_ci95_dB <= ...
    config.acceptance.magnitude_error_plus_ci95_dB_max;
phasePass = abs(historical.phase_error_deg) + ...
    historical.phase_ci95_deg <= ...
    config.acceptance.phase_error_plus_ci95_deg_max;
magnitudeFail = max(abs(historical.magnitude_error_dB) - ...
    historical.magnitude_ci95_dB, 0) > ...
    config.acceptance.magnitude_error_plus_ci95_dB_max;
phaseFail = max(abs(historical.phase_error_deg) - ...
    historical.phase_ci95_deg, 0) > ...
    config.acceptance.phase_error_plus_ci95_deg_max;

state = repmat("INCONCLUSIVE", height(historical), 1);
state(eligible & magnitudePass & phasePass) = "PASS";
state(eligible & (magnitudeFail | phaseFail)) = "MODEL_FAIL";
reason = strings(height(historical), 1);
for index = 1:height(historical)
    reason(index) = classifyReason(historical(index, :), ...
        qualityPass(index), domainPass(index), linearityPass(index), ...
        magnitudePass(index), phasePass(index), ...
        magnitudeFail(index), phaseFail(index));
end

classified = table( ...
    historical.load_A, historical.frequency_Hz, ...
    historical.frequency_kHz, qualityPass, domainPass, ...
    linearityPass, eligible, historical.magnitude_error_dB, ...
    historical.magnitude_ci95_dB, historical.phase_error_deg, ...
    historical.phase_ci95_deg, magnitudePass, phasePass, ...
    magnitudeFail, phaseFail, state, reason, ...
    'VariableNames', {'load_A', 'frequency_Hz', 'frequency_kHz', ...
    'measurement_quality_pass', 'continuous_domain_pass', ...
    'linearity_gate_pass', 'model_eligible', 'magnitude_error_dB', ...
    'magnitude_ci95_dB', 'phase_error_deg', 'phase_ci95_deg', ...
    'magnitude_pass_bound', 'phase_pass_bound', ...
    'magnitude_fail_bound', 'phase_fail_bound', ...
    'three_state', 'classification_reason'});

[acceptancePrefixHz, physicalLimitHz, groups] = ...
    calculateLimits(classified, config.loads_A);
csvPath = fullfile(config.results_folder, ...
    'legacy_frf_three_state.csv');
jsonPath = fullfile(config.results_folder, ...
    'legacy_frf_three_state.json');
writetable(classified, csvPath);

summary = struct();
summary.test = 'historical_frf_three_state_reclassification';
summary.status = 'PASS';
summary.pass = true;
summary.source_file = strrep(historicalPath, '\', '/');
summary.source_commit = config.baseline_commit;
summary.historical_files_modified = false;
summary.point_count = height(classified);
summary.pass_count = nnz(state == "PASS");
summary.model_fail_count = nnz(state == "MODEL_FAIL");
summary.inconclusive_count = nnz(state == "INCONCLUSIVE");
summary.data_quality_pass_count = nnz(qualityPass);
summary.model_eligible_count = nnz(eligible);
summary.acceptance_prefix_limit_Hz = acceptancePrefixHz;
summary.acceptance_prefix_limit_kHz = acceptancePrefixHz / 1e3;
if isnan(physicalLimitHz)
    summary.physical_model_limit_Hz = [];
    summary.physical_model_limit_kHz = [];
    summary.physical_model_limit_status = 'NOT_ESTABLISHED';
else
    summary.physical_model_limit_Hz = physicalLimitHz;
    summary.physical_model_limit_kHz = physicalLimitHz / 1e3;
    summary.physical_model_limit_status = 'ESTABLISHED';
end
summary.limit_definitions = struct( ...
    'acceptance_prefix_limit', ...
        ['highest contiguous requested frequency for which all loads ' ...
        'and all lower groups are PASS'], ...
    'physical_model_limit', ...
        ['highest directly tested all-load group that is data-quality, ' ...
        'domain and linearity eligible and PASS']);
summary.first_nonpass = firstNonpass(classified);
summary.frequency_groups = table2struct(groups);
summary.points = table2struct(classified);
ccm_frf_diag_write_json(jsonPath, summary);

fprintf('FRF_THREE_STATE_PASS=%d\n', summary.pass);
fprintf('FRF_THREE_STATE_MODEL_FAIL_COUNT=%d\n', ...
    summary.model_fail_count);
fprintf('FRF_THREE_STATE_INCONCLUSIVE_COUNT=%d\n', ...
    summary.inconclusive_count);
fprintf('FRF_ACCEPTANCE_PREFIX_LIMIT_KHZ=%.9g\n', ...
    summary.acceptance_prefix_limit_kHz);
fprintf('FRF_PHYSICAL_MODEL_LIMIT_STATUS=%s\n', ...
    summary.physical_model_limit_status);
end

function text = classifyReason(row, qualityPass, domainPass, ...
        linearityPass, magnitudePass, phasePass, magnitudeFail, phaseFail)
reasons = strings(7, 1);
reasonIndex = 0;
if ~qualityPass
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = "measurement_quality";
end
if ~row.ci_quality_pass
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = "ci_not_converged";
end
if ~domainPass
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = "outside_continuous_domain";
end
if ~linearityPass
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = "harmonic_linearity_gate";
end
if qualityPass && domainPass && linearityPass && magnitudeFail
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = "magnitude_model_error";
end
if qualityPass && domainPass && linearityPass && phaseFail
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = "phase_model_error";
end
if qualityPass && domainPass && linearityPass && ...
        ~(magnitudePass && phasePass) && ~(magnitudeFail || phaseFail)
    reasonIndex = reasonIndex + 1;
    reasons(reasonIndex) = ...
        "confidence_interval_overlaps_acceptance_boundary";
end
reasons = reasons(1:reasonIndex);
if isempty(reasons)
    reasons = "accepted";
end
text = strjoin(reasons, '+');
end

function [prefixHz, physicalHz, groups] = calculateLimits(points, loadsA)
frequencies = unique(points.frequency_Hz, 'sorted');
allLoadsPresent = false(numel(frequencies), 1);
allPass = false(numel(frequencies), 1);
allEligible = false(numel(frequencies), 1);
cumulativePass = false(numel(frequencies), 1);
prefixHz = 0;
cumulative = true;
for index = 1:numel(frequencies)
    mask = points.frequency_Hz == frequencies(index);
    allLoadsPresent(index) = isequal(sort(points.load_A(mask)).', ...
        sort(loadsA));
    allPass(index) = allLoadsPresent(index) && ...
        all(points.three_state(mask) == "PASS");
    allEligible(index) = allLoadsPresent(index) && ...
        all(points.model_eligible(mask));
    cumulative = cumulative && allPass(index);
    cumulativePass(index) = cumulative;
    if cumulative
        prefixHz = frequencies(index);
    end
end
qualified = allPass & allEligible;
if any(qualified)
    physicalHz = max(frequencies(qualified));
else
    physicalHz = NaN;
end
groups = table(frequencies, allLoadsPresent, allEligible, allPass, ...
    cumulativePass, 'VariableNames', {'frequency_Hz', ...
    'all_loads_present', 'all_loads_model_eligible', ...
    'all_loads_pass', 'cumulative_acceptance_pass'});
end

function first = firstNonpass(points)
index = find(points.three_state ~= "PASS", 1);
if isempty(index)
    first = struct('present', false);
else
    first = struct('present', true, ...
        'load_A', points.load_A(index), ...
        'frequency_Hz', points.frequency_Hz(index), ...
        'state', char(points.three_state(index)), ...
        'reason', char(points.classification_reason(index)));
end
end

function ensureFolders(config)
if ~isfolder(config.results_folder)
    mkdir(config.results_folder);
end
if ~isfolder(config.cache_folder)
    mkdir(config.cache_folder);
end
end
