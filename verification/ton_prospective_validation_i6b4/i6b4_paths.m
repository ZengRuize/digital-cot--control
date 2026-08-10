function paths = i6b4_paths()
%I6B4_PATHS Resolve repository outputs and non-normative runtime storage.
verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
config = ton_prospective_i6b4_config();
paths = struct();
paths.verification_dir = verificationDir;
paths.repo_root = repoRoot;
paths.results_dir = fullfile(repoRoot, 'results', 'ton_prospective_validation_i6b4');
paths.state_catalog = fullfile(paths.results_dir, 'prospective_state_catalog.csv');
paths.protocol_json = fullfile(paths.results_dir, 'prospective_validation_protocol_i6b4.json');
paths.protocol_md = fullfile(paths.results_dir, 'PROSPECTIVE_VALIDATION_PROTOCOL_I6B4.md');
paths.case_bank_dir = config.case_bank_root;
paths.temp_root = config.temp_root;
paths.model_name = 'four_phase_dcot_ton_cmd_vivado_cosim_i6a';
paths.simulation_model_path = fullfile(config.i6b1_runtime_root, [paths.model_name '.slx']);
for path = string({paths.results_dir, paths.case_bank_dir, paths.temp_root})
    if ~isfolder(path), mkdir(path); end
end
end
