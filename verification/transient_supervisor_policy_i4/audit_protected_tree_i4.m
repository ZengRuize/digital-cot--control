function audit = audit_protected_tree_i4()
%AUDIT_PROTECTED_TREE_I4 Gate i4 work on frozen repository trees.
%   The comparison covers committed, staged, unstaged, and untracked
%   changes relative to the exact i4 base commit.

config = transient_i4_config();
if ~isfolder(config.results_dir)
    mkdir(config.results_dir);
end
outputPath = fullfile(config.results_dir, ...
    'protected_tree_audit.json');

pending = baseArtifact(config);
pending.lifecycle_state = 'STARTED_PENDING';
pending.first_failure = 'A0 protected-tree audit is running.';
transient_i4_write_json(outputPath, pending);

try
    audit = baseArtifact(config);
    audit.lifecycle_state = 'FINAL';
    audit.current_head = gitValue(config.project_root, 'rev-parse HEAD');
    audit.current_branch = gitValue(config.project_root, ...
        'branch --show-current');
    audit.branch_is_correct = strcmp(audit.current_branch, ...
        config.expected_branch);
    [ancestorCode, ancestorOutput] = system(sprintf( ...
        'git -C "%s" merge-base --is-ancestor %s HEAD', ...
        config.project_root, config.base_commit));
    audit.base_is_descendant_of_a23eb61 = ancestorCode == 0;
    audit.ancestor_command_exit_code = ancestorCode;
    audit.ancestor_command_output = strtrim(ancestorOutput);

    scopes = repmat(emptyScope(), 1, ...
        numel(config.protected_scopes));
    for index = 1:numel(config.protected_scopes)
        scopes(index) = auditScope(config, ...
            config.protected_scopes(index));
    end
    audit.protected_scopes = scopes;
    audit.model_diff = diffCount(scopes, 'model');
    audit.rtl_diff = diffCount(scopes, 'rtl');
    audit.i1_diff = diffCount(scopes, 'i1');
    audit.i2_diff = diffCount(scopes, 'i2');
    audit.i3_normative_diff = diffCount(scopes, 'i3_normative');
    audit.i3_supporting_code_diff = diffCount(scopes, ...
        'i3_supporting_code');
    audit.i3_normative_sha256 = verifyI3NormativeBinding(config);
    audit.protected_trees_pass = all([scopes.pass]) && ...
        audit.i3_normative_sha256.normative_pass;
    audit.pass = audit.branch_is_correct && ...
        audit.base_is_descendant_of_a23eb61 && ...
        audit.protected_trees_pass;
    audit.execution_status = ternary(audit.pass, 'PASS', ...
        'IMPLEMENTATION_FAIL');
    audit.first_failure = firstFailure(audit);
    audit.finished_at = transient_i4_timestamp_now();
    transient_i4_write_json(outputPath, audit);
catch exception
    audit = pending;
    audit.lifecycle_state = 'FAILED_EXCEPTION';
    audit.finished_at = transient_i4_timestamp_now();
    audit.error_identifier = exception.identifier;
    audit.first_failure = exception.message;
    transient_i4_write_json(outputPath, audit);
    rethrow(exception);
end

fprintf('TRANSIENT_I4_A0_MODEL_DIFF=%d\n', audit.model_diff);
fprintf('TRANSIENT_I4_A0_RTL_DIFF=%d\n', audit.rtl_diff);
fprintf('TRANSIENT_I4_A0_I1_DIFF=%d\n', audit.i1_diff);
fprintf('TRANSIENT_I4_A0_I2_DIFF=%d\n', audit.i2_diff);
fprintf('TRANSIENT_I4_A0_I3_NORMATIVE_DIFF=%d\n', ...
    audit.i3_normative_diff);
fprintf('TRANSIENT_I4_A0_BRANCH_IS_CORRECT=%d\n', ...
    audit.branch_is_correct);
fprintf('TRANSIENT_I4_A0_BASE_IS_DESCENDANT=%d\n', ...
    audit.base_is_descendant_of_a23eb61);
fprintf('TRANSIENT_I4_A0_PASS=%d\n', audit.pass);

if nargout == 0
    assert(audit.pass, 'TransientI4:A0Gate', ...
        'A0 protected-tree audit failed: %s', audit.first_failure);
end
end

function audit = baseArtifact(config)
audit = struct();
audit.schema_version = 'transient-supervisor-policy-i4-a0-v1';
audit.lifecycle_state = 'STARTED_PENDING';
audit.phase = 'A0_PROTECTED_TREE_AND_TRACEABILITY';
audit.generated_at = transient_i4_timestamp_now();
audit.finished_at = '';
audit.base_commit = config.base_commit;
audit.expected_branch = config.expected_branch;
audit.frozen_semantics = config.frozen_semantics;
audit.pass = false;
audit.execution_status = 'IMPLEMENTATION_FAIL';
audit.first_failure = '';
end

function result = auditScope(config, scope)
pathArguments = strjoin(cellfun(@(path) ['"' path '"'], ...
    scope.paths, 'UniformOutput', false), ' ');
trackedCommand = sprintf( ...
    'git -C "%s" diff --name-only %s -- %s', ...
    config.project_root, config.base_commit, pathArguments);
untrackedCommand = sprintf( ...
    'git -C "%s" ls-files --others --exclude-standard -- %s', ...
    config.project_root, pathArguments);
[trackedCode, trackedOutput] = system(trackedCommand);
[untrackedCode, untrackedOutput] = system(untrackedCommand);
trackedFiles = nonemptyLines(trackedOutput);
untrackedFiles = nonemptyLines(untrackedOutput);
allFiles = unique([trackedFiles; untrackedFiles], 'stable');
result = struct( ...
    'id', scope.id, ...
    'baseline_commit', config.base_commit, ...
    'paths', {scope.paths}, ...
    'tracked_command', trackedCommand, ...
    'untracked_command', untrackedCommand, ...
    'tracked_command_exit_code', trackedCode, ...
    'untracked_command_exit_code', untrackedCode, ...
    'tracked_files', {trackedFiles}, ...
    'untracked_files', {untrackedFiles}, ...
    'all_changed_files', {allFiles}, ...
    'diff_count', numel(allFiles), ...
    'pass', trackedCode == 0 && untrackedCode == 0 && ...
        isempty(allFiles), ...
    'first_failure', scopeFailure(trackedCode, untrackedCode, allFiles));
end

function result = verifyI3NormativeBinding(config)
relativeManifest = ...
    'results/transient_event_charge_i3/SHA256SUMS.txt';
manifestPath = fullfile(config.project_root, ...
    strrep(relativeManifest, '/', filesep));
baseBlob = gitValue(config.project_root, sprintf('rev-parse %s:%s', ...
    config.base_commit, relativeManifest));
currentBlob = gitValue(config.project_root, sprintf( ...
    'hash-object --no-filters -- "%s"', manifestPath));

manifestLines = nonemptyLines(fileread(manifestPath));
manifestPaths = cellfun(@manifestPathFromLine, manifestLines, ...
    'UniformOutput', false);
existsMask = cellfun(@(path) isfile(fullfile(config.project_root, ...
    strrep(path, '/', filesep))), manifestPaths);
missingPaths = manifestPaths(~existsMask);
[trackedCode, trackedOutput] = system(sprintf( ...
    'git -C "%s" ls-tree -r --name-only %s -- "results/transient_event_charge_i3"', ...
    config.project_root, config.base_commit));
assert(trackedCode == 0, 'TransientI4:I3TreeList', ...
    'Cannot list i3 baseline tree: %s', strtrim(trackedOutput));
trackedPaths = nonemptyLines(trackedOutput);
missingTracked = intersect(missingPaths, trackedPaths, 'stable');
previewCount = min(10, numel(missingPaths));
result = struct( ...
    'policy', ['normative integrity is the exact Git-protected tree and ' ...
        'the exact SHA256SUMS blob at a23eb614; absent manifest entries ' ...
        'that were not tracked by the base commit are reported as ' ...
        'non-normative cache incompleteness and do not create a diff'], ...
    'manifest_relative_path', relativeManifest, ...
    'base_manifest_blob', baseBlob, ...
    'current_manifest_blob', currentBlob, ...
    'manifest_blob_matches', strcmp(baseBlob, currentBlob), ...
    'manifest_entry_count', numel(manifestPaths), ...
    'existing_entry_count', sum(existsMask), ...
    'missing_entry_count', numel(missingPaths), ...
    'missing_tracked_entry_count', numel(missingTracked), ...
    'missing_entry_preview', {missingPaths(1:previewCount)}, ...
    'runtime_manifest_complete', isempty(missingPaths), ...
    'runtime_manifest_state', ternary(isempty(missingPaths), 'PASS', ...
        'INCONCLUSIVE_NON_NORMATIVE_CACHE_ABSENT'), ...
    'normative_pass', strcmp(baseBlob, currentBlob) && ...
        isempty(missingTracked));
end

function path = manifestPathFromLine(line)
token = regexp(line, '^[0-9a-fA-F]{64}  (.+)$', 'tokens', 'once');
assert(~isempty(token), 'TransientI4:I3ManifestFormat', ...
    'Malformed i3 SHA256 manifest line: %s', line);
path = token{1};
end

function value = diffCount(scopes, id)
index = find(strcmp({scopes.id}, id), 1);
assert(~isempty(index), 'TransientI4:ScopeMissing', ...
    'Protected scope is missing: %s', id);
value = scopes(index).diff_count;
end

function value = gitValue(projectRoot, arguments)
[exitCode, output] = system(sprintf('git -C "%s" %s', ...
    projectRoot, arguments));
assert(exitCode == 0, 'TransientI4:GitCommand', ...
    'git %s failed: %s', arguments, strtrim(output));
value = strtrim(output);
end

function lines = nonemptyLines(value)
if isempty(strtrim(value))
    lines = cell(0, 1);
    return;
end
lines = regexp(strtrim(value), '\r?\n', 'split')';
lines = lines(~cellfun(@isempty, lines));
end

function value = scopeFailure(trackedCode, untrackedCode, files)
if trackedCode ~= 0
    value = sprintf('Tracked diff command exited with %d.', trackedCode);
elseif untrackedCode ~= 0
    value = sprintf('Untracked scan command exited with %d.', ...
        untrackedCode);
elseif ~isempty(files)
    value = sprintf('Protected scope changed: %s', ...
        strjoin(files, ', '));
else
    value = '';
end
end

function value = firstFailure(audit)
if ~audit.branch_is_correct
    value = sprintf('Current branch %s does not match %s.', ...
        audit.current_branch, audit.expected_branch);
    return;
end
if ~audit.base_is_descendant_of_a23eb61
    value = sprintf('HEAD is not descended from %s.', audit.base_commit);
    return;
end
for index = 1:numel(audit.protected_scopes)
    if ~audit.protected_scopes(index).pass
        value = sprintf('%s: %s', audit.protected_scopes(index).id, ...
            audit.protected_scopes(index).first_failure);
        return;
    end
end
if ~audit.i3_normative_sha256.normative_pass
    value = 'i3 normative Git tree/SHA256 manifest binding failed.';
    return;
end
value = '';
end

function value = emptyScope()
value = struct( ...
    'id', '', 'baseline_commit', '', 'paths', {{}}, ...
    'tracked_command', '', 'untracked_command', '', ...
    'tracked_command_exit_code', -1, ...
    'untracked_command_exit_code', -1, ...
    'tracked_files', {{}}, 'untracked_files', {{}}, ...
    'all_changed_files', {{}}, 'diff_count', inf, ...
    'pass', false, 'first_failure', '');
end

function value = ternary(condition, trueValue, falseValue)
if condition
    value = trueValue;
else
    value = falseValue;
end
end
