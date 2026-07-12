function generatedModel = generate_modelsim_cosim()
%GENERATE_MODELSIM_COSIM Rebuild the HDL Verifier ModelSim artifacts.
% The generated block uses an externally driven reset, a forced 240 MHz
% rising-edge clock, 1 fs ModelSim resolution, and explicit fixed-point
% output types.  No MATLAB Function block is introduced into any model.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
rtlFolder = fullfile(projectRoot, 'rtl');
outputFolder = fullfile(projectRoot, 'verification', 'cosim_modelsim');
if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

oldFolder = pwd;
folderCleanup = onCleanup(@() cd(oldFolder));
cd(outputFolder);

setenv('MGLS_LICENSE_FILE', 'D:\modelsim\LICENSE.TXT');

hdlFiles = {
    fullfile(rtlFolder, 'dcot_state_5cycle.v')
    fullfile(rtlFolder, 'dcot_average_current_4phase.v')
    fullfile(rtlFolder, 'dcot_control_4phase.v')
    fullfile(rtlFolder, 'dcot_pulse_gen.v')
    fullfile(rtlFolder, 'dcot_ton_gen.v')
    fullfile(rtlFolder, 'dcot_pwm_latch.v')
    fullfile(rtlFolder, 'dcot_4phase_top.v')
    fullfile(rtlFolder, 'dcot_4phase_cosim_wrapper.v')
    };

cfg = cosimulationConfiguration( ...
    'ModelSim', 'Simulink', 'dcot_4phase_cosim_wrapper');
cfg.HDLFiles = hdlFiles;
cfg.HDLSimulatorPath = 'D:\modelsim\win64';
cfg.Connection = 'Shared Memory';
cfg.HDLSimulationOptions = '-t 1fs -voptargs=+acc ';
cfg.HDLTimeUnit = 'fs';
cfg.AutoTimeScale = false;
cfg.TimeScale = {1, 's'};

% Keep reset visible as a Simulink input so directed mid-run reset tests are
% possible.  The HDL clock remains forced by HDL Verifier.
cfg.ResetPortRegularExpression = 'a^';
specifyInput(cfg, 'rst');
specifyClock(cfg, 'clk', ...
    'Edge', 'Rising', 'Period', 4166666); % even integer fs required

tsLogic = 1 / 240e6;
unsignedOutputs = {
    'Q1', 'Q2', 'Q3', 'Q4', 'state_mon', ...
    'vtr_bus_mon', 'set_bus_mon', 'ton_reset_bus_mon', ...
    'ocp_bus_mon', 'pwm_reset_bus_mon'};
specifyOutput(cfg, unsignedOutputs, ...
    'SampleTime', tsLogic, ...
    'DataType', 'Fixedpoint', 'Signed', false, 'FractionLength', 0);
specifyOutput(cfg, {'iave_mon', 'accumulator_mon'}, ...
    'SampleTime', tsLogic, ...
    'DataType', 'Fixedpoint', 'Signed', true, 'FractionLength', 0);

runWorkflow(cfg);
generatedModel = fullfile(outputFolder, ...
    'hdlverifier_wizard_dcot_4phase_cosim_wrapper.slx');

% R2024b's wizard serializes 4.166666... ns as 4.1667 ns in PortTimes.
% That rounded text is not an integer multiple of the exact 240 MHz fixed
% step and Simulink correctly rejects it.  Restore the full-precision sample
% time after generation while leaving HDL time at 1 fs resolution.
generatedModelName = 'hdlverifier_wizard_dcot_4phase_cosim_wrapper';
load_system(generatedModel);
cosimBlock = [generatedModelName '/dcot_4phase_cosim_wrapper'];
portTimes = [-ones(1, 6), tsLogic * ones(1, 12)];
set_param(cosimBlock, 'PortTimes', mat2str(portTimes, 17));
save_system(generatedModelName, generatedModel);
close_system(generatedModelName, 0);

fprintf('MODELSIM_COSIM_MODEL=%s\n', generatedModel);
clear folderCleanup;
end
