function fit = theory_frf_synchronous_fit(time, values, frequencyHz)
%THEORY_FRF_SYNCHRONOUS_FIT Actual-time least-squares harmonic estimator.
%   Fits offset, linear trend, and the first three harmonics.  Complex
%   phasors use y(t)=real(Y*exp(j*w*t)).

arguments
    time (:, 1) double
    values (:, 1) double
    frequencyHz (1, 1) double {mustBePositive}
end
assert(numel(time) == numel(values), ...
    'FRF fit time and value vectors must have equal length.');
finiteMask = isfinite(time) & isfinite(values);
time = time(finiteMask);
values = values(finiteMask);
[time, uniqueIndex] = unique(time, 'last');
values = values(uniqueIndex);
assert(numel(time) >= 32, ...
    'FRF fit requires at least 32 finite unique samples.');

timeCentre = mean(time);
timeScale = max(time) - min(time);
assert(timeScale > 0, 'FRF fit has no time extent.');
trendTime = (time - timeCentre) / timeScale;
omega = 2 * pi * frequencyHz;
design = [ones(size(time)), trendTime];
for harmonic = 1:3
    design = [design, cos(harmonic * omega * time), ... %#ok<AGROW>
        sin(harmonic * omega * time)]; %#ok<AGROW>
end
coefficients = design \ values;
estimate = design * coefficients;
residual = values - estimate;

phasors = complex(zeros(1, 3));
for harmonic = 1:3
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
fit.thd = hypot(abs(phasors(2)), abs(phasors(3))) / ...
    max(abs(phasors(1)), realmin);
fit.residual_rms = sqrt(mean(residual .^ 2));
fit.total_ac_rms = sqrt(mean((values - mean(values)) .^ 2));
fit.fundamental_snr_db = 20 * log10( ...
    max(abs(phasors(1)) / sqrt(2), realmin) / ...
    max(fit.residual_rms, realmin));
fit.sample_count = numel(time);
fit.start_time_s = time(1);
fit.stop_time_s = time(end);
end
