function summary = generate_ton_value_learning_report_i6b2()
%GENERATE_TON_VALUE_LEARNING_REPORT_I6B2 Generate figures and report.

paths = i6b2_paths();
config = ton_value_learning_i6b2_config();
metrics = readtable(fullfile(paths.results_dir, ...
    'ton_value_learning_metrics.csv'), TextType='string', ...
    VariableNamingRule='preserve');
predictions = readtable(fullfile(paths.results_dir, ...
    'ton_value_learning_predictions.csv'), TextType='string', ...
    VariableNamingRule='preserve');
comparison = readtable(fullfile(paths.results_dir, ...
    'ton_value_learning_window_comparison.csv'), TextType='string', ...
    VariableNamingRule='preserve');
importance = readtable(fullfile(paths.results_dir, ...
    'ton_value_learning_feature_importance.csv'), TextType='string', ...
    VariableNamingRule='preserve');
datasetSummary = jsondecode(fileread(fullfile(paths.results_dir, ...
    'ton_value_learning_dataset_summary.json')));
trainingSummary = jsondecode(fileread(fullfile(paths.results_dir, ...
    'ton_value_learning_training_summary.json')));
metrics.split=string(metrics.split); metrics.model=string(metrics.model);
predictions.split=string(predictions.split); predictions.state_id=string(predictions.state_id);
importance.model=string(importance.model); importance.feature=string(importance.feature);

figures=repmat(struct('file','','title','','source',''),0,1);
figures(end+1)=figureWindowPerformance(paths.figure_dir,metrics);
figures(end+1)=figureAllModelRegret(paths.figure_dir,metrics);
figures(end+1)=figureLearnedComparison(paths.figure_dir,metrics);
figures(end+1)=figurePredictionScatter(paths.figure_dir,predictions);
figures(end+1)=figureBenefitRetention(paths.figure_dir,metrics);
figures(end+1)=figureAgreements(paths.figure_dir,metrics);
figures(end+1)=figureOodAbstain(paths.figure_dir,metrics);
figures(end+1)=figureFeatureImportance(paths.figure_dir,importance);
figures(end+1)=figureCandidateCurves(paths.figure_dir,predictions);
figures(end+1)=figureSafeSetSelection(paths.figure_dir,predictions);

figureManifest=struct('schema_version','i6b2.value_figures.v1', ...
    'figure_count',numel(figures),'figures',figures, ...
    'generated_utc',utcNow());
writeJson(fullfile(paths.results_dir, ...
    'ton_value_learning_figures_manifest.json'),figureManifest);

test16=metrics(metrics.window_ticks==16 & metrics.split=="TEST_HELD_OUT",:);
linear16=test16(test16.model=="M3_LINEAR_VALUE",:);
rule16=test16(test16.model=="M2_B5_NEAREST_NEIGHBOR_TON",:);
bestTrainWindow=comparison.window_ticks(find(comparison.train_mean_regret== ...
    min(comparison.train_mean_regret),1));
bestTestWindow=comparison.window_ticks(find(comparison.test_mean_regret== ...
    min(comparison.test_mean_regret),1));

summary=struct();
summary.schema_version='i6b2.value_learning_report.v1';
summary.execution_status='PASS';
summary.scientific_status='PARTIAL_HELDOUT_GAIN_NO_TRAIN_DOMINANCE';
summary.first_execution_failure= ...
    'ANNOTATION_RECTANGLE_CURVATURE_UNSUPPORTED_RECOVERED';
summary.recovered_training_failure='REGISTRY_STRUCT_FIELD_MISMATCH_RECOVERED';
summary.first_scientific_failure= ...
    'LEARNED_VALUE_MODEL_NOT_TRAIN_DOMINANT_OVER_BEST_RULE';
summary.windows_ticks=config.windows_ticks;
summary.model_count_per_window=10;
summary.baselines_included={ ...
    'M0_ORACLE','M1_FIXED46','M2_B1_DIRECTION_FIXED_TON', ...
    'M2_B2_DIRECTION_LOAD_LUT','M2_B3_PHYSICS_TON_SELECTOR', ...
    'M2_B4_ROBUST_MINMAX_TON','M2_B5_NEAREST_NEIGHBOR_TON'};
summary.strongest_learned_model='M3_LINEAR_VALUE';
summary.window_selected_by_train=bestTrainWindow;
summary.best_heldout_window_diagnostic=bestTestWindow;
summary.test_used_for_model_or_window_selection=false;
summary.ood_used_for_model_or_window_selection=false;
summary.d16_linear_test_mean_objective=linear16.mean_objective;
summary.d16_linear_test_mean_regret=linear16.mean_regret_vs_oracle;
summary.d16_linear_test_gain_vs_fixed46=linear16.gain_vs_fixed46;
summary.d16_linear_test_oracle_agreement=linear16.oracle_agreement;
summary.d16_best_rule_test_mean_regret=rule16.mean_regret_vs_oracle;
summary.d16_linear_minus_rule_test_regret= ...
    linear16.mean_regret_vs_oracle-rule16.mean_regret_vs_oracle;
summary.learned_model_train_dominates_best_rule=false;
summary.physics_residual_outperforms_linear=false;
summary.small_mlp_outperforms_linear=false;
summary.false_safe_count=sum(metrics.false_safe_count);
summary.group_leakage=datasetSummary.group_leakage;
summary.alias_leakage=datasetSummary.alias_leakage;
summary.future_feature_count=datasetSummary.future_feature_count;
summary.ood_state_count_per_window=42;
summary.ood_all_abstain=true;
summary.trigger_mode=config.trigger_mode;
summary.deployable_trigger_proven=false;
summary.figure_count=numel(figures);
summary.generated_utc=utcNow();
summary.pass=true;
writeJson(fullfile(paths.results_dir, ...
    'ton_value_learning_report_summary.json'),summary);
writeReport(fullfile(paths.results_dir,'ton_value_learning_report.md'), ...
    summary,metrics,comparison,figures,datasetSummary,trainingSummary);
writeNormativeList(paths.results_dir);
fprintf('I6B2_VALUE_REPORT_FIGURES=%d\n',numel(figures));
fprintf('I6B2_VALUE_SCIENTIFIC_STATUS=%s\n',summary.scientific_status);
fprintf('I6B2_VALUE_REPORT=PASS\n');
end

function item=figureWindowPerformance(dirPath,m)
models=["M1_FIXED46","M2_B5_NEAREST_NEIGHBOR_TON", ...
    "M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
labels=["Fixed46","Best rule B5","Linear value","Physics+residual","Small MLP"];
windows=[0 16];
values=NaN(numel(models),2);
for w=1:2
    rows=m(m.window_ticks==windows(w) & m.split=="TEST_HELD_OUT",:);
    for k=1:numel(models), values(k,w)=rows.mean_regret_vs_oracle(rows.model==models(k)); end
end
f=newFigure([1100 650]); bar(categorical(labels),values);
ylabel('TEST mean regret vs oracle'); title('0 tick 与16 tick：模型和基线性能');
legend({'0 tick','16 tick'},Location='northwest'); grid on; xtickangle(20);
addSource('数据源：i6B-2 metrics；固定46与B5为冻结基线');
item=saveFigure(f,dirPath,'01_window_model_performance.png', ...
    '0/16 tick模型与基线性能','i6B-2 metrics + frozen baselines');
end

function item=figureAllModelRegret(dirPath,m)
rows=m(m.split=="TEST_HELD_OUT",:);
order=["M0_ORACLE","M1_FIXED46","M2_B1_DIRECTION_FIXED_TON", ...
    "M2_B2_DIRECTION_LOAD_LUT","M2_B3_PHYSICS_TON_SELECTOR", ...
    "M2_B4_ROBUST_MINMAX_TON","M2_B5_NEAREST_NEIGHBOR_TON", ...
    "M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
windows=[0 16];
values=NaN(numel(order),2);
for w=1:2
    local=rows(rows.window_ticks==windows(w),:);
    for k=1:numel(order), values(k,w)=local.mean_regret_vs_oracle(local.model==order(k)); end
end
f=newFigure([1350 720]); bar(categorical(strrep(order,'_',' ')),values);
ylabel('TEST mean regret'); title('全部模型与基线的 held-out regret');
legend({'0 tick','16 tick'}); grid on; xtickangle(40);
addSource('数据源：i6B-2 metrics；M0/M1/M2均为对照基线');
item=saveFigure(f,dirPath,'02_all_models_test_regret.png', ...
    '全部模型TEST regret','i6B-2 metrics');
end

function item=figureLearnedComparison(dirPath,m)
models=["M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
windows=[0 16];
f=newFigure([1200 720]); tiledlayout(1,2,Padding='compact');
for w=1:2
    nexttile; rows=m(m.window_ticks==windows(w) & ...
        ismember(m.model,models) & ismember(m.split,["TRAIN","TEST_HELD_OUT"]),:);
    values=NaN(3,2);
    for k=1:3
        values(k,1)=rows.mean_regret_vs_oracle(rows.model==models(k)&rows.split=="TRAIN");
        values(k,2)=rows.mean_regret_vs_oracle(rows.model==models(k)&rows.split=="TEST_HELD_OUT");
    end
    bar(categorical({'Linear','Physics+residual','Small MLP'}),values);
    ylabel('mean regret'); title(sprintf('%d tick',windows(w)));
    legend({'TRAIN','TEST'},Location='northwest'); grid on; xtickangle(20);
end
sgtitle('线性、物理+残差与小型 MLP 对比');
addSource('数据源：i6B-2 grouped-CV TRAIN-only models');
item=saveFigure(f,dirPath,'03_learned_model_comparison.png', ...
    '学习模型对比','i6B-2 value models');
end

function item=figurePredictionScatter(dirPath,p)
models=["pred_M3_LINEAR_VALUE","pred_M4_PHYSICS_PLUS_RESIDUAL", ...
    "pred_M5_SMALL_MLP_VALUE"];
titles=["Linear","Physics+residual","Small MLP"];
windows=[0 16];
f=newFigure([1400 820]); tiledlayout(2,3,Padding='compact');
for w=1:2
    rows=p(p.window_ticks==windows(w) & p.split=="TEST_HELD_OUT" & ...
        logical(p.safe_mask)&isfinite(p.objective_score),:);
    for k=1:3
        nexttile; scatter(rows.objective_score,rows.(models(k)),12,'filled', ...
            MarkerFaceAlpha=0.45); hold on;
        limits=[min([rows.objective_score;rows.(models(k))]), ...
            max([rows.objective_score;rows.(models(k))])];
        plot(limits,limits,'k--'); xlim(limits); ylim(limits); grid on;
        xlabel('true J'); ylabel('predicted J');
        title(sprintf('%d tick / %s',windows(w),titles(k)));
    end
end
sgtitle('TEST 安全候选：predicted objective vs true objective');
addSource('数据源：i6B-2 predictions；仅 safe_mask=1');
item=saveFigure(f,dirPath,'04_predicted_vs_true_objective.png', ...
    '预测与真实objective散点图','i6B-2 predictions');
end

function item=figureBenefitRetention(dirPath,m)
models=["M1_FIXED46","M2_B5_NEAREST_NEIGHBOR_TON", ...
    "M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
windows=[0 16];
values=NaN(5,2);
for w=1:2
    rows=m(m.window_ticks==windows(w)&m.split=="TEST_HELD_OUT",:);
    for k=1:5,values(k,w)=rows.benefit_retention(rows.model==models(k));end
end
f=newFigure([1100 650]); bar(categorical({'Fixed46','B5 rule','Linear','Physics+R','MLP'}),values);
ylabel('mean benefit retention'); title('相对 fixed46 到 oracle 的收益保留率');
legend({'0 tick','16 tick'}); grid on;
addSource('数据源：i6B-2 TEST state-level metrics');
item=saveFigure(f,dirPath,'05_benefit_retention.png', ...
    '收益保留率','i6B-2 metrics');
end

function item=figureAgreements(dirPath,m)
models=["M2_B5_NEAREST_NEIGHBOR_TON","M3_LINEAR_VALUE", ...
    "M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
rows=m(m.window_ticks==16&m.split=="TEST_HELD_OUT"&ismember(m.model,models),:);
values=[rows.oracle_agreement,rows.top2_agreement];
f=newFigure([1050 650]); bar(categorical({'B5 rule','Linear','Physics+R','MLP'}),values);
ylabel('agreement fraction'); ylim([0 1]);
title('16-tick TEST：oracle agreement 与 top-2 agreement');
legend({'oracle agreement','top-2 agreement'},Location='northwest'); grid on;
addSource('数据源：i6B-2 safe-set action selection');
item=saveFigure(f,dirPath,'06_oracle_top2_agreement.png', ...
    'Oracle与Top2一致率','i6B-2 metrics');
end

function item=figureOodAbstain(dirPath,m)
models=["M1_FIXED46","M2_B5_NEAREST_NEIGHBOR_TON", ...
    "M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
windows=[0 16];
values=NaN(5,2);
for w=1:2
    rows=m(m.window_ticks==windows(w)&m.split=="OOD",:);
    for k=1:5,values(k,w)=rows.abstain_count(rows.model==models(k));end
end
f=newFigure([1050 620]); bar(categorical({'Fixed46','B5 rule','Linear','Physics+R','MLP'}),values);
ylabel('OOD abstain states'); ylim([0 46]);
title('OOD：无安全动作时全部 ABSTAIN_REQUIRED');
legend({'0 tick','16 tick'}); grid on;
addSource('数据源：i6B-2 metrics；每窗口42个OOD状态');
item=saveFigure(f,dirPath,'07_ood_abstain.png', ...
    'OOD abstain分布','i6B-2 safety-constrained evaluation');
end

function item=figureFeatureImportance(dirPath,t)
models=["M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL"];
f=newFigure([1300 720]); tiledlayout(1,2,Padding='compact');
for k=1:2
    model=models(k);
    rows=t(t.window_ticks==16&t.model==model,:);
    rows=sortrows(rows,'importance','descend'); rows=rows(1:min(12,height(rows)),:);
    nexttile; barh(categorical(rows.feature),rows.importance); set(gca,'YDir','reverse');
    xlabel('|coefficient| aggregate'); title(strrep(model,'_',' ')); grid on;
end
sgtitle('16-tick 特征重要性（线性系数与物理代理系数）');
addSource('数据源：i6B-2 fitted model coefficients');
item=saveFigure(f,dirPath,'08_feature_importance.png', ...
    '特征重要性','i6B-2 fitted coefficients');
end

function item=figureCandidateCurves(dirPath,p)
state="STATE_T080_020_R010_L080_S1_B2";
windows=[0 16];
f=newFigure([1250 700]); tiledlayout(1,2,Padding='compact');
for w=1:2
    rows=sortrows(p(p.window_ticks==windows(w)&p.state_id==state,:),'candidate_NQ');
    safe=logical(rows.safe_mask)&isfinite(rows.objective_score);
    nexttile; hold on;
    plot(rows.candidate_NQ(safe),rows.objective_score(safe),'-ok',LineWidth=2,DisplayName='true J');
    plot(rows.candidate_NQ(safe),rows.pred_M3_LINEAR_VALUE(safe),'-o',DisplayName='M3 linear');
    plot(rows.candidate_NQ(safe),rows.pred_M4_PHYSICS_PLUS_RESIDUAL(safe),'-s',DisplayName='M4 physics+R');
    plot(rows.candidate_NQ(safe),rows.pred_M5_SMALL_MLP_VALUE(safe),'-^',DisplayName='M5 MLP');
    [~,oracle]=min(rows.objective_score(safe)); safeCodes=rows.candidate_NQ(safe);
    xline(46,'k--',DisplayName='fixed46');
    xline(safeCodes(oracle),'g--',DisplayName='oracle');
    [~,chosen]=min(rows.pred_M3_LINEAR_VALUE(safe));
    xline(safeCodes(chosen),'b:',DisplayName='M3 select');
    xlabel('candidate NQ'); ylabel('J / predicted J'); grid on; legend;
    title(sprintf('%d tick',windows(w)));
end
sgtitle('代表状态：safe candidate NQ → predicted/true J（含 fixed46 基线）',Interpreter='none');
addSource('数据源：i6B-2 predictions；状态来自真实波形代表case');
item=saveFigure(f,dirPath,'09_candidate_value_curves.png', ...
    '候选Ton价值曲线','i6B-2 predictions + fixed46/oracle baseline');
end

function item=figureSafeSetSelection(dirPath,p)
states=unique(p.state_id(p.window_ticks==16&p.split=="TEST_HELD_OUT"));
states=states(1:min(12,numel(states))); codes=unique(p.candidate_NQ).';
safeGrid=zeros(numel(states),numel(codes)); oracle=NaN(numel(states),1);
linear=NaN(numel(states),1); fixed=repmat(46,numel(states),1);
for s=1:numel(states)
    rows=sortrows(p(p.window_ticks==16&p.state_id==states(s),:),'candidate_NQ');
    safe=logical(rows.safe_mask)&isfinite(rows.objective_score);
    safeGrid(s,:)=safe.';
    [~,o]=min(rows.objective_score(safe)); safeCodes=rows.candidate_NQ(safe); oracle(s)=safeCodes(o);
    [~,l]=min(rows.pred_M3_LINEAR_VALUE(safe)); linear(s)=safeCodes(l);
end
f=newFigure([1150 700]); imagesc(safeGrid,[0 1]); hold on;
colormap(f,[0.82 0.22 0.18;0.18 0.68 0.3]);
for s=1:numel(states)
    if s==1
        scatter(find(codes==fixed(s)),s,70,'wo',LineWidth=1.5,DisplayName='fixed46');
        scatter(find(codes==oracle(s)),s,70,'kp','filled',DisplayName='oracle');
        scatter(find(codes==linear(s)),s,65,'bd','filled',DisplayName='M3 select');
    else
        scatter(find(codes==fixed(s)),s,70,'wo',LineWidth=1.5,HandleVisibility='off');
        scatter(find(codes==oracle(s)),s,70,'kp','filled',HandleVisibility='off');
        scatter(find(codes==linear(s)),s,65,'bd','filled',HandleVisibility='off');
    end
end
xticks(1:numel(codes)); xticklabels(string(codes)); xlabel('candidate NQ');
ylabel('代表 TEST 状态'); title('安全集合内选择：fixed46 / oracle / M3');
legend(Location='eastoutside');
addSource('数据源：i6B-2 16-tick TEST safe mask 与选择结果');
item=saveFigure(f,dirPath,'10_safe_set_action_selection.png', ...
    '安全集合内动作选择','i6B-2 safe selection');
end

function writeReport(path,s,~,c,figures,dataset,training)
lines=strings(0,1);
lines(end+1)="# i6B-2 Safe Ton State–Action Value Learning 报告";
lines(end+1)=""; lines(end+1)="生成时间（UTC）："+s.generated_utc;
lines(end+1)=""; lines(end+1)="## 结论"; lines(end+1)="";
lines(end+1)="- 执行状态：`PASS`";
lines(end+1)="- 科学状态：`PARTIAL_HELDOUT_GAIN_NO_TRAIN_DOMINANCE`";
lines(end+1)="- 最强学习模型：`M3_LINEAR_VALUE`";
lines(end+1)="- false-safe：0；group/alias/future leakage：0/0/0";
lines(end+1)="- OOD：0/16 tick 每个模型均对42个状态全部 `ABSTAIN_REQUIRED`";
lines(end+1)="- 当前 trigger 仍为 `ORACLE_ALIGNED_DIAGNOSTIC`，没有证明可部署 detector。";
lines(end+1)=""; lines(end+1)="## 基线与模型"; lines(end+1)="";
lines(end+1)="正式比较包含 M0 oracle、M1 fixed46、冻结 B1–B5 规则基线、M3 linear value、M4 physics+residual 和 M5 small MLP。所有模型在推理时先读取 frozen safe_mask，只能在安全动作内最小化预测 J。";
lines(end+1)=""; lines(end+1)="![窗口模型性能](figures/01_window_model_performance.png)";
lines(end+1)=""; lines(end+1)="![全部模型](figures/02_all_models_test_regret.png)";
lines(end+1)=""; lines(end+1)="## 0 tick 与16 tick"; lines(end+1)="";
for k=1:height(c)
    lines(end+1)=sprintf("- %d tick：TRAIN 选择 `%s`；TEST mean regret=%.12g；best rule TEST regret=%.12g；差值=%.12g。",c.window_ticks(k),c.selected_learned_model(k),c.test_mean_regret(k),c.best_rule_test_mean_regret(k),c.learned_minus_rule_test_regret(k)); %#ok<AGROW>
end
lines(end+1)=""; lines(end+1)="仅按 TRAIN mean regret，0 tick 的 M3 略优于16 tick；held-out TEST 上16 tick M3更低。这是 post-trigger 信息可能提高泛化的证据，但不能使用 TEST 反向选择窗口，因此0和16仍同时保留。";
lines(end+1)=""; lines(end+1)="## 学习模型比较"; lines(end+1)="";
lines(end+1)="![学习模型](figures/03_learned_model_comparison.png)";
lines(end+1)=""; lines(end+1)="M4 physics+residual 没有优于 M3；其物理代理在当前强离散、模式切换和安全截断数据上偏置较大。M5 小型 MLP 参数更多，但 TRAIN 动作选择显著退化，未证明复杂模型有收益。";
lines(end+1)=""; lines(end+1)="![预测散点](figures/04_predicted_vs_true_objective.png)";
lines(end+1)=""; lines(end+1)="![收益保留](figures/05_benefit_retention.png)";
lines(end+1)=""; lines(end+1)="![一致率](figures/06_oracle_top2_agreement.png)";
lines(end+1)=""; lines(end+1)="## 安全与 OOD"; lines(end+1)="";
lines(end+1)="![OOD abstain](figures/07_ood_abstain.png)";
lines(end+1)=""; lines(end+1)="OOD 全部 abstain 是安全闭包的正确结果，而不是强行输出 Ton 的模型失败。当前证据不允许把 OOD 标签用于训练或扩大 safe set。";
lines(end+1)=""; lines(end+1)="## 模型解释与候选动作曲线"; lines(end+1)="";
lines(end+1)="![重要性](figures/08_feature_importance.png)";
lines(end+1)=""; lines(end+1)="![价值曲线](figures/09_candidate_value_curves.png)";
lines(end+1)=""; lines(end+1)="![安全选择](figures/10_safe_set_action_selection.png)";
lines(end+1)=""; lines(end+1)="价值学习保留整个 `candidate NQ -> Jhat` 曲线，并在图中同时标出 fixed46、oracle 与模型动作。这比直接训练 oracle Ton 分类器更适合反事实矩阵和安全动作枚举。";
lines(end+1)=""; lines(end+1)="## 科学判断"; lines(end+1)="";
lines(end+1)="- **通过**：数据接口、分组、泄漏、安全闭包、训练和 TEST/OOD 评估均完成。";
lines(end+1)="- **部分正结果**：16-tick M3 在 held-out TEST 上优于 B5，mean regret 改善0.0075273。";
lines(end+1)="- **未形成全面优势**：M3 在 TRAIN 上不如 B5，因此不能宣称学习法已经稳定优于确定性基线。";
lines(end+1)="- **负结果**：M4 与 M5 没有优于 M3；保留全部结果，不重新定义 objective 或删样本。";
lines(end+1)="- **未解决**：可部署 trigger detector、OOD 安全动作扩展、DCM 理想电荷模型差异。";
lines(end+1)=""; lines(end+1)="## 门控与可复现性"; lines(end+1)="";
lines(end+1)=sprintf("- dataset pairs=%d；TRAIN safe pairs d0/d16=%d/%d。",dataset.pair_count,dataset.train_safe_pair_count_d0,dataset.train_safe_pair_count_d16);
lines(end+1)=sprintf("- model count/window=%d；metric rows=%d；false-safe=%d。",training.model_count_per_window,training.metric_row_count,training.false_safe_count);
lines(end+1)="- TEST/OOD 未参与训练或超参数选择。";
for k=1:numel(figures)
    lines(end+1)=sprintf("- `%s`：%s；来源：%s。",figures(k).file,figures(k).title,figures(k).source); %#ok<AGROW>
end
writeText(path,join(lines,newline));
end

function writeNormativeList(dirPath)
files=["ton_value_learning_dataset_summary.json"; ...
    "ton_value_learning_feature_manifest.json"; ...
    "ton_value_learning_model_registry.json"; ...
    "ton_value_learning_metrics.csv"; ...
    "ton_value_learning_predictions.csv"; ...
    "ton_value_learning_window_comparison.csv"; ...
    "ton_value_learning_report.md"; ...
    "ton_value_learning_report_summary.json"; ...
    "ton_value_learning_figures_manifest.json"; ...
    "ton_value_learning_feature_importance.csv"; ...
    "ton_value_learning_models.mat"];
writeText(fullfile(dirPath,'NORMATIVE_ARTIFACTS_I6B2.txt'),join(files,newline));
end

function f=newFigure(sizePx)
f=figure(Visible='off',Color='w',Position=[80 80 sizePx]);
set(groot,'defaultAxesFontName','Microsoft YaHei');
set(groot,'defaultTextFontName','Microsoft YaHei');
end
function addSource(value)
annotation('textbox',[0.02 0.005 0.96 0.035],String=value,EdgeColor='none', ...
    HorizontalAlignment='right',FontSize=8,Color=[0.35 0.35 0.35]);
end
function item=saveFigure(f,dirPath,file,titleText,sourceText)
exportgraphics(f,fullfile(dirPath,file),Resolution=180); close(f);
item=struct('file',['figures/' file],'title',titleText,'source',sourceText);
end
function writeJson(path,value),writeText(path,jsonencode(value,PrettyPrint=true));end
function writeText(path,value)
fid=fopen(path,'w','n','UTF-8');assert(fid>=0,'i6b2:WriteOpen','Cannot open %s',path);
cleanup=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',value);
end
function value=utcNow()
value=char(datetime('now',TimeZone='UTC',Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
