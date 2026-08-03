function i6a_write_json(path, value)
%I6A_WRITE_JSON Write stable, human-readable UTF-8 JSON.

folder = fileparts(path);
if ~isempty(folder) && ~isfolder(folder)
    mkdir(folder);
end
fileId = fopen(path, 'w', 'n', 'UTF-8');
assert(fileId >= 0, 'i6a:JsonOpenFailed', ...
    'Cannot open JSON output: %s', path);
cleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
end
