function digest = i6a_sha256_file(path)
%I6A_SHA256_FILE Return an uppercase SHA256 digest for a file.

fileId = fopen(path, 'rb');
assert(fileId >= 0, 'i6a:HashOpenFailed', ...
    'Cannot open file for SHA256: %s', path);
cleanup = onCleanup(@() fclose(fileId));
bytes = fread(fileId, Inf, '*uint8');
digest = sha256Bytes(bytes);
end

function digest = sha256Bytes(bytes)
engine = java.security.MessageDigest.getInstance('SHA-256');
if ~isempty(bytes)
    engine.update(typecast(uint8(bytes), 'int8'));
end
raw = typecast(engine.digest(), 'uint8');
digest = upper(reshape(dec2hex(raw, 2).', 1, []));
end
