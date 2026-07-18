function identity = transient_i3_atomic_save_mat(path, payload)
%TRANSIENT_I3_ATOMIC_SAVE_MAT Atomically publish a v7.3 MAT payload.

assert(isstruct(payload) && isscalar(payload), ...
    'TransientI3:InvalidMatPayload', ...
    'Atomic MAT payload must be a scalar structure.');
parent = fileparts(path);
if ~isfolder(parent)
    mkdir(parent);
end
temporaryPath = [tempname(parent) '.mat.tmp'];
cleanup = onCleanup(@() deleteIfPresent(temporaryPath));
save(temporaryPath, '-struct', 'payload', '-v7.3');
source = javaObject('java.io.File', temporaryPath).toPath();
target = javaObject('java.io.File', path).toPath();
options = javaArray('java.nio.file.CopyOption', 2);
options(1) = javaMethod('valueOf', ...
    'java.nio.file.StandardCopyOption', 'ATOMIC_MOVE');
options(2) = javaMethod('valueOf', ...
    'java.nio.file.StandardCopyOption', 'REPLACE_EXISTING');
javaMethod('move', 'java.nio.file.Files', source, target, options);
clear cleanup;
identity = transient_i3_file_identity(path);
end

function deleteIfPresent(path)
if isfile(path)
    delete(path);
end
end
