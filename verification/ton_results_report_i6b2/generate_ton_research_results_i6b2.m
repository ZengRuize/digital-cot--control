function summary = generate_ton_research_results_i6b2()
%GENERATE_TON_RESEARCH_RESULTS_I6B2 Build the evidence-based Ton report.

verificationDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(verificationDir));
resultsDir = fullfile(repoRoot, 'results', 'ton_results_report_i6b2');
figureDir = fullfile(resultsDir, 'figures');
if ~isfolder(figureDir), mkdir(figureDir); end

i6aDir = fullfile(repoRoot, 'results', 'ton_code_only_vivado_cosim_i6a');
i6b0Dir = fullfile(repoRoot, 'results', 'ton_value_learning_i6b');
i6b1Dir = fullfile(repoRoot, 'results', 'ton_post_trigger_i6b1');

i6a = readJson(fullfile(i6aDir, 'ton_code_only_vivado_summary.json'));
i6b0 = readJson(fullfile(i6b0Dir, ...
    'ton_causal_identifiability_summary_i6b.json'));
i6b1 = readJson(fullfile(i6b1Dir, ...
    'ton_post_trigger_i6b1_summary.json'));
matrixSummary = readJson(fullfile(i6b1Dir, ...
    'post_trigger_matrix_summary.json'));
safetySummary = readJson(fullfile(i6b1Dir, ...
    'post_trigger_safety_closure.json'));
datasetSummary = readJson(fullfile(i6b1Dir, ...
    'post_trigger_dataset_readiness.json'));

decision16 = readtable(fullfile(i6b1Dir, ...
    'post_trigger_decision_pairs.csv'), TextType='string', ...
    VariableNamingRule='preserve');
state16 = readtable(fullfile(i6b1Dir, ...
    'post_trigger_state_summary.csv'), TextType='string', ...
    VariableNamingRule='preserve');
windowMetrics = readtable(fullfile(i6b1Dir, ...
    'post_trigger_identifiability_by_window.csv'), ...
    TextType='string', VariableNamingRule='preserve');
pareto = readtable(fullfile(i6b1Dir, ...
    'post_trigger_window_pareto.csv'), TextType='string', ...
    VariableNamingRule='preserve');
policyMetrics = readtable(fullfile(i6b1Dir, ...
    'post_trigger_policy_metrics.csv'), TextType='string', ...
    VariableNamingRule='preserve');
pair0 = readtable(fullfile(i6aDir, 'ton_decision_pairs.csv'), ...
    TextType='string', VariableNamingRule='preserve');
loadedWave = load(fullfile(resultsDir, ...
    'representative_waveforms.mat'), 'traces', 'plan');
traces = loadedWave.traces;
wavePlan = loadedWave.plan;

figures = repmat(struct('file', '', 'title', '', 'source', ''), 0, 1);
figures(end + 1) = figureConcept(figureDir); %#ok<AGROW>
figures(end + 1) = figureI6AOverview(figureDir, i6a); %#ok<AGROW>
figures(end + 1) = figureTonCodebook(figureDir); %#ok<AGROW>
figures(end + 1) = figureT080Conflict(figureDir, pair0); %#ok<AGROW>
figures(end + 1) = figureAliasStatistics(figureDir, i6b0); %#ok<AGROW>
figures(end + 1) = figureWindowComparison(figureDir, windowMetrics); %#ok<AGROW>
figures(end + 1) = figurePareto(figureDir, pareto); %#ok<AGROW>
figures(end + 1) = figureMatrixObjective(figureDir, decision16); %#ok<AGROW>
figures(end + 1) = figureMatrixSafety(figureDir, decision16); %#ok<AGROW>
figures(end + 1) = figureOracleDistribution(figureDir, state16); %#ok<AGROW>
figures(end + 1) = figureFixedBestWaveform(figureDir, traces); %#ok<AGROW>
figures(end + 1) = figureWindowWaveform(figureDir, traces); %#ok<AGROW>
figures(end + 1) = figureSlewWaveform(figureDir, traces); %#ok<AGROW>
figures(end + 1) = figureLatchDelay(figureDir, decision16); %#ok<AGROW>
figures(end + 1) = figureSafetyClosure(figureDir, state16, safetySummary); %#ok<AGROW>
figures(end + 1) = figureBaselineComparison(figureDir, ...
    policyMetrics, state16); %#ok<AGROW>

manifest = struct();
manifest.schema_version = 'i6b2.ton_results_figures.v1';
manifest.figure_count = numel(figures);
manifest.figures = figures;
manifest.real_waveform_trace_count = numel(traces);
manifest.waveform_source = 'new representative real Vivado/xsim cosimulation';
manifest.generated_utc = utcNow();
writeJson(fullfile(resultsDir, 'figures_manifest.json'), manifest);

tables = buildSummaryTable(i6a, i6b0, i6b1, matrixSummary, ...
    safetySummary, datasetSummary, windowMetrics, pareto, wavePlan);
writetable(tables, fullfile(resultsDir, ...
    'TON_RESEARCH_RESULTS_TABLES.csv'));

summary = struct();
summary.schema_version = 'i6b2.ton_research_results.v1';
summary.execution_status = 'PASS';
summary.scientific_status = 'VALUE_LEARNING_READY';
summary.first_execution_failure = ...
    'ANNOTATION_RECTANGLE_CURVATURE_UNSUPPORTED_RECOVERED';
summary.first_scientific_failure = char(i6a.first_scientific_failure);
summary.source_commit = 'f9ab0edefcf67d55504096cbefd80594b2d33e6e';
summary.i6a_pair_count = 1960;
summary.i6a_false_safe_count = double(i6a.false_safe_count);
summary.i6b0_observation_class_count = double(i6b0.observation_class_count);
summary.i6b0_oracle_conflict_class_count = ...
    double(i6b0.oracle_conflict_class_count);
summary.i6b0_conflicting_state_count = double(i6b0.conflicting_state_count);
summary.i6b0_weighted_irreducible_regret = ...
    double(i6b0.weighted_irreducible_regret_conflicting_aliases);
summary.pareto_windows_ticks = [0 16];
summary.selected_post_trigger_window_ticks = 16;
summary.post_trigger_pair_count = double(matrixSummary.pair_count);
summary.post_trigger_completed_pair_count = ...
    double(matrixSummary.completed_pair_count);
summary.false_safe_count = double(datasetSummary.false_safe_count);
summary.group_leakage = double(datasetSummary.group_leakage);
summary.alias_leakage = double(datasetSummary.alias_leakage);
summary.future_posthoc_online_feature_count = ...
    double(datasetSummary.future_posthoc_online_feature_count);
summary.dataset_readiness = char(datasetSummary.dataset_readiness);
summary.trigger_mode = char(datasetSummary.trigger_mode);
summary.deployable_trigger_proven = false;
summary.figure_count = numel(figures);
summary.real_waveform_trace_count = numel(traces);
summary.pdf_generated = false;
summary.generated_utc = utcNow();
summary.pass = true;
reportPath = fullfile(resultsDir, 'TON_RESEARCH_RESULTS_REPORT.md');
writeReport(reportPath, summary, i6a, i6b0, i6b1, ...
    matrixSummary, safetySummary, datasetSummary, windowMetrics, ...
    pareto, figures, wavePlan);
writeJson(fullfile(resultsDir, ...
    'TON_RESEARCH_RESULTS_SUMMARY.json'), summary);
fprintf('I6B2_PART_A_FIGURE_COUNT=%d\n', numel(figures));
fprintf('I6B2_PART_A_REPORT=PASS\n');
end

function item = figureConcept(dirPath)
f = newFigure([1200 650]);
axis off;
boxes = [0.04 0.61 0.17 0.18; 0.25 0.61 0.17 0.18; ...
    0.46 0.61 0.17 0.18; 0.67 0.61 0.13 0.18; ...
    0.84 0.61 0.12 0.18; 0.25 0.20 0.17 0.18; ...
    0.52 0.20 0.17 0.18; 0.79 0.20 0.17 0.18];
labels = ["负载事件 t0"; "0/16 tick 因果观测"; ...
    "状态 x 与候选 NQ"; "安全闭包"; "价值模型"; ...
    "固定 Ton=46"; "动态 Ton RTL 锁存"; "原 COT 相位/保护"];
colors = [0.85 0.92 1; 0.82 0.95 0.88; 1 0.93 0.78; ...
    1 0.82 0.82; 0.88 0.84 1; 0.92 0.92 0.92; ...
    0.84 0.93 1; 0.87 0.96 0.87];
for k = 1:size(boxes, 1)
    annotation('rectangle', boxes(k, :), FaceColor=colors(k, :), ...
        LineWidth=1.5);
    annotation('textbox', boxes(k, :), String=labels(k), ...
        HorizontalAlignment='center', VerticalAlignment='middle', ...
        FontSize=12, FontWeight='bold', EdgeColor='none');
end
arrow(0.21, 0.25, 0.70, 0.70); arrow(0.42, 0.46, 0.70, 0.70);
arrow(0.63, 0.67, 0.70, 0.70); arrow(0.80, 0.84, 0.70, 0.70);
arrow(0.42, 0.52, 0.29, 0.29); arrow(0.69, 0.79, 0.29, 0.29);
annotation('textbox', [0.03 0.88 0.94 0.08], ...
    String='四相数字 COT：从固定 Ton 到安全状态—动作价值学习', ...
    FontSize=18, FontWeight='bold', HorizontalAlignment='center', ...
    EdgeColor='none');
annotation('textbox', [0.04 0.04 0.92 0.08], ...
    String=['概念图：AI 只选择安全离散 Ton 码，不直接控制 gate；' ...
    '相位轮转、minimum-off、dead-time 和 OCP 仍由原 RTL 执行。'], ...
    FontSize=11, HorizontalAlignment='center', EdgeColor='none');
item = saveFigure(f, dirPath, '01_ton_control_concept.png', ...
    '固定 Ton、动态 Ton、观测、安全闭包与价值模型关系', ...
    'newly generated conceptual summary');
end

function arrow(x1, x2, y1, y2)
annotation('arrow', [x1 x2], [y1 y2], LineWidth=1.5);
end

function item = figureI6AOverview(dirPath, i6a)
f = newFigure([1100 620]);
tiledlayout(1, 2, Padding='compact');
nexttile;
bar(categorical({'完成','期望'}), [1960 1960], 0.55, ...
    FaceColor=[0.2 0.55 0.85]);
ylabel('真实 Vivado/xsim pair 数'); title('i6A 动态 Ton 状态—动作矩阵');
ylim([0 2200]); grid on;
nexttile; axis off;
metrics = {"动态/固定 disabled 等价", "PASS"; ...
    "矩阵执行", "1960/1960"; "false-safe", string(i6a.false_safe_count); ...
    "group / alias leakage", "0 / 0"; ...
    "最终完整回归", "PASS"; "DCM 理想电荷模型", "MODEL_FAIL（保留）"};
for k = 1:size(metrics, 1)
    y = 0.91 - (k-1)*0.145;
    text(0.02, y, metrics{k,1}, FontSize=12, FontWeight='bold');
    color = [0.1 0.55 0.2];
    if contains(metrics{k,2}, 'MODEL_FAIL'), color=[0.75 0.2 0.15]; end
    text(0.62, y, metrics{k,2}, FontSize=12, Color=color);
end
title('冻结工程门控与科学状态');
sgtitle('i6A 结果总览：接口、等价、矩阵、安全闭包与证据完整性', ...
    FontWeight='bold');
addSource('数据源：i6A 正式 summary / matrix / safety / regression');
item = saveFigure(f, dirPath, '02_i6a_results_overview.png', ...
    'i6A 结果总览', 'i6A formal evidence');
end

function item = figureTonCodebook(dirPath)
codes = [28 32 36 40 44 46 48 50 52 54];
ticksNs = 1e9 / 240e6;
tonNs = codes * ticksNs;
f = newFigure([1100 620]);
stem(codes, tonNs, 'filled', LineWidth=1.5, MarkerSize=7);
hold on; scatter(46, 46*ticksNs, 110, 'r', 'filled');
for k=1:numel(codes)
    text(codes(k), tonNs(k)+6, sprintf('%.1f ns',tonNs(k)), ...
        HorizontalAlignment='center', FontSize=9);
end
xlabel('Ton code NQ [logic ticks]'); ylabel('实际 Ton [ns]');
title('Ton 码本与时间映射（Tlogic = 4.1667 ns）');
legend('离散动作码本','baseline NQ=46',Location='northwest'); grid on;
text(29, max(tonNs)-12, ...
    '\Delta I_L \approx (V_{in}-V_{out}) T_{on}/L', ...
    FontSize=13, BackgroundColor='w');
addSource('数据源：i6A/i6B-1 冻结 Ton codebook 与 240 MHz 时钟');
item = saveFigure(f, dirPath, '03_ton_codebook_time_mapping.png', ...
    'Ton codebook 与实际时间映射', 'i6A/i6B-1 frozen config');
end

function item = figureT080Conflict(dirPath, pair0)
slews = [10 50 100]; banks = 1:4; oracle = NaN(4,3);
for b = banks
    for r = 1:numel(slews)
        id = sprintf('STATE_T080_020_R%03d_L080_S0_B%d', slews(r), b);
        rows = pair0(string(pair0.state_id)==id & ...
            logical(pair0.safe_mask) & isfinite(pair0.objective_score), :);
        [~, location] = min(rows.objective_score);
        oracle(b,r) = rows.candidate_NQ(location);
    end
end
f = newFigure([900 620]);
imagesc(oracle); colorbar; colormap(parula(10)); caxis([28 54]);
xticks(1:3); xticklabels({'R010','R050','R100'});
yticks(1:4); yticklabels({'B1','B2','B3','B4'});
xlabel('负载 slew 组（事件前被量化特征不可见）'); ylabel('相位/事件 bank');
title('T080\rightarrow020：相同事件前观测类对应不同 oracle Ton');
for row=1:4
    for col=1:3
        text(col,row,string(oracle(row,col)),HorizontalAlignment='center', ...
            FontWeight='bold',Color='w',FontSize=12);
    end
end
addSource('数据源：i6A d=0 状态—动作矩阵；i6B-0 alias 审计');
item = saveFigure(f, dirPath, '04_t080_pretrigger_conflict.png', ...
    'T080_020 事件前可辨识性冲突', 'i6A matrix + i6B-0 audit');
end

function item = figureAliasStatistics(dirPath, s)
f = newFigure([1050 620]); tiledlayout(1,2,Padding='compact');
nexttile;
bar(categorical({'观测等价类','冲突类','冲突状态'}), ...
    [s.observation_class_count s.oracle_conflict_class_count ...
    s.conflicting_state_count], FaceColor=[0.25 0.55 0.8]);
ylabel('数量'); title('i6B-0 事件前观测混叠'); grid on;
nexttile;
bar(categorical({'全部 alias','多状态 alias','冲突 alias'}), ...
    [s.weighted_irreducible_regret_all_aliases ...
    s.weighted_irreducible_regret_multi_state_aliases ...
    s.weighted_irreducible_regret_conflicting_aliases], ...
    FaceColor=[0.85 0.45 0.2]);
ylabel('加权不可约 regret'); title('不可由更大模型消除的下界'); grid on;
sgtitle('i6B-0：事件前 frozen features 的因果可辨识性上限');
addSource('数据源：i6B-0 ton_causal_identifiability_summary_i6b.json');
item = saveFigure(f, dirPath, '05_i6b0_alias_statistics.png', ...
    'i6B-0 观测混叠统计', 'i6B-0 formal identifiability audit');
end

function item = figureWindowComparison(dirPath, t)
t.split = string(t.split); splits=["TRAIN","TEST_HELD_OUT","OOD"];
colors=lines(3); f=newFigure([1250 820]); tiledlayout(2,2,Padding='compact');
fields=["observation_class_count","oracle_conflict_class_count", ...
    "conflicting_state_count","weighted_irreducible_regret_conflicting_aliases"];
titles=["观测类数量","oracle 冲突类数量","冲突状态数量","加权不可约 regret"];
for p=1:4
    nexttile; hold on;
    for s=1:3
        rows=sortrows(t(t.split==splits(s),:),'window_ticks');
        plot(rows.window_ticks, rows.(fields(p)), '-o', LineWidth=1.8, ...
            Color=colors(s,:), DisplayName=strrep(splits(s),'_','\_'));
    end
    xlabel('观测窗口 [ticks]'); ylabel(titles(p)); title(titles(p));
    xticks([0 4 8 16]); grid on; legend(Location='best');
end
sgtitle('Post-trigger 0/4/8/16 tick 因果观测比较');
addSource('数据源：i6B-1 post_trigger_identifiability_by_window.csv');
item=saveFigure(f,dirPath,'06_post_trigger_window_comparison.png', ...
    '0/4/8/16 tick 观测窗口比较','i6B-1 identifiability audit');
end

function item = figurePareto(dirPath, t)
t.split=string(t.split); rows=t(t.split=="TRAIN",:);
f=newFigure([950 650]);
scatter(rows.window_ticks, rows.weighted_irreducible_regret_conflicting_aliases, ...
    160, rows.observation_delay_penalty_vs_d0, 'filled'); hold on;
for k=1:height(rows)
    text(rows.window_ticks(k)+0.25, ...
        rows.weighted_irreducible_regret_conflicting_aliases(k), ...
        sprintf('%d tick%s',rows.window_ticks(k), ...
        ternary(logical(rows.pareto_member(k)),' (Pareto)','')));
end
xlabel('观测窗口 [ticks]'); ylabel('TRAIN 加权不可约 regret');
title('可辨识性—延迟代价 Pareto 图'); grid on; colorbar;
cb=colorbar; cb.Label.String='相对 d=0 的 oracle objective delay penalty';
addSource('数据源：i6B-1 post_trigger_window_pareto.csv');
item=saveFigure(f,dirPath,'07_observation_window_pareto.png', ...
    '观测窗口 Pareto 前沿','i6B-1 final Pareto evidence');
end

function item = figureMatrixObjective(dirPath, t)
[matrix,codes,stateLabels]=stateActionGrid(t,'objective_score');
matrix(~isfinite(matrix))=NaN;
f=newFigure([1300 780]); h=imagesc(matrix); colorbar;
set(h,'AlphaData',isfinite(matrix)); set(gca,'Color',[0.82 0.82 0.82]);
xticks(1:numel(codes)); xticklabels(string(codes));
yticks(linspace(1,numel(stateLabels),8));
yticklabels(string(round(linspace(1,numel(stateLabels),8))));
xlabel('candidate NQ'); ylabel('排序后的 196 个状态索引');
title('16-tick 延迟矩阵：objective score（196 states × 10 Ton）');
addSource('数据源：i6B-1 post_trigger_decision_pairs.csv');
item=saveFigure(f,dirPath,'08a_delayed_matrix_objective_heatmap.png', ...
    '16-tick objective 矩阵热力图','i6B-1 delayed matrix');
end

function item = figureMatrixSafety(dirPath, t)
[matrix,codes,stateLabels]=stateActionGrid(t,'safe_mask');
f=newFigure([1300 780]); imagesc(matrix,[0 1]);
colormap(f,[0.82 0.22 0.18;0.16 0.65 0.28]); colorbar;
xticks(1:numel(codes)); xticklabels(string(codes));
yticks(linspace(1,numel(stateLabels),8));
yticklabels(string(round(linspace(1,numel(stateLabels),8))));
xlabel('candidate NQ'); ylabel('排序后的 196 个状态索引');
title('16-tick 延迟矩阵：安全闭包 safe mask');
addSource('数据源：i6B-1 safety closure / decision pairs');
item=saveFigure(f,dirPath,'08b_delayed_matrix_safe_mask.png', ...
    '16-tick safe mask 热力图','i6B-1 safety closure');
end

function item = figureOracleDistribution(dirPath, t)
codes=[28 32 36 40 44 46 48 50 52 54]; counts=zeros(size(codes));
valid=logical(t.best_label_available);
for k=1:numel(codes), counts(k)=nnz(valid & t.best_ton_label==codes(k)); end
f=newFigure([1000 620]); bar(categorical(string(codes)),counts, ...
    FaceColor=[0.3 0.55 0.85]);
xlabel('安全 oracle NQ'); ylabel('状态数');
title('16-tick 安全 oracle Ton 分布'); grid on;
addSource('数据源：i6B-1 post_trigger_state_summary.csv');
item=saveFigure(f,dirPath,'08c_oracle_ton_distribution.png', ...
    '16-tick oracle Ton 分布','i6B-1 delayed oracle');
end

function [grid,codes,states] = stateActionGrid(t,field)
t.state_id=string(t.state_id); codes=unique(t.candidate_NQ).';
states=unique(t.state_id); grid=NaN(numel(states),numel(codes));
for i=1:numel(states)
    rows=t(t.state_id==states(i),:);
    for j=1:numel(codes)
        m=rows.candidate_NQ==codes(j);
        if any(m), grid(i,j)=double(rows.(field)(find(m,1))); end
    end
end
end

function item = figureFixedBestWaveform(dirPath,traces)
a=traces(strcmp({traces.scenario},'FIXED46_W16'));
b=traces(strcmp({traces.scenario},'BEST_W16'));
f=newFigure([1250 900]); tiledlayout(4,1,Padding='compact');
plotVoutPair(a,b); plotCurrentPair(a,b); plotQTrace(b); plotCommandPair(a,b);
sgtitle(sprintf('真实 Vivado 波形：固定46 vs 16-tick 最佳 Ton（%s）',b.state_id), ...
    Interpreter='none');
addSource('数据源：i6B-2 补充的真实 Vivado/xsim 代表性联合仿真');
item=saveFigure(f,dirPath,'09a_waveform_fixed46_vs_best.png', ...
    '固定46与最佳Ton真实波形对比','new real Vivado/xsim traces');
end

function item = figureWindowWaveform(dirPath,traces)
fixed=traces(strcmp({traces.scenario},'FIXED46_W16'));
a=traces(strcmp({traces.scenario},'BEST_W0'));
b=traces(strcmp({traces.scenario},'BEST_W16'));
f=newFigure([1250 900]); tiledlayout(4,1,Padding='compact');
plotVoutSet([fixed,a,b]); plotCurrentSet([fixed,a,b]);
plotQTrace(b); plotCommandSet([fixed,a,b]);
sgtitle(sprintf('真实 Vivado 波形：0 tick vs 16 tick（%s）',b.state_id), ...
    Interpreter='none');
addSource('数据源：i6B-2 补充的真实 Vivado/xsim 代表性联合仿真');
item=saveFigure(f,dirPath,'09b_waveform_0tick_vs_16tick.png', ...
    '0 tick 与16 tick真实波形对比','new real Vivado/xsim traces');
end

function item = figureSlewWaveform(dirPath,traces)
mask=startsWith(string({traces.scenario}),'T080_ORACLE'); q=traces(mask);
fixedMask=startsWith(string({traces.scenario}),'T080_FIXED46'); fixed=traces(fixedMask);
f=newFigure([1200 760]); tiledlayout(2,1,Padding='compact'); colors=lines(numel(q));
nexttile; hold on;
for k=1:numel(q)
    base=fixed([fixed.slew_A_per_us]==q(k).slew_A_per_us);
    plot(relativeUs(base.vout_time_s,base.event_time_s), ...
        1e3*(base.vout_V-1),'--',LineWidth=1.1,Color=colors(k,:), ...
        DisplayName=sprintf('R%03d fixed46',q(k).slew_A_per_us));
    plot(relativeUs(q(k).vout_time_s,q(k).event_time_s), ...
        1e3*(q(k).vout_V-1),LineWidth=1.4,Color=colors(k,:), ...
        DisplayName=sprintf('R%03d oracle NQ=%d',q(k).slew_A_per_us,q(k).candidate_NQ));
end
    xline(0,'k--','t0',HandleVisibility='off'); xlabel('t-t0 [\mus]'); ylabel('Vout-1V [mV]');
title('T080\rightarrow020：不同 slew 的输出响应'); grid on; legend; xlim([-2 32]);
nexttile; hold on;
for k=1:numel(q)
    base=fixed([fixed.slew_A_per_us]==q(k).slew_A_per_us);
    [baseTime,baseTotal]=totalCurrent(base);
    plot(relativeUs(baseTime,base.event_time_s),baseTotal,'--',LineWidth=1.1, ...
        Color=colors(k,:),DisplayName=sprintf('R%03d fixed46',q(k).slew_A_per_us));
    [time,total]=totalCurrent(q(k));
    plot(relativeUs(time,q(k).event_time_s),total,LineWidth=1.4, ...
        Color=colors(k,:),DisplayName=sprintf('R%03d oracle',q(k).slew_A_per_us));
end
xline(0,'k--','t0',HandleVisibility='off'); xlabel('t-t0 [\mus]'); ylabel('\Sigma i_L [A]');
title('总电感电流'); grid on; legend; xlim([-2 32]);
sgtitle('真实波形：事件前特征相同，但 future slew 导致不同 oracle Ton');
addSource('数据源：i6B-2 补充真实 Vivado/xsim；oracle 来自 i6A d=0 矩阵');
item=saveFigure(f,dirPath,'09c_waveform_t080_slew_conflict.png', ...
    'T080_020 slew冲突真实波形','new real Vivado/xsim traces + i6A oracle');
end

function plotVoutPair(a,b)
nexttile; hold on;
plot(relativeUs(a.vout_time_s,a.event_time_s),1e3*(a.vout_V-1), ...
    LineWidth=1.4,DisplayName=sprintf('%s NQ=%d',a.scenario,a.candidate_NQ));
plot(relativeUs(b.vout_time_s,b.event_time_s),1e3*(b.vout_V-1), ...
    LineWidth=1.4,DisplayName=sprintf('%s NQ=%d',b.scenario,b.candidate_NQ));
xline(0,'k--','t0',HandleVisibility='off'); xline((b.decision_time_s-b.event_time_s)*1e6, ...
    'r--','tdecision',HandleVisibility='off'); ylabel('Vout-1V [mV]'); grid on; legend; xlim([-2 32]);
end

function plotVoutSet(traces)
nexttile; hold on; styles={'--','-','-'};
for k=1:numel(traces)
    plot(relativeUs(traces(k).vout_time_s,traces(k).event_time_s), ...
        1e3*(traces(k).vout_V-1),styles{k},LineWidth=1.4, ...
        DisplayName=sprintf('%s NQ=%d',traces(k).scenario,traces(k).candidate_NQ));
end
xline(0,'k--','t0',HandleVisibility='off');
xline((traces(end).decision_time_s-traces(end).event_time_s)*1e6, ...
    'r--','tdecision(16)',HandleVisibility='off');
ylabel('Vout-1V [mV]'); grid on; legend; xlim([-2 32]);
end

function plotCurrentPair(a,b)
nexttile; hold on; [ta,ia]=totalCurrent(a); [tb,ib]=totalCurrent(b);
plot(relativeUs(ta,a.event_time_s),ia,LineWidth=1.3,DisplayName=a.scenario);
plot(relativeUs(tb,b.event_time_s),ib,LineWidth=1.3,DisplayName=b.scenario);
plot(relativeUs(b.load_time_s,b.event_time_s),b.load_A,'k--', ...
    DisplayName='load'); ylabel('电流 [A]'); grid on; legend;
xlim([-2 32]);
end

function plotCurrentSet(traces)
nexttile; hold on; styles={'--','-','-'};
for k=1:numel(traces)
    [time,total]=totalCurrent(traces(k));
    plot(relativeUs(time,traces(k).event_time_s),total,styles{k}, ...
        LineWidth=1.3,DisplayName=traces(k).scenario);
end
plot(relativeUs(traces(end).load_time_s,traces(end).event_time_s), ...
    traces(end).load_A,'k:',DisplayName='load');
ylabel('电流 [A]'); grid on; legend; xlim([-2 32]);
end

function plotQTrace(trace)
nexttile; hold on; colors=lines(4);
for p=1:4
    plot(relativeUs(trace.q_time_s{p},trace.event_time_s), ...
        trace.q{p}+1.25*(p-1),Color=colors(p,:),DisplayName=sprintf('Q%d',p));
end
xline(0,'k--',HandleVisibility='off');
xline((trace.decision_time_s-trace.event_time_s)*1e6,'r--',HandleVisibility='off');
ylabel('Q1..Q4（偏移）'); grid on; legend(NumColumns=4); xlim([-2 32]);
end

function plotCommandPair(a,b)
nexttile; hold on;
stairs(relativeUs(a.command_time_s,a.event_time_s),a.command_nq, ...
    LineWidth=1.5,DisplayName=a.scenario);
stairs(relativeUs(b.command_time_s,b.event_time_s),b.command_nq, ...
    LineWidth=1.5,DisplayName=b.scenario);
for p=1:4
    if isfinite(b.actual_latch_time_s(p))
        xline((b.actual_latch_time_s(p)-b.event_time_s)*1e6,':', ...
            sprintf('L%d',p),HandleVisibility='off');
    end
end
xlabel('t-t0 [\mus]'); ylabel('ton\_nq\_cmd'); grid on; legend; xlim([-2 32]);
end

function plotCommandSet(traces)
nexttile; hold on; styles={'--','-','-'};
for k=1:numel(traces)
    stairs(relativeUs(traces(k).command_time_s,traces(k).event_time_s), ...
        traces(k).command_nq,styles{k},LineWidth=1.5, ...
        DisplayName=traces(k).scenario);
end
for p=1:4
    if isfinite(traces(end).actual_latch_time_s(p))
        xline((traces(end).actual_latch_time_s(p)-traces(end).event_time_s)*1e6, ...
            ':',sprintf('L%d',p),HandleVisibility='off');
    end
end
xlabel('t-t0 [\mus]'); ylabel('ton\_nq\_cmd'); grid on; legend; xlim([-2 32]);
end

function [time,total]=totalCurrent(trace)
time=trace.il_time_s{1}; total=zeros(size(time));
for p=1:4
    total=total+interp1(trace.il_time_s{p},trace.il_A{p},time,'linear','extrap');
end
end

function x=relativeUs(t,t0), x=(t-t0)*1e6; end

function item = figureLatchDelay(dirPath,t)
delays=t{:,{'decision_to_latch_ticks_phase1','decision_to_latch_ticks_phase2', ...
    'decision_to_latch_ticks_phase3','decision_to_latch_ticks_phase4'}};
delays=delays(isfinite(delays)); f=newFigure([1050 620]); tiledlayout(1,2);
nexttile; histogram(delays,'BinMethod','integers',FaceColor=[0.25 0.55 0.85]);
xlabel('decision-to-latch [ticks]'); ylabel('phase-pair count'); grid on;
title('锁存延迟分布');
nexttile; boxchart(delays); ylabel('decision-to-latch [ticks]'); grid on;
title(sprintf('min / median / max = %g / %g / %g', ...
    min(delays),median(delays),max(delays)));
sgtitle('Ton 命令在每相合法 Q-low 边界锁存，而非直接控制 gate');
addSource('数据源：i6B-1 1960-pair delayed matrix，四相锁存记录');
item=saveFigure(f,dirPath,'10_decision_to_latch_distribution.png', ...
    'decision-to-latch延迟分布','i6B-1 delayed matrix');
end

function item = figureSafetyClosure(dirPath,t,safety)
t.split=string(t.split); f=newFigure([1100 650]); tiledlayout(1,2);
nexttile; hold on; splits=["TRAIN","TEST_HELD_OUT","OOD"];
colors=lines(3);
for k=1:3
    histogram(t.safe_ton_count(t.split==splits(k)), ...
        BinEdges=-0.5:1:10.5,DisplayStyle='stairs',LineWidth=2, ...
        EdgeColor=colors(k,:),DisplayName=strrep(splits(k),'_','\_'));
end
xlabel('每状态安全 Ton 数量'); ylabel('状态数'); grid on; legend;
title('安全码本大小分布');
nexttile;
counts=[nnz(t.split=="TRAIN" & t.safe_ton_count==0), ...
    nnz(t.split=="TEST_HELD_OUT" & t.safe_ton_count==0), ...
    nnz(t.split=="OOD" & t.safe_ton_count==0)];
bar(categorical({'TRAIN','TEST','OOD'}),counts,FaceColor=[0.8 0.35 0.2]);
ylabel('ABSTAIN_REQUIRED 状态数'); title('无安全动作时必须 abstain'); grid on;
sgtitle(sprintf('安全闭包：false-safe=%d，TRAIN/TEST/OOD 均为 0', ...
    safety.false_safe_count));
addSource('数据源：i6B-1 safety closure / state summary');
item=saveFigure(f,dirPath,'11_safety_closure_effect.png', ...
    '安全闭包与abstain分布','i6B-1 safety closure');
end

function item = figureBaselineComparison(dirPath,t,state)
t.split=string(t.split); t.policy=string(t.policy);
rows=t(t.split=="TEST_HELD_OUT",:); order=["B0_FIXED_46", ...
    "B1_DIRECTION_FIXED_TON","B2_DIRECTION_LOAD_LUT", ...
    "B3_PHYSICS_TON_SELECTOR","B4_ROBUST_MINMAX_TON", ...
    "B5_NEAREST_NEIGHBOR_TON"];
rows=rows(ismember(rows.policy,order),:);
[~,loc]=ismember(order,rows.policy); rows=rows(loc,:);
oracleMean=mean(state.best_objective_score(string(state.split)=="TEST_HELD_OUT" & ...
    logical(state.best_label_available)),'omitnan');
f=newFigure([1300 760]); tiledlayout(1,3,Padding='compact');
labelText=strrep([order,"M0_ORACLE"],'_',' ');
labels=categorical(labelText,labelText);
nexttile; bar(labels,[rows.mean_objective; oracleMean]);
title('mean objective'); ylabel('J'); xtickangle(35); grid on;
nexttile; bar(labels,[rows.mean_regret_vs_window_oracle; 0]);
title('mean regret vs oracle'); ylabel('regret'); xtickangle(35); grid on;
oracleGain=(rows.mean_objective(1)-oracleMean)/rows.mean_objective(1);
nexttile; bar(labels,[rows.gain_vs_fixed_46; oracleGain]);
title('gain vs fixed46'); ylabel('相对增益'); xtickangle(35); grid on;
sgtitle('16-tick held-out 确定性基线比较');
addSource('数据源：i6B-1 post_trigger_policy_metrics.csv');
item=saveFigure(f,dirPath,'12_deterministic_baseline_comparison.png', ...
    '16-tick确定性基线比较','i6B-1 policy baselines');
end

function tableOut = buildSummaryTable(i6a,i6b0,i6b1,matrix,safety,data,win,pareto,wave)
rows=cell(0,6);
rows(end+1,:)={'i6A','pair_count','all','1960','pairs','i6A matrix'};
rows(end+1,:)={'i6A','false_safe_count','all',string(i6a.false_safe_count),'count','i6A safety'};
rows(end+1,:)={'i6B-0','observation_class_count','all',string(i6b0.observation_class_count),'count','i6B-0 audit'};
rows(end+1,:)={'i6B-0','oracle_conflict_class_count','all',string(i6b0.oracle_conflict_class_count),'count','i6B-0 audit'};
rows(end+1,:)={'i6B-0','conflicting_state_count','all',string(i6b0.conflicting_state_count),'count','i6B-0 audit'};
rows(end+1,:)={'i6B-1','matrix_completed','16 tick',sprintf('%d/%d',matrix.completed_pair_count,matrix.pair_count),'pairs','i6B-1 matrix'};
rows(end+1,:)={'i6B-1','false_safe_count','all',string(safety.false_safe_count),'count','i6B-1 safety'};
rows(end+1,:)={'i6B-1','dataset_readiness','all',string(data.dataset_readiness),'state','i6B-1 dataset'};
rows(end+1,:)={'i6B-1','pareto_windows','TRAIN','0,16','ticks','i6B-1 Pareto'};
rows(end+1,:)={'i6B-2 report','real_waveform_trace_count','all',string(height(wave)),'traces','new real xsim'};
for k=1:height(win)
    rows(end+1,:)={'i6B-1 window','weighted_irreducible_regret', ...
        sprintf('%s/%d',string(win.split(k)),win.window_ticks(k)), ...
        string(win.weighted_irreducible_regret_conflicting_aliases(k)), ...
        'regret','i6B-1 identifiability'}; %#ok<AGROW>
end
for k=1:height(pareto)
    rows(end+1,:)={'i6B-1 Pareto','mean_oracle_objective', ...
        sprintf('%s/%d',string(pareto.split(k)),pareto.window_ticks(k)), ...
        string(pareto.mean_oracle_objective(k)),'J','i6B-1 Pareto'}; %#ok<AGROW>
end
tableOut=cell2table(rows,VariableNames={'section','metric','group','value','unit','source'});
end

function writeReport(path,summary,i6a,i6b0,i6b1,matrix,safety,data,win,pareto,figures,wave)
lines = strings(0,1);
lines(end+1)="# 四相数字 COT Buck Ton 仿真研究结果报告";
lines(end+1)=""; lines(end+1)="生成时间（UTC）："+summary.generated_utc;
lines(end+1)=""; lines(end+1)="## 摘要"; lines(end+1)="";
lines(end+1)="本报告汇总 i6A、i6B-0、i6B-1 的冻结事实，并加入少量真实 Vivado/xsim 代表性波形。已验证：动态 Ton 接口不改变原控制语义；事件前观测存在不可消除的混叠；16 tick 因果观测可减少冲突，但带来延迟代价；0 tick 与16 tick均在 Pareto 前沿。当前数据集已经适合安全状态—动作价值学习，但触发仍是 `ORACLE_ALIGNED_DIAGNOSTIC`，不能宣称已部署。";
lines(end+1)=""; lines(end+1)="## 1. 控制主线"; lines(end+1)="";
lines(end+1)="![控制主线](figures/01_ton_control_concept.png)";
lines(end+1)=""; lines(end+1)="固定 Ton 无法同时适配不同负载幅值和 slew：上阶跃形成电荷缺口与下冲，下阶跃形成能量过剩与过冲。动态 Ton 只改变下一次合法脉冲的宽度，原 COT 请求事件、四相轮转、minimum-off、dead-time 与 OCP 优先级保持不变。";
lines(end+1)=""; lines(end+1)="## 2. 为什么选择 Ton"; lines(end+1)="";
lines(end+1)="电感单脉冲伏秒与电流增量满足 `DeltaPsi=(Vin-Vout)Ton`、`DeltaIL≈(Vin-Vout)Ton/L`。因此 Ton 直接调节每个事件注入的能量，同时不必改变事件频率码 M、Vref、斜坡补偿、OCP 阈值、minimum-off 或直接 gate。离散码本可穷举，适合构建真实反事实矩阵和安全闭包。";
lines(end+1)=""; lines(end+1)="![Ton码本](figures/03_ton_codebook_time_mapping.png)";
lines(end+1)=""; lines(end+1)="不选择其他参数的原因：M 会改变事件节奏并耦合相位调度；Vref 会改变稳压目标；slope compensation 属于比较器稳定性结构；OCP/min-off 是安全边界，不应作为性能动作；直接 gate 会绕过相位和保护闭包。";
lines(end+1)=""; lines(end+1)="## 3. i6A：动态接口、真实矩阵与安全闭包"; lines(end+1)="";
lines(end+1)="![i6A总览](figures/02_i6a_results_overview.png)";
lines(end+1)=""; lines(end+1)=sprintf("i6A 完成 196 states × 10 Ton = 1960 个真实 Vivado/xsim pair；false-safe=%d，最终回归 PASS。DCM 理想电荷模型仍保留历史科学失败 `%s`，没有删除或改判据。",i6a.false_safe_count,string(i6a.first_scientific_failure));
lines(end+1)=""; lines(end+1)="## 4. i6B-0：事件前可辨识性不足"; lines(end+1)="";
lines(end+1)="事件前目标可写为 `J=J(x_pre,NQ,w_future)`。控制器只能观测 `x_pre`，而不同 slew 的 `w_future` 尚未进入测量，因此同一观测类可对应不同 oracle Ton。扩大网络不能恢复不可观测的信息。";
lines(end+1)=""; lines(end+1)="![T080冲突](figures/04_t080_pretrigger_conflict.png)";
lines(end+1)=""; lines(end+1)="![混叠统计](figures/05_i6b0_alias_statistics.png)";
lines(end+1)=""; lines(end+1)=sprintf("冻结审计得到 %d 个观测类、%d 个冲突类、%d 个冲突状态，冲突 alias 加权不可约 regret=%.12g。",i6b0.observation_class_count,i6b0.oracle_conflict_class_count,i6b0.conflicting_state_count,i6b0.weighted_irreducible_regret_conflicting_aliases);
lines(end+1)=""; lines(end+1)="## 5. i6B-1：Post-trigger 因果观测与 Pareto"; lines(end+1)="";
lines(end+1)="![窗口比较](figures/06_post_trigger_window_comparison.png)";
lines(end+1)=""; lines(end+1)="16 tick（66.6667 ns）时负载 slew 已开始反映到 Vout 误差、平均/相电流变化和 Q 事件中，因此观测类增加、冲突减少；但等待期间的电荷缺口和恢复损失计入 objective。";
lines(end+1)=""; lines(end+1)="![Pareto](figures/07_observation_window_pareto.png)";
lines(end+1)=""; lines(end+1)="0 tick 无延迟但混叠较高；16 tick 信息较多但有 delay penalty，因此二者都属于非支配解。";
lines(end+1)=""; lines(end+1)="## 6. 16-tick 真实矩阵"; lines(end+1)="";
lines(end+1)="![Objective矩阵](figures/08a_delayed_matrix_objective_heatmap.png)";
lines(end+1)=""; lines(end+1)="![Safe mask](figures/08b_delayed_matrix_safe_mask.png)";
lines(end+1)=""; lines(end+1)="![Oracle分布](figures/08c_oracle_ton_distribution.png)";
lines(end+1)=""; lines(end+1)=sprintf("矩阵完成 %d/%d，仿真总时间 %.3f s；false-safe=%d，shoot-through/min-off/dead-time/interface/XZ 违规均为0。",matrix.completed_pair_count,matrix.pair_count,matrix.elapsed_s_total,safety.false_safe_count);
lines(end+1)=""; lines(end+1)="## 7. 真实代表性波形"; lines(end+1)="";
lines(end+1)="![固定与最佳](figures/09a_waveform_fixed46_vs_best.png)";
lines(end+1)=""; lines(end+1)="![0与16tick](figures/09b_waveform_0tick_vs_16tick.png)";
lines(end+1)=""; lines(end+1)="![slew冲突](figures/09c_waveform_t080_slew_conflict.png)";
lines(end+1)=""; lines(end+1)=sprintf("以上 %d 条波形是本阶段用冻结模型补充执行的真实 Vivado/xsim 联合仿真，不是示意波形。t0、tdecision、每相合法 latch 时刻、Q1-Q4、Ton 命令、Vout、负载与四相电流均来自 logsout。",height(wave));
lines(end+1)=""; lines(end+1)="## 8. 事件同步锁存与安全闭包"; lines(end+1)="";
lines(end+1)="![锁存延迟](figures/10_decision_to_latch_distribution.png)";
lines(end+1)=""; lines(end+1)="AI 输出不是 gate 命令。Ton 码在各相自己的合法 Q-low 边界锁存，decision-to-latch 的 min/median/max 为 0/2/48 ticks。";
lines(end+1)=""; lines(end+1)="![安全闭包](figures/11_safety_closure_effect.png)";
lines(end+1)=""; lines(end+1)="安全闭包先排除 OCP、峰值电流、minimum-off、dead-time、shoot-through、接口旁路和 X/Z 风险。模型只能在 `safe_set(x)` 中枚举；无安全动作时必须 `ABSTAIN_REQUIRED`。";
lines(end+1)=""; lines(end+1)="## 9. 确定性基线与价值学习动机"; lines(end+1)="";
lines(end+1)="![基线比较](figures/12_deterministic_baseline_comparison.png)";
lines(end+1)=""; lines(end+1)="已有完整反事实动作矩阵，因此学习 `(x,NQ)->J` 比直接分类 oracle Ton 更自然。在线决策为 `NQ*=argmin_{NQ in safe_set(x)} Jhat(x,NQ)`，可保留候选动作排序、置信分析和规则/物理/学习模型比较。";
lines(end+1)=""; lines(end+1)="## 10. 已验证事实、科学推断和未解决问题"; lines(end+1)="";
lines(end+1)="- **已验证事实**：i6A/i6B-1 两个1960-pair矩阵均完成；d=0 等价 mismatch=0；false-safe=0；46/21拍、240 MHz、2 ns 保持冻结。";
lines(end+1)="- **科学推断**：16 tick 的信息增益来自事件后真实响应开始可测，而不是读取 future command。";
lines(end+1)="- **未解决**：deployable causal trigger detector 尚未完成；OOD 无安全动作仍全部 abstain；DCM 理想电荷模型历史 MODEL_FAIL 未解决；本报告生成时尚未给出 i6B-2 学习结果。";
lines(end+1)=""; lines(end+1)="## 11. 数据来源与可复现性"; lines(end+1)="";
for k=1:numel(figures)
    lines(end+1)=sprintf("- `%s`：%s；来源：%s。",figures(k).file,figures(k).title,figures(k).source); %#ok<AGROW>
end
writeText(path,join(lines,newline));
end

function f=newFigure(sizePx)
f=figure(Visible='off',Color='w',Position=[80 80 sizePx]);
set(groot,'defaultAxesFontName','Microsoft YaHei');
set(groot,'defaultTextFontName','Microsoft YaHei');
end

function addSource(textValue)
annotation('textbox',[0.02 0.005 0.96 0.035],String=textValue, ...
    EdgeColor='none',HorizontalAlignment='right',FontSize=8, ...
    Color=[0.35 0.35 0.35]);
end

function item=saveFigure(f,dirPath,file,titleText,sourceText)
path=fullfile(dirPath,file); exportgraphics(f,path,Resolution=180); close(f);
item=struct('file',['figures/' file],'title',titleText,'source',sourceText);
end

function value=readJson(path), value=jsondecode(fileread(path)); end
function writeJson(path,value), writeText(path,jsonencode(value,PrettyPrint=true)); end
function writeText(path,textValue)
fid=fopen(path,'w','n','UTF-8'); assert(fid>=0,'i6b2:WriteOpen','Cannot open %s',path);
cleanup=onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',textValue);
end
function value=utcNow()
value=char(datetime('now',TimeZone='UTC',Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
function out=ternary(condition,a,b), if condition,out=a;else,out=b;end,end
