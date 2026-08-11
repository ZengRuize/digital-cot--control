function manifest = generate_i6b4_figures()
%GENERATE_I6B4_FIGURES Generate preregistered scientific figures.
paths = i6b4_paths();
figureDir = fullfile(paths.results_dir, 'figures');
if ~isfolder(figureDir), mkdir(figureDir); end
historical = readtable(fullfile(paths.results_dir, ...
    'historical_transition_family_catalog.csv'), TextType='string');
selection = jsondecode(fileread(fullfile(paths.results_dir, ...
    'prospective_family_selection.json')));
family = readtable(fullfile(paths.results_dir, ...
    'prospective_family_metrics.csv'), TextType='string');
overall = readtable(fullfile(paths.results_dir, ...
    'prospective_overall_metrics.csv'), TextType='string');
nn = readtable(fullfile(paths.results_dir, ...
    'prospective_nn_distance_analysis.csv'), TextType='string');
policy = readtable(fullfile(paths.results_dir, ...
    'prospective_policy_state_results.csv'), TextType='string');
curves = readtable(fullfile(paths.results_dir, ...
    'prospective_candidate_curve_data.csv'), TextType='string', ...
    VariableNamingRule='preserve');
safety = readtable(fullfile(paths.results_dir, ...
    'prospective_safety_action_results.csv'), TextType='string', ...
    VariableNamingRule='preserve');
bootstrap = readtable(fullfile(paths.results_dir, ...
    'prospective_family_bootstrap_samples.csv'));
files = strings(0, 1);

fig = baseFigure();
up = historical.direction == "UP";
scatter(historical.initial_load_A(up), historical.final_load_A(up), ...
    70, historical.slew_A_per_us(up), '^', 'filled'); hold on;
scatter(historical.initial_load_A(~up), historical.final_load_A(~up), ...
    70, historical.slew_A_per_us(~up), 'v', 'filled');
plot([0 100], [0 100], 'k--'); grid on; colorbar;
xlabel('Initial load (A)'); ylabel('Final load (A)');
title('Historical transition-family catalog (color = slew A/\mus)');
legend('UP', 'DOWN', 'No transition', Location='best');
files(end+1) = saveFigure(fig, figureDir, ...
    '01_historical_transition_family_map.png');

prospective = struct2table(selection.families);
fig = baseFigure();
scatter(historical.amplitude_A, historical.slew_A_per_us, 55, ...
    [0.45 0.45 0.45], 'filled'); hold on;
scatter(prospective.amplitude_A, prospective.slew_A_per_us, 100, ...
    prospective.initial_load_A, 'filled', 'MarkerEdgeColor', 'k');
for index = 1:height(prospective)
    text(prospective.amplitude_A(index)+0.8, ...
        prospective.slew_A_per_us(index), prospective.family_id(index));
end
grid on; colorbar; xlabel('Transition amplitude (A)');
ylabel('Slew (A/\mus)');
title('Historical versus preregistered prospective transition space');
legend('Historical', 'Prospective', Location='best');
files(end+1) = saveFigure(fig, figureDir, ...
    '02_historical_vs_prospective_transition_space.png');

fig = baseFigure();
bar(categorical(family.family_id), ...
    [family.M3C_mean_regret family.B5_mean_regret], 'grouped');
grid on; ylabel('Mean regret'); title('P0 family regret: M3C versus B5');
legend('M3C', 'B5', Location='best');
files(end+1) = saveFigure(fig, figureDir, ...
    '03_prospective_family_regret_m3c_vs_b5.png');

fig = baseFigure();
colors = repmat([0.75 0.2 0.2], height(family), 1);
colors(family.DeltaR < 0, :) = repmat([0.15 0.55 0.25], ...
    nnz(family.DeltaR < 0), 1);
b = bar(categorical(family.family_id), family.DeltaR); b.FaceColor='flat';
b.CData = colors; yline(0, 'k-'); yline(0.05, 'k--', 'Preregistered worst-family limit');
grid on; ylabel('\DeltaR = R_{M3C}-R_{B5}');
title('Prospective family-level regret difference');
files(end+1) = saveFigure(fig, figureDir, ...
    '04_prospective_family_delta_regret.png');

fig = baseFigure();
wins = nnz(family.DeltaR < -1e-12); ties = nnz(abs(family.DeltaR) <= 1e-12);
losses = nnz(family.DeltaR > 1e-12);
bar(categorical(["M3C win","Tie","M3C loss"]), [wins ties losses]);
ylim([0 6]); grid on; ylabel('Family count');
title(sprintf('Family win/tie/loss = %d/%d/%d', wins, ties, losses));
files(end+1) = saveFigure(fig, figureDir, ...
    '05_family_win_tie_loss.png');

fig = baseFigure();
histogram(bootstrap.bootstrap_mean_family_DeltaR, 50, ...
    FaceColor=[0.25 0.45 0.75]); hold on; xline(0, 'r-', LineWidth=1.5);
ci = prctile(bootstrap.bootstrap_mean_family_DeltaR, [2.5 97.5]);
xline(ci(1), 'k--'); xline(ci(2), 'k--'); grid on;
xlabel('Bootstrap mean family \DeltaR'); ylabel('Count');
title(sprintf('Family bootstrap 95%% CI [%.4g, %.4g]', ci(1), ci(2)));
files(end+1) = saveFigure(fig, figureDir, ...
    '06_family_bootstrap_delta_regret.png');

p0 = nn(nn.window_ticks == 0, :);
fig = baseFigure();
scatterByGroup(p0.nearest_train_distance, p0.B5_regret, p0.family_id);
grid on; xlabel('Frozen TRAIN nearest-neighbor distance');
ylabel('B5 regret'); title('Prospective NN distance versus B5 regret (P0)');
files(end+1) = saveFigure(fig, figureDir, ...
    '07_prospective_nn_distance_vs_b5_regret.png');

fig = baseFigure();
scatterByGroup(p0.nearest_train_distance, ...
    p0.DeltaR_learned_minus_B5, p0.family_id);
hold on; yline(0, 'k-');
grid on; xlabel('Frozen TRAIN nearest-neighbor distance');
ylabel('\DeltaR learned - B5');
title('Prospective NN distance versus M3C-B5 regret difference');
files(end+1) = saveFigure(fig, figureDir, ...
    '08_prospective_nn_distance_vs_delta_regret.png');

fig = baseFigure();
hold on;
families = unique(p0.family_id, 'stable');
for index = 1:numel(families)
    part = sortrows(p0(p0.family_id == families(index), :), 'state_id');
    scatter(repmat(index, height(part), 1) + linspace(-0.22,0.22,height(part)).', ...
        part.DeltaR_learned_minus_B5, 35, 'filled');
end
yline(0, 'k-'); xlim([0.5 numel(families)+0.5]);
xticks(1:numel(families)); xticklabels(families); grid on;
ylabel('Statewise \DeltaR'); title('P0 statewise prospective regret difference');
files(end+1) = saveFigure(fig, figureDir, ...
    '09_prospective_statewise_delta_regret.png');

fig = baseFigure([1600 1100]);
states = unique(curves.state_id, 'stable');
layout = tiledlayout(4, 3, TileSpacing='compact', Padding='compact');
for index = 1:min(12, numel(states))
    nexttile; part = sortrows(curves(curves.state_id == states(index), :), ...
        'candidate_NQ');
    yyaxis left; plot(part.candidate_NQ, part.objective_score, 'ko-', ...
        LineWidth=1); ylabel('True objective');
    yyaxis right; plot(part.candidate_NQ, ...
        part.pred_M3C_STATE_CENTERED_VALUE, 'r.-', LineWidth=1);
    ylabel('M3C centered score'); hold on;
    xline(part.FIXED46(1), 'k--');
    xline(part.B5_NEAREST_NEIGHBOR_TON(1), 'b:');
    xline(part.M3C_STATE_CENTERED_VALUE(1), 'r:');
    xline(part.ORACLE_SAFE(1), 'g-.');
    title(sprintf('%s %s', part.family_id(1), part.selection_role(1)), ...
        Interpreter='none'); grid on; xlabel('Candidate NQ');
end
title(layout, 'True candidate curves and frozen M3C scores; vertical lines: Fixed46/B5/M3C/Oracle');
files(end+1) = saveFigure(fig, figureDir, ...
    '10_candidate_curves_m3c_vs_b5.png');

fig = baseFigure();
names = ["B5 P0","M3C P0","B5 P16","M8 P16"];
values = [metric(overall,0,"B5_NEAREST_NEIGHBOR_TON"), ...
    metric(overall,0,"M3C_STATE_CENTERED_VALUE"), ...
    metric(overall,16,"B5_NEAREST_NEIGHBOR_TON"), ...
    metric(overall,16,"M8_PHYSICS_ADVANTAGE_RESIDUAL")];
bar(categorical(names), values); grid on; ylabel('Prospective mean regret');
title('P0 versus P16 performance-observation latency tradeoff');
files(end+1) = saveFigure(fig, figureDir, ...
    '11_p0_vs_p16_prospective.png');

fig = baseFigure();
familyLabels = sort(unique(string(safety.family_id)));
windowValues = numericColumn(safety.window_ticks);
safeValues = logicalColumn(safety.safe_mask);
falseSafeValues = logicalColumn(safety.false_safe);
counts = zeros(numel(familyLabels), 4);
for index = 1:numel(familyLabels)
    familyMask = string(safety.family_id) == familyLabels(index);
    p0Mask = familyMask & windowValues == 0;
    p16Mask = familyMask & windowValues == 16;
    counts(index, :) = [sum(safeValues(p0Mask)), ...
        sum(safeValues(p16Mask)), sum(falseSafeValues(p0Mask)), ...
        sum(falseSafeValues(p16Mask))];
end
bar(categorical(familyLabels), counts, ...
    'grouped'); grid on; ylabel('Pair count');
legend('P0 robust-safe','P16 robust-safe','P0 false-safe','P16 false-safe', ...
    Location='best'); title('Prospective safety closure by family');
files(end+1) = saveFigure(fig, figureDir, ...
    '12_prospective_safety_by_family.png');

waveformPath = fullfile(paths.results_dir, 'prospective_waveforms.mat');
assert(isfile(waveformPath), 'i6b4:WaveformMatMissing', ...
    'Run real waveform reruns before waveform figures.');
wave = load(waveformPath, 'waveformRecords', 'manifest');
for index = 1:6
    familyId = sprintf('PF%02d', index);
    group = string(familyId) + "_P0";
    fig = plotWaveformGroups(wave.waveformRecords, wave.manifest, group);
    files(end+1) = saveFigure(fig, figureDir, ...
        sprintf('%02d_family%d_waveform.png', 12+index, index));
end
fig = plotWaveformGroups(wave.waveformRecords, wave.manifest, ...
    ["PF02_P16","PF05_P16"]);
files(end+1) = saveFigure(fig, figureDir, ...
    '19_p16_waveform_examples.png');

manifest = struct();
manifest.schema_version = 'i6b4.figures_manifest.v1';
manifest.figure_count = numel(files);
manifest.paths = cellstr("results/ton_prospective_validation_i6b4/figures/" + files);
hashes = strings(numel(files), 1);
for index = 1:numel(files)
    hashes(index) = string(i6b4_sha256_file(fullfile(figureDir, files(index))));
end
manifest.sha256 = cellstr(hashes);
manifest.baseline_in_waveform_figures = true;
manifest.pass = numel(files) >= 19;
i6b4_write_json(fullfile(paths.results_dir, ...
    'figures_manifest_i6b4.json'), manifest);
assert(manifest.pass, 'i6b4:FigureCountFail', ...
    'At least 19 prospective figures are required.');
end

function value = metric(tableIn, window, policy)
row = tableIn(tableIn.window_ticks == window & ...
    tableIn.policy == string(policy), :);
assert(height(row) == 1, 'i6b4:MetricLookup', ...
    'Missing overall metric row.');
value = row.mean_regret;
end

function fig = plotWaveformGroups(records, manifest, groups)
groups = string(groups);
fig = baseFigure([1800 max(900, 700*numel(groups))]);
layout = tiledlayout(6, numel(groups), TileSpacing='compact', ...
    Padding='compact');
for column = 1:numel(groups)
    rows = manifest(manifest.waveform_group == groups(column), :);
    rows = sortrows(rows, 'policy');
    labels = strings(height(rows), 1);
    colors = zeros(height(rows), 3);
    for index = 1:height(rows)
        if rows.abstain_required(index) ~= 0
            labels(index) = rows.policy(index) + ...
                " ABSTAIN_REQUIRED (diagnostic Fixed46)";
        else
            labels(index) = rows.policy(index) + " NQ=" + ...
                string(rows.candidate_NQ(index));
        end
        colors(index, :) = policyColor(rows.policy(index));
    end
    baselineIndex = find(rows.policy == "FIXED46", 1);
    if isempty(baselineIndex), baselineIndex = 1; end
    baseRecord = records{rows.waveform_record_index(baselineIndex)};
    base = baseRecord.waveform;
    t0 = base.event_time_s;

    ax = nexttile(column);
    plot((base.time_s-t0)*1e6, base.load_A, 'k-', LineWidth=1.2);
    ylabel('Load A'); grid on; title(groups(column), Interpreter='none');
    addMarkers(ax, base, t0, colors(baselineIndex,:));

    ax = nexttile(numel(groups)+column); hold on;
    for index = 1:height(rows)
        w = records{rows.waveform_record_index(index)}.waveform;
        plot((w.time_s-t0)*1e6, w.Vout_V, Color=colors(index,:), ...
            LineWidth=1.1, DisplayName=labels(index));
    end
    yline(1, 'k--'); ylabel('Vout V'); grid on; legend(Location='best');
    addMarkers(ax, base, t0, colors(baselineIndex,:));

    ax = nexttile(2*numel(groups)+column); hold on;
    for index = 1:height(rows)
        w = records{rows.waveform_record_index(index)}.waveform;
        plot((w.time_s-t0)*1e6, w.total_current_A, ...
            Color=colors(index,:), LineWidth=1, DisplayName=labels(index));
        plot((w.time_s-t0)*1e6, w.average_phase_current_A, ...
            '--', Color=colors(index,:), HandleVisibility='off');
    end
    ylabel('I total/avg A'); grid on;
    addMarkers(ax, base, t0, colors(baselineIndex,:));

    ax = nexttile(3*numel(groups)+column); hold on;
    phaseStyle = {'-','--',':','-.'};
    for index = 1:height(rows)
        w = records{rows.waveform_record_index(index)}.waveform;
        for phase = 1:4
            plot((w.time_s-t0)*1e6, w.phase_current_A(:,phase), ...
                phaseStyle{phase}, Color=colors(index,:), ...
                HandleVisibility=ternary(phase==1,'on','off'), ...
                DisplayName=labels(index));
        end
    end
    ylabel('Phase I A'); grid on;
    addMarkers(ax, base, t0, colors(baselineIndex,:));

    ax = nexttile(4*numel(groups)+column); hold on;
    for index = 1:height(rows)
        w = records{rows.waveform_record_index(index)}.waveform;
        stairs((w.time_s-t0)*1e6, double(w.ton_nq_cmd), ...
            Color=colors(index,:), LineWidth=1, DisplayName=labels(index));
        for latch = reshape(w.latch_time_s, 1, [])
            if isfinite(latch), xline((latch-t0)*1e6, ':', ...
                    Color=colors(index,:), HandleVisibility='off'); end
        end
    end
    ylabel('Ton NQ'); grid on;
    addMarkers(ax, base, t0, colors(baselineIndex,:));

    ax = nexttile(5*numel(groups)+column); hold on;
    for index = 1:height(rows)
        w = records{rows.waveform_record_index(index)}.waveform;
        for phase = 1:4
            stairs((w.time_s-t0)*1e6, double(w.Q(:,phase)) + phase-1, ...
                phaseStyle{phase}, Color=colors(index,:), ...
                HandleVisibility=ternary(phase==1,'on','off'), ...
                DisplayName=labels(index));
        end
    end
    ylabel('Q1..Q4 offset'); xlabel('Time from t0 (\mus)'); grid on;
    addMarkers(ax, base, t0, colors(baselineIndex,:));
end
title(layout, 'Real Simulink + HDL Verifier + xsim waveforms with Fixed46 baseline');
end

function addMarkers(axisHandle, waveform, t0, color)
xline(axisHandle, 0, 'k--', 't0', HandleVisibility='off');
xline(axisHandle, (waveform.decision_time_s-t0)*1e6, ...
    '-', 'decision', Color=color, HandleVisibility='off');
end

function color = policyColor(policy)
switch string(policy)
    case "FIXED46", color = [0 0 0];
    case "B5_NEAREST_NEIGHBOR_TON", color = [0.1 0.35 0.85];
    case "M3C_STATE_CENTERED_VALUE", color = [0.85 0.15 0.15];
    case "M8_PHYSICS_ADVANTAGE_RESIDUAL", color = [0.65 0.15 0.75];
    case "ORACLE_SAFE", color = [0.1 0.6 0.25];
    otherwise, color = [0.4 0.4 0.4];
end
end

function scatterByGroup(x, y, group)
labels = unique(string(group), 'stable');
colors = lines(numel(labels));
hold on;
for index = 1:numel(labels)
    mask = string(group) == labels(index);
    scatter(x(mask), y(mask), 36, colors(index, :), 'filled', ...
        DisplayName=labels(index));
end
legend(Location='best');
end

function values = logicalColumn(input)
if islogical(input)
    values = input;
elseif isnumeric(input)
    values = input ~= 0;
else
    text = lower(string(input));
    assert(all(ismember(text, ["true","false","1","0"])), ...
        'i6b4:BooleanColumnParse', ...
        'Safety boolean column contains an unsupported value.');
    values = text == "true" | text == "1";
end
end

function values = numericColumn(input)
if isnumeric(input)
    values = double(input);
else
    values = str2double(string(input));
end
assert(all(isfinite(values)), 'i6b4:NumericColumnParse', ...
    'Numeric plotting column contains a non-finite value.');
end

function fig = baseFigure(position)
if nargin < 1, position = [1200 760]; end
fig = figure(Visible='off', Color='w', Position=[50 50 position]);
end

function name = saveFigure(fig, directory, name)
exportgraphics(fig, fullfile(directory, name), Resolution=180);
close(fig);
name = string(name);
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end
