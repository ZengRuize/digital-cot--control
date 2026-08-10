function i6b1_write_json(path, value)
%I6B1_WRITE_JSON Write reproducible UTF-8 JSON with LF endings.

folder = fileparts(path);
if ~isempty(folder) && ~isfolder(folder), mkdir(folder); end
text = jsonencode(value, PrettyPrint=true);
i6b1_write_text(path, string(text) + newline);
end
