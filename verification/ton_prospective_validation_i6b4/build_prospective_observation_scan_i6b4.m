function report = build_prospective_observation_scan_i6b4(options)
%BUILD_PROSPECTIVE_OBSERVATION_SCAN_I6B4 Extract frozen P0/P16 features.
arguments
    options.Smoke (1,1) logical = false
    options.Force (1,1) logical = false
    options.AggregateOnly (1,1) logical = false
end
audit_i6a_i6b0_protected_inputs_i6b4();
prepare_i6b4_vivado_runtime();
[name, generatedPath, generatedHash] = ...
    materialize_i6b4_observation_runner();
generatedDir = fileparts(generatedPath); addpath(generatedDir);
cleanup = onCleanup(@() rmpath(generatedDir)); %#ok<NASGU>
report = feval(name, Smoke=options.Smoke, Force=options.Force, ...
    AggregateOnly=options.AggregateOnly);
report.protocol_commit_sha = ton_prospective_i6b4_config().protocol_commit_sha;
report.protocol_mutation_count = 0;
report.generated_runner_sha256 = generatedHash;
report.scientific_protocol_unchanged = true;
paths = i6b4_paths();
suffix = ternary(options.Smoke, '_smoke', '');
i6b4_write_json(fullfile(paths.results_dir, ...
    ['prospective_observation_scan' suffix '.json']), report);
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
