function harness = theory_frf_prepare_model(projectRoot, loggingDecimation)
%THEORY_FRF_PREPARE_MODEL Build a disposable single-tone FRF harness.
%   The released model is copied to a uniquely named file below tempdir.
%   All structural edits are made through the Simulink API on that copy.

arguments
    projectRoot (1, :) char
    loggingDecimation (1, 1) double {mustBeInteger, mustBePositive} = 10
end

sourceModel = fullfile(projectRoot, 'model', ...
    'four_phase_dcot_native_bittrue.slx');
sourceInit = fullfile(projectRoot, 'model', 'init_four_phase_dcot.m');
assert(isfile(sourceModel), 'Missing released native model: %s', sourceModel);
assert(isfile(sourceInit), 'Missing released initialization script: %s', sourceInit);

temporaryRoot = tempname(tempdir);
mkdir(temporaryRoot);
[~, uniqueLeaf] = fileparts(temporaryRoot);
modelName = matlab.lang.makeValidName(['theory_frf_' uniqueLeaf]);
temporaryModel = fullfile(temporaryRoot, [modelName '.slx']);
temporaryInit = fullfile(temporaryRoot, 'init_four_phase_dcot.m');
copyfile(sourceModel, temporaryModel);
copyfile(sourceInit, temporaryInit);

addpath(temporaryRoot, '-begin');
cleanupObject = onCleanup(@() localCleanup( ...
    modelName, temporaryRoot));
load_system(temporaryModel);
assert(bdIsLoaded(modelName), ...
    'Temporary model did not load under its unique filename: %s', modelName);

clearStreamingMarks(modelName);

% Replace the released load connection with base-load + root perturbation.
loadProfile = Simulink.ID.getFullName([modelName ':535']);
loadSource = Simulink.ID.getFullName([modelName ':511']);
sourcePorts = get_param(loadSource, 'PortHandles');
oldLine = get_param(sourcePorts.Inport(1), 'Line');
assert(oldLine ~= -1, 'Released load source has no input connection.');
delete_line(oldLine);

perturbation = [modelName '/frf_delta_i_A'];
loadSum = [modelName '/FRF_Load_Command_Sum'];
add_block('simulink/Sources/In1', perturbation, ...
    'Port', '1', ...
    'OutDataTypeStr', 'double', ...
    'PortDimensions', '1', ...
    'SampleTime', '-1', ...
    'Interpolate', 'on', ...
    'Position', [505 1850 535 1870]);
add_block('simulink/Math Operations/Sum', loadSum, ...
    'Inputs', '++', ...
    'IconShape', 'rectangular', ...
    'OutDataTypeStr', 'Inherit: Inherit via internal rule', ...
    'Position', [590 1805 630 1875]);
add_line(modelName, relativePort(modelName, loadProfile, 1), ...
    'FRF_Load_Command_Sum/1', 'autorouting', 'on');
add_line(modelName, 'frf_delta_i_A/1', ...
    'FRF_Load_Command_Sum/2', 'autorouting', 'on');
add_line(modelName, 'FRF_Load_Command_Sum/1', ...
    relativePort(modelName, loadSource, 1), 'autorouting', 'on');

% Log only the physical signals required by the FRF requirement.  The
% logging decimation reduces result size; it does not change the original
% 2 ns powergui discretization or the 240 MHz controller semantics.
instrumentSid(modelName, '33', 1, 'frf_vout', loggingDecimation);
for phase = 1:4
    instrumentSid(modelName, num2str(373 + phase), 1, ...
        sprintf('frf_il%d_raw', phase), loggingDecimation);
end
instrumentSid(modelName, '513', 1, ...
    'frf_load_measured', loggingDecimation);
instrumentPath(loadSum, 1, 'frf_load_command', loggingDecimation);
gateSids = {'78', '99', '120', '141'};
for phase = 1:4
    instrumentSid(modelName, gateSids{phase}, 1, ...
        sprintf('frf_qh%d', phase), loggingDecimation);
end

controller = Simulink.ID.getFullName([modelName ':645']);
resetCandidates = find_system(controller, 'SearchDepth', 1, ...
    'Type', 'Block', 'Name', 'Reset_To_boolean');
assert(isscalar(resetCandidates), ...
    'Expected one startup-reset conversion block in the temporary model.');
coreCandidates = find_system(controller, 'SearchDepth', 1, ...
    'Type', 'Block', 'Name', 'DCOT_Logic_Native');
assert(isscalar(coreCandidates), ...
    'Expected one native DCOT logic core in the temporary model.');

% The temporary FRF harness preserves the released startup-reset path
% unchanged.  Every frequency point starts at t=0 and performs its own
% 0.8 ms zero-injection warm-up, so no reset override is required.
resetLoggingDecimation = 1;
instrumentPath(resetCandidates{1}, 1, 'frf_reset', ...
    resetLoggingDecimation);
instrumentPath(coreCandidates{1}, 11, 'frf_ocp_bus', loggingDecimation);

set_param(modelName, 'SimulationCommand', 'update');
save_system(modelName, temporaryModel);

harness.model_name = modelName;
harness.model_file = temporaryModel;
harness.temp_root = temporaryRoot;
harness.source_model = sourceModel;
harness.init_copy = temporaryInit;
harness.logging_decimation = loggingDecimation;
harness.reset_logging_decimation = resetLoggingDecimation;
harness.startup_reset_path_preserved_by_structure = true;
harness.cleanup = cleanupObject;
end

function port = relativePort(modelName, fullBlockPath, portNumber)
prefix = [modelName '/'];
assert(startsWith(fullBlockPath, prefix), ...
    'Block is not contained by the expected temporary model.');
port = sprintf('%s/%d', extractAfter(fullBlockPath, prefix), portNumber);
end

function instrumentSid(modelName, sid, portNumber, signalName, decimation)
instrumentPath(Simulink.ID.getFullName([modelName ':' sid]), ...
    portNumber, signalName, decimation);
end

function instrumentPath(blockPath, portNumber, signalName, decimation)
ports = get_param(blockPath, 'PortHandles');
assert(numel(ports.Outport) >= portNumber, ...
    'Missing output port %d on %s.', portNumber, blockPath);
portHandle = ports.Outport(portNumber);
lineHandle = get_param(portHandle, 'Line');
if lineHandle ~= -1
    set_param(lineHandle, 'Name', signalName);
end
portParameters = get_param(portHandle, 'ObjectParameters');
if isfield(portParameters, 'DataLoggingDecimateData')
    set_param(portHandle, 'DataLoggingDecimateData', 'on');
end
if isfield(portParameters, 'DataLoggingDecimation')
    set_param(portHandle, 'DataLoggingDecimation', num2str(decimation));
end
Simulink.sdi.markSignalForStreaming(portHandle, 'on');
end

function clearStreamingMarks(modelName)
blocks = find_system(modelName, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
for blockIndex = 1:numel(blocks)
    ports = get_param(blocks{blockIndex}, 'PortHandles');
    if ~isfield(ports, 'Outport')
        continue;
    end
    for portIndex = 1:numel(ports.Outport)
        Simulink.sdi.markSignalForStreaming( ...
            ports.Outport(portIndex), 'off');
    end
end
end

function localCleanup(modelName, temporaryRoot)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
if contains(path, temporaryRoot)
    rmpath(temporaryRoot);
end
resolvedTemp = char(java.io.File(tempdir).getCanonicalPath());
resolvedTarget = char(java.io.File(temporaryRoot).getCanonicalPath());
assert(startsWith(lower(resolvedTarget), [lower(resolvedTemp) filesep]), ...
    'Refusing to remove a temporary FRF directory outside tempdir.');
if isfolder(resolvedTarget)
    rmdir(resolvedTarget, 's');
end
end
