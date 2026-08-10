function report = verify_protocol_immutability_i6b4(protocolCommit)
%VERIFY_PROTOCOL_IMMUTABILITY_I6B4 Compare current protocol blobs with commit.
arguments, protocolCommit (1,:) char, end
paths = i6b4_paths();
rel = {'results/ton_prospective_validation_i6b4/prospective_validation_protocol_i6b4.json', ...
       'results/ton_prospective_validation_i6b4/PROSPECTIVE_VALIDATION_PROTOCOL_I6B4.md'};
report = struct('protocol_commit_sha', protocolCommit, 'protocol_mutation_count', 0, ...
    'scientific_protocol_unchanged', true, 'files', strings(numel(rel),1));
for index = 1:numel(rel)
    [status, committed] = system(sprintf('git rev-parse "%s:%s"', protocolCommit, rel{index}));
    assert(status == 0, 'i6b4:ProtocolCommitBlobMissing', '%s', rel{index});
    absolute = fullfile(paths.repo_root, rel{index});
    [status, current] = system(sprintf('git hash-object --path="%s" "%s"', rel{index}, absolute));
    assert(status == 0, 'i6b4:ProtocolCurrentBlobHashFail', '%s', rel{index});
    if ~strcmp(strtrim(committed), strtrim(current))
        report.protocol_mutation_count = report.protocol_mutation_count + 1;
        report.scientific_protocol_unchanged = false;
    end
    report.files(index) = string(rel{index});
end
assert(report.protocol_mutation_count == 0, 'i6b4:ProtocolMutation', ...
    'Protocol files differ from the frozen protocol commit.');
end
