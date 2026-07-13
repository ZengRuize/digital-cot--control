function theory_logic_write_json(path, value)
%THEORY_LOGIC_WRITE_JSON Write deterministic, human-readable JSON.

fileId = fopen(path, 'w');
assert(fileId ~= -1, 'TheoryLogic:CannotWriteJson', ...
    'Cannot open JSON output: %s', path);
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear fileCleanup;
end
