function summary = audit_final_models()
%AUDIT_FINAL_MODELS Static acceptance audit for final native/RTL models.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
modelFolder = fullfile(projectRoot, 'model');
resultsFolder = fullfile(projectRoot, 'results', 'equivalence');
nativeName = 'four_phase_dcot_native_bittrue';
rtlName = 'four_phase_dcot_rtl_cosim';
nativeFile = fullfile(modelFolder, [nativeName '.slx']);
rtlFile = fullfile(modelFolder, [rtlName '.slx']);
assert(isfile(nativeFile) && isfile(rtlFile), ...
    'Final native/RTL closed-loop model is missing.');

closeIfLoaded(nativeName);
closeIfLoaded(rtlName);
load_system(nativeFile);
load_system(rtlFile);
modelCleanup = onCleanup(@() closeModels(nativeName, rtlName));

nativeController = [nativeName '/DCOT_Verilog_Equivalent_4Phase'];
rtlController = [rtlName '/DCOT_Verilog_Equivalent_4Phase'];
summary.native_model = nativeFile;
summary.rtl_model = rtlFile;
summary.native_forbidden_block_count = ...
    countForbiddenBlocks(nativeController, false);
summary.rtl_forbidden_block_count = ...
    countForbiddenBlocks(rtlController, true);

hdlBlocks = find_system(rtlController, 'SearchDepth', 1, ...
    'Name', 'RTL_HDL_Cosimulation');
summary.rtl_hdl_cosimulation_block_count = numel(hdlBlocks);
assert(summary.native_forbidden_block_count == 0, ...
    'Native controller contains a forbidden Function/S-Function block.');
assert(summary.rtl_forbidden_block_count == 0, ...
    'RTL adapter contains a non-whitelisted Function/S-Function block.');
assert(summary.rtl_hdl_cosimulation_block_count == 1, ...
    'RTL adapter must contain exactly one HDL Cosimulation block.');

summary.native_reset = auditReset(nativeController);
summary.rtl_reset = auditReset(rtlController);
assert(summary.native_reset.pass && summary.rtl_reset.pass, ...
    'The common 8-cycle startup reset is not configured correctly.');

cosimPath = hdlBlocks{1};
portTimes = parseNumericVector(get_param(cosimPath, 'PortTimes'));
expectedLogicSample = 1 / 240e6;
summary.rtl_port_times = portTimes;
summary.rtl_timing_scale_factor = ...
    str2double(get_param(cosimPath, 'TimingScaleFactor'));
summary.rtl_port_times_pass = numel(portTimes) == 18 && ...
    all(portTimes(1:6) == -1) && ...
    all(abs(portTimes(7:18) - expectedLogicSample) <= eps(expectedLogicSample));
summary.rtl_timing_scale_pass = ...
    summary.rtl_timing_scale_factor == 0.99999984;
assert(summary.rtl_port_times_pass && summary.rtl_timing_scale_pass, ...
    'HDL Cosimulation timing parameters are not the frozen 240 MHz values.');

variableNames = {
    'Vin', 'Vo_ref', 'L', 'DCR_L1', 'Cout', 'ESR_C', ...
    'Ron_HS', 'Ron_LS', 'Rd_body', 'Vfd_body', ...
    'Rs_snubber', 'Cs_snubber', 'Ts_ctrl', 'Ts_logic', ...
    'powergui_Ts', 'max_step_cont', 'IL_adc_counts_per_A', ...
    'RESET_TICKS'};
nativeWorkspace = get_param(nativeName, 'ModelWorkspace');
rtlWorkspace = get_param(rtlName, 'ModelWorkspace');
summary.model_workspace_mismatch_count = 0;
summary.resolved_parameters = struct();
for index = 1:numel(variableNames)
    name = variableNames{index};
    nativeValue = evalin(nativeWorkspace, name);
    rtlValue = evalin(rtlWorkspace, name);
    summary.resolved_parameters.(name) = numericForJson(nativeValue);
    summary.model_workspace_mismatch_count = ...
        summary.model_workspace_mismatch_count + ...
        double(~isequaln(nativeValue, rtlValue));
end
assert(summary.model_workspace_mismatch_count == 0, ...
    'Native and RTL model workspaces have different plant/timing values.');

summary.critical_block_parameter_mismatch_count = ...
    compareCriticalBlocks(nativeName, rtlName);
summary.model_configuration_mismatch_count = ...
    compareModelConfiguration(nativeName, rtlName);
assert(summary.critical_block_parameter_mismatch_count == 0, ...
    'Native and RTL critical plant block parameters differ.');
assert(summary.model_configuration_mismatch_count == 0, ...
    'Native and RTL solver/model configurations differ.');

summary.solver_type = get_param(nativeName, 'SolverType');
summary.solver = get_param(nativeName, 'Solver');
summary.relative_tolerance = get_param(nativeName, 'RelTol');
summary.maximum_step = get_param(nativeName, 'MaxStep');
summary.pass = true;

if ~isfolder(resultsFolder)
    mkdir(resultsFolder);
end
resultFile = fullfile(resultsFolder, 'model_audit_summary.json');
writeJson(resultFile, summary);
fprintf('FINAL_MODEL_AUDIT_FORBIDDEN_NATIVE=%d\n', ...
    summary.native_forbidden_block_count);
fprintf('FINAL_MODEL_AUDIT_FORBIDDEN_RTL=%d\n', ...
    summary.rtl_forbidden_block_count);
fprintf('FINAL_MODEL_AUDIT_PARAMETER_MISMATCH=%d\n', ...
    summary.critical_block_parameter_mismatch_count + ...
    summary.model_workspace_mismatch_count + ...
    summary.model_configuration_mismatch_count);
fprintf('FINAL_MODEL_AUDIT_PASS=%d\n', summary.pass);
clear modelCleanup;
end

function result = auditReset(controller)
stepPath = [controller '/Reset_Startup_8Cycles'];
conversionPath = [controller '/Reset_To_boolean'];
result.step_time = get_param(stepPath, 'Time');
result.before = get_param(stepPath, 'Before');
result.after = get_param(stepPath, 'After');
result.sample_time = get_param(stepPath, 'SampleTime');
result.output_type = get_param(conversionPath, 'OutDataTypeStr');
result.pass = strcmp(result.step_time, 'RESET_TICKS*Ts_logic') && ...
    strcmp(result.before, '1') && strcmp(result.after, '0') && ...
    strcmp(result.sample_time, 'Ts_logic') && ...
    strcmp(result.output_type, 'boolean');
end

function count = countForbiddenBlocks(scope, allowHdlBridge)
blocks = find_system(scope, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
count = 0;
for index = 1:numel(blocks)
    blockType = get_param(blocks{index}, 'BlockType');
    maskType = lower(get_param(blocks{index}, 'MaskType'));
    isHdlBridge = allowHdlBridge && ...
        (contains(blocks{index}, 'RTL_HDL_Cosimulation') || ...
        contains(maskType, 'hdl cosimulation'));
    forbidden = strcmp(blockType, 'MATLABFunction') || ...
        strcmp(blockType, 'Fcn') || ...
        strcmp(blockType, 'MATLABSystem') || ...
        (strcmp(blockType, 'S-Function') && ~isHdlBridge) || ...
        contains(maskType, 'matlab function') || ...
        contains(maskType, 'interpreted matlab');
    count = count + double(forbidden);
end
end

function count = compareCriticalBlocks(nativeName, rtlName)
mosfetNames = {'Mosfet', 'Mosfet1', 'Mosfet2', 'Mosfet3', ...
    'Mosfet4', 'Mosfet5', 'Mosfet6', 'Mosfet7'};
rlcNames = {'Series RLC Branch', 'Series RLC Branch1', ...
    'Series RLC Branch2', 'Series RLC Branch3', ...
    'Series RLC Branch4'};
count = 0;
for index = 1:numel(mosfetNames)
    count = count + compareBlockParameters(nativeName, rtlName, ...
        mosfetNames{index}, {'Ron', 'Rd', 'Vfd', 'Rs', 'Cs'});
end
for index = 1:numel(rlcNames)
    count = count + compareBlockParameters(nativeName, rtlName, ...
        rlcNames{index}, ...
        {'BranchType', 'Resistance', 'Inductance', 'Capacitance'});
end
count = count + compareBlockParameters(nativeName, rtlName, ...
    'powergui', {'SimulationMode', 'SampleTime', 'SolverType'});
end

function count = compareBlockParameters( ...
        nativeName, rtlName, blockName, parameterNames)
nativePath = [nativeName '/' blockName];
rtlPath = [rtlName '/' blockName];
count = 0;
for index = 1:numel(parameterNames)
    nativeValue = get_param(nativePath, parameterNames{index});
    rtlValue = get_param(rtlPath, parameterNames{index});
    count = count + double(~isequaln(nativeValue, rtlValue));
end
end

function count = compareModelConfiguration(nativeName, rtlName)
parameterNames = {'SolverType', 'Solver', 'RelTol', 'MaxStep', ...
    'StartTime', 'StopTime', 'FixedStep'};
count = 0;
for index = 1:numel(parameterNames)
    nativeValue = get_param(nativeName, parameterNames{index});
    rtlValue = get_param(rtlName, parameterNames{index});
    count = count + double(~isequaln(nativeValue, rtlValue));
end
end

function values = parseNumericVector(text)
normalized = replace(text, {'[', ']', ','}, {'', '', ' '});
values = sscanf(normalized, '%f').';
end

function value = numericForJson(value)
if isnumeric(value) && isscalar(value) && isinf(value)
    value = char(string(value));
end
end

function writeJson(path, value)
fileId = fopen(path, 'w');
assert(fileId ~= -1, 'Cannot open JSON output: %s', path);
fileCleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', jsonencode(value, PrettyPrint=true));
clear fileCleanup;
end

function closeModels(nativeName, rtlName)
closeIfLoaded(nativeName);
closeIfLoaded(rtlName);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
