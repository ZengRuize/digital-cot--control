function transient_i3_write_json(path, value)
%TRANSIENT_I3_WRITE_JSON Write pretty UTF-8 JSON with a trailing newline.

parent = fileparts(path);
if ~isfolder(parent)
    mkdir(parent);
end

temporaryPath = [tempname(parent) '.json.tmp'];
temporaryCleanup = onCleanup(@() deleteIfPresent(temporaryPath));
fileId = fopen(temporaryPath, 'w', 'n', 'UTF-8');
assert(fileId ~= -1, 'TransientI3:CannotWriteJson', ...
    'Cannot open temporary JSON output: %s', temporaryPath);
cleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear cleanup;

source = javaObject('java.io.File', temporaryPath).toPath();
target = javaObject('java.io.File', path).toPath();
options = javaArray('java.nio.file.CopyOption', 2);
options(1) = javaMethod('valueOf', ...
    'java.nio.file.StandardCopyOption', 'ATOMIC_MOVE');
options(2) = javaMethod('valueOf', ...
    'java.nio.file.StandardCopyOption', 'REPLACE_EXISTING');
javaMethod('move', 'java.nio.file.Files', source, target, options);
clear temporaryCleanup;
end

function deleteIfPresent(path)
if isfile(path)
    delete(path);
end
end
