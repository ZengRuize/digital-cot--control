function report = audit_i6a_i6b0_protected_inputs_i6b1()
%AUDIT_I6A_I6B0_PROTECTED_INPUTS_I6B1 Freeze upstream code and evidence.

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
required = [string(paths.model_path); string(paths.wizard_manifest); ...
    string(paths.state_catalog); string(paths.i6a_matrix); ...
    string(paths.i6a_decision_pairs); string(paths.i6a_state_summary); ...
    string(paths.i6a_safe_mask); string(paths.i6a_split_manifest); ...
    string(paths.i6b0_summary)];
assert(all(arrayfun(@(path) isfile(path), required)), ...
    'i6b1:ProtectedInputMissing', ...
    'A frozen i6A or i6B-0 input is missing.');

[branchStatus, branch] = git(paths.repo_root, ...
    'branch', '--show-current');
assert(branchStatus == 0, 'i6b1:GitBranchQueryFailed', ...
    'Cannot query current Git branch.');
branch = strtrim(string(branch));
[baseStatus, resolvedBase] = git(paths.repo_root, 'rev-parse', ...
    config.source_i6b0_commit);
assert(baseStatus == 0 && strtrim(string(resolvedBase)) == ...
    string(config.source_i6b0_commit), 'i6b1:BaseCommitMissing', ...
    'The frozen i6B-0 commit cannot be resolved exactly.');

treeTemplate = struct('path', '', 'expected_sha1', '', ...
    'actual_sha1', '', 'pass', false);
trees = repmat(treeTemplate, numel(config.protected_paths), 1);
treePass = true;
for index = 1:numel(config.protected_paths)
    treePath = config.protected_paths(index);
    [status, output] = git(paths.repo_root, 'rev-parse', ...
        "HEAD:" + treePath);
    actual = strtrim(string(output));
    itemPass = status == 0 && ...
        actual == config.expected_protected_tree_sha1(index);
    trees(index) = struct('path', char(treePath), ...
        'expected_sha1', char(config.expected_protected_tree_sha1(index)), ...
        'actual_sha1', char(actual), 'pass', itemPass);
    treePass = treePass && itemPass;
end

quoted = strjoin('"' + config.protected_paths + '"', ' ');
[diffStatus, diffText] = system(sprintf( ...
    'git -C "%s" diff --name-only %s -- %s', paths.repo_root, ...
    config.source_i6b0_commit, quoted));
assert(diffStatus == 0, 'i6b1:ProtectedDiffQueryFailed', ...
    'Cannot compare protected paths to i6B-0.');
[untrackedStatus, untrackedText] = system(sprintf( ...
    'git -C "%s" ls-files --others --exclude-standard -- %s', ...
    paths.repo_root, quoted));
assert(untrackedStatus == 0, 'i6b1:ProtectedUntrackedQueryFailed', ...
    'Cannot query untracked protected files.');
diffPaths = unique([nonemptyLines(diffText); ...
    nonemptyLines(untrackedText)]);

artifactTemplate = struct('relative_path', '', 'sha256', '', ...
    'bytes', 0);
artifacts = repmat(artifactTemplate, numel(required), 1);
for index = 1:numel(required)
    path = required(index);
    info = dir(path);
    artifacts(index) = struct( ...
        'relative_path', char(normalizePath(relativePath( ...
        paths.repo_root, path))), ...
        'sha256', i6b1_sha256_file(path), 'bytes', info.bytes);
end
modelPass = strcmpi(i6b1_sha256_file(paths.model_path), ...
    config.expected_model_sha256);
wizardPass = strcmpi(i6b1_sha256_file(paths.wizard_manifest), ...
    config.expected_wizard_manifest_sha256);
i6aCache = fullfile(config.i6a_case_bank_root, ...
    ['transient_' config.i6a_formal_run_key(1:16)]);
cacheProgress = fullfile(i6aCache, 'progress.json');
cachePresent = isfile(cacheProgress) && isfolder(fullfile(i6aCache, 'cases'));
cachePairCount = 0;
cacheContainsRawLogs = false;
if cachePresent
    cachePairCount = numel(dir(fullfile(i6aCache, 'cases', '*.mat')));
    files = dir(fullfile(i6aCache, 'cases', '*.mat'));
    if ~isempty(files)
        variables = whos('-file', fullfile(files(1).folder, files(1).name));
        cacheContainsRawLogs = any(ismember(string({variables.name}), ...
            ["logsout", "raw_logs", "trace"]));
    end
end

executionPass = branch == string(config.expected_branch) && ...
    treePass && isempty(diffPaths) && modelPass && wizardPass && ...
    cachePresent && cachePairCount == config.expected_pair_count_zero_window;
report = struct();
report.schema_version = 'i6b1.protected_inputs_audit.v1';
report.execution_status = ternary(executionPass, ...
    'PASS', 'IMPLEMENTATION_FAIL');
report.current_branch = char(branch);
report.source_i6a_commit = config.source_i6a_commit;
report.source_i6b0_commit = config.source_i6b0_commit;
report.protected_diff_count = numel(diffPaths);
report.protected_diff_paths = cellstr(diffPaths);
report.protected_trees = trees;
report.model_sha256_match = modelPass;
report.wizard_manifest_sha256_match = wizardPass;
report.input_artifacts = artifacts;
report.i6a_case_bank_path = i6aCache;
report.i6a_case_bank_present = cachePresent;
report.i6a_case_pair_count = cachePairCount;
report.i6a_case_contains_raw_trace = cacheContainsRawLogs;
report.i6a_nq46_observation_trace_reusable = cacheContainsRawLogs;
report.i6a_nq46_reuse_count = 0;
report.observation_scan_new_simulation_required_count = 196;
report.replay_mode = 'FULL_FROM_ZERO';
report.replay_mode_reason = ...
    'Frozen HDL cosim S-function disallows ModelOperatingPoint SimState.';
report.first_execution_failure = ternary(executionPass, 'NONE', ...
    'PROTECTED_INPUT_AUDIT_FAIL');
report.generated_utc = utcNow();
report.pass = executionPass;
output = fullfile(paths.results_dir, ...
    'protected_inputs_audit_i6b1.json');
i6b1_write_json(output, report);
fprintf('I6B1_PROTECTED_DIFF_COUNT=%d\n', report.protected_diff_count);
fprintf('I6B1_I6A_CASE_PAIR_COUNT=%d\n', report.i6a_case_pair_count);
fprintf('I6B1_I6A_RAW_TRACE_REUSABLE=%d\n', ...
    report.i6a_nq46_observation_trace_reusable);
assert(executionPass, 'i6b1:ProtectedInputAuditFail', ...
    'i6B-1 protected input audit failed.');
end

function [status, output] = git(root, varargin)
args = strjoin('"' + string(varargin) + '"', ' ');
[status, output] = system(sprintf('git -C "%s" %s', root, args));
end

function lines = nonemptyLines(text)
lines = strip(splitlines(string(text)));
lines = lines(strlength(lines) > 0);
end

function text = relativePath(root, path)
text = string(java.io.File(root).toPath().relativize( ...
    java.io.File(path).toPath()).toString());
end

function text = normalizePath(path)
text = replace(string(path), filesep, '/');
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
