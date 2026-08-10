function paths = i6b4_paths()
%I6B4_PATHS Resolve repository outputs and non-normative runtime storage.
verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
config = ton_prospective_i6b4_config();
paths = struct();
paths.verification_dir = verificationDir;
paths.repo_root = repoRoot;
paths.results_dir = fullfile(repoRoot, 'results', 'ton_prospective_validation_i6b4');
paths.i6a_verification_dir = fullfile(repoRoot, 'verification', 'ton_code_only_vivado_cosim_i6a');
paths.i6a_results_dir = fullfile(repoRoot, 'results', 'ton_code_only_vivado_cosim_i6a');
paths.state_catalog = fullfile(paths.results_dir, 'prospective_state_catalog.csv');
paths.protocol_json = fullfile(paths.results_dir, 'prospective_validation_protocol_i6b4.json');
paths.protocol_md = fullfile(paths.results_dir, 'PROSPECTIVE_VALIDATION_PROTOCOL_I6B4.md');
paths.case_bank_dir = config.case_bank_root;
paths.temp_root = config.temp_root;
paths.model_name = 'four_phase_dcot_ton_cmd_vivado_cosim_i6a';
paths.runtime_model_dir = config.runtime_root;
paths.simulation_model_path = fullfile(paths.runtime_model_dir, [paths.model_name '.slx']);
paths.model_path = paths.simulation_model_path;
for path = string({paths.results_dir, paths.case_bank_dir, paths.temp_root, paths.runtime_model_dir})
    if ~isfolder(path), mkdir(path); end
end
end
