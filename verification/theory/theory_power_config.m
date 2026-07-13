function config = theory_power_config()
%THEORY_POWER_CONFIG Frozen settings for the power-stage theory checks.
%
% The published model remains the source of truth.  These values are
% expectations which theory_power_run_sweep checks against the model
% workspace before simulating; they are never written back to the model.

projectRoot = fileparts(fileparts(fileparts(mfilename('fullpath'))));

config.project_root = projectRoot;
config.model_name = 'four_phase_dcot_native_bittrue';
config.model_file = fullfile(projectRoot, 'model', ...
    [config.model_name '.slx']);
config.results_folder = fullfile(projectRoot, 'results', ...
    'theory_validation');

config.loads_A = [5, 7.5, 10, 12.5, 15, 17.5, 20, ...
    22.5, 25, 27.5, 30, 35, 40];
config.stop_time_s = 1.20e-3;
config.steady_window_s = [0.90e-3, 1.20e-3];
config.max_step_s = 2e-9;

config.raw_current_sids = {'374', '375', '376', '377'};
config.physical_load_sid = '513';
config.high_side_gate_sids = {'78', '99', '120', '141'};
config.vout_sid = '33';

config.zero_current_threshold_A = 0.10;
config.zero_current_hold_s = 10e-9;
config.dcm_fraction_threshold = 0.90;
config.ccm_fraction_threshold = 0.10;
config.minimum_cycles_per_phase = 20;

config.expected.phase_count = 4;
config.expected.Ts_logic_s = 1 / 240e6;
config.expected.TON_COUNT_MAX = 44;
config.expected.Q_high_ticks = 46;
config.expected.MIN_OFF_TICKS = 20;
config.expected.effective_min_off_ticks = 21;
config.expected.Tdead_s = 10e-9;
config.expected.Vin_V = 12;
config.expected.Vout_V = 1;
config.expected.L_H = 200e-9;

config.charge_absolute_tolerance_A = 0.15;
config.charge_relative_tolerance = 0.02;
config.nfqp_consistency_absolute_tolerance_A = 0.02;
config.nfqp_consistency_relative_tolerance = 0.002;
end
