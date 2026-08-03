function manifest = generate_vivado_fixed_reference_cosim_block_i6a()
%GENERATE_VIVADO_FIXED_REFERENCE_COSIM_BLOCK_I6A Build fixed reference XSI.
%
% The reference uses the independent fixed TON_COUNT_MAX=44 RTL while
% preserving the same ADC, 8-input/38-output boundary, 1 fs HDL precision,
% and TimingScaleFactor=1 used by the dynamic i6A design.

paths = i6a_paths();
config = ton_code_i6a_config();
topLevel = 'dcot_4p_adc_fixed_ref';
sourceFiles = {
    fullfile(paths.rtl_dir, 'LTC2299_read.v')
    fullfile(paths.rtl_dir, 'dcot_adc_cdc_bridge.v')
    fullfile(paths.rtl_dir, 'dcot_3adc_cosim_wrapper.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_state_5cycle.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_average_current_4phase.v')
    fullfile(paths.rtl_dir, 'dcot_control_4phase_pi.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_pulse_gen.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_ton_gen.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_pwm_latch.v')
    fullfile(paths.rtl_dir, 'dcot_4phase_top_pi_fixed_ref.v')
    fullfile(paths.rtl_dir, ...
        'dcot_4phase_adc_fixed_ref_cosim_wrapper.v')
    }';
assert(all(cellfun(@isfile, sourceFiles)), ...
    'i6a:FixedReferenceSourceMissing', ...
    'One or more fixed-reference Cosim HDL sources are missing.');

recipeFile = [mfilename('fullpath') '.m'];
contentKey = i6a_content_key([sourceFiles(:); {recipeFile}]);
workDir = fullfile(paths.generated_dir, ...
    'fixed_ref_wiz', ['w_' contentKey]);
if ~isfolder(workDir)
    mkdir(workDir);
end
outputModel = fullfile(paths.generated_dir, ...
    'vivado_fixed_reference_cosim_block.slx');
manifestPath = fullfile(paths.results_dir, ...
    'fixed_reference_cosim_wizard_manifest.json');
logPath = fullfile(paths.results_dir, ...
    'fixed_reference_wizard_generation.log');
archiveExistingWizardLog(logPath, paths.results_dir);

i6a_prepare_vivado_environment(config.vivado_bin);
hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
    'ToolPath', fullfile(config.vivado_bin, 'vivado.bat'));
wizard = cosimulationConfiguration( ...
    'Vivado Simulator', 'Simulink', topLevel);
wizard.HDLFiles = alternatingFileTypeList(sourceFiles, 'Verilog');
wizard.HDLSimulatorPath = config.vivado_bin;
wizard.HDLTimePrecision = '1fs';
wizard.HDLTimeUnit = 'fs';
wizard.HDLDebug = 'off';
wizard.AutoTimeScale = false;
wizard.TimeScale = {1, 's'};
wizard.PreCosimulationRunTime = 0;
wizard.Connection = 'Socket';
wizard.ClockPortRegularExpression = '(^|/)(ctrl_clk|adc_clk_p)$';
wizard.ResetPortRegularExpression = 'a^';
wizard.UnusedPortRegularExpression = '';
wizard.specifyClock('ctrl_clk', 'Edge', 'Rising', ...
    'Period', 4166666);
wizard.specifyClock('adc_clk_p', 'Edge', 'Rising', ...
    'Period', 10000000);
wizard.specifyInput({'rst', 'V_FB_raw', 'iL1_raw', 'iL2_raw', ...
    'iL3_raw', 'iL4_raw', 'ton_override_enable', 'ton_nq_cmd'});

unsignedOutputs = {
    'Q1', 'Q2', 'Q3', 'Q4', 'state_mon', ...
    'vtr_bus_mon', 'set_bus_mon', 'ton_reset_bus_mon', ...
    'ocp_bus_mon', 'pwm_reset_bus_mon', ...
    'ton_cmd_clipped_mon', ...
    'ton_latched1_mon', 'ton_latched2_mon', ...
    'ton_latched3_mon', 'ton_latched4_mon', ...
    'ton_counter1_mon', 'ton_counter2_mon', ...
    'ton_counter3_mon', 'ton_counter4_mon', ...
    'off_counter1_mon', 'off_counter2_mon', ...
    'off_counter3_mon', 'off_counter4_mon', ...
    'adc_clk2299_bus_mon', 'adc_sample_valid_bus_mon', ...
    'adc_update_mon', 'adc_ready_mon'
    };
signedOutputs = {
    'iave_mon', 'accumulator_mon', 'pi_integral_mon', ...
    'pi_error_mon', 'pi_iramp_mon', 'adc_vfb_mon', ...
    'adc_il1_mon', 'adc_il2_mon', 'adc_il3_mon', ...
    'adc_il4_mon', 'adc_aux_mon'
    };
wizard.specifyOutput(unsignedOutputs, ...
    'SampleTime', config.logic_sample_s, ...
    'DataType', 'Fixedpoint', 'Signed', false, ...
    'FractionLength', 0);
wizard.specifyOutput(signedOutputs, ...
    'SampleTime', config.logic_sample_s, ...
    'DataType', 'Fixedpoint', 'Signed', true, ...
    'FractionLength', 0);

manifest = initialManifest(config, topLevel, sourceFiles, ...
    contentKey, workDir, outputModel);
oldDir = pwd;
directoryCleanup = onCleanup(@() cd(oldDir)); %#ok<NASGU>
cd(workDir);
diary off;
diary(logPath);
diaryCleanup = onCleanup(@() diary('off')); %#ok<NASGU>

try
    fprintf('I6A_FIXED_REFERENCE_WIZARD_CONTENT_KEY=%s\n', ...
        contentKey);
    fprintf('I6A_FIXED_REFERENCE_WIZARD_TOP=%s\n', topLevel);
    wizard.portInterface();
    runWorkflow(wizard);
    diary off;
    assertVivadoLogClean(logPath);

    generatedSource = locateGeneratedModel(workDir, topLevel);
    [~, generatedName] = fileparts(generatedSource);
    open_system(generatedSource);
    modelCleanup = onCleanup( ...
        @() closeIfLoaded(generatedName)); %#ok<NASGU>
    save_system(generatedName, outputModel);
    connectionAudit = connectWizardModel(outputModel, config);

    manifest.generated_source_model = generatedSource;
    manifest.wizard_generated_model_sha256 = ...
        connectionAudit.wizard_generated_model_sha256;
    manifest.generated_model_sha256 = ...
        connectionAudit.connected_model_sha256;
    manifest.connected_model_path = outputModel;
    manifest.connected_model_sha256 = ...
        connectionAudit.connected_model_sha256;
    manifest.connection_audit = connectionAudit;
    manifest.wizard_mat_path = fullfile(workDir, ...
        ['cosimWizard_' topLevel '.mat']);
    manifest.wizard_mat_sha256 = ...
        i6a_sha256_file(manifest.wizard_mat_path);
    manifest.port_manifest = buildPortManifest(wizard, config);
    manifest.clock_audit = buildClockAudit(wizard, config);
    manifest.interface_confirmation_pass = ...
        manifest.port_manifest.pass;
    manifest.clock_timebase_pass = manifest.clock_audit.pass;
    manifest.execution_status = 'PASS';
    manifest.first_execution_failure = 'NONE';
    manifest.pass = manifest.interface_confirmation_pass && ...
        manifest.clock_timebase_pass;

    copyGeneratedEvidence(workDir, paths, topLevel);
    i6a_write_json(fullfile(paths.results_dir, ...
        'fixed_reference_port_manifest.json'), ...
        manifest.port_manifest);
    i6a_write_json(fullfile(paths.results_dir, ...
        'fixed_reference_clock_timebase_audit.json'), ...
        manifest.clock_audit);
catch exception
    diary off;
    manifest.execution_status = 'IMPLEMENTATION_FAIL';
    manifest.first_execution_failure = ...
        'FIXED_REFERENCE_COSIM_WIZARD_WORKFLOW_FAIL';
    manifest.error_identifier = exception.identifier;
    manifest.error_report = getReport(exception, 'extended', ...
        'hyperlinks', 'off');
    manifest.pass = false;
    i6a_write_json(manifestPath, manifest);
    rethrow(exception)
end

i6a_write_json(manifestPath, manifest);
fprintf('I6A_FIXED_REFERENCE_WIZARD_INTERFACE_PASS=%d\n', ...
    manifest.interface_confirmation_pass);
fprintf('I6A_FIXED_REFERENCE_WIZARD_CLOCK_PASS=%d\n', ...
    manifest.clock_timebase_pass);
fprintf('I6A_FIXED_REFERENCE_WIZARD_STATE=%s\n', ...
    manifest.execution_status);
assert(manifest.pass, 'i6a:FixedReferenceWizardBuildFail', ...
    'Fixed-reference Wizard build failed: %s', ...
    manifest.first_execution_failure);
end

function manifest = initialManifest(config, topLevel, sourceFiles, ...
        contentKey, workDir, outputModel)
manifest = struct();
manifest.schema_version = 'i6a.fixed_reference_cosim_wizard.v1';
manifest.generator = 'cosimulationConfiguration/runWorkflow';
manifest.reason = ...
    'Independent fixed-Ton Vivado reference with unit timing scale';
manifest.execution_status = 'IMPLEMENTATION_FAIL';
manifest.first_execution_failure = ...
    'FIXED_REFERENCE_COSIM_WIZARD_NOT_RUN';
manifest.top_level = topLevel;
manifest.content_key = contentKey;
manifest.work_dir = workDir;
manifest.output_model = outputModel;
manifest.vivado_bin = config.vivado_bin;
manifest.source_files = sourceFiles;
manifest.source_sha256 = cellfun(@i6a_sha256_file, sourceFiles, ...
    UniformOutput=false);
manifest.generator_recipe_path = [mfilename('fullpath') '.m'];
manifest.generator_recipe_sha256 = ...
    i6a_sha256_file(manifest.generator_recipe_path);
manifest.hdl_time_precision = '1fs';
manifest.auto_time_scale = false;
manifest.time_scale = {1, 's'};
manifest.timing_scale_factor = '1';
manifest.forbidden_timing_scale_factor = '0.99999984';
manifest.logic_sample_s = config.logic_sample_s;
manifest.power_sample_s = config.power_sample_s;
manifest.pass = false;
end

function list = alternatingFileTypeList(files, fileType)
list = cell(1, 2 * numel(files));
list(1:2:end) = files;
list(2:2:end) = {fileType};
end

function path = locateGeneratedModel(workDir, topLevel)
candidates = {
    fullfile(workDir, [topLevel '.slx'])
    fullfile(workDir, ['hdlcosim_' topLevel '.slx'])
    fullfile(workDir, ['hdlverifier_wizard_' topLevel '.slx'])
    };
for index = 1:numel(candidates)
    if isfile(candidates{index})
        path = candidates{index};
        return
    end
end
files = dir(fullfile(workDir, '*.slx'));
assert(isscalar(files), ...
    'i6a:FixedReferenceWizardModelAmbiguous', ...
    'Expected one Wizard SLX, found %d.', numel(files));
path = fullfile(files(1).folder, files(1).name);
end

function manifest = buildPortManifest(wizard, config)
expectedInputs = ["rst", "V_FB_raw", "iL1_raw", "iL2_raw", ...
    "iL3_raw", "iL4_raw", "ton_override_enable", "ton_nq_cmd"];
expectedOutputs = ["Q1", "Q2", "Q3", "Q4", "iave_mon", ...
    "state_mon", "accumulator_mon", "vtr_bus_mon", ...
    "set_bus_mon", "ton_reset_bus_mon", "ocp_bus_mon", ...
    "pwm_reset_bus_mon", "ton_cmd_clipped_mon", ...
    "ton_latched1_mon", "ton_latched2_mon", ...
    "ton_latched3_mon", "ton_latched4_mon", ...
    "ton_counter1_mon", "ton_counter2_mon", ...
    "ton_counter3_mon", "ton_counter4_mon", ...
    "off_counter1_mon", "off_counter2_mon", ...
    "off_counter3_mon", "off_counter4_mon", ...
    "pi_integral_mon", "pi_error_mon", "pi_iramp_mon", ...
    "adc_clk2299_bus_mon", "adc_sample_valid_bus_mon", ...
    "adc_update_mon", "adc_ready_mon", "adc_vfb_mon", ...
    "adc_il1_mon", "adc_il2_mon", "adc_il3_mon", ...
    "adc_il4_mon", "adc_aux_mon"];
inputNames = string(wizard.InputDataPorts.Name);
outputNames = string(wizard.OutputDataPorts.Name);
outputNames(outputNames == "default_output_definition") = [];
clockNames = string(wizard.ClockPorts.Name);
clockNames(clockNames == "default_clock_definition") = [];
resetNames = string(wizard.ResetPorts.Name);
resetNames(resetNames == "default_reset_definition") = [];

manifest = struct();
manifest.schema_version = 'i6a.fixed_reference_port_manifest.v1';
manifest.expected_inputs = cellstr(expectedInputs);
manifest.expected_outputs = cellstr(expectedOutputs);
manifest.actual_inputs = cellstr(inputNames);
manifest.actual_output_set = cellstr(outputNames);
manifest.clock_ports = cellstr(clockNames);
manifest.reset_ports = cellstr(resetNames);
manifest.logic_sample_s = config.logic_sample_s;
manifest.input_order_pass = isequal(inputNames(:), expectedInputs(:));
manifest.output_set_pass = numel(outputNames) == ...
    numel(expectedOutputs) && isequal(sort(outputNames(:)), ...
    sort(expectedOutputs(:)));
manifest.clock_pass = isequal(sort(clockNames(:)), ...
    sort(["ctrl_clk"; "adc_clk_p"]));
manifest.rst_is_regular_input = any(inputNames == "rst") && ...
    isempty(resetNames);
manifest.pass = manifest.input_order_pass && ...
    manifest.output_set_pass && manifest.clock_pass && ...
    manifest.rst_is_regular_input;
end

function audit = buildClockAudit(wizard, config)
clockRows = wizard.ClockPorts;
clockRows(strcmp(clockRows.Name, ...
    'default_clock_definition'), :) = [];
names = string(clockRows.Name);
ctrlIndex = find(names == "ctrl_clk", 1);
adcIndex = find(names == "adc_clk_p", 1);
audit = struct();
audit.schema_version = 'i6a.fixed_reference_clock_timebase.v1';
audit.logic_clock_hz = config.logic_clock_hz;
audit.logic_period_s = config.logic_sample_s;
audit.ctrl_period_fs_requested = 1e15 / config.logic_clock_hz;
audit.ctrl_period_fs_programmed = clockRows.Period(ctrlIndex);
audit.ctrl_period_error_fs = audit.ctrl_period_fs_programmed - ...
    audit.ctrl_period_fs_requested;
audit.adc_clock_hz = 100e6;
audit.adc_period_fs_requested = 1e7;
audit.adc_period_fs_programmed = clockRows.Period(adcIndex);
audit.adc_period_error_fs = audit.adc_period_fs_programmed - ...
    audit.adc_period_fs_requested;
audit.auto_time_scale = wizard.AutoTimeScale;
audit.time_scale = wizard.TimeScale;
audit.timing_scale_factor = '1';
audit.power_sample_s = config.power_sample_s;
audit.maximum_solver_step_s = config.maximum_solver_step_s;
audit.forbidden_timing_scale_factor_absent = true;
audit.pass = abs(audit.ctrl_period_error_fs) <= 1 && ...
    audit.adc_period_error_fs == 0 && ...
    ~wizard.AutoTimeScale && isequal(wizard.TimeScale, {1, 's'});
end

function copyGeneratedEvidence(workDir, paths, topLevel)
destination = fullfile(paths.vivado_dir, ...
    'scripts_generated_by_wizard_fixed_reference');
if ~isfolder(destination)
    mkdir(destination);
end
names = {
    'hdlverifier_compile.tcl'
    'hdlverifier_compile.m'
    'hdlverifier_gendll.tcl'
    ['hdlverifier_gendll_' topLevel '.m']
    ['cosimWizard_' topLevel '.mat']
    'hdlverifier_tcl_query_info.txt'
    'hdlverifier_rstclk_waveform.jpg'
    };
for index = 1:numel(names)
    source = fullfile(workDir, names{index});
    if isfile(source)
        copyfile(source, fullfile(destination, names{index}), 'f');
    end
end
end

function audit = connectWizardModel(modelPath, config)
% Connect every regular port through explicit native Simulink blocks.
%
% Vivado Simulator stores clock periods as integer femtoseconds.  The
% closest legal period to 1/240 MHz is 4,166,666 fs.  Root inputs retain
% the exact 1/240e6 sample time; eight native Rate Transition blocks make
% the integer-fs boundary explicit without a non-unit TimingScaleFactor.

wizardGeneratedSha = i6a_sha256_file(modelPath);
[~, modelName] = fileparts(modelPath);
open_system(modelPath);
modelCleanup = onCleanup(@() closeIfLoaded(modelName)); %#ok<NASGU>

hdlBlocks = find_system(modelName, 'SearchDepth', 1, ...
    'MaskType', 'Simulink and Vivado Simulator Cosimulation');
assert(isscalar(hdlBlocks), 'i6a:FixedReferenceHdlBlockCount', ...
    'Expected one Vivado Cosim block, found %d.', ...
    numel(hdlBlocks));
hdlBlock = hdlBlocks{1};

inputNames = ["rst", "V_FB_raw", "iL1_raw", "iL2_raw", ...
    "iL3_raw", "iL4_raw", "ton_override_enable", "ton_nq_cmd"];
inputTypes = ["boolean", "fixdt(1,14,0)", "fixdt(1,14,0)", ...
    "fixdt(1,14,0)", "fixdt(1,14,0)", "fixdt(1,14,0)", ...
    "boolean", "uint8"];
outputNames = ["Q1", "Q2", "Q3", "Q4", "iave_mon", ...
    "state_mon", "accumulator_mon", "vtr_bus_mon", ...
    "set_bus_mon", "ton_reset_bus_mon", "ocp_bus_mon", ...
    "pwm_reset_bus_mon", "ton_cmd_clipped_mon", ...
    "ton_latched1_mon", "ton_latched2_mon", ...
    "ton_latched3_mon", "ton_latched4_mon", ...
    "ton_counter1_mon", "ton_counter2_mon", ...
    "ton_counter3_mon", "ton_counter4_mon", ...
    "off_counter1_mon", "off_counter2_mon", ...
    "off_counter3_mon", "off_counter4_mon", ...
    "pi_integral_mon", "pi_error_mon", "pi_iramp_mon", ...
    "adc_clk2299_bus_mon", "adc_sample_valid_bus_mon", ...
    "adc_update_mon", "adc_ready_mon", "adc_vfb_mon", ...
    "adc_il1_mon", "adc_il2_mon", "adc_il3_mon", ...
    "adc_il4_mon", "adc_aux_mon"];

deleteRootBlocks(modelName, {'Inport', 'Outport', 'RateTransition'});

portTime = 4166666e-15;
portTimeText = sprintf('%.15g', portTime);
allPortTimes = repmat(portTime, 1, ...
    numel(inputNames) + numel(outputNames));
portTimesText = ['[' strjoin(compose('%.15g', allPortTimes), ...
    ',') ']'];
set_param(hdlBlock, 'TimingScaleFactor', '1', ...
    'PortTimes', portTimesText);

hdlPosition = [410 60 650 1410];
set_param(hdlBlock, 'Position', hdlPosition);
hdlPorts = get_param(hdlBlock, 'PortHandles');
assert(numel(hdlPorts.Inport) == numel(inputNames) && ...
    numel(hdlPorts.Outport) == numel(outputNames), ...
    'i6a:FixedReferenceHdlPortCount', ...
    'Wizard HDL block does not expose the expected 8/38 interface.');

for index = 1:numel(inputNames)
    y = 75 + 55 * (index - 1);
    inputBlock = add_block('built-in/Inport', ...
        [modelName '/' char(inputNames(index))], ...
        'Port', num2str(index), ...
        'SampleTime', '1/240e6', ...
        'OutDataTypeStr', char(inputTypes(index)), ...
        'Interpolate', 'off', ...
        'Position', [35 y 65 y + 20]);
    adapterBlock = add_block('built-in/RateTransition', ...
        [modelName '/' char(inputNames(index)) ...
        '_HDL_Rate_Adapter'], ...
        'OutPortSampleTime', portTimeText, ...
        'Integrity', 'off', ...
        'Deterministic', 'off', ...
        'Position', [190 y - 5 275 y + 25]);
    add_line(modelName, get_param(inputBlock, 'PortHandles').Outport, ...
        get_param(adapterBlock, 'PortHandles').Inport, ...
        'autorouting', 'on');
    add_line(modelName, ...
        get_param(adapterBlock, 'PortHandles').Outport, ...
        hdlPorts.Inport(index), 'autorouting', 'on');
end

for index = 1:numel(outputNames)
    y = 75 + 35 * (index - 1);
    outputBlock = add_block('built-in/Outport', ...
        [modelName '/' char(outputNames(index))], ...
        'Port', num2str(index), ...
        'Position', [820 y 850 y + 20]);
    add_line(modelName, hdlPorts.Outport(index), ...
        get_param(outputBlock, 'PortHandles').Inport, ...
        'autorouting', 'on');
end

save_system(modelName);
close_system(modelName, 0);
open_system(modelPath);

hdlBlocks = find_system(modelName, 'SearchDepth', 1, ...
    'MaskType', 'Simulink and Vivado Simulator Cosimulation');
hdlBlock = hdlBlocks{1};
hdlPorts = get_param(hdlBlock, 'PortHandles');
rateTransitions = find_system(modelName, 'SearchDepth', 1, ...
    'BlockType', 'RateTransition');
rootInputs = find_system(modelName, 'SearchDepth', 1, ...
    'BlockType', 'Inport');
rootOutputs = find_system(modelName, 'SearchDepth', 1, ...
    'BlockType', 'Outport');

audit = struct();
audit.schema_version = ...
    'i6a.fixed_reference_connection_replay.v1';
audit.wizard_generated_model_sha256 = wizardGeneratedSha;
audit.connected_model_sha256 = i6a_sha256_file(modelPath);
audit.input_count = numel(rootInputs);
audit.output_count = numel(rootOutputs);
audit.rate_transition_count = numel(rateTransitions);
audit.hdl_input_count = numel(hdlPorts.Inport);
audit.hdl_output_count = numel(hdlPorts.Outport);
audit.root_input_sample_s = config.logic_sample_s;
audit.quantized_hdl_sample_s = portTime;
audit.port_time_error_fs = ...
    (portTime - config.logic_sample_s) * 1e15;
audit.timing_scale_factor = get_param(hdlBlock, ...
    'TimingScaleFactor');
audit.pass = audit.input_count == 8 && ...
    audit.output_count == 38 && ...
    audit.rate_transition_count == 8 && ...
    audit.hdl_input_count == 8 && audit.hdl_output_count == 38 && ...
    abs(audit.port_time_error_fs) <= 1 && ...
    strcmp(strtrim(audit.timing_scale_factor), '1');
assert(audit.pass, 'i6a:FixedReferenceConnectionReplayFail', ...
    'Connected Wizard model replay audit failed.');
end

function deleteRootBlocks(modelName, blockTypes)
for typeIndex = 1:numel(blockTypes)
    blocks = find_system(modelName, 'SearchDepth', 1, ...
        'BlockType', blockTypes{typeIndex});
    for blockIndex = 1:numel(blocks)
        delete_block(blocks{blockIndex});
    end
end
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end

function assertVivadoLogClean(logPath)
assert(isfile(logPath), 'i6a:FixedReferenceWizardLogMissing', ...
    'Fixed-reference Wizard generation log is missing: %s', logPath);
logText = fileread(logPath);
errorLines = regexp(logText, '(?m)^\s*ERROR:.*$', 'match');
assert(isempty(errorLines), ...
    'i6a:FixedReferenceWizardVivadoLogError', ...
    'Vivado reported errors during Wizard generation: %s', ...
    strjoin(errorLines(1:min(3, numel(errorLines))), ' | '));
end

function archiveExistingWizardLog(logPath, resultsDir)
if ~isfile(logPath)
    return
end
logSha = i6a_sha256_file(logPath);
archiveDir = fullfile(resultsDir, 'logs');
if ~isfolder(archiveDir)
    mkdir(archiveDir);
end
archivePath = fullfile(archiveDir, ...
    ['fixed_reference_wizard_generation_' ...
    logSha(1:16) '.log']);
if ~isfile(archivePath)
    copyfile(logPath, archivePath);
end
delete(logPath);
end
