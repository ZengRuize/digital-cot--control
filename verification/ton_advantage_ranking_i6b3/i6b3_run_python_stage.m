function output = i6b3_run_python_stage(stage)
%I6B3_RUN_PYTHON_STAGE Execute deterministic offline scientific pipeline.
verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
pythonExe = getenv('CODEX_I6B3_PYTHON');
bundled = 'C:\Users\zengruize\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe';
if strlength(pythonExe) == 0 && isfile(bundled), pythonExe = bundled; end
if strlength(pythonExe) == 0, pythonExe = 'python'; end
script = fullfile(verificationDir, 'run_i6b3_pipeline.py');
old = pwd; cleanup = onCleanup(@() cd(old)); %#ok<NASGU>
cd(repoRoot);
command = sprintf('"%s" "%s" --stage %s', pythonExe, script, stage);
[status, output] = system(command, '-echo');
assert(status == 0, 'i6b3:PythonStageFail', ...
    'Python stage %s failed:\n%s', stage, output);
end
