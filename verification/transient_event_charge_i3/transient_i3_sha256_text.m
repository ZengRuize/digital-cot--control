function hash = transient_i3_sha256_text(value)
%TRANSIENT_I3_SHA256_TEXT SHA-256 of one UTF-8 character/string value.

assert(ischar(value) || (isstring(value) && isscalar(value)), ...
    'TransientI3:InvalidHashText', ...
    'Text hashing requires one character vector or scalar string.');
digest = java.security.MessageDigest.getInstance('SHA-256');
digest.update(unicode2native(char(value), 'UTF-8'));
hash = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', ...
    1, []));
end
