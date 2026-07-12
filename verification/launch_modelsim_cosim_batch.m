function launch_modelsim_cosim_batch()
%LAUNCH_MODELSIM_COSIM_BATCH Start a repeatable shared-memory HDL server.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
runFolder = fullfile(projectRoot, 'verification', 'cosim_modelsim');
setenv('MGLS_LICENSE_FILE', 'D:\modelsim\LICENSE.TXT');
oldFolder = pwd;
folderCleanup = onCleanup(@() cd(oldFolder));
cd(runFolder);

% Always compile the current RTL before starting the HDL server.  This
% prevents a saved work library from silently masking later source edits.
compile_hdl_design_dcot_4phase_cosim_wrapper();

tclCommands = {
    ['vsimulink dcot_4phase_cosim_wrapper -t 1fs ', ...
     '-voptargs=+acc -f parameter_dcot_4phase_cosim_wrapper.cfg ;']
    'add wave dcot_4phase_cosim_wrapper/*;'
    };

vsim('tclstart', tclCommands, ...
    'vsimdir', 'D:\modelsim\win64', ...
    'rundir', runFolder, ...
    'runmode', 'Batch');
clear folderCleanup;
end
