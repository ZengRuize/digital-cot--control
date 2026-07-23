function config = event_phase_i4_config()
%EVENT_PHASE_I4_CONFIG A-priori B-stage matching/model configuration.
%   These values are signed before the first B-stage smoke run.

config = struct();
config.schema_version = 'transient-supervisor-policy-i4-event-phase-config-v1';
config.feature_sample_policy = ...
    'last sample at or before t_load_command; only reachable i3 traces';
config.physical_feature_names = { ...
    'Vout', 'iL1', 'iL2', 'iL3', 'iL4', 'iSum', 'u'};
config.physical_feature_scales = [2e-3, 2, 2, 2, 2, 2, 2.5e5];
config.maximum_normalized_physical_distance = 1.0;
config.event_distance_definition = [ ...
    'RMS distance of FSM one-hot, accumulator/next-threshold fractions, ' ...
    'Q bits, Q-age/46, capped off-age/21 and M-code/20'];
config.minimum_normalized_event_distance = 0.25;
config.minimum_matched_pair_count = 16;
config.maximum_case_reuse_per_match_group = 1;
config.accumulator_threshold_counts = 2e6;
config.q_high_ticks = 46;
config.minimum_q_low_ticks = 21;
config.M_code_scale = 20;
config.cv_fold_count = 5;
config.cv_group_definition = 'source snapshot_case_id + transition_id';
config.cv_seed = 20260718;
config.predictor_latent_dimension = 6;
config.predictor_parameter_budget = 7;
config.ridge_lambda = 1e-6;
config.bootstrap_seed = 20260719;
config.matching_policy = [ ...
    'within exact transition/direction/slew/initial/final group; ' ...
    'eligible pairs sorted by physical distance ascending then event ' ...
    'distance descending; greedy no-reuse matching'];
end
