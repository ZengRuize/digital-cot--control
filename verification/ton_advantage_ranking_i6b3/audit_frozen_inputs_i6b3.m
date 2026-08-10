function report = audit_frozen_inputs_i6b3()
%AUDIT_FROZEN_INPUTS_I6B3 Recompute frozen audit before learning.
i6b3_run_python_stage('compute');
report = readJson('frozen_input_audit.json');
assert(report.pass, 'i6b3:FrozenAuditFail', report.first_execution_failure);
end
function value=readJson(name)
p=i6b3ResultPath(name); value=jsondecode(fileread(p));
end
function p=i6b3ResultPath(name)
v=fileparts(mfilename('fullpath')); r=fileparts(fileparts(v));
p=fullfile(r,'results','ton_advantage_ranking_i6b3',name);
end
