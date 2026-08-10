function digest = i6b4_sha256_file(path)
%I6B4_SHA256_FILE Return uppercase SHA-256 for a file.
assert(isfile(path), 'i6b4:ShaFileMissing', 'Missing file: %s', path);
stream = java.io.FileInputStream(java.io.File(path));
cleanup = onCleanup(@() stream.close()); %#ok<NASGU>
md = java.security.MessageDigest.getInstance('SHA-256');
buffer = zeros(1, 1024 * 1024, 'int8');
while true
    count = stream.read(buffer, 0, numel(buffer));
    if count < 0, break; end
    md.update(buffer(1:count));
end
digest = upper(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2).', 1, []));
end
