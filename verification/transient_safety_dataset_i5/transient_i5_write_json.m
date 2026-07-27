function transient_i5_write_json(path, value)
%TRANSIENT_I5_WRITE_JSON Atomically write indented UTF-8 JSON.
parent = fileparts(path);
if ~isfolder(parent)
    mkdir(parent);
end
temporaryPath = [path '.tmp'];
text = jsonencode(value, 'PrettyPrint', true);
fileId = fopen(temporaryPath, 'w', 'n', 'UTF-8');
assert(fileId >= 0, 'TransientI5:JsonOpen', ...
    'Cannot open temporary JSON file: %s', temporaryPath);
cleanup = onCleanup(@() fclose(fileId));
content = [text newline];
count = fwrite(fileId, content, 'char');
assert(count == numel(content), ...
    'TransientI5:JsonWrite', 'Incomplete JSON write: %s', path);
clear cleanup;
[ok, message] = movefile(temporaryPath, path, 'f');
assert(ok, 'TransientI5:JsonCommit', ...
    'Cannot commit JSON file %s: %s', path, message);
end
