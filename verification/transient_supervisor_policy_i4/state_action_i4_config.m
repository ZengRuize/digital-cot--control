function config = state_action_i4_config()
%STATE_ACTION_I4_CONFIG Frozen E-stage design and safety criteria.

config = struct();
config.schema_version = ...
    'transient-supervisor-policy-i4-state-action-config-v1';
config.snapshot_suffixes = {'S0_B1', 'S1_B2', 'S2_B3', ...
    'S3_B4', 'S4_B4'};
config.transitions = [ ...
    struct('id', 'T020_080', 'initial_A', 20, 'final_A', 80, ...
        'direction', 'UP'); ...
    struct('id', 'T050_100', 'initial_A', 50, 'final_A', 100, ...
        'direction', 'UP'); ...
    struct('id', 'T080_020', 'initial_A', 80, 'final_A', 20, ...
        'direction', 'DOWN'); ...
    struct('id', 'T100_050', 'initial_A', 100, 'final_A', 50, ...
        'direction', 'DOWN')];
config.slew_A_per_us = [10 100];
config.expected_base_state_count = 40;
config.expected_token_count = 10;
config.expected_pair_count = 400;
config.smoke_snapshot_suffixes = {'S0_B1'};
config.smoke_slew_A_per_us = 10;
config.logic_sample_s = 1 / 240e6;
config.update_sample_s = 5 / 240e6;
config.adc_sample_s = 40e-9;
config.physical_step_s = 2e-9;
config.event_start_relative_s = 2e-6;
config.stop_time_relative_s = 32e-6;
config.accumulator_full_scale_counts = 2e6;
config.q_high_baseline_ticks = 46;
config.minimum_q_low_ticks = 21;
config.projected_peak_limit_A = 34.5;
config.ocp_limit_A = 35;
config.ocp_boundary_margin_A = 5;
config.vin_V = 12;
config.vout_nominal_V = 1;
config.inductance_H = 200e-9;
config.dead_time_s = 10e-9;
config.dead_time_numerical_tolerance_s = 2e-9;
config.baseline_vout_tolerance_V = 0;
config.baseline_current_tolerance_A = 0;
config.baseline_time_tolerance_s = 1e-15;
config.simulation_batch_size = 8;
config.fallback_alias_requires_baseline_equivalence = true;
config.case_bank_normative = false;
config.unsafe_pair_policy = 'REJECTED_BY_SAFETY_NO_SIMULATION';
config.interface_bypass_is_stop_condition = true;
config.posthoc_safety_failure_is_scientific_failure = true;
config.state_group_definition = ...
    'snapshot_case_id + transition_id; both slew derivatives remain grouped';
end
