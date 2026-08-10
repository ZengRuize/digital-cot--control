function summary = analyze_test_paired_statistics_i6b3()
%ANALYZE_TEST_PAIRED_STATISTICS_I6B3 Return state-paired/bootstrap results.
i6b3_run_python_stage('compute'); summary=readtable(resultPath('test_paired_summary.csv'),TextType='string');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
