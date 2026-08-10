function data = analyze_nearest_neighbor_generalization_i6b3()
%ANALYZE_NEAREST_NEIGHBOR_GENERALIZATION_I6B3 Return distance/regret evidence.
i6b3_run_python_stage('compute'); data=readtable(resultPath('nearest_neighbor_distance_generalization.csv'),TextType='string');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
