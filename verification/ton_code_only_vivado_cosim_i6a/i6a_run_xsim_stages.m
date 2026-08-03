function stages = i6a_run_xsim_stages(files, topLevel, snapshot, workDir, ...
        vivadoBin)
%I6A_RUN_XSIM_STAGES Run xvlog, xelab, and xsim in an isolated directory.

arguments
    files (1,:) cell
    topLevel (1,1) string
    snapshot (1,1) string
    workDir (1,1) string
    vivadoBin (1,1) string
end

if ~isfolder(workDir)
    mkdir(workDir);
end

xvlogPath = fullfile(vivadoBin, 'xvlog.bat');
xelabPath = fullfile(vivadoBin, 'xelab.bat');
xsimPath = fullfile(vivadoBin, 'xsim.bat');
assert(isfile(xvlogPath) && isfile(xelabPath) && isfile(xsimPath), ...
    'i6a:VivadoExecutableMissing', ...
    'Vivado simulator executable is missing under %s.', vivadoBin);

quotedFiles = cellfun(@quoteWindows, files, UniformOutput=false);
compileCommand = sprintf('cd /d %s && call %s --sv %s', ...
    quoteWindows(char(workDir)), quoteWindows(xvlogPath), ...
    strjoin(quotedFiles, ' '));
elaborateCommand = sprintf('cd /d %s && call %s %s -s %s', ...
    quoteWindows(char(workDir)), quoteWindows(xelabPath), ...
    char(topLevel), char(snapshot));
simulateCommand = sprintf('cd /d %s && call %s %s -runall', ...
    quoteWindows(char(workDir)), quoteWindows(xsimPath), char(snapshot));

stages = struct();
[stages.compile_status, stages.compile_console] = ...
    system(compileCommand);
stages.compile_command = compileCommand;
if stages.compile_status ~= 0
    stages.elaborate_status = NaN;
    stages.elaborate_console = '';
    stages.elaborate_command = elaborateCommand;
    stages.simulate_status = NaN;
    stages.simulate_console = '';
    stages.simulate_command = simulateCommand;
    return
end

[stages.elaborate_status, stages.elaborate_console] = ...
    system(elaborateCommand);
stages.elaborate_command = elaborateCommand;
if stages.elaborate_status ~= 0
    stages.simulate_status = NaN;
    stages.simulate_console = '';
    stages.simulate_command = simulateCommand;
    return
end

[stages.simulate_status, stages.simulate_console] = ...
    system(simulateCommand);
stages.simulate_command = simulateCommand;
end

function value = quoteWindows(value)
value = ['"' strrep(char(value), '"', '""') '"'];
end
