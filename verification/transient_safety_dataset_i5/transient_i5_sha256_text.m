function hash = transient_i5_sha256_text(value)
%TRANSIENT_I5_SHA256_TEXT Return SHA-256 of UTF-8 text.
assert(ischar(value) || (isstring(value) && isscalar(value)), ...
    'TransientI5:InvalidHashText', ...
    'Text hashing requires one character vector or scalar string.');
digest = java.security.MessageDigest.getInstance('SHA-256');
digest.update(unicode2native(char(value), 'UTF-8'));
hash = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', ...
    1, []));
end
