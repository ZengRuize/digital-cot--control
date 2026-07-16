function [publishedPath, failurePath] = ...
        ccm_frf_diag_resolve_published_artifact(artifactBase)
%CCM_FRF_DIAG_RESOLVE_PUBLISHED_ARTIFACT Resolve one immutable worker file.
%   Partials are retained but ignored. A content hash mismatch, duplicate
%   success/failure, or mixed success and failure is a hard audit error.

arguments
    artifactBase (1, 1) string
end

[folder, leaf, baseSuffix] = fileparts(char(artifactBase));
% artifactBase is deliberately extensionless, but case IDs and rerun
% tokens may contain dots (for example L49.5 or .r_deadbeef). fileparts
% treats the final dot segment as an extension, so restore it before
% matching the immutable SHA256 suffix.
leaf = [leaf baseSuffix];
assert(isfolder(folder), 'FRFDiag:PostprocessArtifactFolder', ...
    'Worker-side artifact folder is missing: %s', folder);
listing = dir(fullfile(folder, [leaf '.*.mat']));
successPattern = ['^' regexptranslate('escape', leaf) ...
    '\.([0-9a-f]{64})\.mat$'];
failurePattern = ['^' regexptranslate('escape', leaf) ...
    '\.failure_[^.]+\.([0-9a-f]{64})\.mat$'];
successPaths = strings(0, 1);
failurePaths = strings(0, 1);
for index = 1:numel(listing)
    successToken = regexp(listing(index).name, successPattern, ...
        'tokens', 'once');
    failureToken = regexp(listing(index).name, failurePattern, ...
        'tokens', 'once');
    if isempty(successToken) && isempty(failureToken)
        continue;
    end
    path = string(fullfile(listing(index).folder, listing(index).name));
    if ~isempty(successToken)
        expectedHash = string(successToken{1});
        successPaths(end + 1, 1) = path; %#ok<AGROW>
    else
        expectedHash = string(failureToken{1});
        failurePaths(end + 1, 1) = path; %#ok<AGROW>
    end
    assert(ccm_frf_diag_sha256(path, "file") == expectedHash, ...
        'FRFDiag:PostprocessArtifactHash', ...
        'Worker-side artifact content hash mismatch: %s', path);
end
assert(numel(successPaths) <= 1 && numel(failurePaths) <= 1, ...
    'FRFDiag:PostprocessArtifactConflict', ...
    ['Multiple immutable worker artifacts exist for one target base. ' ...
    'Refusing silent selection.']);
assert(~isempty(successPaths) || ~isempty(failurePaths), ...
    'FRFDiag:PostprocessArtifact', ...
    'Worker-side postprocess did not publish an artifact for %s.', ...
    artifactBase);
assert(isempty(successPaths) || isempty(failurePaths), ...
    'FRFDiag:PostprocessArtifactConflict', ...
    ['Both success and failure artifacts exist for one target base. ' ...
    'Refusing to hide either result.']);
publishedPath = "";
failurePath = "";
if ~isempty(successPaths)
    publishedPath = successPaths(1);
else
    failurePath = failurePaths(1);
end
end
