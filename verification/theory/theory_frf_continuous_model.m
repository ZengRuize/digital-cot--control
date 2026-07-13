function model = theory_frf_continuous_model( ...
        frequencyHz, parameters, switchingFrequencyHz)
%THEORY_FRF_CONTINUOUS_MODEL Averaged four-phase closed-loop Zout model.
%   The model retains the verified 46-clock Q command, removes only the
%   existing 10 ns high-side dead time from its effective on-time, and uses
%   the existing ADC/update delays and physical parasitics without tuning.

arguments
    frequencyHz (:, 1) double {mustBePositive}
    parameters (1, 1) struct
    switchingFrequencyHz double {mustBePositive} = parameters.fsw_ph
end
assert(isscalar(switchingFrequencyHz) || ...
    isequal(size(switchingFrequencyHz), size(frequencyHz)), ...
    ['Switching frequency must be scalar or have the same size as the ' ...
    'analysis-frequency vector.']);

omega = 2 * pi * frequencyHz;
s = 1i * omega;
updatePeriod = 5 * parameters.Ts_logic;
effectiveHighTime = 46 * parameters.Ts_logic - parameters.Tdead;
accumulatorThreshold = 2e6;
modulatorGain = effectiveHighTime / ...
    (updatePeriod * accumulatorThreshold);
voltageGain = 128 * parameters.DCOT_VFB_COUNTS_PER_V;
currentGain = parameters.DCOT_IAVE_GAIN * ...
    parameters.IL_adc_counts_per_A / 4;

% A full accumulator cycle fires every phase once, so modulatorGain is a
% per-phase duty gain.  The four inductors become L/4 for total current.
equivalentInductance = parameters.L / 4;
nominalDuty = parameters.Vo_ref / parameters.Vin;
mosfetResistance = parameters.Ron_HS * nominalDuty + ...
    parameters.Ron_LS * (1 - nominalDuty);
deadTimeResistance = 2 * parameters.Tdead * parameters.fsw_ph * ...
    parameters.Rd_body;
equivalentResistance = (parameters.DCR_L + mosfetResistance + ...
    deadTimeResistance) / 4;

% The released plant has one 40 ns ADC ZOH in both voltage and current
% acquisition paths.  The current path additionally has the existing
% 5*Ts_ctrl transport delay.  The five-state arithmetic hold and the
% load-specific measured COT event-period hold are kept separate so every
% delay used by this approximation remains auditable.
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
model.Le_H = equivalentInductance;
model.Re_Ohm = equivalentResistance;
model.effective_q_high_s = effectiveHighTime;
model.modulator_gain = modulatorGain;
model.voltage_gain_counts_per_V = voltageGain;
model.current_gain_counts_per_A_total = currentGain;
model.update_period_s = updatePeriod;
model.adc_zoh_sample_s = parameters.Ts_ctrl;
model.current_adc_delay_s = 5 * parameters.Ts_ctrl;
model.modulator_switching_frequency_Hz = switchingFrequencyHz;
model.modulator_event_period_s = eventPeriod;
model.modulator_half_period_delay_s = eventPeriod / 2;
model.nominal_resonance_Hz = sqrt( ...
    (1 + plantModulatorGain * voltageGain) / ...
    (equivalentInductance * parameters.Cout)) / (2 * pi);
model.static_zout_Ohm = (equivalentResistance + ...
    plantModulatorGain * currentGain) / ...
    (1 + plantModulatorGain * voltageGain);
end
