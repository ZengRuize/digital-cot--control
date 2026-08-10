function paths = i6b1_paths()
%I6B1_PATHS Resolve frozen inputs, outputs, and non-normative E: cache.

verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
config = ton_post_trigger_i6b1_config();
paths = struct();
paths.verification_dir = verificationDir;
paths.repo_root = repoRoot;
paths.results_dir = fullfile(repoRoot, 'results', ...
    'ton_post_trigger_i6b1');
paths.i6a_verification_dir = fullfile(repoRoot, 'verification', ...
    'ton_code_only_vivado_cosim_i6a');
paths.i6a_results_dir = fullfile(repoRoot, 'results', ...
    'ton_code_only_vivado_cosim_i6a');
paths.i6b0_results_dir = fullfile(repoRoot, 'results', ...
    'ton_value_learning_i6b');
paths.generated_dir = fullfile(paths.i6a_verification_dir, 'generated');
paths.model_name = 'four_phase_dcot_ton_cmd_vivado_cosim_i6a';
paths.model_path = fullfile(paths.generated_dir, [paths.model_name '.slx']);
paths.combined_model_path = fullfile(paths.generated_dir, ...
    'vivado_combined_cosim_block.slx');
paths.wizard_manifest = fullfile(paths.i6a_results_dir, ...
    'combined_cosim_wizard_manifest.json');
paths.state_catalog = fullfile(paths.i6a_results_dir, ...
    'ton_state_catalog.csv');
paths.i6a_matrix = fullfile(paths.i6a_results_dir, ...
    'expanded_ton_state_action_matrix.csv');
paths.i6a_decision_pairs = fullfile(paths.i6a_results_dir, ...
    'ton_decision_pairs.csv');
paths.i6a_state_summary = fullfile(paths.i6a_results_dir, ...
    'ton_state_summary.csv');
paths.i6a_safe_mask = fullfile(paths.i6a_results_dir, ...
    'ton_robust_safe_mask.csv');
paths.i6a_split_manifest = fullfile(paths.i6a_results_dir, ...
    'ton_split_manifest.json');
paths.i6b0_summary = fullfile(paths.i6b0_results_dir, ...
    'ton_causal_identifiability_summary_i6b.json');
paths.case_bank_dir = config.i6b1_case_bank_root;
paths.temp_root = config.i6b1_temp_root;
paths.runtime_model_dir = fullfile(config.i6b1_case_bank_root, ...
    ['runtime_' config.combined_wizard_content_key]);
paths.simulation_model_path = fullfile(paths.runtime_model_dir, ...
    [paths.model_name '.slx']);

ensureDirectory(paths.results_dir);
ensureDirectory(paths.case_bank_dir);
ensureDirectory(paths.temp_root);
end

function ensureDirectory(path)
if ~isfolder(path)
    mkdir(path);
end
end
