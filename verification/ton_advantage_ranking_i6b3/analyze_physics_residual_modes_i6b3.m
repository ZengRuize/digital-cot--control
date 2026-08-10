function data = analyze_physics_residual_modes_i6b3()
%ANALYZE_PHYSICS_RESIDUAL_MODES_I6B3 Compare frozen M4 and new M8 by mode.
i6b3_run_python_stage('compute'); data=readtable(resultPath('physics_residual_mode_analysis.csv'),TextType='string');
end
function p=resultPath(n),v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));p=fullfile(r,'results','ton_advantage_ranking_i6b3',n);end
