function paths = i6b2_paths()
%I6B2_PATHS Resolve frozen inputs and i6B-2 outputs.

verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
paths = struct();
paths.repo_root = repoRoot;
paths.verification_dir = verificationDir;
paths.results_dir = fullfile(repoRoot, 'results', ...
    'ton_value_learning_i6b2');
paths.report_results_dir = fullfile(repoRoot, 'results', ...
    'ton_results_report_i6b2');
paths.i6a_results_dir = fullfile(repoRoot, 'results', ...
    'ton_code_only_vivado_cosim_i6a');
paths.i6b0_results_dir = fullfile(repoRoot, 'results', ...
    'ton_value_learning_i6b');
paths.i6b1_results_dir = fullfile(repoRoot, 'results', ...
    'ton_post_trigger_i6b1');
paths.figure_dir = fullfile(paths.results_dir, 'figures');
if ~isfolder(paths.results_dir), mkdir(paths.results_dir); end
if ~isfolder(paths.figure_dir), mkdir(paths.figure_dir); end
end
