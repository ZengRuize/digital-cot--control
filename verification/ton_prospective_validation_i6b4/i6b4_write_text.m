function i6b4_write_text(path, text)
%I6B4_WRITE_TEXT Atomically write UTF-8 text.
folder = fileparts(path); if ~isfolder(folder), mkdir(folder); end
temporary = [path '.tmp'];
fid = fopen(temporary, 'w', 'n', 'UTF-8'); assert(fid >= 0);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid, '%s', text); clear cleanup;
movefile(temporary, path, 'f');
end
