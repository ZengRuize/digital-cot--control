function output = i6b4_run_postprocess_stage(stage)
%I6B4_RUN_POSTPROCESS_STAGE Run frozen prospective analysis/report code.
arguments
    stage (1,1) string {mustBeMember(stage,["analyze","report","all"])} = "analyze"
end
verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
pythonExe = ['C:\Users\zengruize\.cache\codex-runtimes\' ...
    'codex-primary-runtime\dependencies\python\python.exe'];
script = fullfile(verificationDir, 'run_i6b4_postprocess.py');
assert(isfile(pythonExe) && isfile(script), ...
    'i6b4:PostprocessRuntimeMissing', ...
    'Bundled Python runtime or i6B-4 postprocess script is missing.');
old = pwd;
cleanup = onCleanup(@() cd(old)); %#ok<NASGU>
cd(repoRoot);
[status, output] = system(sprintf('"%s" "%s" --stage %s', ...
    pythonExe, script, stage), '-echo');
assert(status == 0, 'i6b4:PostprocessPythonFail', '%s', output);
end
