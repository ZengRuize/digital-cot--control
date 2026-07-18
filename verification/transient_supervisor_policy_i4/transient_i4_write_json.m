function transient_i4_write_json(path, value)
%TRANSIENT_I4_WRITE_JSON Atomically write indented UTF-8 JSON.
parent = fileparts(path);
if ~isfolder(parent)
    mkdir(parent);
end
temporaryPath = [path '.tmp'];
text = jsonencode(value, 'PrettyPrint', true);
fileId = fopen(temporaryPath, 'w', 'n', 'UTF-8');
assert(fileId >= 0, 'TransientI4:JsonOpen', ...
    'Cannot open temporary JSON file: %s', temporaryPath);
cleanup = onCleanup(@() fclose(fileId));
count = fwrite(fileId, [text newline], 'char');
assert(count == numel([text newline]), ...
    'TransientI4:JsonWrite', 'Incomplete JSON write: %s', path);
clear cleanup;
[ok, message] = movefile(temporaryPath, path, 'f');
assert(ok, 'TransientI4:JsonCommit', ...
    'Cannot commit JSON file %s: %s', path, message);
end
