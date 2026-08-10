function summary = analyze_group_robustness_i6b3()
%ANALYZE_GROUP_ROBUSTNESS_I6B3 Return transition-group LOGO summary.
i6b3_run_python_stage('compute'); summary=readtable(resultPath('group_cv_summary.csv'),TextType='string');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
