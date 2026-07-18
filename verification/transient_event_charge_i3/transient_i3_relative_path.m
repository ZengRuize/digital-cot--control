function relative = transient_i3_relative_path(root, path)
%TRANSIENT_I3_RELATIVE_PATH Return a slash-normalized path below root.

root = char(java.io.File(root).getCanonicalPath());
path = char(java.io.File(path).getCanonicalPath());
prefix = [root filesep];
assert(startsWith(lower(path), lower(prefix)), ...
    'TransientI3:ForeignEvidenceArtifact', ...
    'Evidence artifact is outside the project root: %s', path);
relative = strrep(extractAfter(path, prefix), '\', '/');
end
