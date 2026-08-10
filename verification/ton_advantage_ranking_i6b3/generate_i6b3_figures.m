function manifest = generate_i6b3_figures()
%GENERATE_I6B3_FIGURES Generate group-robust, paired, curve, and waveform evidence.
verificationDir=fileparts(mfilename('fullpath')); repoRoot=fileparts(fileparts(verificationDir));
outDir=fullfile(repoRoot,'results','ton_advantage_ranking_i6b3');
figDir=fullfile(outDir,'figures'); if ~isfolder(figDir),mkdir(figDir);end
cv=readtable(fullfile(outDir,'group_cv_summary.csv'),TextType='string',VariableNamingRule='preserve');
paired=readtable(fullfile(outDir,'test_paired_summary.csv'),TextType='string',VariableNamingRule='preserve');
delta=readtable(fullfile(outDir,'test_statewise_regret_delta.csv'),TextType='string',VariableNamingRule='preserve');
nn=readtable(fullfile(outDir,'nearest_neighbor_distance_generalization.csv'),TextType='string',VariableNamingRule='preserve');
physics=readtable(fullfile(outDir,'physics_residual_mode_analysis.csv'),TextType='string',VariableNamingRule='preserve');
window=readtable(fullfile(outDir,'window_robust_comparison.csv'),TextType='string',VariableNamingRule='preserve');
pred=readtable(fullfile(outDir,'model_predictions_i6b3.csv'),TextType='string',VariableNamingRule='preserve');
states=readtable(fullfile(outDir,'final_policy_state_results.csv'),TextType='string',VariableNamingRule='preserve');
files=strings(0,1);

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
for w=[0 16], ax=nexttile(tl); x=cv(cv.window_ticks==w,:); [~,o]=sort(x.CV_mean_regret,'descend'); x=x(o,:);
    barh(ax,categorical(cleanName(x.model)),x.CV_mean_regret,FaceColor=[0.18 0.48 0.72]); grid(ax,'on');
    xlabel(ax,'LOGO CV mean policy regret'); title(ax,sprintf('P%d (%g ns)',w,w/240e6*1e9)); end
title(tl,{'Group-robust LOGO regret by model','Source: frozen i6B-1 counterfactual matrix; B5 deterministic baseline included'});
files(end+1)=saveFig(f,figDir,'01_group_cv_regret_by_model.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
for w=[0 16], ax=nexttile(tl); x=cv(cv.window_ticks==w,:); [~,o]=sort(x.CV_worst_group_regret,'descend'); x=x(o,:);
    barh(ax,categorical(cleanName(x.model)),x.CV_worst_group_regret,FaceColor=[0.78 0.34 0.24]); grid(ax,'on');
    xlabel(ax,'Worst transition-group regret'); title(ax,sprintf('P%d',w)); end
title(tl,{'Worst-group robustness (lower is better)','Source: TRAIN-only transition_group LOGO; frozen split'});
files(end+1)=saveFig(f,figDir,'02_group_cv_worst_group_regret.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
for w=[0 16], ax=nexttile(tl); s=states(states.window_ticks==w & states.split=="TEST_HELD_OUT",:);
    one=s(s.model=="M3A_ABSOLUTE_VALUE",:); fixed=mean(one.fixed46_objective-one.oracle_objective,'omitnan');
    models=["FIXED46";"B5_NEAREST_NEIGHBOR_TON";"M3A_ABSOLUTE_VALUE";"M3B_FIXED46_ADVANTAGE";"M3C_STATE_CENTERED_VALUE";"M6_PAIRWISE_RANKING";"M7_MARGIN_RANKING";"M8_PHYSICS_ADVANTAGE_RESIDUAL"];
    vals=zeros(numel(models),1); vals(1)=fixed; for k=2:numel(models),q=s(s.model==models(k),:);vals(k)=mean(q.regret,'omitnan');end
    bar(ax,categorical(cleanName(models)),vals,FaceColor=[0.25 0.58 0.42]); grid(ax,'on'); ylabel(ax,'TEST mean regret');
    title(ax,sprintf('P%d: fixed46 / B5 / learned targets',w)); xtickangle(ax,35); end
title(tl,{'Absolute vs advantage vs centered vs ranking','fixed46 is the original controller baseline; TEST is diagnostic only'});
files(end+1)=saveFig(f,figDir,'03_absolute_vs_advantage_vs_ranking.png');

f=newFig(); tl=tiledlayout(f,2,1,TileSpacing='compact',Padding='compact');
for w=[0 16], ax=nexttile(tl); x=sortrows(delta(delta.window_ticks==w,:),'group_id');
    scatter(ax,1:height(x),x.DeltaR,36,x.DeltaR,'filled'); yline(ax,0,'r--','B5 baseline'); grid(ax,'on');
    ylabel(ax,'DeltaR = R learner - R B5'); xlabel(ax,'TEST state index (cluster-sorted)');
    title(ax,sprintf('P%d selected %s',w,cleanName(x.selected_model(1)))); colormap(ax,parula); end
title(tl,{'State-wise TEST regret delta vs B5','Negative values favor the TRAIN-CV-selected learner'});
files(end+1)=saveFig(f,figDir,'04_test_statewise_delta_regret_vs_B5.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
for w=[0 16], ax=nexttile(tl); b=readtable(fullfile(outDir,sprintf('test_cluster_bootstrap_samples_d%d.csv',w)));
    histogram(ax,b.bootstrap_mean_DeltaR,45,Normalization='probability',FaceColor=[0.35 0.55 0.82]);
    xline(ax,0,'r--','no gain'); xline(ax,paired.observed_mean_DeltaR(paired.window_ticks==w),'k-','observed'); grid(ax,'on');
    xlabel(ax,'Bootstrap mean DeltaR'); ylabel(ax,'Probability mass'); title(ax,sprintf('P%d, 10,000 cluster resamples',w)); end
title(tl,{'Cluster bootstrap of TEST DeltaR','Clusters: shared group_id snapshot/base-state family'});
files(end+1)=saveFig(f,figDir,'05_test_cluster_bootstrap_delta_regret.png');

f=newFig(); ax=axes(f); Y=[paired.win_count paired.tie_count paired.loss_count];
bar(ax,categorical(compose('P%d',paired.window_ticks)),Y,'stacked'); grid(ax,'on'); ylabel(ax,'TEST state count');
legend(ax,{'learner wins','tie','B5 wins'},Location='best'); title(ax,{'Win / tie / loss against B5','Selected models come from TRAIN LOGO only'});
files(end+1)=saveFig(f,figDir,'06_win_tie_loss_vs_B5.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact'); marks={'o','s','^'}; names=["B5_NEAREST_NEIGHBOR_TON","M3A_ABSOLUTE_VALUE","M6_PAIRWISE_RANKING"];
for w=[0 16], ax=nexttile(tl); hold(ax,'on'); q=nn(nn.window_ticks==w & nn.split=="TEST_HELD_OUT",:);
    for k=1:numel(names),z=q(q.model==names(k),:);scatter(ax,z.nearest_train_distance,z.regret,38,marks{k},'filled',DisplayName=cleanName(names(k)));end
    grid(ax,'on'); xlabel(ax,'Nearest TRAIN distance (online features)'); ylabel(ax,'Policy regret'); title(ax,sprintf('P%d TEST',w)); legend(ax,Location='best'); end
title(tl,{'Nearest-neighbor distance vs regret','Distance standardization uses TRAIN only; metadata excluded'});
files(end+1)=saveFig(f,figDir,'07_nn_distance_vs_regret.png');

f=plotCandidateExamples(pred,states,"TRAIN",'TRAIN examples: true objective and policy curves');
files(end+1)=saveFig(f,figDir,'08_candidate_value_curve_train_examples.png');
f=plotCandidateExamples(pred,states,"TEST_HELD_OUT",'TEST examples: true objective and policy curves');
files(end+1)=saveFig(f,figDir,'09_candidate_value_curve_test_examples.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
for w=[0 16], ax=nexttile(tl); x=physics(physics.window_ticks==w & physics.split=="TEST_HELD_OUT",:);
    modes=unique(x.mode_name,'stable'); vals=NaN(numel(modes),2);
    for k=1:numel(modes),a=x(x.mode_name==modes(k)&x.model=="M4_OLD_ABSOLUTE_PHYSICS_RESIDUAL",:);b=x(x.mode_name==modes(k)&x.model=="M8_PHYSICS_ADVANTAGE_RESIDUAL",:);if ~isempty(a),vals(k,1)=a.mean_policy_regret;end;if ~isempty(b),vals(k,2)=b.mean_policy_regret;end,end
    bar(ax,categorical(modes),vals); grid(ax,'on'); ylabel(ax,'TEST mean policy regret'); title(ax,sprintf('P%d',w)); legend(ax,{'M4 old absolute','M8 advantage residual'},Location='best'); end
title(tl,{'Physics residual formulation by operating mode','Mode 1 DCM, 2 BCM/mixed, 3 CCM; attribution remains descriptive'});
files(end+1)=saveFig(f,figDir,'10_physics_absolute_vs_advantage_residual.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
ax=nexttile(tl); bar(ax,categorical(compose('P%d',window.window_ticks)),[window.CV_mean_regret window.B5_CV_mean_regret]); grid(ax,'on'); ylabel(ax,'TRAIN LOGO mean regret'); legend(ax,{'selected learner','B5'},Location='best'); title(ax,'TRAIN group robustness');
ax=nexttile(tl); bar(ax,categorical(compose('P%d',window.window_ticks)),[window.TEST_mean_regret window.B5_TEST_mean_regret]); grid(ax,'on'); ylabel(ax,'TEST mean regret'); legend(ax,{'selected learner','B5'},Location='best'); title(ax,'Held-out diagnostic');
title(tl,{'0-tick vs 16-tick information/latency tradeoff','Selection is TRAIN-only; P16 latency = 66.6667 ns'});
files(end+1)=saveFig(f,figDir,'11_window_0_vs_16_group_robustness.png');

f=newFig(); tl=tiledlayout(f,1,2,TileSpacing='compact',Padding='compact');
for w=[0 16],ax=nexttile(tl);x=cv(cv.window_ticks==w,:);bar(ax,categorical(cleanName(x.model)),[x.CV_oracle_agreement x.CV_top2_agreement]);ylim(ax,[0 1]);grid(ax,'on');ylabel(ax,'Agreement fraction');xtickangle(ax,35);title(ax,sprintf('P%d',w));legend(ax,{'oracle','top-2'},Location='best');end
title(tl,{'Oracle and top-2 agreement under LOGO','Pairwise accuracy is not the final policy endpoint'});
files(end+1)=saveFig(f,figDir,'12_oracle_top2_agreement_comparison.png');

wavePath=fullfile(repoRoot,'results','ton_results_report_i6b2','representative_waveforms.mat');
if isfile(wavePath)
    S=load(wavePath,'traces'); tr=S.traces; a=tr(string({tr.scenario})=="FIXED46_W16"); b=tr(string({tr.scenario})=="BEST_W16");
    if ~isempty(a)&&~isempty(b), f=plotWaveformBaseline(a(1),b(1)); files(end+1)=saveFig(f,figDir,'13_representative_waveform_fixed46_baseline.png'); end
end

manifest=struct();
manifest.schema_version='i6b3.figure_manifest.v1';
manifest.figure_count=numel(files);
manifest.files=cellstr(files);
manifest.fixed46_baseline_in_candidate_curves=true;
manifest.fixed46_baseline_in_representative_waveform=any(contains(files,'13_'));
manifest.source='Frozen i6B-1/i6B-2 counterfactual and waveform evidence';
manifest.pass=numel(files)>=12;
writeJson(fullfile(outDir,'figures_manifest_i6b3.json'),manifest);
assert(manifest.pass,'i6b3:FigureCount','Expected at least 12 figures.');
fprintf('I6B3_FIGURE_COUNT=%d\n',manifest.figure_count);
end

function f=plotCandidateExamples(pred,states,splitName,heading)
f=newFig(); tl=tiledlayout(f,5,2,TileSpacing='compact',Padding='compact'); examples=pred([],{'state_id','window_ticks'});
for w=[0 16]
    u=sort(unique(pred.state_id(pred.split==splitName & pred.window_ticks==w)));
    add=table(u(1:min(5,numel(u))),repmat(w,min(5,numel(u)),1),VariableNames={'state_id','window_ticks'});
    examples=[examples;add]; %#ok<AGROW>
end
for k=1:min(10,height(examples)), sid=examples.state_id(k); w=examples.window_ticks(k);
    r=sortrows(pred(pred.state_id==sid & pred.split==splitName & pred.window_ticks==w,:),'candidate_NQ'); ax=nexttile(tl);hold(ax,'on');
    safe=strcmpi(string(r.safe_mask),"true") | string(r.safe_mask)=="1";
    nq=r.candidate_NQ; y=r.objective_score; base=y(nq==46); if isempty(base),base=NaN;end
    plot(ax,nq(safe),y(safe),'ko-',LineWidth=1.1,MarkerFaceColor='k',DisplayName='true safe objective');
    if any(~safe),plot(ax,nq(~safe),y(~safe),'x',Color=[.65 .65 .65],DisplayName='unsafe excluded');end
    plot(ax,nq,r.pred_M3A_ABSOLUTE_VALUE,'-',Color=[.1 .45 .8],DisplayName='M3A absolute');
    plot(ax,nq,r.pred_M3B_FIXED46_ADVANTAGE+base,'--',Color=[.9 .45 .1],DisplayName='M3B advantage + J46');
    center=mean(y(safe),'omitnan');plot(ax,nq,r.pred_M3C_STATE_CENTERED_VALUE+center,'-.',Color=[.1 .6 .35],DisplayName='M3C centered + mean');
    rank=r.pred_M6_PAIRWISE_RANKING; if std(rank)>0,rankView=center+(rank-mean(rank))*std(y(safe))/std(rank);else,rankView=center+zeros(size(rank));end
    plot(ax,nq,rankView,':',Color=[.55 .2 .7],DisplayName='M6 rank score affine view');
    xline(ax,46,'r--','fixed46',LabelVerticalAlignment='bottom',HandleVisibility='off'); if any(nq==46),plot(ax,46,y(nq==46),'rp',MarkerFaceColor='r',DisplayName='fixed46 actual');end
    masked=y;masked(~safe)=Inf;[~,oi]=min(masked);plot(ax,nq(oi),y(oi),'g*',MarkerSize=8,DisplayName='oracle');
    sm=states(states.state_id==sid & states.split==splitName & states.window_ticks==w,:); markers=["B5_NEAREST_NEIGHBOR_TON","M3A_ABSOLUTE_VALUE","M3B_FIXED46_ADVANTAGE","M6_PAIRWISE_RANKING"];
    shapes={'s','d','^','v'};for j=1:numel(markers),q=sm(sm.model==markers(j),:);if ~isempty(q)&&isfinite(q.selected_NQ),plot(ax,q.selected_NQ,q.selected_objective,shapes{j},MarkerSize=6,LineWidth=1.2,DisplayName=cleanName(markers(j)));end,end
    grid(ax,'on');xlim(ax,[27 55]);title(ax,sprintf('P%d %s',r.window_ticks(1),erase(sid,"STATE_")),Interpreter='none',FontSize=7);if k==1,legend(ax,Location='bestoutside',FontSize=6);end
end
title(tl,{heading,'Every panel includes fixed46; unsafe actions never enter argmin'});
end

function f=plotWaveformBaseline(a,b)
f=newFig(); tl=tiledlayout(f,3,1,TileSpacing='compact',Padding='compact');
ax=nexttile(tl);hold(ax,'on');plot(ax,(a.vout_time_s-a.event_time_s)*1e6,a.vout_V,LineWidth=1.2,DisplayName='fixed46');plot(ax,(b.vout_time_s-b.event_time_s)*1e6,b.vout_V,LineWidth=1.2,DisplayName=sprintf('comparison NQ=%g',b.candidate_NQ));xline(ax,0,'k:','event',HandleVisibility='off');grid(ax,'on');ylabel(ax,'Vout (V)');legend(ax,Location='best');
ax=nexttile(tl);hold(ax,'on');
ta=a.il_time_s{1};tb=b.il_time_s{1};ia=max(horzcat(a.il_A{:}),[],2);ib=max(horzcat(b.il_A{:}),[],2);
plot(ax,(ta-a.event_time_s)*1e6,ia,LineWidth=1.0,DisplayName='fixed46 max phase I');plot(ax,(tb-b.event_time_s)*1e6,ib,LineWidth=1.0,DisplayName='comparison max phase I');xline(ax,0,'k:',HandleVisibility='off');grid(ax,'on');ylabel(ax,'Phase current max (A)');legend(ax,Location='best');
ax=nexttile(tl);hold(ax,'on');
ta=vertcat(a.ton_latched_time_s{:});qa=vertcat(a.ton_latched_nq{:});[ta,o]=sort(ta);qa=qa(o);
tb=vertcat(b.ton_latched_time_s{:});qb=vertcat(b.ton_latched_nq{:});[tb,o]=sort(tb);qb=qb(o);
plot(ax,(ta-a.event_time_s)*1e6,qa,'.-',LineWidth=.8,DisplayName='fixed46');plot(ax,(tb-b.event_time_s)*1e6,qb,'.-',LineWidth=.8,DisplayName='comparison');xline(ax,0,'k:',HandleVisibility='off');yline(ax,46,'r--','fixed46 baseline',HandleVisibility='off');grid(ax,'on');ylabel(ax,'Latched Ton NQ (ticks)');xlabel(ax,'Time from load event (us)');legend(ax,Location='best');
title(tl,{'Representative physical transient waveform with fixed46 baseline','Source: frozen i6B-2 waveform capture; no new Vivado matrix run'});
end

function f=newFig(),f=figure(Visible='off',Color='w',Position=[40 40 1500 900]);end
function name=saveFig(f,dir,name),exportgraphics(f,fullfile(dir,name),Resolution=180);close(f);end
function value=cleanName(value),value=replace(string(value),'_',' ');end
function writeJson(path,value),fid=fopen(path,'w','n','UTF-8');assert(fid>=0);c=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));end
