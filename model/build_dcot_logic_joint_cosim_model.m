function modelFile = build_dcot_logic_joint_cosim_model()
%BUILD_DCOT_LOGIC_JOINT_COSIM_MODEL Build native-vs-RTL joint harness.
% The pure native controller is copied from four_phase_dcot_logic_native.
% A generated HDL Verifier/ModelSim Cosimulation block receives the exact
% same six discrete inputs.  Its twelve outputs are terminated in the model
% and marked for streaming by run_joint_cosim_equivalence at run time.

thisFolder = fileparts(mfilename('fullpath'));
projectRoot = fileparts(thisFolder);
sourceFile = fullfile(thisFolder, 'four_phase_dcot_logic_native.slx');
modelName = 'four_phase_dcot_logic_equiv';
modelFile = fullfile(thisFolder, [modelName '.slx']);
generatedFile = fullfile(projectRoot, 'verification', 'cosim_modelsim', ...
    'hdlverifier_wizard_dcot_4phase_cosim_wrapper.slx');
generatedName = 'hdlverifier_wizard_dcot_4phase_cosim_wrapper';

assert(isfile(sourceFile), 'Missing native model: %s', sourceFile);
assert(isfile(generatedFile), 'Missing generated cosim model: %s', ...
    generatedFile);

closeIfLoaded(modelName);
closeIfLoaded('four_phase_dcot_logic_native');
closeIfLoaded(generatedName);

load_system(sourceFile);
save_system('four_phase_dcot_logic_native', modelFile);
close_system('four_phase_dcot_logic_native', 0);
load_system(modelFile);
load_system(generatedFile);

cosimPath = [modelName '/RTL_HDL_Cosimulation'];
add_block([generatedName '/dcot_4phase_cosim_wrapper'], cosimPath, ...
    'Position', [250 760 510 1200]);

inputNames = {'rst', 'V_FB', 'iL1', 'iL2', 'iL3', 'iL4'};
for index = 1:numel(inputNames)
    add_line(modelName, ...
        [inputNames{index} '/1'], ...
        ['RTL_HDL_Cosimulation/' num2str(index)], ...
        'autorouting', 'on');
end

rtlNames = {'rtl_Q1', 'rtl_Q2', 'rtl_Q3', 'rtl_Q4', ...
    'rtl_iave_mon', 'rtl_state_mon', 'rtl_accumulator_mon', ...
    'rtl_vtr_bus_mon', 'rtl_set_bus_mon', 'rtl_ton_reset_bus_mon', ...
    'rtl_ocp_bus_mon', 'rtl_pwm_reset_bus_mon'};
for index = 1:numel(rtlNames)
    y = 750 + 38 * (index - 1);
    terminator = [modelName '/RTL_Term_' num2str(index)];
    add_block('simulink/Sinks/Terminator', terminator, ...
        'Position', [650 y 670 y + 20]);
    lineHandle = add_line(modelName, ...
        ['RTL_HDL_Cosimulation/' num2str(index)], ...
        ['RTL_Term_' num2str(index) '/1'], ...
        'autorouting', 'on');
    set_param(lineHandle, 'Name', rtlNames{index});
end

% One physical Simulink second maps to 0.99999984 HDL seconds.  Therefore
% the exact 1/240 MHz Simulink tick maps to 4,166,666 integer femtoseconds,
% exactly the period used by the forced ModelSim clock.
set_param(cosimPath, 'TimingScaleFactor', '0.99999984');

add_block('built-in/Note', [modelName '/Joint_Cosim_Intent'], ...
    'Position', [520 760 630 880], ...
    'Text', sprintf(['Same integer ADC vectors\n' ...
    'Native blocks + ModelSim RTL\n' ...
    'Run verification/run_joint_cosim_equivalence.m']));

save_system(modelName, modelFile);
close_system(generatedName, 0);
close_system(modelName, 0);

fprintf('JOINT_COSIM_MODEL=%s\n', modelFile);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
