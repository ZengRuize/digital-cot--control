function theory_power_write_json(path, value)
%THEORY_POWER_WRITE_JSON Write deterministic human-readable JSON evidence.

fileId = fopen(path, 'w');
assert(fileId ~= -1, 'TheoryPower:CannotWriteJson', ...
    'Cannot open JSON output: %s', path);
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear fileCleanup;
end
