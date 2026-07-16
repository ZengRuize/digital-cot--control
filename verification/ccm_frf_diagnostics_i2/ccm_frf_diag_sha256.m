function digestText = ccm_frf_diag_sha256(value, kind)
%CCM_FRF_DIAG_SHA256 Hash a file or a canonical JSON-encoded value.

arguments
    value
    kind (1, 1) string {mustBeMember(kind, ["file", "json"])}
end

switch kind
    case "file"
        path = string(value);
        assert(isscalar(path) && isfile(path), ...
            'FRFDiag:HashFile', 'Cannot hash missing file: %s', path);
        fileId = fopen(path, 'r');
        assert(fileId ~= -1, 'FRFDiag:HashRead', ...
            'Cannot read file for SHA256: %s', path);
        cleanup = onCleanup(@() fclose(fileId));
        bytes = fread(fileId, Inf, '*uint8');
        clear cleanup;
    case "json"
        bytes = unicode2native(jsonencode(value), 'UTF-8');
        bytes = reshape(uint8(bytes), [], 1);
end

engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(bytes);
digest = typecast(engine.digest(), 'uint8');
digestText = string(lower(reshape(dec2hex(digest, 2).', 1, [])));
end
