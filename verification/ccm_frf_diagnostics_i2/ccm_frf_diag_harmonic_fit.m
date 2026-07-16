function fit = ccm_frf_diag_harmonic_fit( ...
        time, values, frequencyHz, harmonicCount)
%CCM_FRF_DIAG_HARMONIC_FIT Actual-time least-squares harmonic estimator.

arguments
    time (:, 1) double
    values (:, 1) double
    frequencyHz (1, 1) double {mustBePositive}
    harmonicCount (1, 1) double {mustBeInteger, mustBePositive} = 10
end
assert(numel(time) == numel(values), 'FRFDiag:FitSize', ...
    'Fit time and value vectors must have equal length.');
finiteMask = isfinite(time) & isfinite(values);
time = time(finiteMask);
values = values(finiteMask);
[time, uniqueIndex] = unique(time, 'last');
values = values(uniqueIndex);
assert(numel(time) >= max(32, 4 * harmonicCount), ...
    'FRFDiag:FitSamples', 'Not enough samples for harmonic fit.');

timeCentre = mean(time);
timeScale = max(time) - min(time);
assert(timeScale > 0, 'FRFDiag:FitExtent', ...
    'Harmonic fit has no time extent.');
trendTime = (time - timeCentre) / timeScale;
omega = 2 * pi * frequencyHz;
design = [ones(size(time)), trendTime];
for harmonic = 1:harmonicCount
    design = [design, cos(harmonic * omega * time), ... %#ok<AGROW>
        sin(harmonic * omega * time)]; %#ok<AGROW>
end
coefficients = design \ values;
estimate = design * coefficients;
residual = values - estimate;

phasors = complex(zeros(1, harmonicCount));
for harmonic = 1:harmonicCount
    cosineIndex = 2 + 2 * harmonic - 1;
    sineIndex = cosineIndex + 1;
    phasors(harmonic) = coefficients(cosineIndex) - ...
        1i * coefficients(sineIndex);
end

fit.dc = coefficients(1);
fit.normalized_trend = coefficients(2);
fit.phasors = phasors;
fit.fundamental = phasors(1);
fit.peak = abs(phasors(1));
fit.phase_deg = angle(phasors(1)) * 180 / pi;
fit.thd = sqrt(sum(abs(phasors(2:end)) .^ 2)) / ...
    max(abs(phasors(1)), realmin);
fit.thd_2_3 = hypot(abs(phasors(2)), abs(phasors(3))) / ...
    max(abs(phasors(1)), realmin);
fit.residual_rms = sqrt(mean(residual .^ 2));
fit.sample_count = numel(time);
fit.start_time_s = time(1);
fit.stop_time_s = time(end);
end
