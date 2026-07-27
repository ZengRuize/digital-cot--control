function value = transient_i5_timestamp_now()
%TRANSIENT_I5_TIMESTAMP_NOW Return an ISO-8601 UTC timestamp.
value = char(datetime('now', 'TimeZone', 'UTC', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
