function report = validate_i6b3()
%VALIDATE_I6B3 Validate scientific outputs, safety, leakage, and protected trees.
config=ton_advantage_ranking_i6b3_config();
verificationDir=fileparts(mfilename('fullpath')); repoRoot=fileparts(fileparts(verificationDir));
outDir=fullfile(repoRoot,'results','ton_advantage_ranking_i6b3');
required=["frozen_input_audit.json";"model_selection_protocol.json"; ...
    "group_cv_fold_manifest.csv";"group_cv_metrics.csv";"group_cv_summary.csv"; ...
    "advantage_training_dataset.csv";"ranking_training_dataset_summary.json"; ...
    "model_registry_i6b3.json";"model_predictions_i6b3.csv";"model_metrics_i6b3.csv"; ...
    "test_statewise_regret_delta.csv";"test_cluster_bootstrap.json"; ...
    "nearest_neighbor_distance_generalization.csv";"physics_residual_mode_analysis.csv"; ...
    "window_robust_comparison.csv";"ton_advantage_ranking_summary.json"; ...
    "TON_ADVANTAGE_RANKING_REPORT_I6B3.md";"figures_manifest_i6b3.json"];
missing=required(~arrayfun(@(n)isfile(fullfile(outDir,n)),required));
audit=jsondecode(fileread(fullfile(outDir,'frozen_input_audit.json')));
summary=jsondecode(fileread(fullfile(outDir,'ton_advantage_ranking_summary.json')));
protocol=jsondecode(fileread(fullfile(outDir,'model_selection_protocol.json')));
figures=jsondecode(fileread(fullfile(outDir,'figures_manifest_i6b3.json')));
states=readtable(fullfile(outDir,'final_policy_state_results.csv'),TextType='string');
falseSafe=sum(states.false_safe); learned=startsWith(states.model,"M");
ood=states(states.split=="OOD" & learned,:);
oodPass=all(groupsummary(ood,{'window_ticks','model'},'sum','abstain').sum_abstain==42);
folds=readtable(fullfile(outDir,'group_cv_fold_manifest.csv'),TextType='string');
foldPass=height(folds)==8 && all(groupsummary(folds,'window_ticks').GroupCount==4);
old=pwd;cleanup=onCleanup(@()cd(old)); %#ok<NASGU>
cd(repoRoot); [status,branch]=system('git branch --show-current'); assert(status==0);branch=strtrim(branch);
protected=["model";"rtl";"verification/ton_code_only_vivado_cosim_i6a"; ...
    "results/ton_code_only_vivado_cosim_i6a";"verification/ton_value_learning_i6b"; ...
    "results/ton_value_learning_i6b";"verification/ton_post_trigger_i6b1"; ...
    "results/ton_post_trigger_i6b1";"verification/ton_results_report_i6b2"; ...
    "results/ton_results_report_i6b2";"verification/ton_value_learning_i6b2"; ...
    "results/ton_value_learning_i6b2"];
quoted=join('"'+protected+'"',' ');[status,diffText]=system(sprintf('git diff --name-only %s -- %s',config.base_commit,quoted));assert(status==0);
protectedDiff=splitlines(strip(string(diffText)));protectedDiff=protectedDiff(strlength(protectedDiff)>0);
pass=isempty(missing)&&audit.pass&&summary.pass&&~protocol.selection_uses_test&& ...
    ~protocol.selection_uses_ood&&figures.figure_count>=12&& ...
    figures.fixed46_baseline_in_candidate_curves&&figures.fixed46_baseline_in_representative_waveform&& ...
    falseSafe==0&&oodPass&&foldPass&&isempty(protectedDiff)&&strcmp(branch,config.expected_branch);
report=struct();
report.schema_version='i6b3.validation.v1';
report.execution_status=ternary(pass,'PASS','IMPLEMENTATION_FAIL');
report.first_execution_failure=ternary(pass,'NONE','I6B3_VALIDATION_GATE_FAIL');
report.branch=branch; report.base_commit=config.base_commit;
report.missing_files=cellstr(missing);
report.false_safe_count=falseSafe; report.ood_abstain_pass=oodPass;
report.logo_fold_pass=foldPass; report.figure_count=figures.figure_count;
report.fixed46_curve_baseline=figures.fixed46_baseline_in_candidate_curves;
report.fixed46_waveform_baseline=figures.fixed46_baseline_in_representative_waveform;
report.group_leakage=audit.group_leakage; report.alias_leakage=audit.alias_leakage;
report.future_leakage=audit.future_leakage;
report.protected_diff_count=numel(protectedDiff); report.protected_diff_files=cellstr(protectedDiff);
report.matlab_version=version; report.matlab_release=version('-release'); report.pass=pass;
writeJson(fullfile(outDir,'i6b3_validation_summary.json'),report);
fprintf('I6B3_FALSE_SAFE=%d\n',falseSafe);fprintf('I6B3_PROTECTED_DIFF=%d\n',numel(protectedDiff));
assert(pass,'i6b3:ValidationFail',report.first_execution_failure);fprintf('I6B3_VALIDATION_PASS=1\n');
end
function out=ternary(c,a,b),if c,out=a;else,out=b;end,end
function writeJson(p,v),fid=fopen(p,'w','n','UTF-8');assert(fid>=0);c=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(v,PrettyPrint=true));end
