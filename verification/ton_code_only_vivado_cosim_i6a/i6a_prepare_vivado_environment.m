function audit = i6a_prepare_vivado_environment(vivadoBin)
%I6A_PREPARE_VIVADO_ENVIRONMENT Make XSim launchable from MATLAB.
%
% The MATLAB MCP process can start without PROCESSOR_ARCHITECTURE even on
% 64-bit Windows.  Vivado 2023.1 batch launchers use that variable in
% setupEnv.bat; when it is empty, xvlog/xelab/xsim return status 1 without
% diagnostic text.  Set the architecture explicitly and self-test all
% simulator executables before the Cosimulation Wizard validates the path.

arguments
    vivadoBin (1, :) char
end

assert(isfolder(vivadoBin), 'i6a:VivadoBinMissing', ...
    'Vivado bin directory does not exist: %s', vivadoBin);

architectureBefore = getenv('PROCESSOR_ARCHITECTURE');
setenv('PROCESSOR_ARCHITECTURE', 'AMD64');
setenv('PROCESSOR_ARCHITEW6432', 'AMD64');

vivadoRoot = fileparts(vivadoBin);
vivadoLib = fullfile(vivadoRoot, 'lib', 'win64.o');
currentPath = getenv('PATH');
pathParts = split(string(currentPath), pathsep);
prepend = strings(0, 1);
if ~any(strcmpi(pathParts, vivadoBin))
    prepend(end + 1, 1) = string(vivadoBin); %#ok<AGROW>
end
if isfolder(vivadoLib) && ~any(strcmpi(pathParts, vivadoLib))
    prepend(end + 1, 1) = string(vivadoLib); %#ok<AGROW>
end
if ~isempty(prepend)
    setenv('PATH', char(join([prepend; string(currentPath)], pathsep)));
end

names = {'xvlog', 'xelab', 'xsim'};
statuses = zeros(1, numel(names));
outputs = cell(1, numel(names));
paths = cell(1, numel(names));
for index = 1:numel(names)
    executable = fullfile(vivadoBin, [names{index} '.bat']);
    assert(isfile(executable), 'i6a:VivadoExecutableMissing', ...
        'Vivado executable does not exist: %s', executable);
    command = sprintf('call "%s" -version', executable);
    [statuses(index), outputs{index}] = system(command);
    paths{index} = executable;
end

audit = struct();
audit.schema_version = 'i6a.vivado_environment.v1';
audit.architecture_before = architectureBefore;
audit.architecture_after = getenv('PROCESSOR_ARCHITECTURE');
audit.processor_architew6432_after = ...
    getenv('PROCESSOR_ARCHITEW6432');
audit.vivado_bin = vivadoBin;
audit.vivado_lib = vivadoLib;
audit.executable_names = names;
audit.executable_paths = paths;
audit.self_test_status = statuses;
audit.self_test_output = outputs;
audit.pass = strcmpi(audit.architecture_after, 'AMD64') && ...
    all(statuses == 0) && ...
    all(contains(string(outputs), 'Vivado Simulator v2023.1'));

assert(audit.pass, 'i6a:VivadoEnvironmentSelfTestFailed', ...
    ['Vivado simulator environment self-test failed. ' ...
    'statuses=[%s].'], strtrim(sprintf('%d ', statuses)));
end
