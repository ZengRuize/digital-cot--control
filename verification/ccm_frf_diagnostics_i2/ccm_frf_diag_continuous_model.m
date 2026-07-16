function model = ccm_frf_diag_continuous_model( ...
        frequencyHz, parameters, modulatorGain, switchingFrequencyHz)
%CCM_FRF_DIAG_CONTINUOUS_MODEL Evaluate M0/M1 without changing M0 history.

arguments
    frequencyHz (:, 1) double {mustBePositive}
    parameters (1, 1) struct
    modulatorGain (1, 1) double {mustBePositive}
    switchingFrequencyHz double {mustBePositive} = parameters.fsw_ph
end
assert(isscalar(switchingFrequencyHz) || ...
    isequal(size(switchingFrequencyHz), size(frequencyHz)), ...
    'FRFDiag:SwitchingFrequencyShape', ...
    'Switching frequency shape does not match analysis frequency.');

omega = 2 * pi * frequencyHz;
s = 1i * omega;
updatePeriod = 5 * parameters.Ts_logic;
voltageGain = 128 * parameters.DCOT_VFB_COUNTS_PER_V;
currentGain = parameters.DCOT_IAVE_GAIN * ...
    parameters.IL_adc_counts_per_A / 4;
equivalentInductance = parameters.L / 4;
nominalDuty = parameters.Vo_ref / parameters.Vin;
mosfetResistance = parameters.Ron_HS * nominalDuty + ...
    parameters.Ron_LS * (1 - nominalDuty);
deadTimeResistance = 2 * parameters.Tdead * parameters.fsw_ph * ...
    parameters.Rd_body;
equivalentResistance = (parameters.DCR_L + mosfetResistance + ...
    deadTimeResistance) / 4;

adcHold = sinc(frequencyHz * parameters.Ts_ctrl) .* ...
    exp(-s * parameters.Ts_ctrl / 2);
updateHold = sinc(frequencyHz * updatePeriod) .* ...
    exp(-s * updatePeriod / 2);
eventPeriod = 1 ./ switchingFrequencyHz;
modulatorHold = sinc(frequencyHz .* eventPeriod) .* ...
    exp(-s .* eventPeriod / 2);
voltagePath = adcHold .* updateHold;
currentPath = adcHold .* updateHold .* ...
    exp(-s * 5 * parameters.Ts_ctrl);
plantModulatorGain = parameters.Vin * modulatorGain;

inductorTerm = equivalentInductance * s + equivalentResistance + ...
    plantModulatorGain * currentGain .* modulatorHold .* currentPath;
voltageTerm = 1 + plantModulatorGain * voltageGain .* ...
    modulatorHold .* voltagePath;
capacitorImpedance = parameters.ESR_C + ...
    1 ./ (s * parameters.Cout);
zout = inductorTerm .* capacitorImpedance ./ ...
    (inductorTerm + voltageTerm .* capacitorImpedance);

model.zout_Ohm = zout;
model.magnitude_Ohm = abs(zout);
model.phase_deg = angle(zout) * 180 / pi;
model.modulator_gain = modulatorGain;
model.switching_frequency_Hz = switchingFrequencyHz;
model.static_zout_Ohm = (equivalentResistance + ...
    plantModulatorGain * currentGain) / ...
    (1 + plantModulatorGain * voltageGain);
model.Le_H = equivalentInductance;
model.Re_Ohm = equivalentResistance;
model.voltage_gain_counts_per_V = voltageGain;
model.current_gain_counts_per_A_total = currentGain;
end
