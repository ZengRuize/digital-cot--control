function protocol = freeze_prospective_protocol_i6b4()
%FREEZE_PROSPECTIVE_PROTOCOL_I6B4 Generate Phase-A protocol, no simulation.
i6b4_run_python_stage(); paths = i6b4_paths();
protocol = jsondecode(fileread(paths.protocol_json));
assert(protocol.protocol_mutation_count == 0 && protocol.pass);
fprintf('I6B4_PROTOCOL_READY=1\n');
fprintf('I6B4_PROTOCOL_PAYLOAD_SHA256=%s\n', protocol.scientific_payload_sha256);
end
