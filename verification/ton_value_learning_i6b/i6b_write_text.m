function i6b_write_text(path, text)
%I6B_WRITE_TEXT Write UTF-8 text with LF line endings.

folder = fileparts(path);
if ~isempty(folder) && ~isfolder(folder)
    mkdir(folder);
end
fileId = fopen(path, 'w', 'n', 'UTF-8');
assert(fileId >= 0, 'i6b:TextOpenFailed', ...
    'Cannot open text output: %s', path);
cleanup = onCleanup(@() fclose(fileId)); %#ok<NASGU>
text = replace(string(text), sprintf('\r\n'), newline);
fprintf(fileId, '%s', char(text));
end
