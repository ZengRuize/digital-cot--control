function report = validate_i6b1_static_configuration()
%VALIDATE_I6B1_STATIC_CONFIGURATION Run the A1 non-simulation gate.

config = ton_post_trigger_i6b1_config();
paths = i6b1_paths();
audit = audit_i6a_i6b0_protected_inputs_i6b1();
manifest = write_post_trigger_feature_manifest_i6b1();

exactConfigPass = config.logic_clock_hz == 240e6 && ...
    config.logic_sample_s == 1 / 240e6 && ...
    config.power_sample_s == 2e-9 && ...
    config.maximum_solver_step_s == 2e-9 && ...
    isequal(config.observation_windows_ticks, [0 4 8 16]) && ...
    config.baseline_nq == 46 && ...
    isequal(config.ton_codebook, ...
        [28 32 36 40 44 46 48 50 52 54]) && ...
    config.minimum_q_low_ticks == 21 && ...
    config.ocp_limit_A == 35 && ...
    config.projected_peak_limit_A == 34.5 && ...
    config.current_adc_counts_per_A == 205 && ...
    config.controller_vref_counts == 3932;

files = dir(fullfile(paths.verification_dir, '*.m'));
messages = repmat(struct('file', '', 'id', '', 'line', 0, ...
    'column', 0, 'message', ''), 0, 1);
for index = 1:numel(files)
    filePath = fullfile(files(index).folder, files(index).name);
    findings = checkcode(filePath, '-id');
    for findingIndex = 1:numel(findings)
        finding = findings(findingIndex);
        messages(end + 1, 1) = struct( ...
            'file', files(index).name, 'id', finding.id, ...
            'line', finding.line, 'column', finding.column, ...
            'message', finding.message); %#ok<AGROW>
    end
end
analyzerPass = isempty(messages);

modelBefore = fileIdentity(paths.model_path);
load_system(paths.model_path);
cleanupModel = onCleanup(@() closeUnsaved(paths.model_name));
rootInports = find_system(paths.model_name, SearchDepth=1, ...
    BlockType='Inport');
inportNames = string(get_param(rootInports, 'Name'));
requiredInports = ["ton_override_enable", "ton_nq_cmd"];
inportPass = all(arrayfun(@(name) nnz(inportNames == name) == 1, ...
    requiredInports));
interpolatePass = true;
for name = requiredInports
    path = rootInports(inportNames == name);
    interpolatePass = interpolatePass && isscalar(path) && ...
        strcmp(get_param(path{1}, 'Interpolate'), 'off');
end
modelSolver = struct('solver_type', ...
    get_param(paths.model_name, 'SolverType'), ...
    'solver', get_param(paths.model_name, 'Solver'), ...
    'max_step_saved', get_param(paths.model_name, 'MaxStep'), ...
    'fixed_step_saved', get_param(paths.model_name, 'FixedStep'));
closeUnsaved(paths.model_name);
clear cleanupModel;
modelAfter = fileIdentity(paths.model_path);
modelUnchanged = identitiesEqual(modelBefore, modelAfter);

executionPass = strcmp(audit.execution_status, 'PASS') && ...
    exactConfigPass && manifest.pass && analyzerPass && ...
    inportPass && interpolatePass && modelUnchanged;
report = struct();
report.schema_version = 'i6b1.static_validation.v1';
report.execution_status = ternary(executionPass, ...
    'PASS', 'IMPLEMENTATION_FAIL');
report.first_execution_failure = firstFailure(audit, ...
    exactConfigPass, manifest.pass, analyzerPass, inportPass, ...
    interpolatePass, modelUnchanged);
report.protected_audit_pass = strcmp(audit.execution_status, 'PASS');
report.exact_config_pass = exactConfigPass;
report.feature_manifest_pass = manifest.pass;
report.code_analyzer_message_count = numel(messages);
report.code_analyzer_messages = messages;
report.root_inport_pass = inportPass;
report.inport_interpolate_off_pass = interpolatePass;
report.model_solver_saved_configuration = modelSolver;
report.simulation_override_maximum_step_s = ...
    config.maximum_solver_step_s;
report.model_identity_unchanged = modelUnchanged;
report.model_sha256 = modelAfter.sha256;
report.matlab_version = version;
report.matlab_release = version('-release');
report.generated_utc = utcNow();
report.pass = executionPass;
i6b1_write_json(fullfile(paths.results_dir, ...
    'static_validation_i6b1.json'), report);
fprintf('I6B1_CODE_ANALYZER_MESSAGE_COUNT=%d\n', numel(messages));
fprintf('I6B1_STATIC_VALIDATION=%s\n', report.execution_status);
assert(executionPass, 'i6b1:StaticValidationFail', ...
    'i6B-1 A1 static validation failed.');
end

function token = firstFailure(audit, configPass, manifestPass, ...
    analyzerPass, inportPass, interpolatePass, modelUnchanged)
if ~strcmp(audit.execution_status, 'PASS')
    token = 'PROTECTED_INPUT_AUDIT_FAIL';
elseif ~configPass
    token = 'FROZEN_CONFIGURATION_MISMATCH';
elseif ~manifestPass
    token = 'FEATURE_MANIFEST_ROLE_OVERLAP';
elseif ~analyzerPass
    token = 'MATLAB_CODE_ANALYZER_MESSAGE';
elseif ~inportPass
    token = 'TON_INPORT_SCHEMA_MISMATCH';
elseif ~interpolatePass
    token = 'TON_INPORT_INTERPOLATION_ENABLED';
elseif ~modelUnchanged
    token = 'FROZEN_MODEL_MODIFIED';
else
    token = 'NONE';
end
end

function identity = fileIdentity(path)
info = dir(path);
identity = struct('path', char(path), ...
    'sha256', i6b1_sha256_file(path), 'bytes', info.bytes);
end

function pass = identitiesEqual(left, right)
pass = strcmpi(left.sha256, right.sha256) && ...
    left.bytes == right.bytes;
end

function value = utcNow()
value = char(datetime('now', TimeZone='UTC', ...
    Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end

function output = ternary(condition, whenTrue, whenFalse)
if condition, output = whenTrue; else, output = whenFalse; end
end

function closeUnsaved(modelName)
if bdIsLoaded(modelName)
    set_param(modelName, 'Dirty', 'off');
    close_system(modelName, 0);
end
end
