function digest = i6b_sha256_file(path)
%I6B_SHA256_FILE Return an uppercase SHA256 digest for one file.

fileId = fopen(path, 'rb');
assert(fileId >= 0, 'i6b:HashOpenFailed', ...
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
