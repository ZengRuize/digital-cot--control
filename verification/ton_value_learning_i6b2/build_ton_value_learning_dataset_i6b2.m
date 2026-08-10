function summary = build_ton_value_learning_dataset_i6b2()
%BUILD_TON_VALUE_LEARNING_DATASET_I6B2 Join frozen d=0 and d=16 data.

config = ton_value_learning_i6b2_config();
paths = i6b2_paths();
audit_i6b2_protected_inputs();
readiness = jsondecode(fileread(fullfile(paths.i6b1_results_dir, ...
    'post_trigger_dataset_readiness.json')));
assert(readiness.pass && strcmp(readiness.dataset_readiness, ...
    'READY_FOR_VALUE_LEARNING'), 'i6b2:SourceDatasetNotReady', ...
    'The frozen i6B-1 dataset is not ready for value learning.');
assert(readiness.group_leakage == 0 && readiness.alias_leakage == 0 && ...
    readiness.future_posthoc_online_feature_count == 0 && ...
    readiness.false_safe_count == 0, 'i6b2:SourceDatasetGate', ...
    'The frozen source dataset violates an acceptance gate.');

observation = readtable(fullfile(paths.i6b1_results_dir, ...
    'post_trigger_observation_features.csv'), TextType='string', ...
    VariableNamingRule='preserve');
d0 = buildD0(paths, config, observation);
d16 = buildD16(paths, config);
dataset = [d0; d16];
dataset = sortrows(dataset, {'window_ticks','state_id','candidate_NQ'});
dataset.ton_s = dataset.candidate_NQ / config.logic_clock_hz;
dataset.pulse_volt_seconds = (config.vin_V - config.vout_nominal_V) .* ...
    dataset.ton_s;
dataset.ideal_delta_il_A = dataset.pulse_volt_seconds / ...
    config.inductance_H;
dataset.model_training_eligible = dataset.split == "TRAIN" & ...
    dataset.safe_mask & isfinite(dataset.objective_score);

assert(height(dataset) == 3920, 'i6b2:DatasetPairCount', ...
    'Expected 3920 d=0/d=16 pairs.');
for window = config.windows_ticks
    rows = dataset(dataset.window_ticks == window, :);
    assert(height(rows) == 1960, 'i6b2:WindowPairCount', ...
        'Each Pareto window must contain 1960 pairs.');
    counts = groupsummary(rows, 'state_id');
    assert(all(counts.GroupCount == 10), 'i6b2:StateActionCount', ...
        'Every state/window must contain all 10 Ton actions.');
end

groupLeakage = leakageCount(dataset.group_id, dataset.split);
stateLeakage = leakageCount(dataset.state_id, dataset.split);
sameStateWindows = groupsummary(unique(dataset(:, ...
    {'state_id','split','window_ticks'}), 'rows'), 'state_id', ...
    'numunique', 'split');
sameStateAllWindows = all(sameStateWindows.numunique_split == 1);
aliasLeakage = 0;
for window = config.windows_ticks
    observationColumns = [{'state_id','split'}, ...
        cellstr(config.allowed_online_features.')];
    observations = unique(dataset(dataset.window_ticks == window, ...
        observationColumns), 'rows');
    key = composeFeatureKey(observations, config.allowed_online_features);
    aliasLeakage = aliasLeakage + leakageCount(key, observations.split);
end
futureCount = numel(intersect(config.allowed_online_features, ...
    config.forbidden_online_features));
nonfiniteFeatureCount = nnz(~isfinite(dataset{:, ...
    cellstr(config.allowed_online_features)}));
falseSafe = nnz(dataset.safe_mask & ~dataset.actual_safe);

csvPath = fullfile(paths.results_dir, ...
    'ton_value_learning_dataset.csv');
matPath = fullfile(paths.results_dir, ...
    'ton_value_learning_dataset.mat');
writetable(dataset, csvPath);
save(matPath, 'dataset', 'config', '-v7.3');

featureManifest = struct();
featureManifest.schema_version = 'i6b2.value_feature_manifest.v1';
featureManifest.allowed_online_features = ...
    cellstr(config.allowed_online_features);
featureManifest.action_input = 'candidate_NQ';
featureManifest.derived_action_features = { ...
    'ton_s','pulse_volt_seconds','ideal_delta_il_A'};
featureManifest.target_columns = {'objective_score','safe_mask'};
featureManifest.forbidden_online_features = ...
    cellstr(config.forbidden_online_features);
featureManifest.future_feature_overlap_count = futureCount;
featureManifest.trigger_mode = config.trigger_mode;
featureManifest.deployable_trigger_proven = false;
featureManifest.generated_utc = utcNow();
featureManifest.pass = futureCount == 0;
writeJson(fullfile(paths.results_dir, ...
    'ton_value_learning_feature_manifest.json'), featureManifest);

summary = struct();
summary.schema_version = 'i6b2.value_dataset_summary.v1';
summary.execution_status = ternary(groupLeakage == 0 && ...
    stateLeakage == 0 && aliasLeakage == 0 && futureCount == 0 && ...
    nonfiniteFeatureCount == 0 && falseSafe == 0 && ...
    sameStateAllWindows, 'PASS', 'IMPLEMENTATION_FAIL');
summary.first_execution_failure = ternary(strcmp(summary.execution_status, ...
    'PASS'), 'NONE', 'VALUE_DATASET_SCHEMA_OR_LEAKAGE_FAIL');
summary.source_i6b1_commit = config.base_commit;
summary.windows_ticks = config.windows_ticks;
summary.pair_count = height(dataset);
summary.state_window_count = height(unique(dataset(:, ...
    {'state_id','window_ticks'}), 'rows'));
summary.pair_count_d0 = nnz(dataset.window_ticks == 0);
summary.pair_count_d16 = nnz(dataset.window_ticks == 16);
summary.train_safe_pair_count_d0 = nnz(dataset.window_ticks == 0 & ...
    dataset.model_training_eligible);
summary.train_safe_pair_count_d16 = nnz(dataset.window_ticks == 16 & ...
    dataset.model_training_eligible);
summary.group_leakage = groupLeakage;
summary.state_split_leakage = stateLeakage;
summary.alias_leakage = aliasLeakage;
summary.future_feature_count = futureCount;
summary.nonfinite_online_feature_count = nonfiniteFeatureCount;
summary.false_safe_count = falseSafe;
summary.same_state_all_windows_same_split = sameStateAllWindows;
summary.test_used_for_training = false;
summary.ood_used_for_training = false;
summary.trigger_mode = config.trigger_mode;
summary.deployable_trigger_proven = false;
summary.dataset_csv_sha256 = sha256File(csvPath);
summary.dataset_mat_sha256 = sha256File(matPath);
summary.generated_utc = utcNow();
summary.pass = strcmp(summary.execution_status, 'PASS');
writeJson(fullfile(paths.results_dir, ...
    'ton_value_learning_dataset_summary.json'), summary);
fprintf('I6B2_DATASET_PAIRS=%d\n', height(dataset));
fprintf('I6B2_GROUP_LEAKAGE=%d\n', groupLeakage);
fprintf('I6B2_ALIAS_LEAKAGE=%d\n', aliasLeakage);
fprintf('I6B2_FUTURE_FEATURE_COUNT=%d\n', futureCount);
assert(summary.pass, 'i6b2:DatasetBuildFail', ...
    'The i6B-2 dataset failed its schema or leakage gate.');
end

function d0 = buildD0(paths, config, observation)
pair = readtable(fullfile(paths.i6a_results_dir, ...
    'ton_decision_pairs.csv'), TextType='string', ...
    VariableNamingRule='preserve');
safety = readtable(fullfile(paths.i6a_results_dir, ...
    'ton_safety_dataset.csv'), TextType='string', ...
    VariableNamingRule='preserve');
keys = {'state_id','group_id','transition_group','split'};
actionKeys = [keys, {'candidate_NQ'}];
pair.state_id=string(pair.state_id); pair.group_id=string(pair.group_id);
pair.transition_group=string(pair.transition_group); pair.split=string(pair.split);
safety.state_id=string(safety.state_id); safety.group_id=string(safety.group_id);
safety.transition_group=string(safety.transition_group); safety.split=string(safety.split);
pair.safe_mask=logical(pair.safe_mask); pair.training_eligible=logical(pair.training_eligible);
safety.actual_safe=logical(safety.actual_safe);
pair = innerjoin(pair, safety(:,[actionKeys,{'actual_safe'}]), Keys=actionKeys);
pair.window_ticks = zeros(height(pair),1);
pair.window_ns = zeros(height(pair),1);
pair.source_training_eligible = pair.training_eligible;
obs = observation(observation.window_ticks == 0, ...
    [keys, {'window_ticks','window_ns'}, cellstr(config.allowed_online_features.')]);
obs.state_id=string(obs.state_id); obs.group_id=string(obs.group_id);
obs.transition_group=string(obs.transition_group); obs.split=string(obs.split);
d0 = innerjoin(pair(:,[keys,{'window_ticks','window_ns','candidate_NQ', ...
    'objective_score','safe_mask','actual_safe','source_training_eligible'}]), ...
    obs, Keys=[keys,{'window_ticks','window_ns'}]);
assert(height(d0)==1960,'i6b2:D0JoinCount','d=0 feature join changed pair count.');
end

function d16 = buildD16(paths, config)
pair = readtable(fullfile(paths.i6b1_results_dir, ...
    'post_trigger_decision_pairs.csv'), TextType='string', ...
    VariableNamingRule='preserve');
pair.state_id=string(pair.state_id); pair.group_id=string(pair.group_id);
pair.transition_group=string(pair.transition_group); pair.split=string(pair.split);
pair.safe_mask=logical(pair.safe_mask); pair.actual_safe=logical(pair.actual_safe);
pair.value_training_eligible=logical(pair.value_training_eligible);
pair.source_training_eligible=pair.value_training_eligible;
columns=[{'state_id','group_id','transition_group','split','window_ticks', ...
    'window_ns','candidate_NQ','objective_score','safe_mask','actual_safe', ...
    'source_training_eligible'}, cellstr(config.allowed_online_features.')];
d16=pair(:,columns);
assert(height(d16)==1960,'i6b2:D16PairCount','d=16 source pair count is not 1960.');
end

function key=composeFeatureKey(rows,names)
components=strings(height(rows),numel(names));
for k=1:numel(names), components(:,k)=string(rows.(names(k))); end
key=join(components,'|',2);
end
function count=leakageCount(keys,split)
keys=string(keys); split=string(split); count=0;
for key=unique(keys).', count=count+max(0,numel(unique(split(keys==key)))-1); end
end
function writeJson(path,value)
fid=fopen(path,'w','n','UTF-8'); assert(fid>=0,'i6b2:JsonOpen','Cannot open %s',path);
cleanup=onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));
end
function digest=sha256File(path)
engine=java.security.MessageDigest.getInstance('SHA-256');
stream=java.io.FileInputStream(java.io.File(path)); cleanup=onCleanup(@() stream.close()); %#ok<NASGU>
buffer=zeros(1,1024*1024,'int8');
while true, count=stream.read(buffer,0,numel(buffer)); if count<0,break,end; engine.update(buffer(1:count)); end
raw=typecast(engine.digest(),'uint8'); digest=upper(reshape(dec2hex(raw,2).',1,[]));
end
function value=utcNow()
value=char(datetime('now',TimeZone='UTC',Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
function out=ternary(condition,a,b), if condition,out=a;else,out=b;end,end
