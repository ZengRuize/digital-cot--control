function metrics = i6a_read_metric_csv(path)
%I6A_READ_METRIC_CSV Convert a metric,value CSV into a scalar struct.
%
% Do not use readtable type inference here.  This deliberately mixed column
% contains numbers and the literal NONE; automatic import can treat numeric
% values as character code points and NONE as a missing token.

lines = readlines(path);
assert(~isempty(lines) && strtrim(lines(1)) == "metric,value", ...
    'i6a:MetricCsvSchema', 'Unexpected metric CSV schema: %s', path);

metrics = struct();
for row = 2:numel(lines)
    line = char(lines(row));
    if isempty(strtrim(line))
        continue
    end
    comma = find(line == ',', 1, 'first');
    assert(~isempty(comma), 'i6a:MetricCsvRow', ...
        'Metric CSV row has no comma: %s', line);
    name = matlab.lang.makeValidName(strtrim(line(1:comma-1)));
    valueText = string(strtrim(line(comma+1:end)));
    valueNumber = str2double(char(valueText));
    if strlength(valueText) == 0
        value = '';
    elseif ~isnan(valueNumber)
        value = double(valueNumber);
    else
        value = char(valueText);
    end
    metrics.(name) = value;
end
end
