function report = run_prospective_smoke_i6b4()
%RUN_PROSPECTIVE_SMOKE_I6B4 Run the pre-registered six smoke pairs.
report = run_prospective_matrix_i6b4(Smoke=true);
assert(report.completed_pair_count == 6 && report.pass, 'i6b4:SmokeGateFail', ...
    'Prospective smoke must complete exactly six passing pairs.');
fprintf('I6B4_SMOKE_PAIR_COUNT=6\nI6B4_SMOKE_PASS=1\n');
end
