function summary = run_transient_safety_dataset_i5(varargin)
%RUN_TRANSIENT_SAFETY_DATASET_I5 Execute the gated i5 research workflow.

parser = inputParser;
parser.FunctionName = mfilename;
addParameter(parser, 'Smoke', false, @isScalarLogicalLike);
addParameter(parser, 'ForceRerun', false, @isScalarLogicalLike);
addParameter(parser, 'RunRegression', true, @isScalarLogicalLike);
addParameter(parser, 'Finalize', true, @isScalarLogicalLike);
parse(parser, varargin{:});
smoke = logical(parser.Results.Smoke);
forceRerun = logical(parser.Results.ForceRerun);
runRegression = logical(parser.Results.RunRegression);
finalize = logical(parser.Results.Finalize);
assert(~smoke || ~runRegression, ...
    'TransientI5:RunnerSmokeRegression', ...
    'Smoke mode must not run the final full regression.');
assert(~smoke || ~finalize, ...
    'TransientI5:RunnerSmokeFinalize', ...
    'Smoke mode must not publish the final normative report.');

i5 = transient_i5_config();
addpath(i5.verification_dir);
audit_protected_tree_i5;
validate_i4_fresh_replay_i5('Smoke', smoke, ...
    'ForceRerun', forceRerun);
validate_stateful_trigger_i5;
validate_safety_closure_i5;
validate_expanded_state_action_i5('Smoke', smoke, ...
    'ForceRerun', forceRerun, 'Resume', true);
validate_policy_baselines_i5('Smoke', smoke);
validate_online_supervisor_i5('Smoke', smoke, ...
    'ForceRerun', forceRerun, 'Resume', true);
if runRegression
    command = sprintf( ...
        'pwsh -NoProfile -File "%s"', fullfile( ...
        i5.verification_dir, 'run_final_full_regression_i5.ps1'));
    [status, output] = system(command, '-echo');
    assert(status == 0, 'TransientI5:RunnerRegression', ...
        'Final full regression failed:\n%s', output);
end
summary = build_training_ready_datasets_i5('Smoke', smoke);
if finalize
    summary = finalize_transient_safety_dataset_i5;
end
end

function tf = isScalarLogicalLike(value)
tf = isscalar(value) && (islogical(value) || isnumeric(value));
end
