function states = evaluate_safe_policy_i6b3()
%EVALUATE_SAFE_POLICY_I6B3 Return safe-projected final policy decisions.
i6b3_run_python_stage('compute'); states=readtable(resultPath('final_policy_state_results.csv'),TextType='string');
assert(all(states.false_safe==0),'i6b3:FalseSafe','false-safe selection detected.');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
