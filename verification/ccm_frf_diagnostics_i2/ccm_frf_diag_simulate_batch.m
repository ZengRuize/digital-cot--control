function [out, metadata, artifactPaths] = ccm_frf_diag_simulate_batch( ...
        harness, cases, config, parameters, postprocessModes, caseIds, ...
        artifactTargets, provenanceRecords)
%CCM_FRF_DIAG_SIMULATE_BATCH Run a case table with SimulationInput.

arguments
    harness (1, 1) struct
    cases table
    config (1, 1) struct
    parameters (1, 1) struct
    postprocessModes string = strings(0, 1)
    caseIds string = strings(0, 1)
    artifactTargets string = strings(0, 1)
    provenanceRecords struct = struct.empty(0, 1)
end

required = {'load_A', 'frequency_Hz', 'amplitude_peak_A', ...
    'discard_cycles', 'measure_cycles'};
assert(all(ismember(required, cases.Properties.VariableNames)), ...
    'FRFDiag:CaseColumns', 'Simulation case table is incomplete.');
assert(height(cases) > 0, 'FRFDiag:NoCases', ...
    'At least one simulation case is required.');
workerPostprocess = ~isempty(postprocessModes);
if workerPostprocess
    assert(numel(postprocessModes) == height(cases) && ...
        numel(caseIds) == height(cases), ...
        'FRFDiag:PostprocessCases', ...
        'Postprocess mode and case ID counts must match the case table.');
    postprocessModes = reshape(postprocessModes, [], 1);
    caseIds = reshape(caseIds, [], 1);
    artifactFolder = fullfile(config.cache_folder, 'postsim_artifacts');
    if ~isfolder(artifactFolder)
        mkdir(artifactFolder);
    end
    artifactPaths = strings(height(cases), 1);
    if ~isempty(artifactTargets)
        assert(numel(artifactTargets) == height(cases), ...
            'FRFDiag:ArtifactTargets', ...
            'Artifact target count must match the case table.');
        artifactTargets = reshape(artifactTargets, [], 1);
    end
    if isempty(provenanceRecords)
        provenanceRecords = repmat(defaultProvenance(), ...
            height(cases), 1);
    else
        assert(numel(provenanceRecords) == height(cases), ...
            'FRFDiag:ArtifactProvenance', ...
            'Artifact provenance count must match the case table.');
        provenanceRecords = reshape(provenanceRecords, [], 1);
    end
else
    artifactPaths = strings(0, 1);
end

in(1, height(cases)) = Simulink.SimulationInput(harness.model_name);
metadataCell = cell(height(cases), 1);
for index = 1:height(cases)
    [in(index), metadataCell{index}] = ccm_frf_diag_make_input( ...
        harness.model_name, cases.load_A(index), ...
        cases.frequency_Hz(index), cases.amplitude_peak_A(index), ...
        cases.discard_cycles(index), cases.measure_cycles(index), ...
        config, parameters);
    if workerPostprocess
        if isempty(artifactTargets)
            artifactPaths(index) = string(tempname(artifactFolder));
        else
            artifactPaths(index) = artifactTargets(index);
        end
        mode = postprocessModes(index);
        caseId = caseIds(index);
        metadataForCase = metadataCell{index};
        artifactBase = artifactPaths(index);
        provenance = provenanceRecords(index);
        in(index) = in(index).setPostSimFcn(@(simOut) ...
            ccm_frf_diag_postprocess(simOut, mode, metadataForCase, ...
            caseId, config, parameters, artifactBase, provenance));
    end
end
metadata = vertcat(metadataCell{:});

if config.parallel_workers > 1
    pool = gcp('nocreate');
    if isempty(pool) || pool.NumWorkers ~= config.parallel_workers
        if ~isempty(pool)
            delete(pool);
        end
        pool = parpool('local', config.parallel_workers);
    end
    attachedFiles = {harness.model_file, harness.init_copy};
    if workerPostprocess
        diagnosticSources = dir(fullfile( ...
            config.verification_folder, '*.m'));
        diagnosticPaths = arrayfun(@(item) fullfile( ...
            item.folder, item.name), diagnosticSources, ...
            'UniformOutput', false);
        attachedFiles = [attachedFiles, diagnosticPaths.'];
    end
    addAttachedFiles(pool, attachedFiles);
    out = parsim(in, ...
        'UseFastRestart', 'on', ...
        'ShowProgress', 'off');
else
    out = sim(in, 'UseFastRestart', 'on', 'ShowProgress', 'off');
end
for index = 1:numel(out)
    assert(strlength(string(out(index).ErrorMessage)) == 0, ...
        'FRFDiag:SimulationError', ...
        'Diagnostic simulation %d failed: %s', ...
        index, out(index).ErrorMessage);
    if workerPostprocess
        artifactBase = artifactPaths(index);
        [publishedPath, failurePath] = ...
            ccm_frf_diag_resolve_published_artifact( ...
            artifactBase);
        if strlength(failurePath) > 0
            failed = load(failurePath, 'failure');
            error('FRFDiag:PostprocessFailure', ...
                'Worker-side analysis %d failed: %s', ...
                index, failed.failure.message);
        end
        artifactPaths(index) = publishedPath;
        returnedVariables = string(who(out(index)));
        assert(~any(returnedVariables == "logsout"), ...
            'FRFDiag:PostprocessTransfer', ...
            ['Diagnostic simulation %d returned raw logsout instead of ' ...
            'the memory-safe artifact contract.'], index);
        assert(isfile(artifactPaths(index)), ...
            'FRFDiag:PostprocessArtifact', ...
            'Diagnostic simulation %d did not create its artifact.', ...
            index);
        artifactInfo = whos('-file', artifactPaths(index));
        artifactVariables = string({artifactInfo.name});
        expectedVariables = expectedArtifactVariables( ...
            postprocessModes(index));
        assert(all(ismember(expectedVariables, artifactVariables)), ...
            'FRFDiag:PostprocessArtifact', ...
            ['Diagnostic simulation %d artifact is incomplete for ' ...
            'mode %s.'], index, postprocessModes(index));
    end
end
end

function variables = expectedArtifactVariables(mode)
switch mode
    case "dynamic_reduced"
        variables = ["run", "cycles", "provenance"];
    case "dynamic_full"
        variables = ["analysis", "provenance"];
    case "static"
        variables = ["row", "codeTrace", "provenance"];
    otherwise
        error('FRFDiag:PostprocessMode', ...
            'Unsupported artifact mode: %s', mode);
end
end

function provenance = defaultProvenance()
provenance = struct( ...
    'schema_version', uint32(0), ...
    'origin', "UNSPECIFIED", ...
    'generation_provenance_embedded', false);
end
