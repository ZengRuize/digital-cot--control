function config = ton_prospective_i6b4_config()
%TON_PROSPECTIVE_I6B4_CONFIG Frozen prospective validation constants.
config = struct();
config.schema_version = 'i6b4.config.v1';
config.base_commit = 'a270a52e1ee4a66dc879df5e596b0ab4250b7a2d';
config.protocol_commit_sha = 'cd586ef2358426c6c26b325f17e8e3d87941d1c2';
config.expected_branch = 'research/ton-prospective-validation-i6b4';
config.source_i6a_commit = '8649fe3ed9004bfe35f090819645f317d9f349ab';
config.random_seed = 20260810;
config.logic_clock_hz = 240e6;
config.logic_sample_s = 1 / config.logic_clock_hz;
config.power_sample_s = 2e-9;
config.maximum_solver_step_s = 2e-9;
config.windows_ticks = [0 16];
config.baseline_nq = 46;
config.ton_codebook = [28 32 36 40 44 46 48 50 52 54];
config.ton_min = min(config.ton_codebook);
config.ton_max = max(config.ton_codebook);
config.minimum_q_low_ticks = 21;
config.ocp_limit_A = 35;
config.projected_peak_limit_A = 34.5;
config.dead_time_s = 10e-9;
config.dead_time_numerical_tolerance_s = 2e-9;
config.settling_band_V = 5e-3;
config.event_start_relative_s = 2e-6;
config.stop_time_relative_s = 32e-6;
config.transient_initial_settle_s = 0.3e-3;
config.objective_weights = struct( ...
    'peak_residual', 1.0, 'IAE', 0.8, 'settling', 0.4, ...
    'peak_current', 0.3, 'overlap', 0.2, ...
    'action_effort', 0.1);
config.minimum_peak_residual_normalizer_mV = 0.1;
config.minimum_IAE_normalizer_Vs = 1e-12;
config.minimum_settling_normalizer_s = 100e-9;
config.expected_family_count = 6;
config.expected_states_per_family = 14;
config.expected_state_count = 84;
config.expected_pair_count = 1680;
config.smoke_codes = [28 46 54];
config.smoke_windows = [0 16];
config.bootstrap_repetitions = 10000;
config.primary_min_family_wins = 4;
config.primary_worst_family_delta_max = 0.05;
config.vivado_bin = 'E:\AMDDesignTools\Vivado\2023.1\bin';
config.case_bank_root = 'E:\DigitalCOTCache\i6b4\case_bank';
config.temp_root = 'F:\DigitalCOTTemp\zengruize\i6b4_runtime';
config.runtime_root = 'E:\DigitalCOTCache\i6b4\runtime_5CB6DE33021C8BC2';
config.i6a_verified_runtime_source_root = ...
    'C:\Users\zengruize\Documents\design\work\design_i6a';
config.combined_wizard_content_key = '5CB6DE33021C8BC2';
config.expected_model_sha256 = ...
    '0273D1FC9A4E8BFB8D560C6A6BBC873D5F2819BC026FCEB3667A153C55636DFF';
config.expected_combined_model_sha256 = ...
    '473A68A20D8D654C5A9A05641696437985E0696D28347CF281A0792600B3D711';
end
