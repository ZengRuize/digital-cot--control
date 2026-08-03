function audit = audit_vivado_toolchain_i6a()
%AUDIT_VIVADO_TOOLCHAIN_I6A Record and validate the mandated toolchain.

paths = i6a_paths();
config = ton_code_i6a_config();
environmentAudit = i6a_prepare_vivado_environment( ...
    config.vivado_bin);
vivado = fullfile(config.vivado_bin, 'vivado.bat');
xvlog = fullfile(config.vivado_bin, 'xvlog.bat');
xelab = fullfile(config.vivado_bin, 'xelab.bat');
xsim = fullfile(config.vivado_bin, 'xsim.bat');
queryTcl = fullfile(paths.vivado_dir, 'query_version.tcl');

simulinkInfo = ver('simulink');
hdlInfo = ver('hdlverifier');
[osStatus, osText] = system('ver');
versionCommand = sprintf( ...
    'call "%s" -mode batch -nolog -nojournal -notrace -source "%s"', ...
    vivado, queryTcl);
[vivadoStatus, vivadoConsole] = system(versionCommand);
versionToken = regexp(vivadoConsole, ...
    'I6A_VIVADO_VERSION=([^\r\n]+)', 'tokens', 'once');
if isempty(versionToken)
    vivadoVersion = '';
else
    vivadoVersion = strtrim(versionToken{1});
end

hdlSetupPass = false;
hdlSetupMessage = '';
try
    hdlsetuptoolpath('ToolName', 'Xilinx Vivado', ...
        'ToolPath', vivado);
    hdlSetupPass = true;
catch exception
    hdlSetupMessage = getReport(exception, 'extended', ...
        'hyperlinks', 'off');
end

cosimWizardPath = which('cosimWizard');
cosimWizardPass = ~isempty(cosimWizardPath);
vivadoLibraryPass = false;
vivadoLibraryMessage = '';
try
    load_system('vivadosimlib');
    vivadoLibraryPass = true;
    close_system('vivadosimlib', 0);
catch exception
    vivadoLibraryMessage = getReport(exception, 'extended', ...
        'hyperlinks', 'off');
end

sourceNativeExists = isfile(config.source_native_model);
sourceCosimExists = isfile(config.source_cosim_model);
sourceNativeHash = hashIfPresent(config.source_native_model);
sourceCosimHash = hashIfPresent(config.source_cosim_model);

audit = struct();
audit.schema_version = 'i6a.vivado_toolchain.v1';
audit.matlab_version = version;
audit.matlab_release = version('-release');
audit.simulink = productInfo(simulinkInfo);
audit.hdl_verifier = productInfo(hdlInfo);
audit.os_query_status = osStatus;
audit.os_version = strtrim(osText);
audit.vivado_bin = config.vivado_bin;
audit.vivado_executable = vivado;
audit.xvlog_executable = xvlog;
audit.xelab_executable = xelab;
audit.xsim_executable = xsim;
audit.executable_exists = struct( ...
    'vivado', isfile(vivado), ...
    'xvlog', isfile(xvlog), ...
    'xelab', isfile(xelab), ...
    'xsim', isfile(xsim));
audit.vivado_query_status = vivadoStatus;
audit.vivado_version = vivadoVersion;
audit.vivado_version_console = vivadoConsole;
audit.hdlsetuptoolpath_pass = hdlSetupPass;
audit.hdlsetuptoolpath_message = hdlSetupMessage;
audit.cosim_wizard_path = cosimWizardPath;
audit.cosim_wizard_pass = cosimWizardPass;
audit.vivadosimlib_load_pass = vivadoLibraryPass;
audit.vivadosimlib_message = vivadoLibraryMessage;
audit.source_models = struct( ...
    'native_path', config.source_native_model, ...
    'native_exists', sourceNativeExists, ...
    'native_sha256', sourceNativeHash, ...
    'cosim_path', config.source_cosim_model, ...
    'cosim_exists', sourceCosimExists, ...
    'cosim_sha256', sourceCosimHash);
audit.forbidden_modelsim_timing_scale_factor = '0.99999984';
audit.forbidden_modelsim_timing_scale_factor_reused = false;
audit.environment = environmentAudit;

executablesPass = all(structfun(@(value) value, ...
    audit.executable_exists));
environmentPass = environmentAudit.pass;
versionPass = vivadoStatus == 0 && contains(vivadoVersion, '2023.1');
productPass = ~isempty(simulinkInfo) && ~isempty(hdlInfo);
audit.pass = executablesPass && environmentPass && ...
    versionPass && productPass && ...
    hdlSetupPass && cosimWizardPass && vivadoLibraryPass && ...
    sourceNativeExists && sourceCosimExists;
if audit.pass
    audit.execution_status = 'PASS';
    audit.first_execution_failure = 'NONE';
else
    audit.execution_status = 'IMPLEMENTATION_FAIL';
    audit.first_execution_failure = firstFailure( ...
        executablesPass, environmentPass, versionPass, ...
        productPass, hdlSetupPass, cosimWizardPass, ...
        vivadoLibraryPass, ...
        sourceNativeExists && sourceCosimExists);
end

i6a_write_text(fullfile(paths.results_dir, 'vivado_version.txt'), ...
    sprintf(['Vivado version: %s\nVivado: %s\nxvlog: %s\n' ...
    'xelab: %s\nxsim: %s\n'], vivadoVersion, vivado, xvlog, ...
    xelab, xsim));
i6a_write_text(fullfile(paths.results_dir, 'matlab_version.txt'), ...
    sprintf(['MATLAB: %s (%s)\nSimulink: %s\n' ...
    'HDL Verifier: %s\nOS: %s\n'], version, version('-release'), ...
    audit.simulink.version, audit.hdl_verifier.version, ...
    audit.os_version));
i6a_write_json(fullfile(paths.results_dir, ...
    'vivado_toolchain_audit.json'), audit);

fprintf('I6A_VIVADO_VERSION=%s\n', vivadoVersion);
fprintf('I6A_VIVADO_ENVIRONMENT_PASS=%d\n', ...
    environmentAudit.pass);
fprintf('I6A_HDLSETUPTOOLPATH_PASS=%d\n', hdlSetupPass);
fprintf('I6A_COSIM_WIZARD_PASS=%d\n', cosimWizardPass);
fprintf('I6A_VIVADOSIMLIB_LOAD_PASS=%d\n', vivadoLibraryPass);
fprintf('I6A_VIVADO_TOOLCHAIN_STATE=%s\n', audit.execution_status);
assert(audit.pass, 'i6a:VivadoToolchainFailed', ...
    'Vivado toolchain audit failed: %s', ...
    audit.first_execution_failure);
end

function value = productInfo(info)
if isempty(info)
    value = struct('name', '', 'version', '', 'release', '');
else
    value = struct('name', info.Name, 'version', info.Version, ...
        'release', info.Release);
end
end

function digest = hashIfPresent(path)
if isfile(path)
    digest = i6a_sha256_file(path);
else
    digest = '';
end
end

function failure = firstFailure(executablesPass, environmentPass, ...
        versionPass, ...
        productPass, hdlSetupPass, wizardPass, libraryPass, modelsPass)
if ~executablesPass
    failure = 'VIVADO_EXECUTABLE_MISSING';
elseif ~environmentPass
    failure = 'VIVADO_ENVIRONMENT_SELF_TEST_FAIL';
elseif ~versionPass
    failure = 'VIVADO_VERSION_QUERY_FAIL';
elseif ~productPass
    failure = 'MATLAB_PRODUCT_MISSING';
elseif ~hdlSetupPass
    failure = 'VIVADO_MATLAB_VERSION_INCOMPATIBLE';
elseif ~wizardPass
    failure = 'COSIM_WIZARD_MISSING';
elseif ~libraryPass
    failure = 'VIVADOSIMLIB_LOAD_FAIL';
elseif ~modelsPass
    failure = 'SOURCE_MODEL_MISSING';
else
    failure = 'UNKNOWN_TOOLCHAIN_FAILURE';
end
end
