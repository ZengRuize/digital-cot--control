function audit = audit_protected_tree_i3()
%AUDIT_PROTECTED_TREE_I3 Audit frozen trees and the latest A0 regression.
%   The audit separates committed, staged, unstaged, and untracked changes.

config = transient_i3_config();
project = config.project_root;
outputPath = fullfile(config.results_dir, 'protected_tree_audit.json');

pending = baseAuditArtifact(config);
pending.lifecycle_state = 'STARTED_PENDING';
pending.first_failure = 'A0 audit started; final result is pending.';
transient_i3_write_json(outputPath, pending);

try
audit = baseAuditArtifact(config);
audit.lifecycle_state = 'FINAL';
audit.generation_model_baseline = config.generation_model_baseline;
audit.i2_evidence_commit = config.i2_evidence_commit;
audit.i3_start_commit = config.i3_start_commit;
audit.i3_evidence_commit = config.i3_evidence_commit;
audit.expected_branch = config.expected_branch;
audit.current_branch = gitValue(project, 'branch --show-current');
audit.current_head = gitValue(project, 'rev-parse HEAD');
audit.branch_matches = strcmp(audit.current_branch, config.expected_branch);
audit.current_head_equals_start_commit = ...
    strcmp(audit.current_head, config.i3_start_commit);
[ancestorStatus, ~] = system(sprintf( ...
    'git -C "%s" merge-base --is-ancestor %s HEAD', ...
    project, config.i3_start_commit));
audit.start_commit_is_ancestor = ancestorStatus == 0;
audit.frozen_semantics = config.frozen_semantics;
audit.automation = config.automation;
audit.worktree_isolation = auditWorktreeIsolation(config);

scopeAudits = repmat(emptyScopeAudit(), 1, numel(config.protected_scopes));
for index = 1:numel(config.protected_scopes)
    scopeAudits(index) = auditScope(project, config.protected_scopes(index));
end
audit.protected_scopes = scopeAudits;
audit.protected_trees_pass = all([scopeAudits.pass]);
audit.regression = auditLatestRegression(config);

audit.pass = audit.branch_matches && audit.start_commit_is_ancestor && ...
    audit.worktree_isolation.pass && audit.protected_trees_pass && ...
    audit.regression.pass;
audit.execution_status = ternary(audit.pass, 'PASS', ...
    'IMPLEMENTATION_FAIL');
audit.scientific_state = 'NOT_RUN_DUE_TO_GATE';
audit.first_failure = firstFailure(audit);
audit.finished_at = timestampNow();

transient_i3_write_json(outputPath, audit);
catch exception
    audit = pending;
    audit.lifecycle_state = 'FAILED_EXCEPTION';
    audit.finished_at = timestampNow();
    audit.error_identifier = exception.identifier;
    audit.first_failure = exception.message;
    transient_i3_write_json(outputPath, audit);
    rethrow(exception);
end
fprintf('TRANSIENT_I3_A0_PROTECTED_TREES_PASS=%d\n', ...
    audit.protected_trees_pass);
fprintf('TRANSIENT_I3_A0_REGRESSION_PASS=%d\n', audit.regression.pass);
fprintf('TRANSIENT_I3_A0_AUDIT_PASS=%d\n', audit.pass);
fprintf('TRANSIENT_I3_A0_EXECUTION_STATUS=%s\n', audit.execution_status);
fprintf('TRANSIENT_I3_A0_SCIENTIFIC_STATE=%s\n', audit.scientific_state);

if nargout == 0
    assert(audit.pass, 'TransientI3:A0AuditFailed', ...
        'A0 protected-tree audit failed: %s', audit.first_failure);
end

function audit = baseAuditArtifact(config)
audit = struct();
audit.schema_version = '1.1';
audit.audit_id = 'transient_event_charge_i3_a0';
audit.phase = 'A0_BASELINE_AND_TRACEABILITY_AUDIT';
audit.generated_at = timestampNow();
audit.finished_at = '';
audit.generation_model_baseline = config.generation_model_baseline;
audit.i2_evidence_commit = config.i2_evidence_commit;
audit.i3_start_commit = config.i3_start_commit;
audit.i3_evidence_commit = config.i3_evidence_commit;
audit.pass = false;
audit.execution_status = 'IMPLEMENTATION_FAIL';
audit.scientific_state = 'NOT_RUN_DUE_TO_GATE';
audit.first_failure = '';
end
end

function result = auditScope(project, scope)
pathArgs = quotePaths(scope.paths);
commands = struct();
commands.committed = sprintf( ...
    'git -C "%s" diff --name-only %s HEAD -- %s', ...
    project, scope.baseline_commit, pathArgs);
commands.baseline_to_worktree = sprintf( ...
    'git -C "%s" diff --name-only %s -- %s', ...
    project, scope.baseline_commit, pathArgs);
commands.staged = sprintf( ...
    'git -C "%s" diff --cached --name-only -- %s', project, pathArgs);
commands.unstaged = sprintf( ...
    'git -C "%s" diff --name-only -- %s', project, pathArgs);
commands.untracked = sprintf( ...
    'git -C "%s" ls-files --others --exclude-standard -- %s', ...
    project, pathArgs);

[statuses.committed, outputs.committed] = system(commands.committed);
[statuses.baseline_to_worktree, outputs.baseline_to_worktree] = ...
    system(commands.baseline_to_worktree);
[statuses.staged, outputs.staged] = system(commands.staged);
[statuses.unstaged, outputs.unstaged] = system(commands.unstaged);
[statuses.untracked, outputs.untracked] = system(commands.untracked);

files = struct();
files.committed_tracked = nonemptyLines(outputs.committed);
files.baseline_to_worktree_tracked = ...
    nonemptyLines(outputs.baseline_to_worktree);
files.staged = nonemptyLines(outputs.staged);
files.unstaged = nonemptyLines(outputs.unstaged);
files.untracked = nonemptyLines(outputs.untracked);
allFiles = unique([files.committed_tracked; ...
    files.baseline_to_worktree_tracked; files.staged; ...
    files.unstaged; files.untracked], 'stable');

commandPass = all(structfun(@(value) value == 0, statuses));
pass = commandPass && isempty(allFiles);
result = struct( ...
    'id', scope.id, ...
    'baseline_commit', scope.baseline_commit, ...
    'paths', {scope.paths}, ...
    'coverage', {{'committed_tracked', 'baseline_to_worktree_tracked', ...
    'staged', 'unstaged', 'untracked'}}, ...
    'commands', commands, ...
    'command_exit_codes', statuses, ...
    'changed_files', files, ...
    'all_changed_files', {allFiles}, ...
    'pass', pass, ...
    'first_failure', scopeFailure(statuses, allFiles));
end

function regression = auditLatestRegression(config)
entries = dir(config.regression.log_pattern);
entries = entries(~[entries.isdir]);
if isempty(entries)
    regression = emptyRegressionAudit();
    regression.first_failure = sprintf( ...
        'No A0 regression log matches %s.', config.regression.log_pattern);
    return;
end

[entry, selection] = selectA0Log(entries);
logPath = fullfile(entry.folder, entry.name);
logText = fileread(logPath);
expected = config.regression.required_log_values;
metricNames = fieldnames(expected);
metrics = struct();
metricSources = struct();
metricCounts = struct();
missing = cell(0, 1);
failed = cell(0, 1);
for index = 1:numel(metricNames)
    name = metricNames{index};
    [count, value] = parseUniqueMetric(logText, name);
    metrics.(name) = value;
    metricCounts.(name) = count;
    metricSources.(name) = relativePath(config.project_root, logPath);
    if count == 0
        missing{end + 1, 1} = name; %#ok<AGROW>
    elseif count ~= 1
        failed{end + 1, 1} = sprintf( ...
            '%s occurs %d times; expected exactly once', ...
            name, count); %#ok<AGROW>
    elseif value ~= expected.(name)
        failed{end + 1, 1} = sprintf('%s=%g expected %g', ...
            name, value, expected.(name)); %#ok<AGROW>
    end
end

crossEvidence = auditAbCrossEvidence(config, logText, metrics);
if ~crossEvidence.pass
    failed{end + 1, 1} = crossEvidence.first_failure;
end
provenance = auditRunProvenance(config, entry, logText);
if ~provenance.pass
    failed{end + 1, 1} = provenance.first_failure;
end

pass = isempty(missing) && isempty(failed);
regression = struct( ...
    'pass', pass, ...
    'latest_log', relativePath(config.project_root, logPath), ...
    'selection', selection, ...
    'metrics', metrics, ...
    'metric_occurrence_counts', metricCounts, ...
    'metric_sources', metricSources, ...
    'ab_json_cross_evidence', crossEvidence, ...
    'run_provenance', provenance, ...
    'missing_metrics', {missing}, ...
    'failed_metrics', {failed}, ...
    'first_failure', regressionFailure(missing, failed));
end

function [entry, selection] = selectA0Log(entries)
keys = strings(numel(entries), 1);
formats = strings(numel(entries), 1);
newFormat = false(numel(entries), 1);
for index = 1:numel(entries)
    name = string(entries(index).name);
    runToken = regexp(name, ...
        '^a0_full_regression_(\d{8}T\d{13}Z_[0-9a-f]{32})\.log$', ...
        'tokens', 'once');
    legacyToken = regexp(name, ...
        '^a0_full_regression_(\d{8})_(\d{6})\.log$', ...
        'tokens', 'once');
    if ~isempty(runToken)
        keys(index) = string(runToken{1});
        formats(index) = "RUN_ID";
        newFormat(index) = true;
    elseif ~isempty(legacyToken)
        keys(index) = string(legacyToken{1}) + "T" + ...
            string(legacyToken{2}) + "0000000Z_legacy";
        formats(index) = "LEGACY";
    else
        keys(index) = "~~~~~~~~~~~~~~~~~~~~_" + name;
        formats(index) = "INVALID";
    end
end
newCount = sum(newFormat);
if newCount > 0
    eligible = find(newFormat);
    legacyIgnored = true;
else
    eligible = (1:numel(entries))';
    legacyIgnored = false;
end
[~, relativeOrder] = sort(keys(eligible), 'descend');
order = eligible(relativeOrder);
entry = entries(order(1));
selection = struct( ...
    'rule', ['if any run-id filename exists, ignore every legacy log; ' ...
    'sort run-id candidates by UTC token and full run-id descending; ' ...
    'filesystem mtime is not used'], ...
    'candidate_count', numel(entries), ...
    'new_format_candidate_count', newCount, ...
    'eligible_candidate_count', numel(eligible), ...
    'legacy_ignored', legacyIgnored, ...
    'legacy_ignored_count', numel(entries) - numel(eligible), ...
    'selected_filename', entry.name, ...
    'selected_format', char(formats(order(1))), ...
    'selected_sort_key', char(keys(order(1))), ...
    'all_candidate_filenames', {{entries.name}}, ...
    'eligible_candidate_filenames', {{entries(order).name}});
end

function provenance = auditRunProvenance(config, entry, logText)
names = config.regression.required_unique_text_markers;
values = struct();
counts = struct();
failures = cell(0, 1);
for index = 1:numel(names)
    name = names{index};
    [count, value] = parseUniqueTextMarker(logText, name, false);
    counts.(name) = count;
    values.(name) = value;
    if count ~= 1
        failures{end + 1, 1} = sprintf( ...
            '%s occurs %d times; expected exactly once', ...
            name, count); %#ok<AGROW>
    end
end

runId = optionalField(values, 'A0_RUN_ID');
expectedFilename = ['a0_full_regression_' runId '.log'];
filenameMatches = strcmp(entry.name, expectedFilename);
firstLine = firstLogLine(logText);
firstLineMatches = strcmp(firstLine, ['A0_RUN_ID=' runId]);
startMatchesRunId = runStartMatchesRunId( ...
    optionalField(values, 'A0_REGRESSION_RUN_START_UTC'), runId);

loggedHead = optionalField(values, 'A0_GIT_HEAD');
loggedHeadFormatValid = ~isempty(regexp(loggedHead, ...
    '^[0-9a-fA-F]{40}$', 'once'));
if loggedHeadFormatValid
    [headStatus, ~] = system(sprintf( ...
        'git -C "%s" merge-base --is-ancestor %s HEAD', ...
        config.project_root, loggedHead));
else
    headStatus = -1;
end
headIsAncestor = loggedHeadFormatValid && headStatus == 0;
branchMatches = strcmp(optionalField(values, 'A0_GIT_BRANCH'), ...
    gitValue(config.project_root, 'branch --show-current'));

bindingResults = repmat(struct('marker', '', 'path', '', ...
    'logged_sha256', '', 'current_sha256', '', 'pass', false), ...
    1, numel(config.regression.binding_files));
for index = 1:numel(config.regression.binding_files)
    binding = config.regression.binding_files(index);
    loggedHash = optionalField(values, binding.marker);
    currentHash = '';
    if isfile(binding.path)
        currentHash = sha256File(binding.path);
    end
    bindingResults(index) = struct( ...
        'marker', binding.marker, ...
        'path', relativePath(config.project_root, binding.path), ...
        'logged_sha256', loggedHash, ...
        'current_sha256', currentHash, ...
        'pass', strcmpi(loggedHash, currentHash) && ...
        isSha256(loggedHash));
end

[rtlCount, rtlHash] = rtlManifest(config.project_root);
rtlManifestMatches = rtlCount == ...
    config.regression.expected_rtl_manifest_file_count && ...
    strcmpi(rtlHash, optionalField(values, 'A0_RTL_MANIFEST_SHA256'));
expectedRtlRoot = strrep(fullfile(config.project_root, 'rtl'), '\', '/');
compiledRtlRootMatches = strcmpi(strrep(optionalField(values, ...
    'A0_COMPILED_RTL_ROOT'), '\', '/'), expectedRtlRoot);
actualCompiledRoots = parseTextMarkerValues( ...
    logText, 'HDLVERIFIER_COMPILED_RTL_ROOT', true);
actualRootCount = numel(actualCompiledRoots);
actualCompiledRootMatches = actualRootCount == 2 && all(cellfun( ...
    @(value) strcmpi(strrep(value, '\', '/'), expectedRtlRoot), ...
    actualCompiledRoots));

statusHash = optionalField(values, 'A0_GIT_STATUS_PORCELAIN_SHA256');
formatChecks = filenameMatches && firstLineMatches && ...
    startMatchesRunId && headIsAncestor && branchMatches && ...
    isSha256(statusHash) && all([bindingResults.pass]) && ...
    rtlManifestMatches && compiledRtlRootMatches && ...
    actualCompiledRootMatches;
if ~formatChecks
    failures{end + 1, 1} = firstProvenanceFailure( ...
        filenameMatches, firstLineMatches, startMatchesRunId, ...
        headIsAncestor, branchMatches, statusHash, bindingResults, ...
        rtlManifestMatches, compiledRtlRootMatches, ...
        actualCompiledRootMatches);
end

provenance = struct( ...
    'pass', isempty(failures), ...
    'marker_occurrence_counts', counts, ...
    'logged_values', values, ...
    'filename_matches_run_id', filenameMatches, ...
    'run_id_is_first_line', firstLineMatches, ...
    'run_start_matches_run_id', startMatchesRunId, ...
    'logged_head_is_current_ancestor', headIsAncestor, ...
    'branch_matches_current', branchMatches, ...
    'bound_files', bindingResults, ...
    'rtl_manifest_current_file_count', rtlCount, ...
    'rtl_manifest_current_sha256', rtlHash, ...
    'rtl_manifest_matches', rtlManifestMatches, ...
    'expected_compiled_rtl_root', expectedRtlRoot, ...
    'actual_compile_marker_count', actualRootCount, ...
    'actual_compiled_rtl_roots', {actualCompiledRoots}, ...
    'compiled_rtl_root_matches', compiledRtlRootMatches && ...
    actualCompiledRootMatches, ...
    'first_failure', firstCell(failures));
end

function isolation = auditWorktreeIsolation(config)
isolation = config.worktree_isolation;
originalPath = fullfile(isolation.original_workspace, ...
    strrep(isolation.protected_user_file, '/', filesep));
baseSpec = sprintf('%s:%s', config.generation_model_baseline, ...
    isolation.protected_user_file);
[worktreeStatus, worktreeHash] = system(sprintf( ...
    'git hash-object --no-filters -- "%s"', originalPath));
[baseStatus, baseHash] = system(sprintf( ...
    'git -C "%s" rev-parse %s', config.project_root, baseSpec));
isolation.original_worktree_hash_observed = strtrim(worktreeHash);
isolation.generation_baseline_blob_hash_observed = strtrim(baseHash);
isolation.original_hash_command_exit_code = worktreeStatus;
isolation.baseline_hash_command_exit_code = baseStatus;
isolation.original_worktree_hash_matches = worktreeStatus == 0 && ...
    strcmp(isolation.original_worktree_hash_observed, ...
    isolation.original_worktree_hash_expected);
isolation.generation_baseline_blob_hash_matches = baseStatus == 0 && ...
    strcmp(isolation.generation_baseline_blob_hash_observed, ...
    isolation.generation_baseline_blob_hash_expected);
isolation.pass = isolation.original_worktree_hash_matches && ...
    isolation.generation_baseline_blob_hash_matches && ...
    ~isolation.original_file_touched_by_i3;
end

function result = emptyScopeAudit()
result = struct('id', '', 'baseline_commit', '', 'paths', {{}}, ...
    'coverage', {{}}, 'commands', struct(), ...
    'command_exit_codes', struct(), 'changed_files', struct(), ...
    'all_changed_files', {{}}, 'pass', false, 'first_failure', '');
end

function result = emptyRegressionAudit()
result = struct('pass', false, 'latest_log', '', ...
    'selection', struct(), ...
    'metrics', struct(), 'metric_sources', struct(), ...
    'metric_occurrence_counts', struct(), ...
    'ab_json_cross_evidence', emptyAbCrossEvidence(), ...
    'run_provenance', struct(), ...
    'missing_metrics', {{}}, 'failed_metrics', {{}}, ...
    'first_failure', '');
end

function cross = auditAbCrossEvidence(config, logText, logMetrics)
cross = emptyAbCrossEvidence();
abPath = config.regression.ab_metrics_path;
markers = config.regression.ab_binding_markers;
cross.expected_path = relativePath(config.project_root, abPath);

[pathCount, cross.logged_path] = parseUniqueTextMarker( ...
    logText, markers.path, false);
[shaCount, cross.logged_sha256] = parseUniqueTextMarker( ...
    logText, markers.sha256, false);
[lastWriteCount, cross.logged_last_write_epoch_ms] = ...
    parseUniqueMetric(logText, markers.last_write_epoch_ms);
[runStartCount, cross.logged_run_start_epoch_ms] = ...
    parseUniqueMetric(logText, markers.run_start_epoch_ms);
[runEndCount, cross.logged_run_end_epoch_ms] = ...
    parseUniqueMetric(logText, 'A0_REGRESSION_RUN_END_UTC_EPOCH_MS');
cross.path_marker_found = pathCount == 1;
cross.sha256_marker_found = shaCount == 1;
cross.last_write_marker_found = lastWriteCount == 1;
cross.run_start_marker_found = runStartCount == 1;
cross.run_end_marker_found = runEndCount == 1;

cross.json_exists = isfile(abPath);
if cross.json_exists
    ab = jsondecode(fileread(abPath));
    [cross.json_internal_mismatch, internalFound] = ...
        numericField(ab, 'internal_mismatch_count');
    [cross.json_max_di_A, currentFound] = ...
        numericField(ab, 'phase_current_max_abs_delta_A');
    cross.json_fields_found = internalFound && currentFound;
    cross.json_pass = isfield(ab, 'pass') && islogical(ab.pass) && ...
        isscalar(ab.pass) && ab.pass;
    cross.actual_sha256 = sha256File(abPath);
    fileObject = javaObject('java.io.File', abPath);
    cross.actual_last_write_epoch_ms = double(fileObject.lastModified());
else
    cross.json_fields_found = false;
    cross.json_pass = false;
end

cross.path_matches = cross.path_marker_found && ...
    strcmp(strrep(cross.logged_path, '\', '/'), ...
    strrep(cross.expected_path, '\', '/'));
cross.sha256_matches = cross.sha256_marker_found && cross.json_exists && ...
    strcmpi(cross.logged_sha256, cross.actual_sha256);
cross.last_write_matches = cross.last_write_marker_found && ...
    cross.json_exists && cross.logged_last_write_epoch_ms == ...
    cross.actual_last_write_epoch_ms;
cross.freshness_order_valid = cross.run_start_marker_found && ...
    cross.last_write_marker_found && cross.logged_last_write_epoch_ms >= ...
    cross.logged_run_start_epoch_ms;
nowEpochMs = posixtime(datetime('now', 'TimeZone', 'UTC')) * 1000;
cross.upper_time_bound_valid = cross.run_end_marker_found && ...
    cross.last_write_marker_found && ...
    cross.logged_last_write_epoch_ms <= cross.logged_run_end_epoch_ms + ...
    config.regression.timestamp_tolerance_ms && ...
    cross.actual_last_write_epoch_ms <= nowEpochMs + ...
    config.regression.timestamp_tolerance_ms;
cross.metrics_match_json = cross.json_fields_found && ...
    isfield(logMetrics, 'AB_INTERNAL_MISMATCH') && ...
    isfield(logMetrics, 'AB_MAX_DI_A') && ...
    logMetrics.AB_INTERNAL_MISMATCH == cross.json_internal_mismatch && ...
    logMetrics.AB_MAX_DI_A == cross.json_max_di_A;
cross.pass = cross.path_matches && cross.sha256_matches && ...
    cross.last_write_matches && cross.freshness_order_valid && ...
    cross.upper_time_bound_valid && cross.metrics_match_json && ...
    cross.json_pass;
cross.first_failure = abCrossFailure(cross);
end

function cross = emptyAbCrossEvidence()
cross = struct( ...
    'pass', false, ...
    'expected_path', '', ...
    'logged_path', '', ...
    'path_marker_found', false, ...
    'path_matches', false, ...
    'logged_sha256', '', ...
    'actual_sha256', '', ...
    'sha256_marker_found', false, ...
    'sha256_matches', false, ...
    'logged_last_write_epoch_ms', NaN, ...
    'actual_last_write_epoch_ms', NaN, ...
    'last_write_marker_found', false, ...
    'last_write_matches', false, ...
    'logged_run_start_epoch_ms', NaN, ...
    'run_start_marker_found', false, ...
    'logged_run_end_epoch_ms', NaN, ...
    'run_end_marker_found', false, ...
    'freshness_order_valid', false, ...
    'upper_time_bound_valid', false, ...
    'json_exists', false, ...
    'json_fields_found', false, ...
    'json_pass', false, ...
    'json_internal_mismatch', NaN, ...
    'json_max_di_A', NaN, ...
    'metrics_match_json', false, ...
    'first_failure', '');
end

function failure = abCrossFailure(cross)
checks = { ...
    cross.path_marker_found, 'Missing A/B JSON path binding marker.'; ...
    cross.sha256_marker_found, 'Missing A/B JSON SHA-256 binding marker.'; ...
    cross.last_write_marker_found, ...
    'Missing A/B JSON last-write binding marker.'; ...
    cross.run_start_marker_found, ...
    'Missing regression run-start binding marker.'; ...
    cross.json_exists, 'Bound A/B JSON does not exist.'; ...
    cross.path_matches, 'A/B JSON path binding does not match.'; ...
    cross.sha256_matches, 'A/B JSON SHA-256 binding does not match.'; ...
    cross.last_write_matches, 'A/B JSON mtime binding does not match.'; ...
    cross.freshness_order_valid, ...
    'A/B JSON predates the bound regression run.'; ...
    cross.upper_time_bound_valid, ...
    'A/B JSON mtime exceeds the bound run end/current time.'; ...
    cross.json_fields_found, 'A/B JSON required fields are missing.'; ...
    cross.metrics_match_json, ...
    'Logged A/B metrics do not match the bound JSON.'; ...
    cross.json_pass, 'Bound A/B JSON pass field is not true.'};
failure = '';
for index = 1:size(checks, 1)
    if ~checks{index, 1}
        failure = checks{index, 2};
        return;
    end
end
end

function [value, found] = numericField(input, name)
found = isfield(input, name) && isnumeric(input.(name)) && ...
    isscalar(input.(name)) && isfinite(input.(name));
if found
    value = double(input.(name));
else
    value = NaN;
end
end

function [count, value] = parseUniqueTextMarker(text, name, allowPrefix)
values = parseTextMarkerValues(text, name, allowPrefix);
count = numel(values);
if count == 1
    value = values{1};
else
    value = '';
end
end

function values = parseTextMarkerValues(text, name, allowPrefix)
prefix = '';
if allowPrefix
    prefix = '(?:#\s*)?';
end
tokens = regexp(text, ['(?m)^' prefix ...
    regexptranslate('escape', name) '=([^\r\n]+)\s*$'], 'tokens');
values = cellfun(@(token) strtrim(token{1}), tokens, ...
    'UniformOutput', false);
end

function hash = sha256File(path)
fileId = fopen(path, 'rb');
assert(fileId ~= -1, 'TransientI3:CannotReadHashInput', ...
    'Cannot read SHA-256 input: %s', path);
cleanup = onCleanup(@() fclose(fileId));
bytes = fread(fileId, Inf, '*uint8');
clear cleanup;
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(bytes);
hash = lower(reshape(dec2hex(typecast(engine.digest(), 'uint8'), 2)', ...
    1, []));
end

function hash = sha256Text(text)
bytes = unicode2native(text, 'UTF-8');
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(bytes);
hash = lower(reshape(dec2hex(typecast(engine.digest(), 'uint8'), 2)', ...
    1, []));
end

function [count, value] = parseUniqueMetric(text, name)
tokens = regexp(text, ['(?m)^' regexptranslate('escape', name) ...
    '=([-+0-9.eE]+)\s*$'], 'tokens');
count = numel(tokens);
if count == 1
    value = str2double(tokens{1}{1});
    if ~isfinite(value)
        count = -1;
    end
else
    value = NaN;
end
end

function [count, hash] = rtlManifest(project)
[status, output] = system(sprintf( ...
    'git -C "%s" ls-files -- rtl', project));
assert(status == 0, 'TransientI3:RtlManifestGitFailed', ...
    'git ls-files failed while constructing RTL manifest.');
paths = nonemptyLines(output);
[~, order] = sort(lower(string(paths)));
paths = paths(order);
lines = cell(numel(paths), 1);
for index = 1:numel(paths)
    path = fullfile(project, strrep(paths{index}, '/', filesep));
    assert(isfile(path), 'TransientI3:RtlManifestFileMissing', ...
        'Tracked RTL manifest file is missing: %s', paths{index});
    lines{index} = sprintf('%s  %s', sha256File(path), ...
        strrep(paths{index}, '\', '/'));
end
count = numel(paths);
if count == 0
    text = '';
else
    text = [strjoin(lines, newline) newline];
end
hash = sha256Text(text);
end

function value = optionalField(input, name)
if isfield(input, name)
    value = input.(name);
else
    value = '';
end
end

function value = firstLogLine(text)
lines = splitlines(string(text));
if isempty(lines)
    value = '';
else
    value = char(lines(1));
end
end

function pass = runStartMatchesRunId(startText, runId)
runToken = regexp(runId, ...
    '^(\d{8}T\d{13}Z)_[0-9a-f]{32}$', 'tokens', 'once');
startToken = regexp(startText, ...
    '^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})\.(\d{7})\+00:00$', ...
    'tokens', 'once');
if isempty(runToken) || isempty(startToken)
    pass = false;
    return;
end
constructed = [startToken{1} startToken{2} startToken{3} 'T' ...
    startToken{4} startToken{5} startToken{6} startToken{7} 'Z'];
pass = strcmp(runToken{1}, constructed);
end

function pass = isSha256(value)
pass = ~isempty(regexp(value, '^[0-9a-fA-F]{64}$', 'once'));
end

function failure = firstProvenanceFailure(filenameMatches, ...
        firstLineMatches, startMatches, headAncestor, branchMatches, ...
        statusHash, bindings, rtlMatches, compiledMatches, actualMatches)
checks = { ...
    filenameMatches, 'A0 filename does not match its unique run-id.'; ...
    firstLineMatches, 'A0 run-id is not the first log line.'; ...
    startMatches, 'A0 run-id timestamp does not match run-start.'; ...
    headAncestor, 'Logged A0 Git HEAD is not an ancestor of current HEAD.'; ...
    branchMatches, 'Logged A0 branch does not match current branch.'; ...
    isSha256(statusHash), 'Logged Git status snapshot hash is invalid.'; ...
    all([bindings.pass]), 'A bound A0 script hash changed.'; ...
    rtlMatches, 'Current 11-file RTL manifest does not match the log.'; ...
    compiledMatches, 'Logged compiled RTL root is not current worktree rtl.'; ...
    actualMatches, 'HDL transcript compiled RTL root is missing or wrong.'};
failure = '';
for index = 1:size(checks, 1)
    if ~checks{index, 1}
        failure = checks{index, 2};
        return;
    end
end
end

function value = firstCell(values)
if isempty(values)
    value = '';
else
    value = values{1};
end
end

function failure = firstFailure(audit)
if ~audit.branch_matches
    failure = sprintf('Branch is %s; expected %s.', ...
        audit.current_branch, audit.expected_branch);
elseif ~audit.start_commit_is_ancestor
    failure = sprintf('i3 start commit %s is not an ancestor of HEAD %s.', ...
        audit.i3_start_commit, audit.current_head);
elseif ~audit.worktree_isolation.pass
    failure = 'Original-workspace isolation hash audit failed.';
elseif ~audit.protected_trees_pass
    index = find(~[audit.protected_scopes.pass], 1, 'first');
    failure = audit.protected_scopes(index).first_failure;
elseif ~audit.regression.pass
    failure = audit.regression.first_failure;
else
    failure = '';
end
end

function failure = scopeFailure(statuses, files)
names = fieldnames(statuses);
for index = 1:numel(names)
    if statuses.(names{index}) ~= 0
        failure = sprintf('Git %s audit exited %d.', names{index}, ...
            statuses.(names{index}));
        return;
    end
end
if ~isempty(files)
    failure = sprintf('Protected path changed: %s', files{1});
else
    failure = '';
end
end

function failure = regressionFailure(missing, failed)
if ~isempty(missing)
    failure = sprintf('Missing regression evidence: %s', missing{1});
elseif ~isempty(failed)
    failure = failed{1};
else
    failure = '';
end
end

function value = gitValue(project, arguments)
[status, output] = system(sprintf('git -C "%s" %s', project, arguments));
if status == 0
    value = strtrim(output);
else
    value = '';
end
end

function result = quotePaths(paths)
quoted = cellfun(@(path) sprintf('"%s"', path), paths, ...
    'UniformOutput', false);
result = strjoin(quoted, ' ');
end

function lines = nonemptyLines(input)
values = splitlines(strtrim(string(input)));
values = values(strlength(values) > 0);
lines = cellstr(values);
end

function result = relativePath(root, path)
root = string(strrep(root, '\', '/'));
path = string(strrep(path, '\', '/'));
if startsWith(lower(path), lower(root + "/"))
    result = char(extractAfter(path, strlength(root) + 1));
else
    result = char(path);
end
end

function value = timestampNow()
value = char(datetime('now', 'TimeZone', 'local', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ssXXX'));
end

function value = ternary(condition, trueValue, falseValue)
if condition
    value = trueValue;
else
    value = falseValue;
end
end
