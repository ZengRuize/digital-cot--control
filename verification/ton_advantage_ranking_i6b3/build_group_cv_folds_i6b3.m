function folds = build_group_cv_folds_i6b3()
%BUILD_GROUP_CV_FOLDS_I6B3 Return frozen TRAIN LOGO fold manifest.
i6b3_run_python_stage('compute'); folds=readtable(resultPath('group_cv_fold_manifest.csv'),TextType='string');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
