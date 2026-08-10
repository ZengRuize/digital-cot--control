function config = ton_advantage_ranking_i6b3_config()
%TON_ADVANTAGE_RANKING_I6B3_CONFIG Frozen i6B-3 scientific configuration.
config = struct();
config.schema_version = 'i6b3.config.v1';
config.base_commit = '8c180dc1e1172edbc035c54d349a750a5b80a265';
config.expected_branch = 'research/ton-advantage-ranking-i6b3';
config.windows_ticks = [0 16];
config.logic_clock_hz = 240e6;
config.logic_sample_s = 1 / config.logic_clock_hz;
config.power_sample_s = 2e-9;
config.baseline_nq = 46;
config.minimum_q_low_ticks = 21;
config.ocp_limit_A = 35;
config.projected_peak_limit_A = 34.5;
config.ton_codebook = [28 32 36 40 44 46 48 50 52 54];
config.random_seed = 20260810;
config.bootstrap_repetitions = 10000;
config.outer_cv = 'Leave-One-Transition-Group-Out';
config.trigger_mode = 'ORACLE_ALIGNED_DIAGNOSTIC';
config.deployable_trigger_proven = false;
config.allowed_output_roots = ["verification/ton_advantage_ranking_i6b3"; ...
    "results/ton_advantage_ranking_i6b3"];
end
