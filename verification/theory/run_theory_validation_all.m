function summary = run_theory_validation_all(varargin)
%RUN_THEORY_VALIDATION_ALL Run the frozen four-phase DCOT theory suite.
%
% The first four stages are exact digital-logic proofs.  Any failure in
% those stages is written to the aggregate JSON/Markdown evidence before
% execution stops.  Plant-level theory checks retain their evidence and
% allow the remaining plant checks to run.  By default the published full
% regression is rerun after all seven subvalidations; this orchestrator is
% the eighth requested validation deliverable.

parser = inputParser;
parser.addParameter('RunQTimingRtl', true, @isScalarLogical);
parser.addParameter('RunFinalRegression', true, @isScalarLogical);
parser.parse(varargin{:});
options = parser.Results;
suiteTimer = tic;

paths = theorySuitePaths();
ensureDirectory(paths.results);
addpath(paths.theory);

baselineCommit = 'f6d703d342f0749e9976326a6414f1500d83e27d';
summary = initializeSummary(paths, options, baselineCommit);
writeAggregateEvidence(paths, summary);

if ~summary.protected_tree_audit.pass
    failure = protectedTreeFailure(summary.protected_tree_audit);
    summary = recordPreflightFailure(summary, failure);
    writeAggregateEvidence(paths, summary);
    error('TheoryValidation:ProtectedTreeChanged', ...
        'Published model/RTL tree differs from the frozen baseline: %s', ...
        failure.message);
end

stages = [ ...
    stageDefinition('q_timing', 'validate_q_timing', ...
        'q_timing_summary.json', true), ...
    stageDefinition('event_frequency', 'validate_event_frequency', ...
        'event_frequency_summary.json', true), ...
    stageDefinition('phase_slots', 'validate_phase_slots', ...
        'phase_slots_summary.json', true), ...
    stageDefinition('accumulated_area', 'validate_accumulated_area', ...
        'accumulated_area_summary.json', true), ...
    stageDefinition('mode_boundary', 'validate_mode_boundary', ...
        'mode_boundary_summary.json', false), ...
    stageDefinition('dcm_charge', 'validate_dcm_charge', ...
        'dcm_charge_summary.json', false), ...
    stageDefinition('ccm_frf', 'validate_ccm_frf', ...
        'ccm_frf_summary.json', false)];

if options.RunQTimingRtl
    [status, commandOutput, commandText] = runQTimingRtl(paths);
    summary.commands(end + 1) = commandRecord( ...
        'q_timing_rtl', commandText, status == 0, commandOutput);
    if status ~= 0
        failure = makeFailure('q_timing_rtl', ...
            'verification/theory/run_q_timing_rtl.ps1', ...
            'QTiming:RtlCommandFailed', lastNonemptyLine(commandOutput));
        summary = recordPreflightFailure(summary, failure);
        writeAggregateEvidence(paths, summary);
        error('TheoryValidation:ExactLogicFailure', ...
            'Q timing RTL preflight failed: %s', failure.message);
    end
    writeAggregateEvidence(paths, summary);
end

for index = 1:numel(stages)
    definition = stages(index);
    fprintf('\nTHEORY_STAGE_START=%s\n', upper(definition.id));
    started = tic;
    stageResult = emptyStageResult(definition, paths);
    try
        validatorSummary = feval(definition.function_name);
        stageResult.pass = logical(validatorSummary.pass);
        stageResult.status = ternary(stageResult.pass, 'PASS', 'FAIL');
        if stageResult.pass
            stageResult.first_failure = "";
        else
            stageResult.first_failure = extractFirstFailure(validatorSummary);
        end
        if ~stageResult.pass && strlength(stageResult.first_failure) == 0
            stageResult.first_failure = "validator returned pass=false";
        end
    catch exception
        stageResult.pass = false;
        stageResult.status = 'FAIL';
        stageResult.error_identifier = exception.identifier;
        stageResult.error_message = exception.message;
        stageResult.first_failure = string(exception.message);
    end
    stageResult.duration_s = toc(started);
    stageResult.completed_at = timestampNow();
    summary.tests(index) = stageResult;
    summary.commands(end + 1) = commandRecord(definition.id, ...
        sprintf('matlab -batch "addpath(''verification/theory''); %s();"', ...
        definition.function_name), stageResult.pass, ...
        char(stageResult.first_failure));
    summary = updateFirstFailure(summary, stageResult);
    writeAggregateEvidence(paths, summary);

    fprintf('THEORY_STAGE_%s_PASS=%d\n', upper(definition.id), ...
        stageResult.pass);
    fprintf('THEORY_STAGE_%s_DURATION_S=%.3f\n', ...
        upper(definition.id), stageResult.duration_s);

    if ~stageResult.pass && definition.exact_logic
        summary.status = 'FAIL';
        summary.finished_at = timestampNow();
        summary.duration_s = toc(suiteTimer);
        summary.orchestrator = struct('status', 'FAIL', 'pass', false, ...
            'first_failure', char(stageResult.first_failure));
        writeAggregateEvidence(paths, summary);
        error('TheoryValidation:ExactLogicFailure', ...
            ['Exact logic stage %s failed. Aggregate evidence was saved; ' ...
            'first failure: %s'], definition.id, ...
            stageResult.first_failure);
    end
end

if options.RunFinalRegression
    [status, commandOutput, commandText] = runFinalRegression(paths);
    summary.commands(end + 1) = commandRecord( ...
        'final_full_regression', commandText, status == 0, commandOutput);
    summary.full_regression = parseRegressionOutput( ...
        commandOutput, status, paths);
    if ~summary.full_regression.pass
        regressionFailure = makeFailure('final_full_regression', ...
            'verification/run_full_regression.ps1', ...
            'TheoryValidation:FinalRegressionFailed', ...
            summary.full_regression.first_failure);
        summary = updateFirstFailureFromStruct(summary, regressionFailure);
    end
else
    summary.full_regression.status = 'NOT_RUN';
    summary.full_regression.pass = false;
    summary.full_regression.first_failure = ...
        'Final regression disabled for this development run.';
end

summary.finished_at = timestampNow();
summary.duration_s = toc(suiteTimer);
summary.protected_tree_audit = protectedTreeAudit(paths.project, ...
    baselineCommit);
summary.scope_guards = scopeGuardSummary(summary.protected_tree_audit);
if ~summary.protected_tree_audit.pass
    summary = updateFirstFailureFromStruct(summary, ...
        protectedTreeFailure(summary.protected_tree_audit));
end
allTestsRan = numel(summary.tests) == numel(stages) && ...
    all(~strcmp({summary.tests.status}, 'NOT_RUN'));
summary.pass = allTestsRan && all([summary.tests.pass]) && ...
    summary.full_regression.pass && summary.protected_tree_audit.pass;
summary.status = ternary(summary.pass, 'PASS', 'FAIL');
summary.orchestrator = struct('status', summary.status, ...
    'pass', summary.pass, ...
    'first_failure', summary.first_failure.message);
writeAggregateEvidence(paths, summary);

[hashStatus, hashOutput] = runTheoryHashManifest(paths);
fprintf('%s', hashOutput);
if hashStatus ~= 0
    hashFailure = makeFailure('theory_sha256_manifest', ...
        'verification/theory/generate_theory_sha256_manifest.ps1', ...
        'TheoryValidation:HashManifestFailed', ...
        lastNonemptyLine(hashOutput));
    summary = updateFirstFailureFromStruct(summary, hashFailure);
    summary.pass = false;
    summary.status = 'FAIL';
    summary.orchestrator.status = 'FAIL';
    summary.orchestrator.pass = false;
    summary.orchestrator.first_failure = hashFailure.message;
    writeAggregateEvidence(paths, summary);
end

fprintf('\nTHEORY_VALIDATION_FIRST_FAILURE=%s\n', ...
    char(string(summary.first_failure.message)));
fprintf('THEORY_VALIDATION_FINAL_REGRESSION_PASS=%d\n', ...
    summary.full_regression.pass);
fprintf('THEORY_VALIDATION_PASS=%d\n', summary.pass);

assert(summary.pass, 'TheoryValidation:SuiteFailed', ...
    'Theory validation suite failed; first failure: %s', ...
    summary.first_failure.message);
end

function paths = theorySuitePaths()
paths.theory = fileparts(mfilename('fullpath'));
paths.project = fileparts(fileparts(paths.theory));
paths.results = fullfile(paths.project, 'results', 'theory_validation');
paths.version = fullfile(paths.project, 'VERSION');
paths.manifest = fullfile(paths.project, 'PROJECT_MANIFEST.json');
paths.summary = fullfile(paths.results, 'theory_validation_summary.json');
paths.report = fullfile(paths.results, 'THEORY_VALIDATION_REPORT.md');
paths.finalRegressionLog = fullfile(paths.results, ...
    'final_full_regression.log');
end

function summary = initializeSummary(paths, options, baselineCommit)
summary = struct();
summary.schema_version = '1.0';
summary.suite = 'four-phase DCOT theory validation';
summary.repository_version = strtrim(fileread(paths.version));
summary.validation_baseline_version = 'v1.0.0';
summary.branch = gitValue(paths.project, 'branch --show-current');
summary.commit_before = gitValue(paths.project, 'rev-parse HEAD');
summary.started_at = timestampNow();
summary.finished_at = '';
summary.duration_s = 0;
baselineLog = fullfile(paths.results, 'stage_a_baseline_reproduction.log');
baselineText = '';
if isfile(baselineLog)
    baselineText = fileread(baselineLog);
end
summary.stage_a_baseline = struct( ...
    'evidence_file', relativePath(paths.project, baselineLog), ...
    'head', baselineCommit, ...
    'full_regression_pass', contains(baselineText, ...
    'FULL_REGRESSION_PASS=1'));
summary.frozen_semantics = struct( ...
    'TON_COUNT_MAX', 44, ...
    'actual_q_high_ticks', 46, ...
    'MIN_OFF_TICKS', 20, ...
    'actual_minimum_q_low_ticks', 21, ...
    'logic_clock_hz', 240e6, ...
    'accumulator_update_ticks', 5, ...
    'accumulator_threshold', 2000000, ...
    'phase_order', '4->3->2->1');
summary.protected_tree_audit = protectedTreeAudit(paths.project, ...
    baselineCommit);
summary.scope_guards = scopeGuardSummary(summary.protected_tree_audit);
summary.scope_declaration = struct( ...
    'component_mismatch_added', false, ...
    'random_noise_or_jitter_added', false, ...
    'temperature_or_aging_added', false, ...
    'monte_carlo_or_pvt_added', false, ...
    'ai_or_ml_added', false);
summary.options = options;
summary.tests = repmat(emptyTestRecord(), 1, 0);
summary.commands = repmat(emptyCommandRecord(), 1, 0);
summary.full_regression = struct( ...
    'status', 'NOT_RUN', 'pass', false, 'exit_code', NaN, ...
    'metrics', struct(), 'first_failure', 'Not run yet.');
summary.orchestrator = struct('status', 'RUNNING', 'pass', false, ...
    'first_failure', '');
summary.first_failure = makeFailure('', '', '', '');
summary.status = 'RUNNING';
summary.pass = false;
end

function definition = stageDefinition(id, functionName, summaryFile, exact)
definition = struct('id', id, 'function_name', functionName, ...
    'summary_file', summaryFile, 'exact_logic', exact);
end

function result = emptyStageResult(definition, paths)
result = emptyTestRecord();
result.id = definition.id;
result.script = ['verification/theory/' definition.function_name '.m'];
result.command = sprintf( ...
    'matlab -batch "addpath(''verification/theory''); %s();"', ...
    definition.function_name);
result.exact_logic = definition.exact_logic;
result.status = 'RUNNING';
result.started_at = timestampNow();
result.summary_file = relativePath(paths.project, ...
    fullfile(paths.results, definition.summary_file));
end

function result = emptyTestRecord()
result = struct( ...
    'id', '', ...
    'script', '', ...
    'command', '', ...
    'exact_logic', false, ...
    'status', 'NOT_RUN', ...
    'pass', false, ...
    'started_at', '', ...
    'completed_at', '', ...
    'duration_s', NaN, ...
    'summary_file', '', ...
    'first_failure', "", ...
    'error_identifier', '', ...
    'error_message', '');
end

function result = commandRecord(id, command, pass, output)
result = emptyCommandRecord();
result.id = id;
result.command = char(command);
result.pass = logical(pass);
result.output_tail = char(lastLines(output, 20));
end

function result = emptyCommandRecord()
result = struct('id', '', 'command', '', 'pass', false, ...
    'output_tail', '');
end

function [status, output, command] = runQTimingRtl(paths)
script = fullfile(paths.theory, 'run_q_timing_rtl.ps1');
command = sprintf('%s -NoProfile -File "%s"', ...
    powerShellExecutable(), script);
[status, output] = system(command);
fprintf('%s', output);
end

function [status, output, command] = runFinalRegression(paths)
script = fullfile(paths.project, 'verification', ...
    'run_full_regression.ps1');
command = sprintf('%s -NoProfile -File "%s"', ...
    powerShellExecutable(), script);
[status, output] = system(command);
writeText(paths.finalRegressionLog, output);
fprintf('%s', output);
end

function [status, output] = runTheoryHashManifest(paths)
script = fullfile(paths.theory, 'generate_theory_sha256_manifest.ps1');
command = sprintf('%s -NoProfile -File "%s"', ...
    powerShellExecutable(), script);
[status, output] = system(command);
end

function executable = powerShellExecutable()
persistent cachedExecutable
if isempty(cachedExecutable)
    [status, ~] = system('pwsh -NoProfile -Command "exit 0"');
    if status == 0
        cachedExecutable = 'pwsh';
    else
        cachedExecutable = 'powershell';
    end
end
executable = cachedExecutable;
end

function regression = parseRegressionOutput(output, exitCode, paths)
metricNames = { ...
    'NATIVE_RTL_TOTAL_MISMATCH', ...
    'NATIVE_RTL_UNKNOWN_COUNT', ...
    'JOINT_COSIM_TOTAL_MISMATCH', ...
    'JOINT_COSIM_UNKNOWN_COUNT', ...
    'AB_Q_MISMATCH', ...
    'AB_MAX_DV_MV', ...
    'FINAL_MODEL_AUDIT_PASS', ...
    'FULL_REGRESSION_PASS'};
metrics = struct();
missing = strings(0, 1);
for index = 1:numel(metricNames)
    name = metricNames{index};
    token = regexp(output, [name '=([-+0-9.eE]+)'], ...
        'tokens', 'once');
    if isempty(token)
        metrics.(name) = NaN;
        missing(end + 1, 1) = string(name); %#ok<AGROW>
    else
        metrics.(name) = str2double(token{1});
    end
end

abPath = fullfile(paths.project, 'results', 'equivalence', ...
    'closed_loop_ab_metrics.json');
if isfile(abPath)
    ab = jsondecode(fileread(abPath));
    metrics.AB_INTERNAL_MISMATCH = ab.internal_mismatch_count;
    metrics.AB_MAX_DI_A = ab.phase_current_max_abs_delta_A;
    metrics.AB_JSON_PASS = double(ab.pass);
else
    metrics.AB_INTERNAL_MISMATCH = NaN;
    metrics.AB_MAX_DI_A = NaN;
    metrics.AB_JSON_PASS = NaN;
    missing(end + 1, 1) = "closed_loop_ab_metrics.json";
end

requiredZero = {'NATIVE_RTL_TOTAL_MISMATCH', ...
    'NATIVE_RTL_UNKNOWN_COUNT', 'JOINT_COSIM_TOTAL_MISMATCH', ...
    'JOINT_COSIM_UNKNOWN_COUNT', 'AB_Q_MISMATCH', ...
    'AB_INTERNAL_MISMATCH', 'AB_MAX_DV_MV', 'AB_MAX_DI_A'};
zeroOk = true;
for index = 1:numel(requiredZero)
    zeroOk = zeroOk && metrics.(requiredZero{index}) == 0;
end
pass = exitCode == 0 && isempty(missing) && zeroOk && ...
    metrics.AB_JSON_PASS == 1 && ...
    metrics.FINAL_MODEL_AUDIT_PASS == 1 && ...
    metrics.FULL_REGRESSION_PASS == 1;
if pass
    firstFailure = '';
elseif exitCode ~= 0
    firstFailure = sprintf('run_full_regression.ps1 exit code %d', exitCode);
elseif ~isempty(missing)
    firstFailure = ['Missing regression marker: ' char(missing(1))];
else
    failed = [requiredZero, {'AB_JSON_PASS', 'FINAL_MODEL_AUDIT_PASS', ...
        'FULL_REGRESSION_PASS'}];
    firstFailure = 'Unknown regression failure.';
    for index = 1:numel(failed)
        expected = double(endsWith(failed{index}, '_PASS'));
        if metrics.(failed{index}) ~= expected
            firstFailure = sprintf('%s=%g expected %g', failed{index}, ...
                metrics.(failed{index}), expected);
            break;
        end
    end
end
regression = struct('status', ternary(pass, 'PASS', 'FAIL'), ...
    'pass', pass, 'exit_code', exitCode, 'metrics', metrics, ...
    'first_failure', firstFailure);
end

function summary = recordPreflightFailure(summary, failure)
summary.status = 'FAIL';
summary.pass = false;
summary.finished_at = timestampNow();
summary = updateFirstFailureFromStruct(summary, failure);
summary.orchestrator = struct('status', 'FAIL', 'pass', false, ...
    'first_failure', failure.message);
end

function summary = updateFirstFailure(summary, stageResult)
if ~stageResult.pass && isempty(summary.first_failure.stage)
    failure = makeFailure(stageResult.id, stageResult.script, ...
        stageResult.error_identifier, char(stageResult.first_failure));
    summary = updateFirstFailureFromStruct(summary, failure);
end
end

function summary = updateFirstFailureFromStruct(summary, failure)
if isempty(summary.first_failure.stage)
    summary.first_failure = failure;
end
end

function failure = makeFailure(stage, location, identifier, message)
failure = struct('stage', char(stage), 'location', char(location), ...
    'identifier', char(identifier), 'message', char(message));
end

function text = extractFirstFailure(value)
text = "";
candidateNames = {'first_failure', 'first_difference', ...
    'first_difference_sample', 'first_difference_cycle'};
for index = 1:numel(candidateNames)
    name = candidateNames{index};
    if ~isfield(value, name)
        continue;
    end
    candidate = value.(name);
    if isstruct(candidate)
        if isfield(candidate, 'sample') && candidate.sample >= 0
            signal = valueOrDefault(candidate, 'signal', '');
            text = sprintf('sample=%g signal=%s', candidate.sample, signal);
        elseif isfield(candidate, 'message') && ...
                strlength(string(candidate.message)) > 0
            text = string(candidate.message);
        end
    elseif isnumeric(candidate) && isscalar(candidate) && candidate >= 0
        text = sprintf('%s=%g', name, candidate);
    elseif (ischar(candidate) || isstring(candidate)) && ...
            strlength(string(candidate)) > 0
        text = string(candidate);
    end
    if strlength(text) > 0
        return;
    end
end
end

function value = valueOrDefault(input, name, fallback)
if isfield(input, name)
    value = input.(name);
else
    value = fallback;
end
value = char(string(value));
end

function writeAggregateEvidence(paths, summary)
writeJson(paths.summary, summary);
writeReport(paths.report, summary);
end

function writeReport(path, summary)
lines = strings(0, 1);
lines(end + 1) = '# 四相 DCOT 理论验证报告';
lines(end + 1) = '';
lines(end + 1) = sprintf('- 仓库版本：`%s`', summary.repository_version);
lines(end + 1) = sprintf('- 验证基线：`%s`', ...
    summary.validation_baseline_version);
lines(end + 1) = sprintf('- 分支：`%s`', summary.branch);
lines(end + 1) = sprintf('- 基线提交：`%s`', summary.commit_before);
lines(end + 1) = sprintf('- 开始时间：`%s`', summary.started_at);
lines(end + 1) = sprintf('- 当前状态：**%s**', summary.status);
lines(end + 1) = sprintf('- 阶段 A 基线复现：**%s**', ...
    ternary(summary.stage_a_baseline.full_regression_pass, ...
    'PASS', 'FAIL/无证据'));
if isfield(summary, 'protected_tree_audit')
    lines(end + 1) = sprintf( ...
        '- 发布 `model/`、`rtl/` 冻结基线/暂存/未跟踪审计：**%s**', ...
        ternary(summary.protected_tree_audit.pass, 'PASS', 'FAIL'));
end
lines(end + 1) = '';
lines(end + 1) = '## 冻结语义';
lines(end + 1) = '';
lines(end + 1) = ['`TON_COUNT_MAX=44` 的实际 Q 高为 **46 拍**；' ...
    '`MIN_OFF_TICKS=20` 的实际最短 Q 低为 **21 拍**。' ...
    '本套件不把它们改写为 45/20 拍。'];
lines(end + 1) = ['研究范围声明：本轮未加入器件/ADC/延迟/温度失配、' ...
    '随机噪声、老化、Monte Carlo、PVT 或 AI，也未重调 VREF、' ...
    '增益、阈值、OCP 或负载轨迹。'];
if isfield(summary, 'protected_tree_audit') && ...
        summary.protected_tree_audit.pass
    lines(end + 1) = sprintf([ ...
        '自动 Git 审计确认发布 `model/`、`rtl/` 相对冻结提交 `%s` ' ...
        '无跟踪、暂存或未跟踪差异；因此本分支未持久化控制重调或 ' ...
        '`.slx` 变更。'], summary.protected_tree_audit.baseline_commit);
elseif isfield(summary, 'protected_tree_audit')
    lines(end + 1) = sprintf('自动 Git 审计失败：%s', ...
        summary.protected_tree_audit.first_failure);
end
lines(end + 1) = '';
lines(end + 1) = '## 七项子验证与统一入口';
lines(end + 1) = '';
lines(end + 1) = '| 项目 | 类型 | 状态 | 耗时/s | 第一失败 |';
lines(end + 1) = '|---|---|---:|---:|---|';
stageLabels = containers.Map( ...
    {'q_timing', 'event_frequency', 'phase_slots', ...
    'accumulated_area', 'mode_boundary', 'dcm_charge', 'ccm_frf'}, ...
    {'Q 时序', '事件频率', '相位槽位', '累积面积', ...
    '模式边界', 'DCM 电荷', 'CCM FRF'});
for index = 1:numel(summary.tests)
    test = summary.tests(index);
    kind = ternary(test.exact_logic, '逻辑精确', '物理理论');
    failure = escapeTableText(char(test.first_failure));
    lines(end + 1) = sprintf('| %s | %s | %s | %.3f | %s |', ...
        stageLabels(test.id), kind, test.status, test.duration_s, failure); %#ok<AGROW>
end
if isempty(summary.tests)
    lines(end + 1) = '| 尚未运行 | - | NOT_RUN | - | - |';
end
lines(end + 1) = sprintf('| 统一入口 | 编排/回归 | %s | %.3f | %s |', ...
    summary.orchestrator.status, summary.duration_s, ...
    escapeTableText(summary.orchestrator.first_failure));
highlights = theoryEvidenceHighlights(fileparts(path));
lines = [lines(:); highlights(:)];
lines(end + 1) = '';
lines(end + 1) = '## 运行命令';
lines(end + 1) = '';
for index = 1:numel(summary.commands)
    lines(end + 1) = sprintf('%d. `%s` — %s', index, ...
        summary.commands(index).command, ...
        ternary(summary.commands(index).pass, 'PASS', 'FAIL')); %#ok<AGROW>
end
if isempty(summary.commands)
    lines(end + 1) = '尚未执行命令。';
end
lines(end + 1) = '';
lines(end + 1) = '## 第一处失败';
lines(end + 1) = '';
if isempty(summary.first_failure.stage)
    lines(end + 1) = '无。';
else
    lines(end + 1) = sprintf('- 阶段：`%s`', ...
        summary.first_failure.stage);
    lines(end + 1) = sprintf('- 位置：`%s`', ...
        summary.first_failure.location);
    lines(end + 1) = sprintf('- 信息：%s', ...
        summary.first_failure.message);
end
lines(end + 1) = '';
lines(end + 1) = '## 最终完整回归';
lines(end + 1) = '';
lines(end + 1) = sprintf('- 状态：**%s**', ...
    summary.full_regression.status);
if isfield(summary.full_regression, 'metrics')
    names = fieldnames(summary.full_regression.metrics);
    for index = 1:numel(names)
        lines(end + 1) = sprintf('- `%s=%g`', names{index}, ...
            summary.full_regression.metrics.(names{index})); %#ok<AGROW>
    end
end
lines(end + 1) = '';
lines(end + 1) = '## 尚未解决问题';
lines(end + 1) = '';
if strcmp(summary.status, 'PASS')
    lines(end + 1) = '无。';
elseif isempty(summary.first_failure.message)
    lines(end + 1) = '验证尚在运行。';
else
    lines(end + 1) = ['见“第一处失败”；失败证据已保留，' ...
        '未通过重新调参或删除日志规避。'];
end
writeText(path, strjoin(lines, newline));
end

function lines = theoryEvidenceHighlights(resultsFolder)
lines = strings(0, 1);
lines(end + 1) = '';
lines(end + 1) = '## 关键测量结果';
lines(end + 1) = '';

q = readOptionalJson(fullfile(resultsFolder, 'q_timing_summary.json'));
if ~isempty(q)
    lines(end + 1) = sprintf([ ...
        '- Q 时序：正常高电平 `%g` 拍，最短合法低电平 `%g` 拍；' ...
        '定向原生/RTL mismatch `%g`，完整核 mismatch `%g`。'], ...
        q.directed.normal_q_high_ticks_rtl, ...
        q.directed.minimum_q_low_ticks_rtl, ...
        q.directed.mismatch_count, ...
        q.full_core_joint_cosim.total_mismatches);
end

event = readOptionalJson(fullfile(resultsFolder, ...
    'event_frequency_summary.json'));
if ~isempty(event)
    lines(end + 1) = sprintf([ ...
        '- 事件频率：`%g` 个 M 工况，更新拍误差 `%g`，' ...
        '周期拍误差 `%g`，最大浮点频率误差 `%.6g Hz`。'], ...
        event.sweep.case_count, ...
        event.exact_errors.max_abs_update_count_error, ...
        event.exact_errors.max_abs_period_tick_error, ...
        event.exact_errors.max_abs_frequency_error_hz);
end

phase = readOptionalJson(fullfile(resultsFolder, ...
    'phase_slots_summary.json'));
if ~isempty(phase)
    lines(end + 1) = sprintf([ ...
        '- 相位槽：相序 `4→3→2→1`，Mp 最大误差 `%g`，' ...
        'Sp 最大误差 `%g`，最大槽宽差 `%g`。'], ...
        phase.sweep.maximum_abs_Mp_error, ...
        phase.sweep.maximum_abs_Sp_error, ...
        phase.sweep.maximum_slot_spread);
end

area = readOptionalJson(fullfile(resultsFolder, ...
    'accumulated_area_summary.json'));
if ~isempty(area)
    lines(end + 1) = sprintf([ ...
        '- 累积面积：记录 `%g` 次 S4 更新、`%g` 个四阈值越过；' ...
        '阈值序号误差 `%g`，满阈值清零延迟 `%g…%g` 拍。'], ...
        area.recording.S4_update_rows, ...
        area.area_relation.threshold_crossing_row_count, ...
        area.area_relation.maximum_threshold_ordinal_error, ...
        area.area_relation.minimum_clear_delay_ticks, ...
        area.area_relation.maximum_clear_delay_ticks);
end

mode = readOptionalJson(fullfile(resultsFolder, ...
    'mode_boundary_summary.json'));
if ~isempty(mode)
    lines(end + 1) = sprintf([ ...
        '- 模式边界：46 拍逻辑理想值 `%.6g A`，10 ns 死区感知值 ' ...
        '`%.6g A`；最高 DCM `%g A`，最低 CCM `%g A`。'], ...
        mode.boundary.logical_46_tick_boundary_A, ...
        mode.boundary.deadtime_aware_boundary_A, ...
        mode.boundary.highest_observed_dcm_load_A, ...
        mode.boundary.lowest_observed_ccm_load_A);
end

dcm = readOptionalJson(fullfile(resultsFolder, ...
    'dcm_charge_summary.json'));
if ~isempty(dcm)
    maxResidual = max(abs([dcm.cases.Iout_minus_sum_fi_qpi_A]));
    lines(end + 1) = sprintf([ ...
        '- DCM 电荷：`%g` 个负载工况、`%g` 个逐脉冲积分；' ...
        '最大 `|Iout-Σfiqpi|=%.6g A`。'], ...
        numel(dcm.cases), dcm.pulse_count, maxResidual);
end

frf = readOptionalJson(fullfile(resultsFolder, 'ccm_frf_summary.json'));
if ~isempty(frf)
    lines(end + 1) = sprintf([ ...
        '- CCM FRF：完成 `%g/%g` 个逐频单音工况；连续模型有效前缀 ' ...
        '`%.6g kHz`；首次模型/质量失败：`%s`。'], ...
        frf.executed_point_count, frf.expected_point_count, ...
        frf.effective_frequency_limit_kHz, ...
        escapeTableText(frf.first_continuous_model_failure));
end
end

function value = readOptionalJson(path)
if isfile(path)
    value = jsondecode(fileread(path));
else
    value = [];
end
end

function writeJson(path, value)
writeText(path, jsonencode(value, PrettyPrint=true));
end

function writeText(path, value)
fileId = fopen(path, 'w', 'n', 'UTF-8');
assert(fileId ~= -1, 'TheoryValidation:CannotWriteFile', ...
    'Cannot open output file: %s', path);
cleanup = onCleanup(@() fclose(fileId));
fprintf(fileId, '%s\n', value);
clear cleanup;
end

function value = gitValue(project, arguments)
command = sprintf('git -C "%s" %s', project, arguments);
[status, output] = system(command);
if status == 0
    value = strtrim(output);
else
    value = '';
end
end

function audit = protectedTreeAudit(project, baselineCommit)
trackedCommand = sprintf( ...
    'git -C "%s" diff --name-only %s -- model rtl', ...
    project, baselineCommit);
untrackedCommand = sprintf( ...
    'git -C "%s" ls-files --others --exclude-standard -- model rtl', ...
    project);
[trackedStatus, trackedOutput] = system(trackedCommand);
[untrackedStatus, untrackedOutput] = system(untrackedCommand);
trackedFiles = nonemptyLines(trackedOutput);
untrackedFiles = nonemptyLines(untrackedOutput);
changedFiles = unique([trackedFiles; untrackedFiles], 'stable');
pass = trackedStatus == 0 && untrackedStatus == 0 && ...
    isempty(changedFiles);
if trackedStatus ~= 0
    firstFailure = sprintf('Frozen-baseline git diff exited %d.', ...
        trackedStatus);
elseif untrackedStatus ~= 0
    firstFailure = sprintf('Untracked-file audit exited %d.', ...
        untrackedStatus);
elseif ~isempty(changedFiles)
    firstFailure = sprintf('Protected tree changed: %s', changedFiles(1));
else
    firstFailure = '';
end
audit = struct( ...
    'pass', pass, ...
    'baseline_commit', baselineCommit, ...
    'tracked_command', trackedCommand, ...
    'untracked_command', untrackedCommand, ...
    'tracked_changed_files', trackedFiles, ...
    'untracked_files', untrackedFiles, ...
    'changed_files', changedFiles, ...
    'tracked_command_exit_code', trackedStatus, ...
    'untracked_command_exit_code', untrackedStatus, ...
    'first_failure', firstFailure);
end

function guards = scopeGuardSummary(audit)
guards = struct( ...
    'evidence_kind', 'frozen-baseline Git audit', ...
    'release_model_or_rtl_changed', ~audit.pass, ...
    'controller_retuned', ~audit.pass, ...
    'slx_xml_edited_directly', ~audit.pass);
end

function failure = protectedTreeFailure(audit)
failure = makeFailure('protected_tree_audit', 'model/ and rtl/', ...
    'TheoryValidation:ProtectedTreeChanged', audit.first_failure);
end

function lines = nonemptyLines(input)
lines = splitlines(strtrim(string(input)));
lines = lines(strlength(lines) > 0);
end

function ensureDirectory(path)
if ~isfolder(path)
    mkdir(path);
end
end

function value = timestampNow()
value = char(datetime('now', 'TimeZone', 'local', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ssXXX'));
end

function result = relativePath(root, path)
root = string(strrep(root, '\', '/'));
path = string(strrep(path, '\', '/'));
if startsWith(lower(path), lower(root + "/"))
    result = char(extractAfter(path, strlength(root) + 1));
else
    result = char(path);
end
end

function value = ternary(condition, trueValue, falseValue)
if condition
    value = trueValue;
else
    value = falseValue;
end
end

function value = isScalarLogical(input)
value = (islogical(input) || isnumeric(input)) && isscalar(input);
end

function output = lastNonemptyLine(input)
lines = splitlines(string(input));
lines = lines(strlength(strtrim(lines)) > 0);
if isempty(lines)
    output = '';
else
    output = char(lines(end));
end
end

function output = lastLines(input, count)
lines = splitlines(string(input));
if numel(lines) > count
    lines = lines(end-count+1:end);
end
output = strjoin(lines, newline);
end

function output = escapeTableText(input)
output = strrep(input, '|', '\|');
output = strrep(output, newline, '<br>');
if isempty(output)
    output = '-';
end
end
