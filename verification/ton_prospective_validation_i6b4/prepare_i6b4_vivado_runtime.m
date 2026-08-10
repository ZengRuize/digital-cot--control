function report = prepare_i6b4_vivado_runtime(options)
%PREPARE_I6B4_VIVADO_RUNTIME Refresh an isolated verified XSim runtime.
arguments, options.Force (1,1) logical = false, end
config = ton_prospective_i6b4_config(); paths = i6b4_paths();
sourceRoot = config.i6a_verified_runtime_source_root;
[headStatus, sourceHead] = system(sprintf('git -C "%s" rev-parse HEAD', sourceRoot));
assert(headStatus == 0 && strcmp(strtrim(sourceHead), config.source_i6a_commit), ...
    'i6b4:RuntimeSourceCommitMismatch');
sourceGenerated = fullfile(sourceRoot, 'verification', 'ton_code_only_vivado_cosim_i6a', 'generated');
sourceWizard = fullfile(sourceGenerated, 'combined_wizard_work', ...
    ['wizard_' config.combined_wizard_content_key]);
assert(isfolder(sourceWizard), 'i6b4:VerifiedXsimCacheMissing', ...
    'Verified i6A XSim wizard cache is missing.');
if options.Force && isfolder(paths.runtime_model_dir), rmdir(paths.runtime_model_dir, 's'); end
if ~isfolder(paths.runtime_model_dir), mkdir(paths.runtime_model_dir); end
copyNames = [string(paths.model_name) + '.slx'; "vivado_combined_cosim_block.slx"; ...
    "init_four_phase_dcot_adc.m"; "init_four_phase_dcot.m"];
for index = 1:numel(copyNames)
    source = fullfile(sourceGenerated, copyNames(index));
    destination = fullfile(paths.runtime_model_dir, copyNames(index));
    assert(isfile(source), 'i6b4:RuntimeSourceMissing', '%s', source);
    if ~isfile(destination) || ~strcmpi(i6b4_sha256_file(source), i6b4_sha256_file(destination))
        copyfile(source, destination, 'f');
    end
end
destinationWizard = fullfile(paths.runtime_model_dir, 'combined_wizard_work', ...
    ['wizard_' config.combined_wizard_content_key]);
if isfolder(destinationWizard), rmdir(destinationWizard, 's'); end
parent = fileparts(destinationWizard); if ~isfolder(parent), mkdir(parent); end
copyfile(sourceWizard, destinationWizard);
modelHash = i6b4_sha256_file(paths.simulation_model_path);
combinedHash = i6b4_sha256_file(fullfile(paths.runtime_model_dir, 'vivado_combined_cosim_block.slx'));
xsimDir = fullfile(destinationWizard, 'hdlverifier_wizard_project', 'wizprj.sim', 'sim_1', 'behav', 'xsim');
pass = strcmpi(modelHash, config.expected_model_sha256) && ...
    strcmpi(combinedHash, config.expected_combined_model_sha256) && isfolder(xsimDir);
report = struct('schema_version', 'i6b4.vivado_runtime.v1', ...
    'execution_status', ternary(pass, 'PASS', 'IMPLEMENTATION_FAIL'), ...
    'first_execution_failure', ternary(pass, 'NONE', 'VIVADO_RUNTIME_IDENTITY_MISMATCH'), ...
    'source_commit', strtrim(sourceHead), 'runtime_model_sha256', modelHash, ...
    'runtime_combined_model_sha256', combinedHash, 'runtime_model_dir', paths.runtime_model_dir, ...
    'xsim_directory', xsimDir, 'non_normative_cache', true, 'pass', pass);
i6b4_write_json(fullfile(paths.results_dir, 'vivado_runtime_cache_i6b4.json'), report);
assert(pass, 'i6b4:VivadoRuntimeGateFail', ...
    'Isolated i6B-4 Vivado runtime identity gate failed.');
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
