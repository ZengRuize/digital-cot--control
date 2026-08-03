function summary = validate_ton_cmd_unit_xsim_i6a()
%VALIDATE_TON_CMD_UNIT_XSIM_I6A Run the dynamic-NQ Vivado XSim unit suite.

paths = i6a_paths();
config = ton_code_i6a_config();
files = {
    fullfile(paths.rtl_dir, 'dcot_ton_gen_cmd.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_pwm_latch.v')
    fullfile(paths.rtl_dir, 'tb_ton_cmd_equivalence.sv')
    }';
key = i6a_content_key(files);
workDir = fullfile(paths.case_bank_dir, ['xsim_unit_' key]);

fprintf('I6A_XSIM_UNIT_WORK_KEY=%s\n', key);
stages = i6a_run_xsim_stages(files, "tb_ton_cmd_equivalence", ...
    "tb_ton_cmd_equivalence_sim", string(workDir), ...
    string(config.vivado_bin));

copyStageLog(workDir, 'xvlog.log', paths.results_dir, ...
    'hdl_compile.log', stages.compile_console);
copyStageLog(workDir, 'xelab.log', paths.results_dir, ...
    'hdl_elaborate.log', stages.elaborate_console);
copyStageLog(workDir, 'xsim.log', paths.results_dir, ...
    'xsim_unit.log', stages.simulate_console);

sourceSummaryCsv = fullfile(workDir, 'ton_cmd_unit_summary.csv');
sourcePulseCsv = fullfile(workDir, 'ton_cmd_unit_pulses.csv');
resultSummaryCsv = fullfile(paths.results_dir, ...
    'xsim_unit_metrics.csv');
resultPulseCsv = fullfile(paths.results_dir, ...
    'xsim_unit_pulses.csv');
copyIfPresent(sourceSummaryCsv, resultSummaryCsv);
copyIfPresent(sourcePulseCsv, resultPulseCsv);

summary = struct();
summary.schema_version = 'i6a.xsim_unit.v1';
summary.execution_status = 'IMPLEMENTATION_FAIL';
summary.first_execution_failure = 'XSIM_UNIT_OUTPUT_MISSING';
summary.content_key = key;
summary.top_level = 'tb_ton_cmd_equivalence';
summary.vivado_bin = config.vivado_bin;
summary.logic_clock_hz = config.logic_clock_hz;
summary.baseline_actual_q_high_ticks = config.baseline_nq_ticks;
summary.minimum_q_low_ticks = config.minimum_q_low_ticks;
summary.ton_codebook = config.ton_codebook;
summary.compile_status = stages.compile_status;
summary.elaborate_status = stages.elaborate_status;
summary.simulate_status = stages.simulate_status;
summary.source_files = files;
summary.source_sha256 = cellfun(@i6a_sha256_file, files, ...
    UniformOutput=false);
summary.command = rmfield(stages, ...
    {'compile_console', 'elaborate_console', 'simulate_console'});
summary.metrics = struct();
summary.candidate_coverage = table();
summary.normative_outputs = {
    'hdl_compile.log'
    'hdl_elaborate.log'
    'xsim_unit.log'
    'xsim_unit_metrics.csv'
    'xsim_unit_pulses.csv'
    'xsim_unit_summary.json'
    };

if stages.compile_status ~= 0
    summary.first_execution_failure = 'XVLOG_COMPILE_FAIL';
elseif stages.elaborate_status ~= 0
    summary.first_execution_failure = 'XELAB_UNIT_FAIL';
elseif stages.simulate_status ~= 0
    summary.first_execution_failure = 'XSIM_UNIT_EXECUTION_FAIL';
elseif isfile(sourceSummaryCsv) && isfile(sourcePulseCsv)
    metrics = i6a_read_metric_csv(sourceSummaryCsv);
    summary.metrics = metrics;
    [coverage, coveragePass] = buildCoverage(metrics, config.ton_codebook);
    summary.candidate_coverage = coverage;

    requiredZero = {
        'normal_pulse_width_mismatch'
        'midpulse_retiming_count'
        'latch_boundary_error'
        'clip_error'
        'ocp_priority_violation'
        'minimum_q_low_violation'
        'set_reset_priority_violation'
        'unexpected_truncation_count'
        'unknown_count'
        'coverage_error'
        };
    zeroPass = all(cellfun(@(name) ...
        isfield(metrics, name) && metrics.(name) == 0, requiredZero));
    classificationPass = ...
        isfield(metrics, 'ocp_truncated_count') && ...
        metrics.ocp_truncated_count >= 1 && ...
        isfield(metrics, 'reset_truncated_count') && ...
        metrics.reset_truncated_count >= 1;
    pulseTable = readtable(sourcePulseCsv, TextType='string', ...
        VariableNamingRule='preserve');
    tracePass = height(pulseTable) >= 201 && ...
        all(ismember(["latched_nq", "measured_high_ticks", ...
        "cause_code"], string(pulseTable.Properties.VariableNames)));
    summary.pulse_trace_rows = height(pulseTable);
    summary.pulse_trace_sha256 = i6a_sha256_file(sourcePulseCsv);

    if zeroPass && coveragePass && classificationPass && tracePass
        summary.execution_status = 'PASS';
        summary.first_execution_failure = 'NONE';
    else
        summary.first_execution_failure = ...
            'DYNAMIC_TON_UNIT_CRITERIA_FAIL';
    end
end

summary.pass = strcmp(summary.execution_status, 'PASS');
summaryPath = fullfile(paths.results_dir, 'xsim_unit_summary.json');
i6a_write_json(summaryPath, summary);

fprintf('NORMAL_PULSE_WIDTH_MISMATCH=%g\n', ...
    metricOrNaN(summary.metrics, 'normal_pulse_width_mismatch'));
fprintf('MIDPULSE_RETIMING_COUNT=%g\n', ...
    metricOrNaN(summary.metrics, 'midpulse_retiming_count'));
fprintf('LATCH_BOUNDARY_ERROR=%g\n', ...
    metricOrNaN(summary.metrics, 'latch_boundary_error'));
fprintf('CLIP_ERROR=%g\n', metricOrNaN(summary.metrics, 'clip_error'));
fprintf('OCP_PRIORITY_VIOLATION=%g\n', ...
    metricOrNaN(summary.metrics, 'ocp_priority_violation'));
fprintf('MINIMUM_Q_LOW_VIOLATION=%g\n', ...
    metricOrNaN(summary.metrics, 'minimum_q_low_violation'));
fprintf('UNKNOWN_COUNT=%g\n', ...
    metricOrNaN(summary.metrics, 'unknown_count'));
fprintf('DYNAMIC_TON_UNIT_STATE=%s\n', summary.execution_status);

assert(summary.pass, 'i6a:XsimUnitFailed', ...
    'Dynamic Ton XSim unit validation failed: %s', ...
    summary.first_execution_failure);
end

function [coverage, pass] = buildCoverage(metrics, codebook)
count = zeros(numel(codebook), 1);
for index = 1:numel(codebook)
    field = sprintf('normal_pulses_nq_%d', codebook(index));
    if isfield(metrics, field)
        count(index) = metrics.(field);
    end
end
coverage = table(codebook(:), count, count >= 20, ...
    VariableNames={'ton_nq', 'normal_pulse_count', 'at_least_20'});
pass = all(coverage.at_least_20);
end

function value = metricOrNaN(metrics, name)
if isfield(metrics, name)
    value = metrics.(name);
else
    value = NaN;
end
end

function copyStageLog(workDir, sourceName, resultDir, resultName, fallback)
source = fullfile(workDir, sourceName);
destination = fullfile(resultDir, resultName);
if isfile(source)
    copyfile(source, destination, 'f');
elseif strlength(string(fallback)) > 0
    i6a_write_text(destination, fallback);
end
end

function copyIfPresent(source, destination)
if isfile(source)
    copyfile(source, destination, 'f');
end
end
