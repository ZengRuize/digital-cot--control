function i6b4_write_json(path, value)
%I6B4_WRITE_JSON Atomically write pretty JSON.
folder = fileparts(path); if ~isfolder(folder), mkdir(folder); end
temporary = [path '.tmp'];
text = jsonencode(value, PrettyPrint=true);
fid = fopen(temporary, 'w', 'n', 'UTF-8'); assert(fid >= 0);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid, '%s\n', text); clear cleanup;
movefile(temporary, path, 'f');
end
