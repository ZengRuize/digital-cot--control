function harness = ccm_frf_diag_prepare_model(config, includeCodeSignals)
%CCM_FRF_DIAG_PREPARE_MODEL Build a disposable diagnostic harness.
%   Structural edits and signal probes are applied only to a temporary copy
%   of the released model through Simulink APIs. The release SLX is never
%   saved or modified.

arguments
    config (1, 1) struct = ccm_frf_diag_config()
    includeCodeSignals (1, 1) logical = true
end

assert(isfile(config.release_model), 'FRFDiag:MissingModel', ...
    'Missing released native model: %s', config.release_model);
assert(isfile(config.release_init), 'FRFDiag:MissingInit', ...
    'Missing released initialization script: %s', config.release_init);

temporaryRoot = tempname(tempdir);
mkdir(temporaryRoot);
[~, uniqueLeaf] = fileparts(temporaryRoot);
modelName = matlab.lang.makeValidName(['ccm_frf_diag_' uniqueLeaf]);
temporaryModel = fullfile(temporaryRoot, [modelName '.slx']);
temporaryInit = fullfile(temporaryRoot, 'init_four_phase_dcot.m');
copyfile(config.release_model, temporaryModel);
copyfile(config.release_init, temporaryInit);

addpath(temporaryRoot, '-begin');
cleanupObject = onCleanup(@() localCleanup(modelName, temporaryRoot));
load_system(temporaryModel);
assert(bdIsLoaded(modelName), 'FRFDiag:HarnessLoad', ...
    'Temporary model did not load under its unique filename.');
clearStreamingMarks(modelName);

% Replace only the temporary copy's load connection by base + sine input.
loadProfile = Simulink.ID.getFullName([modelName ':535']);
loadSource = Simulink.ID.getFullName([modelName ':511']);
sourcePorts = get_param(loadSource, 'PortHandles');
oldLine = get_param(sourcePorts.Inport(1), 'Line');
assert(oldLine ~= -1, 'FRFDiag:LoadDisconnected', ...
    'Released load source has no input connection.');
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

instrumentSid(modelName, '33', 1, 'frf_vout', ...
    config.waveform_logging_decimation);
instrumentSid(modelName, '513', 1, 'frf_load_measured', ...
    config.waveform_logging_decimation);
instrumentPath(loadSum, 1, 'frf_load_command', ...
    config.waveform_logging_decimation);
for phase = 1:4
    instrumentSid(modelName, num2str(373 + phase), 1, ...
        sprintf('frf_il%d_raw', phase), ...
        config.current_logging_decimation);
end

controller = Simulink.ID.getFullName([modelName ':645']);
coreCandidates = find_system(controller, 'SearchDepth', 1, ...
    'Type', 'Block', 'Name', 'DCOT_Logic_Native');
resetCandidates = find_system(controller, 'SearchDepth', 1, ...
    'Type', 'Block', 'Name', 'Reset_To_boolean');
startupCandidates = find_system(controller, 'SearchDepth', 1, ...
    'Type', 'Block', 'Name', 'Reset_Startup_8Cycles');
assert(isscalar(coreCandidates) && isscalar(resetCandidates) && ...
    isscalar(startupCandidates), 'FRFDiag:ControllerStructure', ...
    'Expected one native core and one unchanged startup-reset path.');
core = coreCandidates{1};
% Latch any OCP assertion in the disposable harness so a narrow event
% cannot be hidden by diagnostic logging decimation. This branch has no
% connection back to the controller or power stage.
ocpLatchOr = [controller '/FRF_OCP_Latch_OR'];
ocpLatchDelay = [controller '/FRF_OCP_Latch_Delay'];
add_block('simulink/Logic and Bit Operations/Logical Operator', ...
    ocpLatchOr, 'Operator', 'OR', 'Inputs', '2', ...
    'OutDataTypeStr', 'boolean', 'SampleTime', '-1', ...
    'Position', [2100 780 2140 820]);
add_block('simulink/Discrete/Unit Delay', ocpLatchDelay, ...
    'InitialCondition', '0', 'SampleTime', 'Ts_logic', ...
    'Position', [2180 790 2220 820]);
add_line(controller, 'DCOT_Logic_Native/11', ...
    'FRF_OCP_Latch_OR/1', 'autorouting', 'on');
add_line(controller, 'FRF_OCP_Latch_Delay/1', ...
    'FRF_OCP_Latch_OR/2', 'autorouting', 'on');
add_line(controller, 'FRF_OCP_Latch_OR/1', ...
    'FRF_OCP_Latch_Delay/1', 'autorouting', 'on');
instrumentPath(ocpLatchDelay, 1, 'frf_ocp_latched', ...
    config.current_logging_decimation);

if includeCodeSignals
    % Capture the exact addend and accumulator next-state only while the
    % native controller is in S4. Raw decimation by five is not sufficient:
    % the eight-clock startup reset fixes its phase at S2 in this model.
    % These sample-and-hold monitors have no path back into the controller.
    uCandidates = find_system(core, 'SearchDepth', 1, ...
        'Type', 'Block', 'Name', 'K_Iramp_Reg');
    stateS4Candidates = find_system(core, 'SearchDepth', 1, ...
        'Type', 'Block', 'Name', 'State_Is_S4');
    accumulatorNextCandidates = find_system(core, 'SearchDepth', 1, ...
        'Type', 'Block', 'Name', 'Accumulator_Next_s23');
    assert(isscalar(uCandidates) && isscalar(stateS4Candidates) && ...
        isscalar(accumulatorNextCandidates), ...
        'FRFDiag:MissingCodeMonitor', ...
        ['Expected unique K_Iramp, S4-state and accumulator-next blocks ' ...
        'in the native controller.']);
    uHold = addS4SampleHold(core, uCandidates{1}, ...
        stateS4Candidates{1}, 'FRF_U_S4', [1570 170 1740 245]);
    accumulatorHold = addS4SampleHold(core, ...
        accumulatorNextCandidates{1}, stateS4Candidates{1}, ...
        'FRF_AccumulatorNext_S4', [1570 275 1740 350]);
    instrumentPath(uHold, 1, 'frf_u_counts', ...
        config.code_logging_decimation);
    instrumentPath(accumulatorHold, 1, 'frf_accumulator', ...
        config.code_logging_decimation);
    instrumentPath(core, 5, 'frf_code_state_phase', ...
        config.code_logging_decimation);
end

resetPorts = get_param(resetCandidates{1}, 'PortHandles');
resetLine = get_param(resetPorts.Outport(1), 'Line');
assert(resetLine ~= -1, 'FRFDiag:ResetDisconnected', ...
    'Startup reset conversion is disconnected.');
startupStepTime = get_param(startupCandidates{1}, 'Time');

set_param(modelName, 'SimulationCommand', 'update');
save_system(modelName, temporaryModel);

harness.model_name = modelName;
harness.model_file = temporaryModel;
harness.temp_root = temporaryRoot;
harness.source_model = config.release_model;
harness.init_copy = temporaryInit;
harness.include_code_signals = includeCodeSignals;
harness.startup_reset_path_preserved_by_structure = true;
harness.startup_reset_step_time_expression = startupStepTime;
harness.release_model_saved_or_modified = false;
harness.cleanup = cleanupObject;
end

function holdPath = addS4SampleHold(core, sourcePath, stateS4Path, ...
        namePrefix, position)
switchName = [namePrefix '_Switch'];
holdName = [namePrefix '_Hold'];
switchPath = [core '/' switchName];
holdPath = [core '/' holdName];
add_block('simulink/Signal Routing/Switch', switchPath, ...
    'Criteria', 'u2 ~= 0', 'Threshold', '0', ...
    'Position', position);
add_block('simulink/Discrete/Unit Delay', holdPath, ...
    'InitialCondition', '0', 'SampleTime', 'Ts_logic', ...
    'Position', position + [210 0 210 0]);
add_line(core, relativeChild(core, sourcePath, 1), ...
    [switchName '/1'], 'autorouting', 'on');
add_line(core, relativeChild(core, stateS4Path, 1), ...
    [switchName '/2'], 'autorouting', 'on');
add_line(core, [holdName '/1'], [switchName '/3'], ...
    'autorouting', 'on');
add_line(core, [switchName '/1'], [holdName '/1'], ...
    'autorouting', 'on');
end

function port = relativeChild(parent, childPath, portNumber)
prefix = [parent '/'];
assert(startsWith(childPath, prefix), ...
    'FRFDiag:ForeignMonitorSource', ...
    'Diagnostic monitor source is outside the native core.');
port = sprintf('%s/%d', extractAfter(childPath, prefix), portNumber);
end

function port = relativePort(modelName, fullBlockPath, portNumber)
prefix = [modelName '/'];
assert(startsWith(fullBlockPath, prefix), 'FRFDiag:ForeignBlock', ...
    'Block is not contained by the expected temporary model.');
port = sprintf('%s/%d', extractAfter(fullBlockPath, prefix), portNumber);
end

function instrumentSid(modelName, sid, portNumber, signalName, decimation)
instrumentPath(Simulink.ID.getFullName([modelName ':' sid]), ...
    portNumber, signalName, decimation);
end

function instrumentPath(blockPath, portNumber, signalName, decimation)
ports = get_param(blockPath, 'PortHandles');
assert(numel(ports.Outport) >= portNumber, 'FRFDiag:MissingOutport', ...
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
    if strcmp(get_param(modelName, 'FastRestart'), 'on')
        set_param(modelName, 'FastRestart', 'off');
    end
    set_param(modelName, 'Dirty', 'off');
    close_system(modelName, 0);
end
if contains(path, temporaryRoot)
    rmpath(temporaryRoot);
end
resolvedTemp = char(java.io.File(tempdir).getCanonicalPath());
resolvedTarget = char(java.io.File(temporaryRoot).getCanonicalPath());
assert(startsWith(lower(resolvedTarget), [lower(resolvedTemp) filesep]), ...
    'FRFDiag:UnsafeCleanup', ...
    'Refusing to remove a temporary directory outside tempdir.');
if isfolder(resolvedTarget)
    rmdir(resolvedTarget, 's');
end
end
