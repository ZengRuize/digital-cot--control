function [artifactPath, fileSha256] = ccm_frf_diag_atomic_save( ...
        artifactBase, payload)
%CCM_FRF_DIAG_ATOMIC_SAVE Publish an immutable content-addressed MAT file.
%   The payload is first saved under a unique partial name in the target
%   directory.  Only a complete file is renamed to its SHA256-suffixed
%   final name.  Existing evidence is never overwritten or deleted.

arguments
    artifactBase (1, 1) string
    payload (1, 1) struct
end

folder = string(fileparts(artifactBase));
assert(strlength(folder) > 0, 'FRFDiag:AtomicFolder', ...
    'Atomic artifact base must include a folder.');
if ~isfolder(folder)
    mkdir(folder);
end

token = erase(string(char(java.util.UUID.randomUUID())), "-");
partialPath = artifactBase + ".p_" + token + ".mat";
assert(~isfile(partialPath), 'FRFDiag:AtomicPartialCollision', ...
    'Unexpected partial-artifact collision: %s', partialPath);
save(partialPath, '-struct', 'payload', '-v7.3');
assert(isfile(partialPath), 'FRFDiag:AtomicPartialMissing', ...
    'MATLAB did not create partial artifact: %s', partialPath);

fileSha256 = ccm_frf_diag_sha256(partialPath, "file");
artifactPath = artifactBase + "." + fileSha256 + ".mat";
assert(~isfile(artifactPath), 'FRFDiag:AtomicEvidenceConflict', ...
    ['Refusing to overwrite an existing content-addressed artifact. ' ...
    'The new partial file is retained at %s.'], partialPath);
[moved, message] = movefile(partialPath, artifactPath);
assert(moved && isfile(artifactPath), 'FRFDiag:AtomicRename', ...
    ['Failed to atomically publish %s: %s. The partial file is retained ' ...
    'for audit.'], artifactPath, message);
assert(ccm_frf_diag_sha256(artifactPath, "file") == fileSha256, ...
    'FRFDiag:AtomicHashMismatch', ...
    'Published artifact hash does not match its content-addressed name.');
end
