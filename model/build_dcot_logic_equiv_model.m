function modelFile = build_dcot_logic_equiv_model()
%BUILD_DCOT_LOGIC_EQUIV_MODEL Build a bit-true native Simulink DCOT core.
%
% The generated model is a counts-domain, four-phase implementation of
% rtl/dcot_4phase_cosim_wrapper.v.  It deliberately uses only native
% Simulink blocks.  In particular, there are no MATLAB Function, Fcn,
% Interpreted MATLAB Function, or S-Function blocks.
%
% Interface (one controller clock per model sample):
%   inputs : rst, V_FB, iL1, iL2, iL3, iL4
%   outputs: Q1..Q4, state_mon, iave_mon, accumulator_mon,
%            vtr_bus_mon, set_bus_mon, ton_reset_bus_mon,
%            ocp_bus_mon, pwm_reset_bus_mon
%
% Fixed RTL parameters frozen into the model workspace:
%   fclk=240 MHz, V_REF=4081, thresholds=2.0/1.5/1.0/0.5 M,
%   IAVE_SHIFT=0, IAVE_DIV_SHIFT=2, PULSE_TICKS=2,
%   TON_COUNT_MAX=44, MIN_OFF_TICKS=20, IL_PK_LIMIT=7175 counts.
%
% Running this function replaces only model/four_phase_dcot_logic_native.slx.
% It never loads or changes model/four_phase_dcot.slx.

thisDir = fileparts(mfilename('fullpath'));
modelName = 'four_phase_dcot_logic_native';
modelFile = fullfile(thisDir, [modelName '.slx']);

if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
if isfile(modelFile)
    delete(modelFile);
end

load_system('simulink');
new_system(modelName);

configureModel(modelName);
buildTopLevel(modelName);

% Compilation is an intentional build gate: it catches fixed-point type,
% dimension, and sample-time errors before the artifact is saved.
set_param(modelName, 'SimulationCommand', 'update');
assertNoForbiddenBlocks(modelName);
save_system(modelName, modelFile);

fprintf('Built native bit-true DCOT model:\n  %s\n', modelFile);
fprintf(['Interface: rst,V_FB,iL1..iL4 -> Q1..Q4,state,iave,acc,' ...
    'vtr,set,ton_reset,ocp,pwm_reset\n']);
end

function configureModel(modelName)
modelWorkspace = get_param(modelName, 'ModelWorkspace');
assignin(modelWorkspace, 'Ts_logic', 1 / 240e6);
assignin(modelWorkspace, 'V_REF_COUNTS', 4081);
assignin(modelWorkspace, 'ERR_HIGH', 500);
assignin(modelWorkspace, 'ERR_LOW', -500);
assignin(modelWorkspace, 'VTH1', 2000000);
assignin(modelWorkspace, 'VTH2', 1500000);
assignin(modelWorkspace, 'VTH3', 1000000);
assignin(modelWorkspace, 'VTH4', 500000);
assignin(modelWorkspace, 'PULSE_TICKS', 2);
assignin(modelWorkspace, 'TON_COUNT_MAX', 44);
assignin(modelWorkspace, 'MIN_OFF_TICKS', 20);
assignin(modelWorkspace, 'IL_PK_LIMIT', 7175);

set_param(modelName, ...
    'SolverType', 'Fixed-step', ...
    'Solver', 'FixedStepDiscrete', ...
    'FixedStep', 'Ts_logic', ...
    'StartTime', '0', ...
    'StopTime', '2e-6', ...
    'SaveTime', 'on', ...
    'SaveOutput', 'on', ...
    'SignalLogging', 'on', ...
    'ReturnWorkspaceOutputs', 'on', ...
    'ProdHWDeviceType', 'ASIC/FPGA->ASIC/FPGA', ...
    'IntegerOverflowMsg', 'none', ...
    'SignalInfNanChecking', 'none');
end

function buildTopLevel(modelName)
inputNames = {'rst', 'V_FB', 'iL1', 'iL2', 'iL3', 'iL4'};
inputTypes = {'boolean', sfix(14), sfix(14), sfix(14), sfix(14), sfix(14)};
outputNames = {'Q1', 'Q2', 'Q3', 'Q4', 'state_mon', 'iave_mon', ...
    'accumulator_mon', 'vtr_bus_mon', 'set_bus_mon', ...
    'ton_reset_bus_mon', 'ocp_bus_mon', 'pwm_reset_bus_mon'};
outputTypes = {'boolean', 'boolean', 'boolean', 'boolean', ufix(3), ...
    sfix(14), sfix(23), ufix(4), ufix(4), ufix(4), ufix(4), ufix(4)};

core = [modelName '/DCOT_Logic_Native'];
add_block('simulink/Ports & Subsystems/Subsystem', core, ...
    'Position', [250 70 510 710]);
Simulink.SubSystem.deleteContents(core);
buildControllerCore(core, inputNames, inputTypes, outputNames, outputTypes);

for index = 1:numel(inputNames)
    y = 90 + 70 * (index - 1);
    add_block('simulink/Sources/In1', [modelName '/' inputNames{index}], ...
        'Port', num2str(index), ...
        'OutDataTypeStr', inputTypes{index}, ...
        'PortDimensions', '1', ...
        'SampleTime', 'Ts_logic', ...
        'Position', [35 y 65 y + 20]);
    wire(modelName, [inputNames{index} '/1'], ...
        ['DCOT_Logic_Native/' num2str(index)], inputNames{index});
end

for index = 1:numel(outputNames)
    y = 80 + 52 * (index - 1);
    add_block('simulink/Sinks/Out1', [modelName '/' outputNames{index}], ...
        'Port', num2str(index), ...
        'OutDataTypeStr', outputTypes{index}, ...
        'PortDimensions', '1', ...
        'SampleTime', 'Ts_logic', ...
        'Position', [705 y 735 y + 20]);
    coreSource = ['DCOT_Logic_Native/' num2str(index)];
    if index <= 10
        % The Verilog registers use asynchronous active-high reset.  Native
        % Unit Delay states update on the controller tick, so this output
        % mask exposes the reset initial value immediately at the same
        % Simulink time hit without introducing a Function block.
        zeroName = ['Async_Reset_Zero_' outputNames{index}];
        maskName = ['Async_Reset_Mask_' outputNames{index}];
        addConstant(modelName, zeroName, '0', outputTypes{index}, ...
            [525 y - 8 555 y + 12]);
        addSwitch(modelName, maskName, outputTypes{index}, ...
            [585 y - 10 625 y + 30]);
        wire(modelName, [zeroName '/1'], [maskName '/1']);
        wire(modelName, 'rst/1', [maskName '/2']);
        wire(modelName, coreSource, [maskName '/3']);
        wire(modelName, [maskName '/1'], ...
            [outputNames{index} '/1'], outputNames{index});
    elseif index == 11
        % OCP is a combinational comparison and remains observable during
        % reset, exactly as in dcot_4phase_top.v.
        wire(modelName, coreSource, ...
            [outputNames{index} '/1'], outputNames{index});
    else
        % pwm_reset = registered TON reset OR combinational OCP.  The TON
        % register asynchronously clears, leaving OCP as the reset-time
        % value at the wrapper output.
        maskName = 'Async_Reset_Mask_pwm_reset_bus_mon';
        addSwitch(modelName, maskName, outputTypes{index}, ...
            [585 y - 10 625 y + 30]);
        wire(modelName, 'DCOT_Logic_Native/11', [maskName '/1']);
        wire(modelName, 'rst/1', [maskName '/2']);
        wire(modelName, coreSource, [maskName '/3']);
        wire(modelName, [maskName '/1'], ...
            [outputNames{index} '/1'], outputNames{index});
    end
end

add_block('built-in/Note', [modelName '/Model_Intent'], ...
    'Position', [25 535 220 690], ...
    'Text', sprintf(['Counts-domain 240 MHz controller\n' ...
    'Pure native Simulink blocks\n' ...
    'RTL nonblocking timing retained\n' ...
    'OCP threshold: 7175 counts']));
end

function buildControllerCore(core, inputNames, inputTypes, outputNames, outputTypes)
% Ports -----------------------------------------------------------------
for index = 1:numel(inputNames)
    y = 45 + 95 * (index - 1);
    add_block('simulink/Sources/In1', [core '/' inputNames{index}], ...
        'Port', num2str(index), ...
        'OutDataTypeStr', inputTypes{index}, ...
        'PortDimensions', '1', ...
        'SampleTime', 'Ts_logic', ...
        'Position', [25 y 55 y + 20]);
end
for index = 1:numel(outputNames)
    y = 35 + 63 * (index - 1);
    add_block('simulink/Sinks/Out1', [core '/' outputNames{index}], ...
        'Port', num2str(index), ...
        'OutDataTypeStr', outputTypes{index}, ...
        'PortDimensions', '1', ...
        'SampleTime', 'Ts_logic', ...
        'Position', [1940 y 1970 y + 20]);
end

% Common constants ------------------------------------------------------
addConstant(core, 'False', '0', 'boolean', [85 20 120 40]);
addConstant(core, 'Zero_u3', '0', ufix(3), [85 65 120 85]);
addConstant(core, 'One_u3', '1', ufix(3), [85 100 120 120]);
addConstant(core, 'Four_u3', '4', ufix(3), [85 135 120 155]);
addConstant(core, 'Zero_s16', '0', sfix(16), [85 185 120 205]);
addConstant(core, 'Zero_s17', '0', sfix(17), [85 220 120 240]);
addConstant(core, 'Zero_s23', '0', sfix(23), [85 255 120 275]);
addConstant(core, 'VREF_s14', 'V_REF_COUNTS', sfix(14), [85 305 145 325]);
addConstant(core, 'VTH1_s23', 'VTH1', sfix(23), [85 350 145 370]);
addConstant(core, 'VTH2_s23', 'VTH2', sfix(23), [85 385 145 405]);
addConstant(core, 'VTH3_s23', 'VTH3', sfix(23), [85 420 145 440]);
addConstant(core, 'VTH4_s23', 'VTH4', sfix(23), [85 455 145 475]);
addConstant(core, 'OCP_Limit_s14', 'IL_PK_LIMIT', sfix(14), ...
    [85 505 145 525]);

% Five-state register: valid states increment; S4/default return to S0. --
addUnitDelay(core, 'State_Reg', '0', [385 35 425 65]);
addSum(core, 'State_Increment', '++', ufix(3), [205 25 240 65]);
addRelop(core, 'State_Is_0_to_3', '<', [205 80 240 110]);
addSwitch(core, 'State_Normal_Next', ufix(3), [270 40 310 90]);
addSwitch(core, 'State_Reset_Select', ufix(3), [325 35 365 85]);
addDtc(core, 'State_Next_u3', ufix(3), [370 80 405 110]);
wire(core, 'State_Reg/1', 'State_Increment/1');
wire(core, 'One_u3/1', 'State_Increment/2');
wire(core, 'State_Reg/1', 'State_Is_0_to_3/1');
wire(core, 'Four_u3/1', 'State_Is_0_to_3/2');
wire(core, 'State_Increment/1', 'State_Normal_Next/1');
wire(core, 'State_Is_0_to_3/1', 'State_Normal_Next/2');
wire(core, 'Zero_u3/1', 'State_Normal_Next/3');
wire(core, 'Zero_u3/1', 'State_Reset_Select/1');
wire(core, 'rst/1', 'State_Reset_Select/2');
wire(core, 'State_Normal_Next/1', 'State_Reset_Select/3');
wire(core, 'State_Reset_Select/1', 'State_Next_u3/1');
wire(core, 'State_Next_u3/1', 'State_Reg/1');

% Registered four-phase average.  Arithmetic shift reproduces >>> 2. ----
addSum(core, 'Current_Sum_s16', '++++', sfix(16), [205 165 245 255]);
addSwitch(core, 'Current_Sum_Reset', sfix(16), [275 180 315 230]);
addDtc(core, 'Current_Sum_Next_s16', sfix(16), [330 190 365 220]);
addUnitDelay(core, 'Current_Sum_Reg_s16', '0', [385 190 425 220]);
% With BitShiftDirection=Bidirectional, a positive dialog value denotes a
% right shift in the R2024b Shift Arithmetic block.
addShift(core, 'Average_Shift_Right_2', '2', [450 190 500 220]);
addDtc(core, 'Iave_s14', sfix(14), [520 190 555 220]);
for phase = 1:4
    wire(core, sprintf('iL%d/1', phase), ...
        sprintf('Current_Sum_s16/%d', phase));
end
wire(core, 'Zero_s16/1', 'Current_Sum_Reset/1');
wire(core, 'rst/1', 'Current_Sum_Reset/2');
wire(core, 'Current_Sum_s16/1', 'Current_Sum_Reset/3');
wire(core, 'Current_Sum_Reset/1', 'Current_Sum_Next_s16/1');
wire(core, 'Current_Sum_Next_s16/1', 'Current_Sum_Reg_s16/1');
wire(core, 'Current_Sum_Reg_s16/1', 'Average_Shift_Right_2/1');
wire(core, 'Average_Shift_Right_2/1', 'Iave_s14/1');

% Combinational error path and registered iramp/k_iramp pipeline. --------
addSum(core, 'Voltage_Error_s14', '+-', sfix(14), [205 285 245 325]);
addSaturation(core, 'Error_Clamp_pm500', 'ERR_LOW', 'ERR_HIGH', ...
    [270 290 315 320]);
addDtc(core, 'Verr_w_s11', sfix(11), [335 290 370 320]);
addGain(core, 'Error_x128_s18', '128', sfix(18), [395 285 450 325]);
addShift(core, 'Iave_Feedback_Shift_2', '2', [395 340 450 370]);
addDtc(core, 'Iave_Feedback_s18', sfix(18), [470 340 505 370]);
addSum(core, 'Iramp_Raw_s18', '+-', sfix(18), [535 295 575 345]);
addSaturation(core, 'Iramp_Nonnegative', '0', '131071', ...
    [600 300 645 340]);
addDtc(core, 'Iramp_w_s17', sfix(17), [665 305 700 335]);
wire(core, 'VREF_s14/1', 'Voltage_Error_s14/1');
wire(core, 'V_FB/1', 'Voltage_Error_s14/2');
wire(core, 'Voltage_Error_s14/1', 'Error_Clamp_pm500/1');
wire(core, 'Error_Clamp_pm500/1', 'Verr_w_s11/1');
wire(core, 'Verr_w_s11/1', 'Error_x128_s18/1');
wire(core, 'Iave_s14/1', 'Iave_Feedback_Shift_2/1');
wire(core, 'Iave_Feedback_Shift_2/1', 'Iave_Feedback_s18/1');
wire(core, 'Error_x128_s18/1', 'Iramp_Raw_s18/1');
wire(core, 'Iave_Feedback_s18/1', 'Iramp_Raw_s18/2');
wire(core, 'Iramp_Raw_s18/1', 'Iramp_Nonnegative/1');
wire(core, 'Iramp_Nonnegative/1', 'Iramp_w_s17/1');

addRelop(core, 'State_Is_S2', '==', [535 380 570 410]);
addRelop(core, 'State_Is_S3', '==', [535 425 570 455]);
addRelop(core, 'State_Is_S4', '==', [535 470 570 500]);
addConstant(core, 'State2_u3', '2', ufix(3), [460 390 495 410]);
addConstant(core, 'State3_u3', '3', ufix(3), [460 435 495 455]);
addConstant(core, 'State4_u3', '4', ufix(3), [460 480 495 500]);
wire(core, 'State_Reg/1', 'State_Is_S2/1');
wire(core, 'State2_u3/1', 'State_Is_S2/2');
wire(core, 'State_Reg/1', 'State_Is_S3/1');
wire(core, 'State3_u3/1', 'State_Is_S3/2');
wire(core, 'State_Reg/1', 'State_Is_S4/1');
wire(core, 'State4_u3/1', 'State_Is_S4/2');

addEnabledRegister(core, 'Iramp', sfix(17), '0', 'Iramp_w_s17/1', ...
    'State_Is_S2/1', 'rst/1', 'Zero_s17/1', [735 295]);
addEnabledRegister(core, 'K_Iramp', sfix(17), '0', 'Iramp_Reg/1', ...
    'State_Is_S3/1', 'rst/1', 'Zero_s17/1', [935 295]);

% 23-bit wrapping accumulator and one-clock registered thresholds. -------
addSum(core, 'Accumulator_Add_s23', '++', sfix(23), [1140 295 1180 345]);
addSwitch(core, 'Accumulator_Enable_S4', sfix(23), [1205 300 1245 350]);
addSwitch(core, 'Accumulator_Clear_Priority', sfix(23), [1270 300 1310 350]);
addSwitch(core, 'Accumulator_Reset_Priority', sfix(23), [1335 300 1375 350]);
addDtc(core, 'Accumulator_Next_s23', sfix(23), [1395 310 1430 340]);
addUnitDelay(core, 'Accumulator_Reg_s23', '0', [1450 305 1490 345]);
% Create clear_Ving's register before the accumulator wiring references it.
% Its data input is connected after Vtr1_Compare is created below.
addSwitch(core, 'Clear_Accumulator_Reset', 'boolean', [1210 455 1250 505]);
addDtc(core, 'Clear_Accumulator_Next', 'boolean', [1270 465 1305 495]);
addUnitDelay(core, 'Clear_Accumulator_Reg', '0', [1325 465 1365 495]);
wire(core, 'Accumulator_Reg_s23/1', 'Accumulator_Add_s23/1');
wire(core, 'K_Iramp_Reg/1', 'Accumulator_Add_s23/2');
wire(core, 'Accumulator_Add_s23/1', 'Accumulator_Enable_S4/1');
wire(core, 'State_Is_S4/1', 'Accumulator_Enable_S4/2');
wire(core, 'Accumulator_Reg_s23/1', 'Accumulator_Enable_S4/3');
wire(core, 'Zero_s23/1', 'Accumulator_Clear_Priority/1');
wire(core, 'Clear_Accumulator_Reg/1', 'Accumulator_Clear_Priority/2');
wire(core, 'Accumulator_Enable_S4/1', 'Accumulator_Clear_Priority/3');
wire(core, 'Zero_s23/1', 'Accumulator_Reset_Priority/1');
wire(core, 'rst/1', 'Accumulator_Reset_Priority/2');
wire(core, 'Accumulator_Clear_Priority/1', 'Accumulator_Reset_Priority/3');
wire(core, 'Accumulator_Reset_Priority/1', 'Accumulator_Next_s23/1');
wire(core, 'Accumulator_Next_s23/1', 'Accumulator_Reg_s23/1');

thresholdConstants = {'VTH1_s23', 'VTH2_s23', 'VTH3_s23', 'VTH4_s23'};
for phase = 1:4
    y = 545 + 105 * (phase - 1);
    addRelop(core, sprintf('Vtr%d_Compare', phase), '>=', ...
        [1140 y 1180 y + 30]);
    addSwitch(core, sprintf('Vtr%d_Reset_Select', phase), 'boolean', ...
        [1210 y - 5 1250 y + 45]);
    addDtc(core, sprintf('Vtr%d_Next_bool', phase), 'boolean', ...
        [1270 y 1305 y + 30]);
    addUnitDelay(core, sprintf('Vtr%d_Reg', phase), '0', ...
        [1325 y 1365 y + 30]);
    wire(core, 'Accumulator_Reg_s23/1', sprintf('Vtr%d_Compare/1', phase));
    wire(core, [thresholdConstants{phase} '/1'], ...
        sprintf('Vtr%d_Compare/2', phase));
    wire(core, 'False/1', sprintf('Vtr%d_Reset_Select/1', phase));
    wire(core, 'rst/1', sprintf('Vtr%d_Reset_Select/2', phase));
    wire(core, sprintf('Vtr%d_Compare/1', phase), ...
        sprintf('Vtr%d_Reset_Select/3', phase));
    wire(core, sprintf('Vtr%d_Reset_Select/1', phase), ...
        sprintf('Vtr%d_Next_bool/1', phase));
    wire(core, sprintf('Vtr%d_Next_bool/1', phase), ...
        sprintf('Vtr%d_Reg/1', phase));
end

% clear_Ving is a distinct register in RTL although equal to Vtr1. -------
wire(core, 'False/1', 'Clear_Accumulator_Reset/1');
wire(core, 'rst/1', 'Clear_Accumulator_Reset/2');
wire(core, 'Vtr1_Compare/1', 'Clear_Accumulator_Reset/3');
wire(core, 'Clear_Accumulator_Reset/1', 'Clear_Accumulator_Next/1');
wire(core, 'Clear_Accumulator_Next/1', 'Clear_Accumulator_Reg/1');

% Per-phase pulse generator, TON counter, OCP, and PWM latch. ------------
for phase = 1:4
    y = 1020 + 185 * (phase - 1);
    pulse = sprintf('Pulse_Gen_Phase%d', phase);
    ton = sprintf('TON_Gen_Phase%d', phase);
    pwm = sprintf('PWM_Latch_Phase%d', phase);
    ocp = sprintf('OCP_Phase%d', phase);
    pwmReset = sprintf('PWM_Reset_Phase%d', phase);

    add_block('simulink/Ports & Subsystems/Subsystem', [core '/' pulse], ...
        'Position', [770 y 910 y + 90]);
    Simulink.SubSystem.deleteContents([core '/' pulse]);
    buildPulseGenerator([core '/' pulse]);

    add_block('simulink/Ports & Subsystems/Subsystem', [core '/' ton], ...
        'Position', [1000 y 1140 y + 90]);
    Simulink.SubSystem.deleteContents([core '/' ton]);
    buildTonGenerator([core '/' ton]);

    addRelop(core, ocp, '>=', [1000 y + 115 1040 y + 145]);
    addLogic(core, pwmReset, 'OR', 2, [1170 y + 35 1210 y + 70]);

    add_block('simulink/Ports & Subsystems/Subsystem', [core '/' pwm], ...
        'Position', [1280 y 1420 y + 105]);
    Simulink.SubSystem.deleteContents([core '/' pwm]);
    buildPwmLatch([core '/' pwm]);

    wire(core, 'rst/1', [pulse '/1']);
    wire(core, sprintf('Vtr%d_Reg/1', phase), [pulse '/2']);
    wire(core, 'rst/1', [ton '/1']);
    wire(core, [pwm '/1'], [ton '/2']);
    wire(core, sprintf('iL%d/1', phase), [ocp '/1']);
    wire(core, 'OCP_Limit_s14/1', [ocp '/2']);
    wire(core, [ton '/1'], [pwmReset '/1']);
    wire(core, [ocp '/1'], [pwmReset '/2']);
    wire(core, 'rst/1', [pwm '/1']);
    wire(core, [pulse '/1'], [pwm '/2']);
    wire(core, [pwmReset '/1'], [pwm '/3']);
end

% Debug buses are scalar ufix4, with phase 1 in bit 0 as in the wrapper. -
vtrSignals = cell(1, 4);
setSignals = cell(1, 4);
tonSignals = cell(1, 4);
ocpSignals = cell(1, 4);
pwmResetSignals = cell(1, 4);
qSignals = cell(1, 4);
for phase = 1:4
    vtrSignals{phase} = sprintf('Vtr%d_Reg/1', phase);
    setSignals{phase} = sprintf('Pulse_Gen_Phase%d/1', phase);
    tonSignals{phase} = sprintf('TON_Gen_Phase%d/1', phase);
    ocpSignals{phase} = sprintf('OCP_Phase%d/1', phase);
    pwmResetSignals{phase} = sprintf('PWM_Reset_Phase%d/1', phase);
    qSignals{phase} = sprintf('PWM_Latch_Phase%d/1', phase);
end
addPackedBus(core, 'Vtr_Bus', vtrSignals, [1510 565]);
addPackedBus(core, 'Set_Bus', setSignals, [1510 1090]);
addPackedBus(core, 'TON_Reset_Bus', tonSignals, [1510 1165]);
addPackedBus(core, 'OCP_Bus', ocpSignals, [1510 1240]);
addPackedBus(core, 'PWM_Reset_Bus', pwmResetSignals, [1510 1315]);

% Outputs ---------------------------------------------------------------
for phase = 1:4
    wire(core, qSignals{phase}, sprintf('Q%d/1', phase), sprintf('Q%d', phase));
end
wire(core, 'State_Reg/1', 'state_mon/1', 'state_mon');
wire(core, 'Iave_s14/1', 'iave_mon/1', 'iave_mon');
wire(core, 'Accumulator_Reg_s23/1', 'accumulator_mon/1', 'accumulator_mon');
wire(core, 'Vtr_Bus/1', 'vtr_bus_mon/1', 'vtr_bus_mon');
wire(core, 'Set_Bus/1', 'set_bus_mon/1', 'set_bus_mon');
wire(core, 'TON_Reset_Bus/1', 'ton_reset_bus_mon/1', 'ton_reset_bus_mon');
wire(core, 'OCP_Bus/1', 'ocp_bus_mon/1', 'ocp_bus_mon');
wire(core, 'PWM_Reset_Bus/1', 'pwm_reset_bus_mon/1', 'pwm_reset_bus_mon');
end

function buildPulseGenerator(parent)
addPortPair(parent, {'rst', 'in_level'}, {'boolean', 'boolean'}, ...
    {'out_pulse'}, {'boolean'});
addConstant(parent, 'False', '0', 'boolean', [95 35 130 55]);
addConstant(parent, 'Zero_u8', '0', ufix(8), [95 235 130 255]);
addConstant(parent, 'Pulse_Minus_One_u8', 'PULSE_TICKS-1', ufix(8), ...
    [80 270 150 290]);

addLogic(parent, 'Not_In_D', 'NOT', 1, [255 85 290 115]);
addLogic(parent, 'Rising_Edge', 'AND', 2, [320 50 360 85]);
addRelop(parent, 'Ticks_Nonzero', '~=', [315 175 355 205]);
addLogic(parent, 'Continue_Pulse', 'AND', 2, [390 130 430 165]);
addLogic(parent, 'Pulse_Normal_Next', 'OR', 2, [470 75 510 110]);

addSwitch(parent, 'In_D_Reset_Select', 'boolean', [175 35 215 85]);
addDtc(parent, 'In_D_Next_bool', 'boolean', [235 35 270 65]);
addUnitDelay(parent, 'In_D_Reg', '0', [300 35 340 65]);
wire(parent, 'False/1', 'In_D_Reset_Select/1');
wire(parent, 'rst/1', 'In_D_Reset_Select/2');
wire(parent, 'in_level/1', 'In_D_Reset_Select/3');
wire(parent, 'In_D_Reset_Select/1', 'In_D_Next_bool/1');
wire(parent, 'In_D_Next_bool/1', 'In_D_Reg/1');
wire(parent, 'In_D_Reg/1', 'Not_In_D/1');
wire(parent, 'in_level/1', 'Rising_Edge/1');
wire(parent, 'Not_In_D/1', 'Rising_Edge/2');

addSwitch(parent, 'Pulse_Reset_Select', 'boolean', [545 65 585 115]);
addDtc(parent, 'Pulse_Next_bool', 'boolean', [605 75 640 105]);
addUnitDelay(parent, 'Pulse_Reg', '0', [665 75 705 105]);
wire(parent, 'Pulse_Reg/1', 'Continue_Pulse/1');
wire(parent, 'Ticks_Nonzero/1', 'Continue_Pulse/2');
wire(parent, 'Rising_Edge/1', 'Pulse_Normal_Next/1');
wire(parent, 'Continue_Pulse/1', 'Pulse_Normal_Next/2');
wire(parent, 'False/1', 'Pulse_Reset_Select/1');
wire(parent, 'rst/1', 'Pulse_Reset_Select/2');
wire(parent, 'Pulse_Normal_Next/1', 'Pulse_Reset_Select/3');
wire(parent, 'Pulse_Reset_Select/1', 'Pulse_Next_bool/1');
wire(parent, 'Pulse_Next_bool/1', 'Pulse_Reg/1');

addDtc(parent, 'Continue_u8', ufix(8), [455 175 490 205]);
addSum(parent, 'Ticks_Decrement', '+-', ufix(8), [520 170 560 210]);
addSwitch(parent, 'Ticks_Continue_Select', ufix(8), [585 170 625 220]);
addSwitch(parent, 'Ticks_Rise_Priority', ufix(8), [650 170 690 220]);
addSwitch(parent, 'Ticks_Reset_Select', ufix(8), [715 170 755 220]);
addDtc(parent, 'Ticks_Next_u8', ufix(8), [775 180 810 210]);
addUnitDelay(parent, 'Ticks_Left_Reg', '0', [835 180 875 210]);
wire(parent, 'Ticks_Left_Reg/1', 'Ticks_Nonzero/1');
wire(parent, 'Zero_u8/1', 'Ticks_Nonzero/2');
wire(parent, 'Continue_Pulse/1', 'Continue_u8/1');
wire(parent, 'Ticks_Left_Reg/1', 'Ticks_Decrement/1');
wire(parent, 'Continue_u8/1', 'Ticks_Decrement/2');
wire(parent, 'Ticks_Decrement/1', 'Ticks_Continue_Select/1');
wire(parent, 'Continue_Pulse/1', 'Ticks_Continue_Select/2');
wire(parent, 'Zero_u8/1', 'Ticks_Continue_Select/3');
wire(parent, 'Pulse_Minus_One_u8/1', 'Ticks_Rise_Priority/1');
wire(parent, 'Rising_Edge/1', 'Ticks_Rise_Priority/2');
wire(parent, 'Ticks_Continue_Select/1', 'Ticks_Rise_Priority/3');
wire(parent, 'Zero_u8/1', 'Ticks_Reset_Select/1');
wire(parent, 'rst/1', 'Ticks_Reset_Select/2');
wire(parent, 'Ticks_Rise_Priority/1', 'Ticks_Reset_Select/3');
wire(parent, 'Ticks_Reset_Select/1', 'Ticks_Next_u8/1');
wire(parent, 'Ticks_Next_u8/1', 'Ticks_Left_Reg/1');
wire(parent, 'Pulse_Reg/1', 'out_pulse/1', 'out_pulse');
end

function buildTonGenerator(parent)
addPortPair(parent, {'rst', 'Q'}, {'boolean', 'boolean'}, ...
    {'reset_pulse'}, {'boolean'});
addConstant(parent, 'False', '0', 'boolean', [90 35 125 55]);
addConstant(parent, 'Zero_u16', '0', ufix(16), [90 160 130 180]);
addConstant(parent, 'One_u16', '1', ufix(16), [90 200 130 220]);
addConstant(parent, 'TON_Max_u16', 'TON_COUNT_MAX', ufix(16), ...
    [80 240 145 260]);

addUnitDelay(parent, 'Counter_Reg', '0', [320 205 360 235]);
addRelop(parent, 'Counter_Done', '>=', [390 210 430 240]);
addLogic(parent, 'Reset_Normal_Next', 'AND', 2, [470 60 510 95]);
addSwitch(parent, 'Reset_Reset_Select', 'boolean', [540 55 580 105]);
addDtc(parent, 'Reset_Next_bool', 'boolean', [600 65 635 95]);
addUnitDelay(parent, 'Reset_Pulse_Reg', '0', [660 65 700 95]);
wire(parent, 'Counter_Reg/1', 'Counter_Done/1');
wire(parent, 'TON_Max_u16/1', 'Counter_Done/2');
wire(parent, 'Q/1', 'Reset_Normal_Next/1');
wire(parent, 'Counter_Done/1', 'Reset_Normal_Next/2');
wire(parent, 'False/1', 'Reset_Reset_Select/1');
wire(parent, 'rst/1', 'Reset_Reset_Select/2');
wire(parent, 'Reset_Normal_Next/1', 'Reset_Reset_Select/3');
wire(parent, 'Reset_Reset_Select/1', 'Reset_Next_bool/1');
wire(parent, 'Reset_Next_bool/1', 'Reset_Pulse_Reg/1');

addSum(parent, 'Counter_Increment', '++', ufix(16), [390 285 430 325]);
addSwitch(parent, 'Counter_Done_Select', ufix(16), [470 270 510 320]);
addSwitch(parent, 'Counter_Q_Select', ufix(16), [540 270 580 320]);
addSwitch(parent, 'Counter_Reset_Select', ufix(16), [610 270 650 320]);
addDtc(parent, 'Counter_Next_u16', ufix(16), [675 280 710 310]);
wire(parent, 'Counter_Reg/1', 'Counter_Increment/1');
wire(parent, 'One_u16/1', 'Counter_Increment/2');
wire(parent, 'Zero_u16/1', 'Counter_Done_Select/1');
wire(parent, 'Counter_Done/1', 'Counter_Done_Select/2');
wire(parent, 'Counter_Increment/1', 'Counter_Done_Select/3');
wire(parent, 'Counter_Done_Select/1', 'Counter_Q_Select/1');
wire(parent, 'Q/1', 'Counter_Q_Select/2');
wire(parent, 'Zero_u16/1', 'Counter_Q_Select/3');
wire(parent, 'Zero_u16/1', 'Counter_Reset_Select/1');
wire(parent, 'rst/1', 'Counter_Reset_Select/2');
wire(parent, 'Counter_Q_Select/1', 'Counter_Reset_Select/3');
wire(parent, 'Counter_Reset_Select/1', 'Counter_Next_u16/1');
wire(parent, 'Counter_Next_u16/1', 'Counter_Reg/1');
wire(parent, 'Reset_Pulse_Reg/1', 'reset_pulse/1', 'reset_pulse');
end

function buildPwmLatch(parent)
addPortPair(parent, {'rst', 'set_pulse', 'reset_pulse'}, ...
    {'boolean', 'boolean', 'boolean'}, {'Q'}, {'boolean'});
addConstant(parent, 'False', '0', 'boolean', [90 35 125 55]);
addConstant(parent, 'Zero_u16', '0', ufix(16), [90 230 130 250]);
addConstant(parent, 'One_u16', '1', ufix(16), [90 270 130 290]);
addConstant(parent, 'Min_Off_u16', 'MIN_OFF_TICKS', ufix(16), ...
    [80 310 145 330]);

addUnitDelay(parent, 'Q_Reg', '0', [630 65 670 95]);
addLogic(parent, 'Not_Q', 'NOT', 1, [220 60 255 90]);
addLogic(parent, 'Not_Reset', 'NOT', 1, [220 105 255 135]);
addRelop(parent, 'Off_Ready', '>=', [220 205 260 235]);
addRelop(parent, 'Off_Less_Than_Min', '<', [220 255 260 285]);
addLogic(parent, 'New_Set', 'AND', 4, [305 75 345 120]);
addLogic(parent, 'Q_Or_New_Set', 'OR', 2, [380 65 420 100]);
addLogic(parent, 'Q_Normal_Next', 'AND', 2, [455 65 495 100]);
addSwitch(parent, 'Q_Reset_Select', 'boolean', [520 55 560 105]);
addDtc(parent, 'Q_Next_bool', 'boolean', [580 65 615 95]);
wire(parent, 'Q_Reg/1', 'Not_Q/1');
wire(parent, 'reset_pulse/1', 'Not_Reset/1');
wire(parent, 'set_pulse/1', 'New_Set/1');
wire(parent, 'Not_Reset/1', 'New_Set/2');
wire(parent, 'Off_Ready/1', 'New_Set/3');
wire(parent, 'Not_Q/1', 'New_Set/4');
wire(parent, 'Q_Reg/1', 'Q_Or_New_Set/1');
wire(parent, 'New_Set/1', 'Q_Or_New_Set/2');
wire(parent, 'Not_Reset/1', 'Q_Normal_Next/1');
wire(parent, 'Q_Or_New_Set/1', 'Q_Normal_Next/2');
wire(parent, 'False/1', 'Q_Reset_Select/1');
wire(parent, 'rst/1', 'Q_Reset_Select/2');
wire(parent, 'Q_Normal_Next/1', 'Q_Reset_Select/3');
wire(parent, 'Q_Reset_Select/1', 'Q_Next_bool/1');
wire(parent, 'Q_Next_bool/1', 'Q_Reg/1');

addUnitDelay(parent, 'Off_Counter_Reg', 'MIN_OFF_TICKS', [305 230 345 260]);
addSum(parent, 'Off_Increment', '++', ufix(16), [380 230 420 270]);
addSwitch(parent, 'Off_NotQ_Select', ufix(16), [455 220 495 270]);
addSwitch(parent, 'Off_Q_Reset_Select', ufix(16), [525 220 565 270]);
addSwitch(parent, 'Off_Q_State_Select', ufix(16), [595 220 635 270]);
addSwitch(parent, 'Off_Global_Reset_Select', ufix(16), [665 220 705 270]);
addDtc(parent, 'Off_Next_u16', ufix(16), [730 230 765 260]);
wire(parent, 'Off_Counter_Reg/1', 'Off_Ready/1');
wire(parent, 'Min_Off_u16/1', 'Off_Ready/2');
wire(parent, 'Off_Counter_Reg/1', 'Off_Less_Than_Min/1');
wire(parent, 'Min_Off_u16/1', 'Off_Less_Than_Min/2');
wire(parent, 'Off_Counter_Reg/1', 'Off_Increment/1');
wire(parent, 'One_u16/1', 'Off_Increment/2');
wire(parent, 'Off_Increment/1', 'Off_NotQ_Select/1');
wire(parent, 'Off_Less_Than_Min/1', 'Off_NotQ_Select/2');
wire(parent, 'Off_Counter_Reg/1', 'Off_NotQ_Select/3');
wire(parent, 'Zero_u16/1', 'Off_Q_Reset_Select/1');
wire(parent, 'reset_pulse/1', 'Off_Q_Reset_Select/2');
wire(parent, 'Off_Counter_Reg/1', 'Off_Q_Reset_Select/3');
wire(parent, 'Off_Q_Reset_Select/1', 'Off_Q_State_Select/1');
wire(parent, 'Q_Reg/1', 'Off_Q_State_Select/2');
wire(parent, 'Off_NotQ_Select/1', 'Off_Q_State_Select/3');
wire(parent, 'Min_Off_u16/1', 'Off_Global_Reset_Select/1');
wire(parent, 'rst/1', 'Off_Global_Reset_Select/2');
wire(parent, 'Off_Q_State_Select/1', 'Off_Global_Reset_Select/3');
wire(parent, 'Off_Global_Reset_Select/1', 'Off_Next_u16/1');
wire(parent, 'Off_Next_u16/1', 'Off_Counter_Reg/1');
wire(parent, 'Q_Reg/1', 'Q/1', 'Q');
end

function addPortPair(parent, inputNames, inputTypes, outputNames, outputTypes)
for index = 1:numel(inputNames)
    y = 35 + 55 * (index - 1);
    add_block('simulink/Sources/In1', [parent '/' inputNames{index}], ...
        'Port', num2str(index), 'OutDataTypeStr', inputTypes{index}, ...
        'PortDimensions', '1', 'SampleTime', 'Ts_logic', ...
        'Position', [20 y 50 y + 20]);
end
for index = 1:numel(outputNames)
    y = 65 + 55 * (index - 1);
    add_block('simulink/Sinks/Out1', [parent '/' outputNames{index}], ...
        'Port', num2str(index), 'OutDataTypeStr', outputTypes{index}, ...
        'PortDimensions', '1', 'SampleTime', 'Ts_logic', ...
        'Position', [900 y 930 y + 20]);
end
end

function addEnabledRegister(parent, stem, dataType, initialCondition, ...
    newValue, enable, reset, resetValue, origin)
x = origin(1);
y = origin(2);
addSwitch(parent, [stem '_Enable_Select'], dataType, [x y x + 40 y + 50]);
addSwitch(parent, [stem '_Reset_Select'], dataType, [x + 65 y x + 105 y + 50]);
addDtc(parent, [stem '_Next'], dataType, [x + 125 y + 10 x + 160 y + 40]);
addUnitDelay(parent, [stem '_Reg'], initialCondition, ...
    [x + 180 y + 10 x + 220 y + 40]);
wire(parent, newValue, [stem '_Enable_Select/1']);
wire(parent, enable, [stem '_Enable_Select/2']);
wire(parent, [stem '_Reg/1'], [stem '_Enable_Select/3']);
wire(parent, resetValue, [stem '_Reset_Select/1']);
wire(parent, reset, [stem '_Reset_Select/2']);
wire(parent, [stem '_Enable_Select/1'], [stem '_Reset_Select/3']);
wire(parent, [stem '_Reset_Select/1'], [stem '_Next/1']);
wire(parent, [stem '_Next/1'], [stem '_Reg/1']);
end

function addPackedBus(parent, name, signals, origin)
x = origin(1);
y = origin(2);
weighted = cell(1, 4);
for bit = 1:4
    castName = sprintf('%s_Bit%d_u4', name, bit - 1);
    gainName = sprintf('%s_Weight%d', name, bit - 1);
    addDtc(parent, castName, ufix(4), ...
        [x y + 40 * (bit - 1) x + 35 y + 30 + 40 * (bit - 1)]);
    addGain(parent, gainName, num2str(2^(bit - 1)), ufix(4), ...
        [x + 55 y + 40 * (bit - 1) x + 100 y + 30 + 40 * (bit - 1)]);
    wire(parent, signals{bit}, [castName '/1']);
    wire(parent, [castName '/1'], [gainName '/1']);
    weighted{bit} = [gainName '/1'];
end
addSum(parent, name, '++++', ufix(4), [x + 130 y + 45 x + 175 y + 125]);
for bit = 1:4
    wire(parent, weighted{bit}, sprintf('%s/%d', name, bit));
end
end

function addConstant(parent, name, value, dataType, position)
add_block('simulink/Sources/Constant', [parent '/' name], ...
    'Value', value, ...
    'OutDataTypeStr', dataType, ...
    'SampleTime', 'inf', ...
    'Position', position);
end

function addDtc(parent, name, dataType, position)
add_block('simulink/Signal Attributes/Data Type Conversion', ...
    [parent '/' name], ...
    'OutDataTypeStr', dataType, ...
    'RndMeth', 'Floor', ...
    'SaturateOnIntegerOverflow', 'off', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function addUnitDelay(parent, name, initialCondition, position)
add_block('simulink/Discrete/Unit Delay', [parent '/' name], ...
    'InitialCondition', initialCondition, ...
    'SampleTime', 'Ts_logic', ...
    'Position', position);
end

function addSwitch(parent, name, dataType, position)
add_block('simulink/Signal Routing/Switch', [parent '/' name], ...
    'Criteria', 'u2 ~= 0', ...
    'InputSameDT', 'off', ...
    'OutDataTypeStr', dataType, ...
    'RndMeth', 'Floor', ...
    'SaturateOnIntegerOverflow', 'off', ...
    'ZeroCross', 'off', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function addSum(parent, name, signs, dataType, position)
add_block('simulink/Math Operations/Sum', [parent '/' name], ...
    'Inputs', signs, ...
    'IconShape', 'rectangular', ...
    'OutDataTypeStr', dataType, ...
    'AccumDataTypeStr', dataType, ...
    'InputSameDT', 'off', ...
    'RndMeth', 'Floor', ...
    'SaturateOnIntegerOverflow', 'off', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function addGain(parent, name, gain, dataType, position)
add_block('simulink/Math Operations/Gain', [parent '/' name], ...
    'Gain', gain, ...
    'Multiplication', 'Element-wise(K.*u)', ...
    'ParamDataTypeStr', 'Inherit: Inherit via internal rule', ...
    'OutDataTypeStr', dataType, ...
    'RndMeth', 'Floor', ...
    'SaturateOnIntegerOverflow', 'off', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function addShift(parent, name, shiftAmount, position)
add_block('simulink/Logic and Bit Operations/Shift Arithmetic', ...
    [parent '/' name], ...
    'BitShiftNumberSource', 'Dialog', ...
    'BitShiftNumber', shiftAmount, ...
    'BinPtShiftNumber', '0', ...
    'BitShiftDirection', 'Bidirectional', ...
    'DiagnosticForOORShift', 'None', ...
    'CheckOORBitShift', 'off', ...
    'Position', position);
end

function addSaturation(parent, name, lowerLimit, upperLimit, position)
add_block('simulink/Discontinuities/Saturation', [parent '/' name], ...
    'LowerLimit', lowerLimit, ...
    'UpperLimit', upperLimit, ...
    'ZeroCross', 'off', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function addRelop(parent, name, operator, position)
add_block('simulink/Logic and Bit Operations/Relational Operator', ...
    [parent '/' name], ...
    'Operator', operator, ...
    'InputSameDT', 'off', ...
    'OutDataTypeStr', 'boolean', ...
    'ZeroCross', 'off', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function addLogic(parent, name, operator, inputCount, position)
add_block('simulink/Logic and Bit Operations/Logical Operator', ...
    [parent '/' name], ...
    'Operator', operator, ...
    'Inputs', num2str(inputCount), ...
    'IconShape', 'rectangular', ...
    'AllPortsSameDT', 'off', ...
    'OutDataTypeStr', 'boolean', ...
    'SampleTime', '-1', ...
    'Position', position);
end

function wire(parent, source, destination, signalName)
lineHandle = add_line(parent, source, destination, 'autorouting', 'on');
if nargin >= 4 && ~isempty(signalName)
    set_param(lineHandle, 'Name', signalName);
end
end

function assertNoForbiddenBlocks(modelName)
blocks = find_system(modelName, ...
    'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', ...
    'Type', 'Block');
forbidden = strings(0, 1);
for index = 1:numel(blocks)
    blockType = string(get_param(blocks{index}, 'BlockType'));
    maskType = string(get_param(blocks{index}, 'MaskType'));
    referenceBlock = string(get_param(blocks{index}, 'ReferenceBlock'));
    fingerprint = lower(blockType + " " + maskType + " " + referenceBlock);
    if any(blockType == ["Fcn", "MATLABFcn", "S-Function"]) || ...
            contains(fingerprint, "matlab function") || ...
            contains(fingerprint, "interpreted matlab")
        forbidden(end + 1, 1) = string(blocks{index}); %#ok<AGROW>
    end
end
assert(isempty(forbidden), ...
    'Forbidden Function/Fcn blocks found:\n%s', strjoin(forbidden, newline));
end

function type = sfix(wordLength)
type = sprintf('fixdt(1,%d,0)', wordLength);
end

function type = ufix(wordLength)
type = sprintf('fixdt(0,%d,0)', wordLength);
end
