function key = i6a_content_key(files)
%I6A_CONTENT_KEY Hash ordered file paths and bytes for a simulator work key.

arguments
    files (1,:) cell
end

payload = strings(numel(files), 1);
for index = 1:numel(files)
    filePath = char(files{index});
    payload(index) = string(strrep(filePath, '\', '/')) + "|" + ...
        string(i6a_sha256_file(filePath));
end
text = char(join(payload, newline));
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(typecast(unicode2native(text, 'UTF-8'), 'int8'));
raw = typecast(engine.digest(), 'uint8');
digest = upper(reshape(dec2hex(raw, 2).', 1, []));
key = digest(1:16);
end
