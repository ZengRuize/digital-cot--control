function report = run_prospective_matrix_i6b4(options)
%RUN_PROSPECTIVE_MATRIX_I6B4 Run resumable real Vivado prospective pairs.
arguments
    options.Smoke (1,1) logical = false
    options.ForcePairs (1,1) logical = false
    options.AggregateOnly (1,1) logical = false
    options.MaximumPairs (1,1) double {mustBeInteger,mustBeNonnegative} = 0
end
config = ton_prospective_i6b4_config();
audit_i6a_i6b0_protected_inputs_i6b4();
prepare_i6b4_vivado_runtime();
[name, generatedPath, generatedHash] = materialize_i6b4_matrix_runner();
generatedDir = fileparts(generatedPath); addpath(generatedDir);
cleanup = onCleanup(@() rmpath(generatedDir)); %#ok<NASGU>
report = feval(name, Smoke=options.Smoke, ForcePairs=options.ForcePairs, ...
    AggregateOnly=options.AggregateOnly, MaximumPairs=options.MaximumPairs);
report.protocol_commit_sha = config.protocol_commit_sha;
report.protocol_mutation_count = 0;
report.generated_runner_sha256 = generatedHash;
report.scientific_protocol_unchanged = true;
paths = i6b4_paths();
suffix = ternary(options.Smoke, '_smoke', '');
i6b4_write_json(fullfile(paths.results_dir, ['prospective_matrix_summary' suffix '.json']), report);
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
