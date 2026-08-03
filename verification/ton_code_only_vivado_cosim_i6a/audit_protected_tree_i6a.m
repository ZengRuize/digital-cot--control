function audit = audit_protected_tree_i6a()
%AUDIT_PROTECTED_TREE_I6A Prove protected i1-i5 and release paths are frozen.

paths = i6a_paths();
config = ton_code_i6a_config();
protected = {
    'model/'
    'rtl/'
    'results/theory_validation/'
    'results/ccm_frf_diagnostics_i2/'
    'results/transient_event_charge_i3/'
    'verification/transient_event_charge_i3/'
    'results/transient_supervisor_policy_i4/'
    'verification/transient_supervisor_policy_i4/'
    'results/transient_safety_dataset_i5/'
    'verification/transient_safety_dataset_i5/'
    };

oldDir = pwd;
cleanup = onCleanup(@() cd(oldDir));
cd(paths.repo_root);

[headStatus, head] = runGit('git rev-parse HEAD');
[branchStatus, branch] = runGit('git branch --show-current');
[ancestorStatus, ancestorText] = runGit(sprintf( ...
    'git merge-base --is-ancestor %s HEAD', config.base_commit)); %#ok<ASGLU>
pathArgs = strjoin(cellfun(@quoteArgument, protected, ...
    UniformOutput=false), ' ');
[trackedStatus, trackedText] = runGit(sprintf( ...
    'git diff --name-only %s -- %s', config.base_commit, pathArgs));
[stagedStatus, stagedText] = runGit(sprintf( ...
    'git diff --cached --name-only -- %s', pathArgs));
[untrackedStatus, untrackedText] = runGit(sprintf( ...
    'git ls-files --others --exclude-standard -- %s', pathArgs));
[statusStatus, statusText] = runGit('git status --short');

tracked = nonemptyLines(trackedText);
staged = nonemptyLines(stagedText);
untracked = nonemptyLines(untrackedText);
protectedChanges = unique([tracked; staged; untracked], 'stable');

audit = struct();
audit.schema_version = 'i6a.protected_tree.v1';
audit.base_commit = config.base_commit;
audit.head = strtrim(head);
audit.branch = strtrim(branch);
audit.expected_branch = config.expected_branch;
audit.protected_paths = protected;
audit.tracked_changes_vs_base = tracked;
audit.staged_changes = staged;
audit.untracked_changes = untracked;
audit.protected_change_count = numel(protectedChanges);
audit.protected_changes = protectedChanges;
audit.full_worktree_status = nonemptyLines(statusText);
audit.command_status = struct( ...
    'head', headStatus, ...
    'branch', branchStatus, ...
    'base_is_ancestor', ancestorStatus, ...
    'tracked_diff', trackedStatus, ...
    'staged_diff', stagedStatus, ...
    'untracked_query', untrackedStatus, ...
    'status_query', statusStatus);
audit.pass = headStatus == 0 && branchStatus == 0 && ...
    ancestorStatus == 0 && trackedStatus == 0 && ...
    stagedStatus == 0 && untrackedStatus == 0 && ...
    statusStatus == 0 && ...
    strcmp(audit.branch, config.expected_branch) && ...
    isempty(protectedChanges);
if audit.pass
    audit.execution_status = 'PASS';
    audit.first_execution_failure = 'NONE';
elseif ~strcmp(audit.branch, config.expected_branch)
    audit.execution_status = 'IMPLEMENTATION_FAIL';
    audit.first_execution_failure = 'UNEXPECTED_BRANCH';
elseif ~isempty(protectedChanges)
    audit.execution_status = 'IMPLEMENTATION_FAIL';
    audit.first_execution_failure = 'PROTECTED_TREE_CHANGED';
else
    audit.execution_status = 'IMPLEMENTATION_FAIL';
    audit.first_execution_failure = 'GIT_AUDIT_COMMAND_FAIL';
end

i6a_write_json(fullfile(paths.results_dir, ...
    'protected_tree_audit.json'), audit);
fprintf('I6A_PROTECTED_CHANGE_COUNT=%d\n', ...
    audit.protected_change_count);
fprintf('I6A_PROTECTED_TREE_STATE=%s\n', audit.execution_status);
assert(audit.pass, 'i6a:ProtectedTreeFailed', ...
    'Protected tree audit failed: %s', ...
    audit.first_execution_failure);
end

function [status, output] = runGit(command)
[status, output] = system(command);
output = strtrim(output);
end

function lines = nonemptyLines(text)
if isempty(strtrim(text))
    lines = cell(0, 1);
    return
end
values = splitlines(string(text));
values = values(strlength(strtrim(values)) > 0);
lines = cellstr(values);
end

function value = quoteArgument(value)
value = ['"' strrep(value, '"', '""') '"'];
end
