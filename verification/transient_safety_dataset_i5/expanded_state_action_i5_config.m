function config = expanded_state_action_i5_config()
%EXPANDED_STATE_ACTION_I5_CONFIG Frozen F-I research configuration.

i5 = transient_i5_config();
addpath(fullfile(i5.project_root, 'verification', ...
    'transient_supervisor_policy_i4'));
i4Online = online_supervisor_i4_config();
i4StateAction = state_action_i4_config();

config = struct();
config.schema_version = ...
    'transient-safety-dataset-i5-expanded-config-v1';
config.model_name = 'four_phase_dcot_supervisor_harness_i4';
config.model_path = fullfile(i5.generated_dir, ...
    [config.model_name '.slx']);
config.model_init_path = fullfile(i5.generated_dir, ...
    'init_four_phase_dcot.m');
config.root_inport_order = i4Online.root_inport_order;
config.snapshot_suffixes = { ...
    'S0_B1', 'S0_B2', 'S0_B3', 'S0_B4', ...
    'S1_B1', 'S1_B2', 'S1_B3', 'S1_B4', ...
    'S2_B1', 'S2_B2', 'S2_B3', ...
    'S3_B4', 'S4_B1', 'S4_B4'};
config.smoke_snapshot_suffixes = {'S0_B1'};
config.transitions = i4StateAction.transitions;
config.slew_A_per_us = [10 50 100];
config.smoke_slew_A_per_us = 100;
config.expected_state_count = 168;
config.expected_controllable_state_count = 126;
config.expected_boundary_state_count = 42;
config.expected_pair_count = 1680;
config.expected_robust_safe_pair_count = 756;
config.expected_token_count = 10;
config.logic_sample_s = i4Online.logic_sample_s;
config.update_sample_s = i4Online.update_sample_s;
config.adc_sample_s = i4Online.adc_sample_s;
config.physical_step_s = i4Online.physical_step_s;
config.event_start_relative_s = i4Online.event_start_relative_s;
config.stop_time_relative_s = i4Online.stop_time_relative_s;
config.accumulator_full_scale_counts = ...
    i4Online.accumulator_full_scale_counts;
config.q_high_baseline_ticks = 46;
config.minimum_q_low_ticks = 21;
config.projected_peak_limit_A = i4Online.projected_peak_limit_A;
config.ocp_limit_A = i4Online.ocp_limit_A;
config.current_adc_counts_per_A = 205;
config.projected_peak_limit_counts = ...
    config.projected_peak_limit_A * ...
    config.current_adc_counts_per_A;
config.ocp_limit_counts = config.ocp_limit_A * ...
    config.current_adc_counts_per_A;
config.dead_time_s = i4Online.dead_time_s;
config.dead_time_numerical_tolerance_s = ...
    i4Online.dead_time_numerical_tolerance_s;
config.vin_V = 12;
config.vout_nominal_V = 1;
config.inductance_H = 200e-9;
config.simulation_batch_size = 8;
config.oracle_mode_code = uint8(1);
config.disabled_mode_code = uint8(0);
config.trigger_threshold_counts = ...
    i4Online.trigger_threshold_counts;
config.trigger_initialization_ticks = ...
    i4Online.trigger_initialization_ticks;
config.boundary_transition_id = 'T050_100';
config.baseline_token_id = 'T00_BASELINE';
config.fallback_token_id = 'T09_FALLBACK';
config.case_bank_normative = false;
config.snapshot_bank_normative = false;
config.rejected_pair_policy = ...
    'ROBUST_MASK_REJECTED_NO_SWITCH_LEVEL_SIMULATION';
config.intermediate_slew_bound_method = ...
    'log-slew linear interpolation between frozen i3 10/100 A-per-us bounds';
config.domain_rule = [ ...
    'Baseline OCP is taken from exact frozen i3 traces for 10/100 A/us; ' ...
    '50 A/us is bracketed by the two frozen endpoints. A state is an ' ...
    'OCP boundary if either bracket endpoint is unsafe. Otherwise it is ' ...
    'controllable only when a robust-safe token exists.'];
config.robust_mask_rule = [ ...
    'frozen i4 analytic safety projection AND direction compatibility ' ...
    'AND frozen i5-E one-sided current UCB below 34.5 A AND ' ...
    'CONTROLLABLE_DOMAIN; UCB can only remove tokens'];
config.frozen_semantics = i5.frozen_semantics;
end
