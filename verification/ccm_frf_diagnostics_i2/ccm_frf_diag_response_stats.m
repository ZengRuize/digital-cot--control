function stats = ccm_frf_diag_response_stats(cycleTable, cycleCount, inputKind)
%CCM_FRF_DIAG_RESPONSE_STATS Estimate FRF and 95% CI from cycle phasors.

arguments
    cycleTable table
    cycleCount (1, 1) double {mustBeInteger, mustBePositive}
    inputKind (1, 1) string {mustBeMember(inputKind, ...
        ["command", "physical"])}
end
assert(height(cycleTable) >= cycleCount, 'FRFDiag:CycleCount', ...
    'Requested response prefix is longer than the cycle table.');

subset = cycleTable(1:cycleCount, :);
v = complex(subset.vout_real_V, subset.vout_imag_V);
if inputKind == "command"
    current = complex(subset.command_real_A, subset.command_imag_A);
else
    current = complex(subset.physical_real_A, subset.physical_imag_A);
end
zCycles = -v ./ current;
zReference = -mean(v) / mean(current);

magnitudeDb = 20 * log10(max(abs(zCycles), realmin));
phaseDeltaDeg = ccm_frf_diag_wrap_degrees( ...
    angle(zCycles / zReference) * 180 / pi);
tCritical = studentCritical95(cycleCount - 1);
hacLag = min(floor(sqrt(cycleCount)), cycleCount - 1);
magnitudeCiDb = tCritical * hacStandardError(magnitudeDb, hacLag);
phaseCiDeg = tCritical * hacStandardError(phaseDeltaDeg, hacLag);
crossSpectrum = mean(v .* conj(current));
coherence = abs(crossSpectrum) ^ 2 / max( ...
    mean(abs(v) .^ 2) * mean(abs(current) .^ 2), realmin);
coherence = min(1, max(0, real(coherence)));

stats.cycle_count = cycleCount;
stats.zout = zReference;
stats.zout_magnitude_mOhm = 1e3 * abs(zReference);
stats.zout_phase_deg = angle(zReference) * 180 / pi;
stats.magnitude_ci95_dB = magnitudeCiDb;
stats.phase_ci95_deg = phaseCiDeg;
stats.cycle_phasor_coherence = coherence;
stats.input_fundamental_peak_A = abs(mean(current));
stats.vout_fundamental_peak_mV = 1e3 * abs(mean(v));
stats.ci_method = "cycle_repeatability_Newey_West_Bartlett_95pct";
stats.hac_lag_cycles = hacLag;
end

function standardError = hacStandardError(values, lagCount)
values = values(:);
sampleCount = numel(values);
centred = values - mean(values);
longRunVariance = sum(centred .^ 2) / sampleCount;
for lag = 1:lagCount
    covariance = sum(centred(1 + lag:end) .* ...
        centred(1:end - lag)) / sampleCount;
    bartlettWeight = 1 - lag / (lagCount + 1);
    longRunVariance = longRunVariance + ...
        2 * bartlettWeight * covariance;
end
standardError = sqrt(max(longRunVariance, 0) / sampleCount);
end

function critical = studentCritical95(degreesFreedom)
lookup = [12.706, 4.303, 3.182, 2.776, 2.571, 2.447, 2.365, ...
    2.306, 2.262, 2.228, 2.201, 2.179, 2.160, 2.145, 2.131, ...
    2.120, 2.110, 2.101, 2.093, 2.086, 2.080, 2.074, 2.069, ...
    2.064, 2.060, 2.056, 2.052, 2.048, 2.045, 2.042];
if degreesFreedom <= numel(lookup)
    critical = lookup(max(1, degreesFreedom));
else
    % Cornish-Fisher expansion of t_(0.975,nu), accurate for nu > 30.
    z = 1.959963984540054;
    nu = degreesFreedom;
    critical = z + (z ^ 3 + z) / (4 * nu) + ...
        (5 * z ^ 5 + 16 * z ^ 3 + 3 * z) / (96 * nu ^ 2) + ...
        (3 * z ^ 7 + 19 * z ^ 5 + 17 * z ^ 3 - 15 * z) / ...
        (384 * nu ^ 3);
end
end
