function out = ccm_frf_diag_postprocess(out, mode, metadata, caseId, ...
        config, parameters, artifactBase, provenance)
%CCM_FRF_DIAG_POSTPROCESS Analyse large logs before worker transfer.
%   parsim otherwise serializes the full multi-million-sample logsout
%   dataset for every worker.  This callback preserves the original
%   simulation and logging cadence, analyses the complete worker-local
%   dataset, writes a case artifact, and removes only the already-analysed
%   raw logs from the SimulationOutput returned to the client process.

arguments
    out (1, 1) Simulink.SimulationOutput
    mode (1, 1) string
    metadata (1, 1) struct
    caseId (1, 1) string
    config (1, 1) struct
    parameters (1, 1) struct
    artifactBase (1, 1) string
    provenance (1, 1) struct = struct()
end

logs = out.logsout;
% Keep LOGS owned by the SimulationOutput during analysis.  For large
% Datasets, removing the property here can invalidate shared backing data
% even though a local MATLAB reference still exists.  Every success and
% caught-failure path removes logsout before this function returns, so the
% client process still never receives the raw Dataset.
artifactStatus = "PASS";
failureIdentifier = "";
failureMessage = "";
try
    switch mode
        case "dynamic_reduced"
            analysis = ccm_frf_diag_analyse_dynamic( ...
                logs, metadata, caseId, config, true);
            run = analysis.run;
            cycles = analysis.cycles;
            out = removeRawLogs(out);
            clear analysis logs;
            payload = struct('run', run, 'cycles', cycles, ...
                'provenance', provenance);
        case "dynamic_full"
            analysis = ccm_frf_diag_analyse_dynamic( ...
                logs, metadata, caseId, config, true);
            out = removeRawLogs(out);
            clear logs;
            payload = struct('analysis', analysis, ...
                'provenance', provenance);
        case "static"
            analysis = ccm_frf_diag_analyse_static( ...
                logs, metadata, caseId, config, parameters);
            row = analysis.row;
            codeTrace = analysis.code_trace;
            out = removeRawLogs(out);
            clear analysis logs;
            payload = struct('row', row, 'codeTrace', codeTrace, ...
                'provenance', provenance);
        otherwise
            error('FRFDiag:PostprocessMode', ...
                'Unsupported worker-side postprocess mode: %s', mode);
    end
    [artifactPath, ~] = ccm_frf_diag_atomic_save(artifactBase, payload);
catch exception
    out = removeRawLogs(out);
    clear logs analysis run cycles row codeTrace payload;
    artifactStatus = "FAIL";
    failureIdentifier = string(exception.identifier);
    failureMessage = string(getReport( ...
        exception, 'extended', 'hyperlinks', 'off'));
    failure = struct( ...
        'case_id', caseId, ...
        'mode', mode, ...
        'identifier', failureIdentifier, ...
        'message', failureMessage);
    failurePayload = struct('failure', failure, ...
        'provenance', provenance);
    failureBase = artifactBase + ".failure_" + ...
        string(char(java.util.UUID.randomUUID()));
    [artifactPath, ~] = ccm_frf_diag_atomic_save( ...
        failureBase, failurePayload);
end

assert(isfile(artifactPath), 'FRFDiag:PostprocessArtifact', ...
    'Worker-side postprocess did not create %s.', artifactPath);
artifactInfo = dir(artifactPath);
userData = struct( ...
    'case_id', caseId, ...
    'mode', mode, ...
    'status', artifactStatus, ...
    'artifact_path', artifactPath, ...
    'artifact_bytes', artifactInfo.bytes, ...
    'raw_logs_transferred_to_client', false, ...
    'failure_identifier', failureIdentifier, ...
    'failure_message', failureMessage);
out = setUserData(out, userData);
end

function out = removeRawLogs(out)
if any(string(who(out)) == "logsout")
    out = removeProperty(out, 'logsout');
end
end
