function data = build_advantage_targets_i6b3()
%BUILD_ADVANTAGE_TARGETS_I6B3 Build true fixed46 and state-centered labels.
i6b3_run_python_stage('compute');
data = readtable(resultPath('advantage_training_dataset.csv'), ...
    TextType='string', VariableNamingRule='preserve');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
