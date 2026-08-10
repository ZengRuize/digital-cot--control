function report = prepare_i6b1_vivado_runtime(options)
%PREPARE_I6B1_VIVADO_RUNTIME Materialize a verified non-normative XSim cache.

arguments
    options.Force (1, 1) logical = false
end

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
sourceRoot = config.i6a_verified_runtime_source_root;
[headStatus, sourceHead] = system(sprintf( ...
    'git -C "%s" rev-parse HEAD', sourceRoot));
[treeStatus, sourceTree] = system(sprintf( ...
    'git -C "%s" rev-parse HEAD:verification/ton_code_only_vivado_cosim_i6a', ...
    sourceRoot));
sourceHead = strtrim(string(sourceHead));
sourceTree = strtrim(string(sourceTree));
assert(headStatus == 0 && ...
    sourceHead == string(config.source_i6a_commit), ...
    'i6b1:RuntimeSourceCommitMismatch', ...
    'Verified i6A runtime source checkout is not at the frozen commit.');
assert(treeStatus == 0 && ...
    sourceTree == config.expected_protected_tree_sha1(3), ...
    'i6b1:RuntimeSourceTreeMismatch', ...
    'Verified i6A runtime source tree does not match the frozen tree.');

sourceGenerated = fullfile(sourceRoot, 'verification', ...
    'ton_code_only_vivado_cosim_i6a', 'generated');
sourceWizard = fullfile(sourceGenerated, 'combined_wizard_work', ...
    ['wizard_' config.combined_wizard_content_key]);
sourceXsim = fullfile(sourceWizard, 'hdlverifier_wizard_project', ...
    'wizprj.sim', 'sim_1', 'behav', 'xsim');
assert(isfolder(sourceXsim), 'i6b1:VerifiedXsimCacheMissing', ...
    'The frozen i6A verified XSim runtime cache is missing.');

copyNames = [string(paths.model_name) + '.slx'; ...
    "vivado_combined_cosim_block.slx"; ...
    "init_four_phase_dcot_adc.m"; "init_four_phase_dcot.m"];
if options.Force && isfolder(paths.runtime_model_dir)
    rmdir(paths.runtime_model_dir, 's');
end
if ~isfolder(paths.runtime_model_dir), mkdir(paths.runtime_model_dir); end
for index = 1:numel(copyNames)
    source = fullfile(sourceGenerated, copyNames(index));
    destination = fullfile(paths.runtime_model_dir, copyNames(index));
    assert(isfile(source), 'i6b1:RuntimeSourceFileMissing', ...
        'Missing verified runtime source file: %s', source);
    if ~isfile(destination) || ...
            ~strcmpi(i6b1_sha256_file(source), ...
            i6b1_sha256_file(destination))
        copyfile(source, destination, 'f');
    end
end
destinationWizard = fullfile(paths.runtime_model_dir, ...
    'combined_wizard_work', ...
    ['wizard_' config.combined_wizard_content_key]);
% XSim updates logs and generated launch metadata while it runs.  Refresh
% the small non-normative cache from the verified frozen checkout at every
% MATLAB process boundary, then hash it before simulation starts.
if isfolder(destinationWizard), rmdir(destinationWizard, 's'); end
parent = fileparts(destinationWizard);
if ~isfolder(parent), mkdir(parent); end
copyfile(sourceWizard, destinationWizard);

runtimeModelHash = i6b1_sha256_file(paths.simulation_model_path);
runtimeCombinedHash = i6b1_sha256_file(fullfile( ...
    paths.runtime_model_dir, 'vivado_combined_cosim_block.slx'));
sourceWizardHash = directoryContentHash(sourceWizard);
runtimeWizardHash = directoryContentHash(destinationWizard);
runtimeXsim = fullfile(destinationWizard, ...
    'hdlverifier_wizard_project', 'wizprj.sim', ...
    'sim_1', 'behav', 'xsim');
executionPass = strcmpi(runtimeModelHash, ...
    config.expected_model_sha256) && ...
    strcmpi(runtimeCombinedHash, ...
    config.expected_combined_model_sha256) && ...
    strcmpi(sourceWizardHash, runtimeWizardHash) && ...
    isfolder(runtimeXsim);

report = struct();
report.schema_version = 'i6b1.vivado_runtime_cache.v1';
report.execution_status = ternary(executionPass, ...
    'PASS', 'IMPLEMENTATION_FAIL');
report.first_execution_failure = ternary(executionPass, 'NONE', ...
    'VIVADO_RUNTIME_CACHE_IDENTITY_MISMATCH');
report.non_normative_cache = true;
report.source_checkout = sourceRoot;
report.source_commit = char(sourceHead);
report.source_tree_sha1 = char(sourceTree);
report.runtime_model_dir = paths.runtime_model_dir;
report.runtime_model_sha256 = runtimeModelHash;
report.runtime_combined_model_sha256 = runtimeCombinedHash;
report.source_wizard_directory_sha256 = sourceWizardHash;
report.runtime_wizard_directory_sha256 = runtimeWizardHash;
report.xsim_directory = runtimeXsim;
report.generated_utc = utcNow();
report.pass = executionPass;
i6b1_write_json(fullfile(paths.results_dir, ...
    'vivado_runtime_cache_i6b1.json'), report);
fprintf('I6B1_VIVADO_RUNTIME_CACHE=%s\n', report.execution_status);
assert(executionPass, 'i6b1:VivadoRuntimeCacheFail', ...
    'Verified non-normative Vivado runtime cache preparation failed.');
end

function digest = directoryContentHash(root)
files = dir(fullfile(root, '**', '*'));
files = files(~[files.isdir]);
relative = strings(numel(files), 1);
hashes = strings(numel(files), 1);
for index = 1:numel(files)
    absolute = fullfile(files(index).folder, files(index).name);
    relative(index) = normalizePath(erase(string(absolute), ...
        string(root) + filesep));
    hashes(index) = string(i6b1_sha256_file(absolute));
end
[relative, order] = sort(relative);
hashes = hashes(order);
payload = join(relative + "  " + hashes, newline);
digest = sha256Text(payload);
end

function text = normalizePath(path)
text = replace(string(path), filesep, '/');
end

function digest = sha256Text(text)
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(typecast(unicode2native(char(text), 'UTF-8'), 'int8'));
raw = typecast(engine.digest(), 'uint8');
digest = upper(reshape(dec2hex(raw, 2).', 1, []));
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
