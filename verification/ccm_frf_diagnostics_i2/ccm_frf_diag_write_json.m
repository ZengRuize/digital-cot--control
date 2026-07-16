function ccm_frf_diag_write_json(path, value)
%CCM_FRF_DIAG_WRITE_JSON Write pretty, deterministic diagnostic JSON.

fileId = fopen(path, 'w');
assert(fileId ~= -1, 'FRFDiag:JsonOpen', ...
    'Cannot open diagnostic JSON output: %s', path);
cleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear cleanup;
end
