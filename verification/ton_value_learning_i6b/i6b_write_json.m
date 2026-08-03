function i6b_write_json(path, value)
%I6B_WRITE_JSON Write human-readable UTF-8 JSON without manual edits.

folder = fileparts(path);
if ~isempty(folder) && ~isfolder(folder)
    mkdir(folder);
end
fileId = fopen(path, 'w', 'n', 'UTF-8');
assert(fileId >= 0, 'i6b:JsonOpenFailed', ...
    'Cannot open JSON output: %s', path);
cleanup = onCleanup(@() fclose(fileId)); %#ok<NASGU>
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
end
