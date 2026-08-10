function output = i6b4_run_python_stage()
%I6B4_RUN_PYTHON_STAGE Run the deterministic Phase-A freezer.
verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
pythonExe = 'C:\Users\zengruize\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe';
assert(isfile(pythonExe), 'i6b4:BundledPythonMissing', 'Bundled Python runtime is missing.');
script = fullfile(verificationDir, 'run_i6b4_protocol.py');
old = pwd; cleanup = onCleanup(@() cd(old)); %#ok<NASGU>
cd(repoRoot);
[status, output] = system(sprintf('"%s" "%s" --stage all', pythonExe, script), '-echo');
assert(status == 0, 'i6b4:ProtocolPythonFail', '%s', output);
end
