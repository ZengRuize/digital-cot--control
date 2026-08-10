function summary = build_ranking_pairs_i6b3()
%BUILD_RANKING_PAIRS_I6B3 Build safe-only within-state Ton pairs.
i6b3_run_python_stage('compute'); summary = readJson('ranking_training_dataset_summary.json');
end
function v=readJson(n),p=resultPath(n);v=jsondecode(fileread(p));end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
