function stamp = transient_i3_timestamp_now()
%TRANSIENT_I3_TIMESTAMP_NOW Current UTC ISO-8601 timestamp.

stamp = char(datetime('now', 'TimeZone', 'UTC', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSSXXX'));
end
