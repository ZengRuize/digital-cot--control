function [time, values, finitePass] = ccm_frf_diag_series( ...
        logs, name, startTime, stopTime)
%CCM_FRF_DIAG_SERIES Return unique samples in an inclusive window.
%   FINITEPASS reports whether the original log has a finite timebase and
%   whether its samples in the requested window are finite. Non-finite
%   values are removed only so downstream diagnostics can still be
%   calculated and classified INCONCLUSIVE; they are never silently
%   converted into a data-quality PASS.

series = logs.get(name).Values;
timeRaw = double(series.Time(:));
valuesRaw = squeeze(double(series.Data));
valuesRaw = valuesRaw(:);
assert(numel(timeRaw) == numel(valuesRaw), 'FRFDiag:SeriesShape', ...
    'Signal %s has inconsistent time and data lengths.', name);
finiteTime = isfinite(timeRaw);
windowMask = finiteTime & timeRaw >= startTime & timeRaw <= stopTime;
finitePass = all(finiteTime) && all(isfinite(valuesRaw(windowMask)));
finiteMask = finiteTime & isfinite(valuesRaw);
timeAll = timeRaw(finiteMask);
valuesAll = valuesRaw(finiteMask);
assert(~isempty(timeAll), 'FRFDiag:SeriesEmpty', ...
    'Signal %s contains no finite samples.', name);
if any(diff(timeAll) <= 0)
    [timeAll, uniqueIndex] = unique(timeAll, 'last');
    valuesAll = valuesAll(uniqueIndex);
end
assert(startTime >= timeAll(1) && stopTime <= timeAll(end), ...
    'FRFDiag:SeriesExtent', ...
    ['Signal %s does not cover [%.17g, %.17g] s: finite extent is ' ...
    '[%.17g, %.17g] s and raw extent is [%.17g, %.17g] s.'], ...
    name, startTime, stopTime, timeAll(1), timeAll(end), ...
    timeRaw(1), timeRaw(end));
inside = timeAll > startTime & timeAll < stopTime;
time = [startTime; timeAll(inside); stopTime];
values = [interp1(timeAll, valuesAll, startTime, 'linear'); ...
    valuesAll(inside); interp1(timeAll, valuesAll, stopTime, 'linear')];
assert(numel(time) >= 32 && all(diff(time) > 0), ...
    'FRFDiag:SeriesWindow', ...
    'Signal %s has an invalid or undersampled diagnostic window.', name);
end
