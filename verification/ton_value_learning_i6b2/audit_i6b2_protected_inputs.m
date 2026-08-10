function report = audit_i6b2_protected_inputs()
%AUDIT_I6B2_PROTECTED_INPUTS Verify all frozen trees remain unchanged.

config = ton_value_learning_i6b2_config();
paths = i6b2_paths();
old = pwd; cleanup = onCleanup(@() cd(old)); %#ok<NASGU>
cd(paths.repo_root);
[status, branch] = system('git branch --show-current');
assert(status == 0, 'i6b2:GitBranchRead', 'Cannot read Git branch.');
branch = strtrim(branch);
assert(strcmp(branch, config.expected_branch), 'i6b2:WrongBranch', ...
    'Expected branch %s, found %s.', config.expected_branch, branch);
quoted = join('"' + config.protected_paths + '"', ' ');
[status, diffText] = system(sprintf( ...
    'git diff --name-only %s -- %s', config.base_commit, quoted));
assert(status == 0, 'i6b2:ProtectedDiffCommand', ...
    'Protected diff command failed.');
diffFiles = nonemptyLines(diffText);
[status, worktreeText] = system(sprintf( ...
    'git status --porcelain -- %s', quoted));
assert(status == 0, 'i6b2:ProtectedStatusCommand', ...
    'Protected status command failed.');
worktreeFiles = nonemptyLines(worktreeText);
report = struct();
report.schema_version = 'i6b2.protected_inputs_audit.v1';
report.execution_status = ternary(isempty(diffFiles) && ...
    isempty(worktreeFiles), 'PASS', 'IMPLEMENTATION_FAIL');
report.base_commit = config.base_commit;
report.branch = branch;
report.protected_paths = cellstr(config.protected_paths);
report.protected_diff_count = numel(diffFiles);
report.protected_worktree_change_count = numel(worktreeFiles);
report.diff_files = cellstr(diffFiles);
report.worktree_files = cellstr(worktreeFiles);
report.first_execution_failure = ternary(strcmp(report.execution_status, ...
    'PASS'), 'NONE', 'PROTECTED_INPUT_CHANGED');
report.generated_utc = utcNow();
report.pass = strcmp(report.execution_status, 'PASS');
writeJson(fullfile(paths.results_dir, ...
    'protected_inputs_audit_i6b2.json'), report);
fprintf('I6B2_PROTECTED_DIFF_COUNT=%d\n', report.protected_diff_count);
assert(report.pass, 'i6b2:ProtectedInputChanged', ...
    'A frozen i6A/i6B-0/i6B-1/model/RTL path changed.');
end

function lines = nonemptyLines(textValue)
lines = splitlines(string(textValue)); lines = strip(lines);
lines = lines(strlength(lines) > 0);
end
function out = ternary(condition,a,b), if condition,out=a;else,out=b;end,end
function writeJson(path,value)
fid=fopen(path,'w','n','UTF-8'); assert(fid>=0,'i6b2:JsonOpen','Cannot open %s',path);
cleanup=onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));
end
function value=utcNow()
value=char(datetime('now',TimeZone='UTC',Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
