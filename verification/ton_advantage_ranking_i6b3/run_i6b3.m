function summary = run_i6b3()
%RUN_I6B3 Execute lightweight offline i6B-3 pipeline (no Vivado matrix).
config=ton_advantage_ranking_i6b3_config(); %#ok<NASGU>
i6b3_run_python_stage('compute');
generate_i6b3_figures();
generate_i6b3_report();
summary=validate_i6b3();
verificationDir=fileparts(mfilename('fullpath'));
[status,out]=system(sprintf('pwsh -NoProfile -File "%s"',fullfile(verificationDir,'generate_i6b3_sha256.ps1')),'-echo');
assert(status==0,'i6b3:ShaGenerateFail','%s',out);
[status,out]=system(sprintf('pwsh -NoProfile -File "%s"',fullfile(verificationDir,'verify_i6b3_commit_artifacts.ps1')),'-echo');
assert(status==0,'i6b3:ShaVerifyFail','%s',out);
fprintf('I6B3_RUN_PASS=1\n');
end
