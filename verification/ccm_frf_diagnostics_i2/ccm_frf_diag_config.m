function config = ccm_frf_diag_config()
%CCM_FRF_DIAG_CONFIG Frozen configuration for CCM FRF diagnostics i2.
%   This configuration describes experiments only. It never writes model
%   workspace values back to the released SLX model.

thisFolder = fileparts(mfilename('fullpath'));
projectRoot = fileparts(fileparts(thisFolder));

config.project_root = projectRoot;
config.verification_folder = thisFolder;
config.results_folder = fullfile(projectRoot, 'results', ...
    'ccm_frf_diagnostics_i2');
config.cache_folder = fullfile(config.results_folder, 'cache');
config.release_model = fullfile(projectRoot, 'model', ...
    'four_phase_dcot_native_bittrue.slx');
config.release_init = fullfile(projectRoot, 'model', ...
    'init_four_phase_dcot.m');
config.baseline_commit = ...
    'b5b3fc1de290333fdf4ec69b58c2393a91b4f4a2';
config.branch = 'research/ccm-frf-diagnostics-i2';

config.loads_A = [50, 60, 80, 100];
config.frequencies_Hz = [500, 1000, 2000];
config.amplitudes_peak_A = [0.25, 0.5, 1, 2, 4];
config.discard_cycles = 5;
config.convergence_cycles = [32, 64, 128];
config.amplitude_measure_cycles = 32;
config.warmup_time_s = 0.8e-3;

config.static_offsets_A = [0.25, 0.5, 1, 2, 4];
config.static_stop_time_s = 1.2e-3;
config.static_window_s = [0.9e-3, 1.2e-3];
% Static quality gates are declared before formal simulation and are not
% tuned from the resulting data. They qualify steady-state evidence used
% by the local slope and independent incremental-M1 diagnostics.
config.static_quality.minimum_complete_events = 32;
config.static_quality.minimum_events_per_half = 16;
config.static_quality.block_count = 8;
config.static_quality.ccm_phase_current_min_A = 0.1;
config.static_quality.vout_half_drift_max_uV = 50;
config.static_quality.u_half_drift_floor_counts = 2;
config.static_quality.u_half_drift_fraction_max = 1e-3;
config.static_quality.M_half_drift_max_ticks = 0.10;
config.static_quality.frequency_half_drift_max_ppm = 2500;

% Logging is decimated only after the model computes every original
% 2 ns power-stage and 240 MHz logic sample. It does not alter simulation
% discretization, controller timing, or the 46/21-clock semantics.
config.waveform_logging_decimation = 400;
config.current_logging_decimation = 200;
config.code_logging_decimation = 5;
config.simulation_mode = 'normal';
% Two workers fit the measured 16 GiB host without paging four complete
% Simulink runtimes at once. This changes orchestration only.
config.parallel_workers = 2;

config.accumulator_threshold = 2e6;
config.q_high_ticks = 46;
config.min_q_low_ticks = 21;
config.reset_ticks = 8;

% Existing scientific gates are retained; no tolerance is relaxed.
config.quality.magnitude_ci95_dB_max = 0.5;
config.quality.phase_ci95_deg_max = 5.0;
config.quality.coherence_min = 0.90;
config.quality.input_thd_max = 0.005;
config.quality.vout_thd_max = 0.10;
% A-priori event-frequency evidence gates. A failed gate is
% INCONCLUSIVE and can never be used to announce MODEL_FAIL.
config.dynamic_frequency.minimum_complete_events = 32;
config.dynamic_frequency.minimum_span_fraction = 0.95;
config.dynamic_frequency.crosscheck_error_ppm_max = 2500;
config.acceptance.magnitude_error_plus_ci95_dB_max = 1.0;
config.acceptance.phase_error_plus_ci95_deg_max = 10.0;
config.acceptance.switching_separation_ratio = 0.10;
config.acceptance.frequency_cap_Hz = 40e3;

config.proportionality.gain_deviation_dB_max = 1.0;
config.proportionality.phase_deviation_deg_max = 10.0;
config.proportionality.R2_min = 0.99;

config.output_files = struct( ...
    'report', 'FRF_DIAGNOSTICS_REPORT.md', ...
    'summary', 'diagnostics_summary.json', ...
    'convergence_csv', 'frf_convergence.csv', ...
    'convergence_json', 'frf_convergence.json', ...
    'convergence_png', 'frf_convergence.png', ...
    'amplitude_csv', 'frf_amplitude_sweep.csv', ...
    'amplitude_json', 'frf_amplitude_sweep.json', ...
    'amplitude_png', 'frf_amplitude_sweep.png', ...
    'occupancy_csv', 'frequency_code_occupancy.csv', ...
    'occupancy_json', 'frequency_code_occupancy.json', ...
    'occupancy_png', 'frequency_code_occupancy.png', ...
    'static_csv', 'local_static_slope.csv', ...
    'static_json', 'local_static_slope.json', ...
    'static_png', 'local_static_slope.png', ...
    'comparison_csv', 'model_comparison.csv', ...
    'comparison_json', 'model_comparison.json', ...
    'comparison_png', 'model_comparison.png', ...
    'sha256', 'SHA256SUMS.txt');
end
