function config = ton_code_i6a_config()
%TON_CODE_I6A_CONFIG Frozen configuration for the i6A validation suite.

config = struct();
config.base_commit = '38d36a2ebe9d468a30531f18180d48c014ea3b8c';
config.expected_branch = 'research/ton-code-only-vivado-cosim-i6a';
config.logic_clock_hz = 240e6;
config.logic_sample_s = 1 / config.logic_clock_hz;
config.power_sample_s = 2e-9;
config.maximum_solver_step_s = 2e-9;
config.baseline_nq_ticks = 46;
config.baseline_ton_count_max = 44;
config.minimum_q_low_ticks = 21;
config.min_off_ticks_parameter = 20;
config.ocp_limit_A = 35;
config.projected_peak_limit_A = 34.5;
config.startup_reset_ticks = 8;
% The selected PI source model and its Vivado wrapper both use the true
% 1.000 V ADC code as the controller reference.  Keep the online voltage
% error feature tied to that implemented value; 4081 belongs to the older
% non-PI calibration and is not an effective reference for this model.
config.controller_vref_counts = 3932;
config.current_adc_counts_per_A = 205;
config.accumulator_threshold_counts = 2e6;
config.ton_codebook = [28 32 36 40 44 46 48 50 52 54];
config.ton_min = 28;
config.ton_max = 54;
config.up_hold_update_cycles = 2;
config.down_hold_update_cycles = 4;
config.gamma_u = 1;
config.block_opportunities = 0;
config.minimum_state_count = 168;
config.expected_state_count = 196;
config.expected_candidate_ton_count = 10;
config.minimum_pair_count = 1680;
config.expected_pair_count = 1960;
% The current frozen PI model uses this same 300 us initial settling window
% in the formal static Ton validation.  Earlier i5 snapshot timestamps near
% 80 us predate the Ki=20 source model and are not settled operating points.
config.transient_initial_settle_s = 0.3e-3;
config.event_start_relative_s = 2e-6;
config.stop_time_relative_s = 32e-6;
config.settling_band_V = 5e-3;
config.dead_time_s = 10e-9;
config.dead_time_numerical_tolerance_s = 2e-9;
config.state_catalog_source = fullfile('results', ...
    'transient_safety_dataset_i5', 'expanded_state_catalog.csv');
config.additional_mode_transitions = [ ...
    struct('id', 'T010_020', 'initial_A', 10, 'final_A', 20, ...
        'direction', 'UP', 'slew_A_per_us', 50, ...
        'nominal_mode', 'DCM'); ...
    struct('id', 'T021_030', 'initial_A', 21, 'final_A', 30, ...
        'direction', 'UP', 'slew_A_per_us', 50, ...
        'nominal_mode', 'BCM')];
config.safety_calibration_transition_groups = ...
    {'T020_080', 'T100_050'};
config.test_transition_group = 'T080_020';
config.ood_transition_group = 'T050_100';
config.objective_weights = struct( ...
    'peak_residual', 1.0, 'IAE', 0.8, 'settling', 0.4, ...
    'peak_current', 0.3, 'overlap', 0.2, ...
    'action_effort', 0.1);
config.minimum_peak_residual_normalizer_mV = 0.1;
config.minimum_IAE_normalizer_Vs = 1e-12;
config.minimum_settling_normalizer_s = 100e-9;
config.vivado_bin = 'E:\AMDDesignTools\Vivado\2023.1\bin';
config.source_native_model = ...
    'E:\Desktop\cot\four_phase_dcot_adc_full_pi_ton_ctrl_vivado_simulink.slx';
config.source_cosim_model = ...
    'E:\Desktop\cot\four_phase_dcot_adc_full_pi_ton_ctrl_vivado_cosim.slx';
end
