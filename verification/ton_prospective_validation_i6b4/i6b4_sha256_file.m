function digest = i6b4_sha256_file(path)
%I6B4_SHA256_FILE Return uppercase SHA-256 for a file.
assert(isfile(path), 'i6b4:ShaFileMissing', 'Missing file: %s', path);
fileId = fopen(path, 'rb');
assert(fileId >= 0, 'i6b4:HashOpenFailed', ...
    'Cannot open file for SHA256: %s', path);
cleanup = onCleanup(@() fclose(fileId)); %#ok<NASGU>
bytes = fread(fileId, Inf, '*uint8');
engine = java.security.MessageDigest.getInstance('SHA-256');
if ~isempty(bytes)
    engine.update(typecast(uint8(bytes), 'int8'));
end
raw = typecast(engine.digest(), 'uint8');
digest = upper(reshape(dec2hex(raw, 2).', 1, []));
end
