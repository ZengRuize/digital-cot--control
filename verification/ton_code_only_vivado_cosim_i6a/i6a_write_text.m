function i6a_write_text(path, text)
%I6A_WRITE_TEXT Write UTF-8 text without platform-dependent conversion.

folder = fileparts(path);
if ~isempty(folder) && ~isfolder(folder)
    mkdir(folder);
end
fileId = fopen(path, 'w', 'n', 'UTF-8');
assert(fileId >= 0, 'i6a:TextOpenFailed', ...
    'Cannot open text output: %s', path);
cleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s', char(string(text)));
end
