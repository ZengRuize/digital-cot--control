function harness = prepare_transient_harness_i3(mode, runId)
%PREPARE_TRANSIENT_HARNESS_I3 Build one disposable A1 instrumentation copy.
%   The released SLX is copied before any MATLAB API edit. Minimal and full
%   modes receive the same structural edits and signal names; only their
%   streaming marks differ.

arguments
    mode (1, 1) string {mustBeMember(mode, ["minimal", "full"])}
    runId (1, :) char {mustBeValidRunId}
end

verificationDir = fileparts(mfilename('fullpath'));
projectRoot = fileparts(fileparts(verificationDir));
releaseModel = fullfile(projectRoot, 'model', ...
    'four_phase_dcot_native_bittrue.slx');
releaseInit = fullfile(projectRoot, 'model', 'init_four_phase_dcot.m');
assert(isfile(releaseModel), 'TransientI3:MissingReleaseModel', ...
    'Missing released model: %s', releaseModel);
assert(isfile(releaseInit), 'TransientI3:MissingReleaseInit', ...
    'Missing released initialization script: %s', releaseInit);

modelName = sprintf('transient_i3_%s_%s', runId, char(mode));
temporaryRoot = fullfile(tempdir, [modelName '_root']);
mkdir(temporaryRoot);
temporaryModel = fullfile(temporaryRoot, [modelName '.slx']);
temporaryInit = fullfile(temporaryRoot, 'init_four_phase_dcot.m');
ownership = makeOwnership(projectRoot, runId, char(mode), ...
    modelName, temporaryRoot);
cleanupObject = onCleanup(@() localCleanup(ownership));
copyfile(releaseModel, temporaryModel, 'f');
copyfile(releaseInit, temporaryInit, 'f');

addpath(temporaryRoot, '-begin');
load_system(temporaryModel);
assert(bdIsLoaded(modelName), 'TransientI3:HarnessLoad', ...
    'Temporary model did not load with its unique filename.');
clearStreamingMarks(modelName);
% Materialize powergui's generated EquivalentModel before taking the
% baseline so compilation-owned blocks appear on both audit sides.
set_param(modelName, 'SimulationCommand', 'update');
baselineInventory = basicInventory(modelName);

% Insert a root external perturbation without deleting the released load
% profile. The original profile remains the first summand and is fixed to a
% constant operating load through SimulationInput.setVariable at run time.
loadProfile = Simulink.ID.getFullName([modelName ':535']);
loadSource = Simulink.ID.getFullName([modelName ':511']);
assert(strcmp(get_param(loadProfile, 'Name'), ...
    'Load_Profile_No_Function'), 'TransientI3:LoadProfileIdentity', ...
    'SID 535 is not the expected released load profile.');
assert(strcmp(get_param(loadSource, 'Name'), ...
    'Controlled Current Source1'), 'TransientI3:LoadSourceIdentity', ...
    'SID 511 is not the expected controlled current source.');
loadSourcePorts = get_param(loadSource, 'PortHandles');
oldLine = get_param(loadSourcePorts.Inport(1), 'Line');
assert(oldLine ~= -1, 'TransientI3:LoadSourceDisconnected', ...
    'Released load source input is disconnected.');
oldSourcePort = get_param(oldLine, 'SrcPortHandle');
profilePorts = get_param(loadProfile, 'PortHandles');
assert(oldSourcePort == profilePorts.Outport(1), ...
    'TransientI3:UnexpectedLoadWiring', ...
    'Released load source is not driven directly by the load profile.');
delete_line(oldLine);

deltaIn = [modelName '/delta_i_A'];
loadSum = [modelName '/I3_Load_Command_Sum'];
add_block('simulink/Ports & Subsystems/In1', deltaIn, ...
    'Port', '1', 'OutDataTypeStr', 'double', 'SampleTime', '-1', ...
    'Position', [735 1515 765 1535]);
add_block('simulink/Math Operations/Sum', loadSum, ...
    'Inputs', '++', 'OutDataTypeStr', 'Inherit: Inherit via internal rule', ...
    'Position', [825 1490 855 1550]);
add_line(modelName, relativePort(modelName, loadProfile, 1), ...
    'I3_Load_Command_Sum/1', 'autorouting', 'on');
add_line(modelName, 'delta_i_A/1', 'I3_Load_Command_Sum/2', ...
    'autorouting', 'on');
add_line(modelName, 'I3_Load_Command_Sum/1', ...
    relativePort(modelName, loadSource, 1), 'autorouting', 'on');

controller = uniqueChild(modelName, ...
    'DCOT_Verilog_Equivalent_4Phase', true);
assert(strcmp(Simulink.ID.getSID(controller), [modelName ':645']), ...
    'TransientI3:ControllerIdentity', ...
    'The unique controller no longer has audited SID 645.');
core = uniqueChild(controller, 'DCOT_Logic_Native', true);
corePorts = get_param(core, 'PortHandles');
assert(numel(corePorts.Inport) == 6 && numel(corePorts.Outport) == 12, ...
    'TransientI3:CoreInterface', ...
    'Native core interface is not the audited 6-input/12-output form.');

sources = repmat(emptySource(), 0, 1);
sources(end + 1) = sidSource(modelName, '33', 1, ...
    'i3_vout', 'physical', true, true, 'released stable SID');
sources(end + 1) = pathSource(modelName, loadSum, 1, ...
    'i3_load_command', 'physical', true, true, ...
    'temporary root command sum');
sources(end + 1) = sidSource(modelName, '513', 1, ...
    'i3_load_measured', 'physical', true, false, ...
    'released stable SID');

rawSids = {'374', '375', '376', '377'};
adcSids = {'643', '349', '644', '351'};
for phase = 1:4
    sources(end + 1) = sidSource(modelName, rawSids{phase}, 1, ...
        sprintf('i3_il%d_raw', phase), 'physical', true, true, ...
        'released stable SID'); %#ok<AGROW>
    sources(end + 1) = sidSource(modelName, adcSids{phase}, 1, ...
        sprintf('i3_il%d_adc', phase), 'adc', true, false, ...
        'released stable SID'); %#ok<AGROW>
end

coreNames = {'q1', 'q2', 'q3', 'q4', 'state', 'iave', ...
    'A', 'Vtr', 'set', 'ton_reset', 'ocp', 'pwm_reset'};
for port = 1:12
    minimal = port <= 4;
    sources(end + 1) = pathSource(modelName, core, port, ...
        ['i3_' coreNames{port}], 'logic', true, minimal, ...
        sprintf('native core output %d', port)); %#ok<AGROW>
end

kIramp = uniqueChild(core, 'K_Iramp_Reg', true);
sources(end + 1) = pathSource(modelName, kIramp, 1, ...
    'i3_u_k_iramp', 'logic', true, false, ...
    'unique native core block K_Iramp_Reg');
for phase = 1:4
    compareName = sprintf('Vtr%d_Compare', phase);
    compareBlock = uniqueChild(core, compareName, true);
    sources(end + 1) = pathSource(modelName, compareBlock, 1, ...
        sprintf('i3_vtr%d_compare', phase), 'logic', true, false, ...
        ['unique native core block ' compareName]); %#ok<AGROW>

    latchName = sprintf('PWM_Latch_Phase%d', phase);
    latch = uniqueChild(core, latchName, true);
    newSet = uniqueChild(latch, 'New_Set', true);
    offCounter = uniqueChild(latch, 'Off_Counter_Reg', true);
    sources(end + 1) = pathSource(modelName, newSet, 1, ...
        sprintf('i3_new_set%d', phase), 'logic', true, false, ...
        [latchName '/New_Set unique-child assertion']); %#ok<AGROW>
    sources(end + 1) = pathSource(modelName, offCounter, 1, ...
        sprintf('i3_off_counter%d', phase), 'logic', true, false, ...
        [latchName '/Off_Counter_Reg unique-child assertion']); %#ok<AGROW>

    tonName = sprintf('TON_Gen_Phase%d', phase);
    ton = uniqueChild(core, tonName, false);
    if isempty(ton)
        sources(end + 1) = unavailableSource( ...
            sprintf('i3_ton_counter%d', phase), 'logic', false, ...
            [tonName '/Counter_Reg optional unique-child assertion']); ...
            %#ok<AGROW>
    else
        tonCounter = uniqueChild(ton, 'Counter_Reg', false);
        if isempty(tonCounter)
            sources(end + 1) = unavailableSource( ...
                sprintf('i3_ton_counter%d', phase), 'logic', false, ...
                [tonName '/Counter_Reg optional unique-child assertion']); ...
                %#ok<AGROW>
        else
            sources(end + 1) = pathSource(modelName, tonCounter, 1, ...
                sprintf('i3_ton_counter%d', phase), 'logic', false, ...
                false, [tonName ...
                '/Counter_Reg optional unique-child assertion']); ...
                %#ok<AGROW>
        end
    end
end

available = sources([sources.available]);
sourceNames = string({available.name});
sourceKeys = string({available.block_relative_path}) + "#" + ...
    string([available.port]);
assert(numel(unique(sourceNames)) == numel(sourceNames), ...
    'TransientI3:DuplicateMonitorName', ...
    'Direct monitor names must be globally unique.');
assert(numel(unique(sourceKeys)) == numel(sourceKeys), ...
    'TransientI3:DuplicateMonitorSource', ...
    'Direct monitor (block,port) keys must be globally unique.');

% Configure every available port identically in both copies, then vary only
% the streaming mark. Decimation is disabled (effective decimation = 1).
for index = 1:numel(sources)
    if ~sources(index).available
        continue;
    end
    blockPath = [modelName '/' sources(index).block_relative_path];
    configureLoggingPort(blockPath, sources(index).port, ...
        sources(index).name);
    shouldStream = mode == "full" || sources(index).minimal_common;
    ports = get_param(blockPath, 'PortHandles');
    streamingState = 'off';
    if shouldStream
        streamingState = 'on';
    end
    Simulink.sdi.markSignalForStreaming( ...
        ports.Outport(sources(index).port), ...
        streamingState);
end

set_param(modelName, 'SimulationCommand', 'update');
[structure, structureRows] = structuralSignature(modelName);
editAudit = structuralEditAudit(baselineInventory, ...
    basicInventory(modelName));
assert(editAudit.pass, 'TransientI3:UnexpectedStructuralEdit', ...
    'Temporary harness contains an unexpected edit: %s', ...
    jsonencode(editAudit));
save_system(modelName, temporaryModel);

harness = struct();
harness.mode = char(mode);
harness.model_name = modelName;
harness.model_file = temporaryModel;
harness.temp_root = temporaryRoot;
harness.init_copy = temporaryInit;
harness.release_model = releaseModel;
harness.release_init = releaseInit;
harness.monitor_sources = sources;
harness.structure = structure;
harness.structure_rows = structureRows;
harness.structural_edit_audit = editAudit;
harness.ownership = ownership;
harness.root_inport_count = numel(find_system(modelName, ...
    'SearchDepth', 1, 'BlockType', 'Inport'));
harness.load_profile_preserved = true;
harness.load_profile_component_definition = ...
    'load_I1..load_I5 fixed equal; original profile output remains summand 1';
harness.final_command_logged_directly = true;
harness.release_model_saved_or_modified = false;
harness.cleanup = cleanupObject;
end

function source = emptySource()
source = struct( ...
    'name', '', ...
    'block_relative_path', '', ...
    'source_identifier', '', ...
    'port', 0, ...
    'domain', '', ...
    'cadence', '', ...
    'required', false, ...
    'available', false, ...
    'minimal_common', false, ...
    'direct_or_derived', 'direct');
end

function source = sidSource(modelName, sid, port, name, domain, ...
        required, minimal, identifier)
blockPath = Simulink.ID.getFullName([modelName ':' sid]);
source = pathSource(modelName, blockPath, port, name, domain, ...
    required, minimal, [identifier ' SID=' sid]);
end

function source = pathSource(modelName, blockPath, port, name, domain, ...
        required, minimal, identifier)
prefix = [modelName '/'];
assert(startsWith(blockPath, prefix), 'TransientI3:ForeignSource', ...
    'Instrumentation source is outside the temporary model.');
source = emptySource();
source.name = name;
source.block_relative_path = extractAfter(blockPath, prefix);
source.source_identifier = identifier;
source.port = port;
source.domain = domain;
source.cadence = cadenceForDomain(domain);
source.required = required;
source.available = true;
source.minimal_common = minimal;
end

function source = unavailableSource(name, domain, required, identifier)
source = emptySource();
source.name = name;
source.source_identifier = identifier;
source.domain = domain;
source.cadence = cadenceForDomain(domain);
source.required = required;
source.available = false;
end

function cadence = cadenceForDomain(domain)
if strcmp(domain, 'physical')
    cadence = '2 ns maximum solver step; streaming decimation 1';
elseif strcmp(domain, 'adc')
    cadence = 'released ADC/ZOH sample hits; streaming decimation 1';
else
    cadence = 'native signal sample hits; streaming decimation 1';
end
end

function child = uniqueChild(parent, name, required)
candidates = find_system(parent, 'SearchDepth', 1, ...
    'Type', 'Block', 'Name', name);
if isempty(candidates) && ~required
    child = '';
    return;
end
assert(isscalar(candidates), 'TransientI3:UniqueBlockAssertion', ...
    'Expected exactly one direct child named %s below %s; found %d.', ...
    name, parent, numel(candidates));
child = candidates{1};
end

function configureLoggingPort(blockPath, portNumber, signalName)
ports = get_param(blockPath, 'PortHandles');
assert(numel(ports.Outport) >= portNumber, ...
    'TransientI3:MissingMonitorPort', ...
    'Missing output port %d on %s.', portNumber, blockPath);
portHandle = ports.Outport(portNumber);
lineHandle = get_param(portHandle, 'Line');
if lineHandle ~= -1
    set_param(lineHandle, 'Name', signalName);
end
parameters = get_param(portHandle, 'ObjectParameters');
if isfield(parameters, 'DataLoggingDecimateData')
    set_param(portHandle, 'DataLoggingDecimateData', 'off');
end
if isfield(parameters, 'DataLoggingDecimation')
    set_param(portHandle, 'DataLoggingDecimation', '1');
end
Simulink.sdi.markSignalForStreaming(portHandle, 'off');
end

function [signature, normalizedRows] = structuralSignature(modelName)
blocks = find_system(modelName, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
autoGotoTags = canonicalAutoGotoTags(modelName, blocks);
blockRows = cell(size(blocks));
stateful = false(size(blocks));
dialogParameterCount = 0;
statefulTypes = {'UnitDelay', 'Delay', 'Memory', 'Integrator', ...
    'DiscreteIntegrator', 'StateSpace', 'DiscreteStateSpace', ...
    'TransferFcn', 'DiscreteTransferFcn', 'DiscreteFilter', ...
    'S-Function', 'TransportDelay'};
for index = 1:numel(blocks)
    blockPath = blocks{index};
    relative = relativeBlock(modelName, blockPath);
    blockType = get_param(blockPath, 'BlockType');
    ports = get_param(blocks{index}, 'PortHandles');
    portShape = sprintf('%d,%d,%d,%d', ...
        countPort(ports, 'Inport'), countPort(ports, 'Outport'), ...
        countPort(ports, 'Enable'), countPort(ports, 'Trigger'));
    [parameterText, parameterCount] = allDialogParameterText( ...
        blockPath, modelName, autoGotoTags);
    dialogParameterCount = dialogParameterCount + parameterCount;
    blockRows{index} = sprintf('%s|%s|ports=%s|params=%s', ...
        relative, blockType, portShape, parameterText);
    stateful(index) = ismember(blockType, statefulTypes);
end
blockRows = sort(blockRows);
lineRows = connectionRows(modelName);
solverRows = solverConfigurationRows(modelName);
payload = strjoin([blockRows(:); lineRows(:); solverRows(:)], newline);
normalizedRows = [blockRows(:); lineRows(:); solverRows(:)];
signature = struct( ...
    'normalized_sha256', sha256Text(payload), ...
    'block_count', numel(blocks), ...
    'connection_count', numel(lineRows), ...
    'dialog_parameter_value_count', dialogParameterCount, ...
    'solver_parameter_count', numel(solverRows), ...
    'state_count', sum(stateful), ...
    'stateful_block_count', sum(stateful), ...
    'state_count_kind', 'declared_stateful_block_proxy_not_compiled_state_count', ...
    'state_count_definition', ...
    ['count of blocks with declared Simulink state-bearing BlockType; ' ...
    'state absence is additionally proved by the structural edit audit'], ...
    'coverage', ...
    ['all block DialogParameters values plus MaskType/MaskValues/' ...
    'MaskVariables/ReferenceBlock/LinkStatus, block type, port shape, ' ...
    'all connections and model solver configuration'], ...
    'normalization_excludes', ...
    ['root model name, line names, port streaming marks and port ' ...
    'logging properties only'], ...
    'normalization_canonicalizes', ...
    ['SPS-generated GotoTag instance IDs by the normalized block-path ' ...
    'membership of each shared tag']);
end

function [text, count] = allDialogParameterText(blockPath, modelName, ...
        autoGotoTags)
dialog = get_param(blockPath, 'DialogParameters');
if isempty(dialog)
    names = cell(0, 1);
else
    assert(isstruct(dialog), 'TransientI3:DialogParameterSchema', ...
        'DialogParameters must be empty or a structure.');
    names = sort(fieldnames(dialog));
end
extras = {'MaskType', 'MaskValues', 'MaskVariables', ...
    'ReferenceBlock', 'LinkStatus'};
objectParameters = get_param(blockPath, 'ObjectParameters');
for index = 1:numel(extras)
    if isfield(objectParameters, extras{index}) && ...
            ~ismember(extras{index}, names)
        names{end + 1, 1} = extras{index}; %#ok<AGROW>
    end
end
names = sort(names);
rows = cell(numel(names), 1);
for index = 1:numel(names)
    value = get_param(blockPath, names{index});
    if strcmp(names{index}, 'GotoTag') && ischar(value) && ...
            isKey(autoGotoTags, value)
        value = autoGotoTags(value);
    end
    rows{index} = [names{index} '=' canonicalValue(value, modelName)];
end
text = strjoin(rows, ';');
count = numel(rows);
end

function tagMap = canonicalAutoGotoTags(modelName, blocks)
members = containers.Map('KeyType', 'char', 'ValueType', 'any');
for index = 1:numel(blocks)
    objectParameters = get_param(blocks{index}, 'ObjectParameters');
    if ~isfield(objectParameters, 'GotoTag')
        continue;
    end
    tag = get_param(blocks{index}, 'GotoTag');
    if ~ischar(tag) || isempty(regexp(tag, '^T\d+_\d+_\d+$', 'once'))
        continue;
    end
    if isKey(members, tag)
        paths = members(tag);
    else
        paths = cell(0, 1);
    end
    paths{end + 1, 1} = relativeBlock(modelName, blocks{index}); %#ok<AGROW>
    members(tag) = paths;
end
tagMap = containers.Map('KeyType', 'char', 'ValueType', 'char');
tags = keys(members);
for index = 1:numel(tags)
    paths = sort(unique(members(tags{index})));
    tagMap(tags{index}) = ['<auto_goto_tag:' ...
        sha256Text(strjoin(paths, '|')) '>'];
end
end

function rows = solverConfigurationRows(modelName)
requested = {'SolverType', 'Solver', 'FixedStep', 'MaxStep', ...
    'MinStep', 'InitialStep', 'RelTol', 'AbsTol', 'StartTime', ...
    'StopTime', 'ZeroCrossControl', 'AlgebraicLoopSolver', ...
    'TaskingMode', 'SimulationMode', 'SaveFormat', ...
    'SignalLogging', 'SignalLoggingName'};
objectParameters = get_param(modelName, 'ObjectParameters');
rows = cell(0, 1);
for index = 1:numel(requested)
    name = requested{index};
    if isfield(objectParameters, name)
        rows{end + 1, 1} = ['solver.' name '=' ...
            canonicalValue(get_param(modelName, name), modelName)]; ...
            %#ok<AGROW>
    end
end
rows = sort(rows);
end

function text = canonicalValue(value, modelName)
if ischar(value)
    text = jsonencode(strrep(value, modelName, '<root>'));
elseif isstring(value)
    text = jsonencode(strrep(value, modelName, '<root>'));
elseif isnumeric(value) || islogical(value)
    text = [class(value) ':' mat2str(value, 17)];
elseif iscell(value)
    items = cellfun(@(item) canonicalValue(item, modelName), ...
        value, 'UniformOutput', false);
    text = ['cell{' strjoin(items(:).', ',') '}'];
elseif isstruct(value)
    names = sort(fieldnames(value));
    items = cell(numel(names), 1);
    for index = 1:numel(names)
        items{index} = [names{index} '=' ...
            canonicalValue(value.(names{index}), modelName)];
    end
    text = ['struct{' strjoin(items, ',') '}'];
else
    text = strrep(strtrim(evalc('disp(value)')), modelName, '<root>');
end
text = strrep(text, newline, '\n');
end

function inventory = basicInventory(modelName)
blocks = find_system(modelName, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
blockRows = cell(size(blocks));
for index = 1:numel(blocks)
    blockRows{index} = [relativeBlock(modelName, blocks{index}) '|' ...
        get_param(blocks{index}, 'BlockType')];
end
inventory = struct( ...
    'blocks', {sort(blockRows)}, ...
    'connections', {connectionRows(modelName)});
end

function audit = structuralEditAudit(before, after)
addedBlocks = setdiff(after.blocks, before.blocks, 'stable');
removedBlocks = setdiff(before.blocks, after.blocks, 'stable');
addedConnections = setdiff(after.connections, before.connections, 'stable');
removedConnections = setdiff(before.connections, after.connections, 'stable');
expectedBlocks = sort({'delta_i_A|Inport'; 'I3_Load_Command_Sum|Sum'});
forbiddenTypes = {'UnitDelay', 'Delay', 'Memory', 'Integrator', ...
    'DiscreteIntegrator', 'ToWorkspace', 'S-Function'};
addedTypes = extractAfter(string(addedBlocks), '|');
noStateOrSink = ~any(ismember(addedTypes, forbiddenTypes));
expectedTopology = numel(addedConnections) == 3 && ...
    isscalar(removedConnections) && ...
    contains(strjoin(string(addedConnections), newline), ...
    'I3_Load_Command_Sum') && ...
    contains(strjoin(string(addedConnections), newline), 'delta_i_A') && ...
    contains(strjoin(string(addedConnections), newline), ...
    'Load_Profile_No_Function') && ...
    contains(string(removedConnections{1}), 'Load_Profile_No_Function');
pass = isequal(sort(addedBlocks), expectedBlocks) && ...
    isempty(removedBlocks) && noStateOrSink && expectedTopology;
audit = struct( ...
    'pass', pass, ...
    'added_blocks', {addedBlocks}, ...
    'removed_blocks', {removedBlocks}, ...
    'added_connections', {addedConnections}, ...
    'removed_connections', {removedConnections}, ...
    'added_block_types', {cellstr(addedTypes)}, ...
    'added_stateful_or_workspace_sink_count', sum( ...
    ismember(addedTypes, forbiddenTypes)), ...
    'monitoring_added_block_count', 0, ...
    'monitoring_feedback_branch_added', false, ...
    'proof', ...
    ['only root Inport and feed-forward Sum are added; the one released ' ...
    'profile-to-load edge is replaced by three feed-forward load edges; ' ...
    'all monitoring is port streaming only']);
end

function rows = connectionRows(modelName)
lines = find_system(modelName, 'FindAll', 'on', 'Type', 'line');
rows = cell(0, 1);
for index = 1:numel(lines)
    src = get_param(lines(index), 'SrcPortHandle');
    dst = get_param(lines(index), 'DstPortHandle');
    if src == -1 || isempty(dst)
        continue;
    end
    srcBlock = get_param(src, 'Parent');
    srcNumber = get_param(src, 'PortNumber');
    for branch = 1:numel(dst)
        if dst(branch) == -1
            continue;
        end
        dstBlock = get_param(dst(branch), 'Parent');
        dstNumber = get_param(dst(branch), 'PortNumber');
        rows{end + 1, 1} = sprintf('%s:%d>%s:%d', ...
            relativeBlock(modelName, srcBlock), srcNumber, ...
            relativeBlock(modelName, dstBlock), dstNumber); %#ok<AGROW>
    end
end
rows = sort(rows);
end

function count = countPort(ports, name)
if isfield(ports, name)
    count = numel(ports.(name));
else
    count = 0;
end
end

function relative = relativeBlock(modelName, blockPath)
if strcmp(blockPath, modelName)
    relative = '<root>';
else
    relative = extractAfter(blockPath, [modelName '/']);
end
end

function hash = sha256Text(text)
digest = java.security.MessageDigest.getInstance('SHA-256');
bytes = unicode2native(text, 'UTF-8');
digest.update(bytes);
hash = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', ...
    1, []));
end

function port = relativePort(modelName, fullBlockPath, portNumber)
prefix = [modelName '/'];
assert(startsWith(fullBlockPath, prefix), 'TransientI3:ForeignBlock', ...
    'Block is outside the temporary model.');
port = sprintf('%s/%d', extractAfter(fullBlockPath, prefix), portNumber);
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

function ownership = makeOwnership(projectRoot, runId, mode, ...
        modelName, temporaryRoot)
ownership = struct( ...
    'run_id', runId, ...
    'mode', mode, ...
    'model_name', modelName, ...
    'project_root', canonicalPath(projectRoot), ...
    'temporary_root', canonicalPath(temporaryRoot), ...
    'temporary_model', canonicalPath(fullfile(temporaryRoot, ...
    [modelName '.slx'])), ...
    'slxc_path', canonicalPath(fullfile(projectRoot, ...
    [modelName '.slxc'])), ...
    'varcache_path', canonicalPath(fullfile(projectRoot, ...
    'slprj', 'sim', 'varcache', modelName)));
validateOwnership(ownership);
end

function localCleanup(ownership)
errors = cell(0, 1);
if bdIsLoaded(ownership.model_name)
    try
        set_param(ownership.model_name, 'Dirty', 'off');
        close_system(ownership.model_name, 0);
    catch exception
        errors{end + 1, 1} = ['close_model: ' exception.message];
    end
end
try
    if contains(path, ownership.temporary_root)
        rmpath(ownership.temporary_root);
    end
catch exception
    errors{end + 1, 1} = ['remove_path: ' exception.message];
end
steps = { ...
    {'slxc', ownership.slxc_path}, ...
    {'varcache', ownership.varcache_path}, ...
    {'temporary_root', ownership.temporary_root}};
for index = 1:numel(steps)
    try
        deleteOwnedPath(ownership, steps{index}{1}, steps{index}{2});
    catch exception
        errors{end + 1, 1} = sprintf('%s: %s', ...
            steps{index}{1}, exception.message); %#ok<AGROW>
    end
end
if ~isempty(errors)
    error('TransientI3:CleanupAggregate', '%s', strjoin(errors, ' | '));
end
end

function deleteOwnedPath(ownership, kind, path)
validateOwnership(ownership);
resolvedPath = canonicalPath(path);
switch kind
    case 'slxc'
        expected = canonicalPath(ownership.slxc_path);
        isDirectory = false;
    case 'varcache'
        expected = canonicalPath(ownership.varcache_path);
        isDirectory = true;
    case 'temporary_root'
        expected = canonicalPath(ownership.temporary_root);
        isDirectory = true;
    otherwise
        error('TransientI3:UnsafeCleanup', ...
            'Unknown owned cleanup kind: %s', kind);
end
assert(strcmpi(resolvedPath, expected), ...
    'TransientI3:UnsafeCleanup', ...
    'Cleanup path does not exactly match the ownership manifest.');
if isDirectory
    if isfolder(resolvedPath)
        rmdir(resolvedPath, 's');
    end
elseif isfile(resolvedPath)
    delete(resolvedPath);
end
end

function validateOwnership(ownership)
mustBeValidRunId(ownership.run_id);
expectedModel = sprintf('transient_i3_%s_%s', ...
    ownership.run_id, ownership.mode);
assert(strcmp(ownership.model_name, expectedModel), ...
    'TransientI3:OwnershipMismatch', ...
    'Owned model name does not match run-id and mode.');
projectRoot = canonicalPath(ownership.project_root);
expectedSlxc = canonicalPath(fullfile(projectRoot, ...
    [expectedModel '.slxc']));
expectedVarcache = canonicalPath(fullfile(projectRoot, ...
    'slprj', 'sim', 'varcache', expectedModel));
expectedTemporaryRoot = canonicalPath(fullfile(tempdir, ...
    [expectedModel '_root']));
assert(strcmpi(canonicalPath(ownership.slxc_path), expectedSlxc) && ...
    strcmpi(canonicalPath(ownership.varcache_path), expectedVarcache) && ...
    strcmpi(canonicalPath(ownership.temporary_root), ...
    expectedTemporaryRoot), 'TransientI3:OwnershipMismatch', ...
    'Owned cleanup paths do not match exact run-derived paths.');
end

function mustBeValidRunId(runId)
assert(~isempty(regexp(runId, '^r[0-9a-f]{16}$', 'once')), ...
    'TransientI3:InvalidRunId', ...
    'Run-id must match r plus sixteen lowercase hexadecimal digits.');
end

function path = canonicalPath(path)
path = char(java.io.File(path).getCanonicalPath());
end
