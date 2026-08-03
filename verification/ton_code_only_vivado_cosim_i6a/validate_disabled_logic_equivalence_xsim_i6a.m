function summary = validate_disabled_logic_equivalence_xsim_i6a()
%VALIDATE_DISABLED_LOGIC_EQUIVALENCE_XSIM_I6A Compare fixed and disabled DUTs.

paths = i6a_paths();
config = ton_code_i6a_config();
files = {
    fullfile(paths.repo_root, 'rtl', 'dcot_state_5cycle.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_average_current_4phase.v')
    fullfile(paths.rtl_dir, 'dcot_control_4phase_pi.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_pulse_gen.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_ton_gen.v')
    fullfile(paths.rtl_dir, 'dcot_ton_gen_cmd.v')
    fullfile(paths.repo_root, 'rtl', 'dcot_pwm_latch.v')
    fullfile(paths.rtl_dir, 'dcot_4phase_top_pi_fixed_ref.v')
    fullfile(paths.rtl_dir, 'dcot_4phase_ton_cmd_top.v')
    fullfile(paths.rtl_dir, 'tb_disabled_logic_equivalence.sv')
    }';
key = i6a_content_key(files);
workDir = fullfile(paths.case_bank_dir, ...
    ['xsim_disabled_logic_' key]);

fprintf('I6A_XSIM_DISABLED_LOGIC_WORK_KEY=%s\n', key);
stages = i6a_run_xsim_stages(files, ...
    "tb_disabled_logic_equivalence", ...
    "tb_disabled_logic_equivalence_sim", string(workDir), ...
    string(config.vivado_bin));

copyStageLog(workDir, 'xvlog.log', paths.results_dir, ...
    'hdl_compile_equivalence.log', stages.compile_console);
copyStageLog(workDir, 'xelab.log', paths.results_dir, ...
    'hdl_elaborate_equivalence.log', stages.elaborate_console);
copyStageLog(workDir, 'xsim.log', paths.results_dir, ...
    'xsim_equivalence.log', stages.simulate_console);

sourceSummaryCsv = fullfile(workDir, ...
    'disabled_logic_summary.csv');
sourceInputsCsv = fullfile(workDir, 'disabled_logic_inputs.csv');
resultSummaryCsv = fullfile(paths.results_dir, ...
    'xsim_logic_equivalence_metrics.csv');
resultInputsCsv = fullfile(paths.results_dir, ...
    'xsim_logic_equivalence_inputs.csv');
copyIfPresent(sourceSummaryCsv, resultSummaryCsv);
copyIfPresent(sourceInputsCsv, resultInputsCsv);

summary = struct();
summary.schema_version = 'i6a.xsim_disabled_logic.v1';
summary.execution_status = 'IMPLEMENTATION_FAIL';
summary.first_execution_failure = ...
    'XSIM_DISABLED_LOGIC_OUTPUT_MISSING';
summary.content_key = key;
summary.fixed_reference_top = 'dcot_4phase_top_pi_fixed_ref';
summary.dynamic_top = 'dcot_4phase_ton_cmd_top';
summary.override_enable = 0;
summary.command_is_intentionally_random_but_inactive = true;
summary.vivado_bin = config.vivado_bin;
summary.logic_clock_hz = config.logic_clock_hz;
summary.baseline_actual_q_high_ticks = config.baseline_nq_ticks;
summary.compile_status = stages.compile_status;
summary.elaborate_status = stages.elaborate_status;
summary.simulate_status = stages.simulate_status;
summary.source_files = files;
summary.source_sha256 = cellfun(@i6a_sha256_file, files, ...
    UniformOutput=false);
summary.command = rmfield(stages, ...
    {'compile_console', 'elaborate_console', 'simulate_console'});
summary.metrics = struct();
summary.compared_signals = {
    'Q1..Q4'
    'state'
    'iave'
    'accumulator'
    'Vtr1..Vtr4'
    'set1..set4'
    'Ton reset1..4'
    'OCP1..4'
    'PWM reset1..4'
    'PI integral/error/iramp'
    'off counters1..4'
    };

if stages.compile_status ~= 0
    summary.first_execution_failure = 'XVLOG_EQUIVALENCE_COMPILE_FAIL';
elseif stages.elaborate_status ~= 0
    summary.first_execution_failure = 'XELAB_EQUIVALENCE_FAIL';
elseif stages.simulate_status ~= 0
    summary.first_execution_failure = 'XSIM_EQUIVALENCE_EXECUTION_FAIL';
elseif isfile(sourceSummaryCsv) && isfile(sourceInputsCsv)
    metrics = i6a_read_metric_csv(sourceSummaryCsv);
    summary.metrics = metrics;
    summary.input_trace_rows = countCsvRows(sourceInputsCsv);
    summary.input_trace_sha256 = i6a_sha256_file(sourceInputsCsv);
    criteriaPass = ...
        isfield(metrics, 'checked_cycles') && ...
        metrics.checked_cycles >= 12000 && ...
        isfield(metrics, 'total_mismatch') && ...
        metrics.total_mismatch == 0 && ...
        isfield(metrics, 'unknown_count') && ...
        metrics.unknown_count == 0 && ...
        isfield(metrics, 'first_divergence_signal') && ...
        strcmp(string(metrics.first_divergence_signal), "NONE") && ...
        isfield(metrics, 'set_event_count') && ...
        metrics.set_event_count > 0 && ...
        isfield(metrics, 'ton_reset_event_count') && ...
        metrics.ton_reset_event_count > 0 && ...
        isfield(metrics, 'ocp_event_count') && ...
        metrics.ocp_event_count > 0 && ...
        isfield(metrics, 'accepted_set_boundary_count') && ...
        metrics.accepted_set_boundary_count > 0;
    if criteriaPass
        summary.execution_status = 'PASS';
        summary.first_execution_failure = 'NONE';
    else
        summary.first_execution_failure = ...
            'DISABLED_LOGIC_EQUIVALENCE_CRITERIA_FAIL';
    end
end

summary.pass = strcmp(summary.execution_status, 'PASS');
i6a_write_json(fullfile(paths.results_dir, ...
    'xsim_logic_equivalence.json'), summary);

fprintf('TOTAL_MISMATCH=%g\n', ...
    metricOrNaN(summary.metrics, 'total_mismatch'));
fprintf('UNKNOWN_COUNT=%g\n', ...
    metricOrNaN(summary.metrics, 'unknown_count'));
fprintf('FIRST_DIVERGENCE=%s\n', ...
    string(metricOrText(summary.metrics, ...
    'first_divergence_signal', 'MISSING')));
fprintf('CHECKED_CYCLES=%g\n', ...
    metricOrNaN(summary.metrics, 'checked_cycles'));
fprintf('DISABLED_LOGIC_EQUIVALENCE_STATE=%s\n', ...
    summary.execution_status);

assert(summary.pass, 'i6a:XsimDisabledEquivalenceFailed', ...
    'Disabled logic equivalence failed: %s', ...
    summary.first_execution_failure);
end

function rows = countCsvRows(path)
fileId = fopen(path, 'r');
assert(fileId >= 0, 'i6a:CsvOpenFailed', ...
    'Cannot open CSV: %s', path);
cleanup = onCleanup(@() fclose(fileId));
rows = -1;
while ~feof(fileId)
    line = fgetl(fileId);
    if ischar(line)
        rows = rows + 1;
    end
end
rows = max(rows, 0);
end

function value = metricOrNaN(metrics, name)
if isfield(metrics, name)
    value = metrics.(name);
else
    value = NaN;
end
end

function value = metricOrText(metrics, name, fallback)
if isfield(metrics, name)
    value = metrics.(name);
else
    value = fallback;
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
