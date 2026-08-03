function paths = i6a_paths()
%I6A_PATHS Resolve repository and i6A evidence directories.

verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));

paths = struct();
paths.verification_dir = verificationDir;
paths.repo_root = repoRoot;
paths.project_root = repoRoot;
paths.results_dir = fullfile(repoRoot, 'results', ...
    'ton_code_only_vivado_cosim_i6a');
paths.case_bank_dir = fullfile(paths.results_dir, 'case_bank');
paths.rtl_dir = fullfile(verificationDir, 'rtl');
paths.vivado_dir = fullfile(verificationDir, 'vivado');
paths.generated_dir = fullfile(verificationDir, 'generated');

ensureDirectory(paths.results_dir);
ensureDirectory(paths.case_bank_dir);
ensureDirectory(paths.generated_dir);
end

function ensureDirectory(path)
if ~isfolder(path)
    mkdir(path);
end
end
