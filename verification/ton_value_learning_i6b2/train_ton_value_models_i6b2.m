function report = train_ton_value_models_i6b2()
%TRAIN_TON_VALUE_MODELS_I6B2 Train safe state-action value models.

config = ton_value_learning_i6b2_config();
paths = i6b2_paths();
datasetPath = fullfile(paths.results_dir, ...
    'ton_value_learning_dataset.mat');
assert(isfile(datasetPath), 'i6b2:DatasetMissing', ...
    'Run build_ton_value_learning_dataset_i6b2 first.');
loaded = load(datasetPath, 'dataset');
dataset = loaded.dataset;
featureNames = config.allowed_online_features;

models = repmat(struct(), numel(config.windows_ticks), 1);
predictionTables = cell(numel(config.windows_ticks), 1);
metricTables = cell(numel(config.windows_ticks), 1);
registryModels = cell(0, 1);
importanceTables = cell(numel(config.windows_ticks), 1);

for windowIndex = 1:numel(config.windows_ticks)
    window = config.windows_ticks(windowIndex);
    rows = dataset(dataset.window_ticks == window, :);
    trainMask = rows.model_training_eligible;
    Xtrain = rows{trainMask, cellstr(featureNames)};
    actionTrain = rows.candidate_NQ(trainMask);
    ytrain = rows.objective_score(trainMask);
    groupTrain = rows.group_id(trainMask);
    assert(~isempty(ytrain) && all(isfinite(ytrain)), ...
        'i6b2:TrainingRowsInvalid', 'No finite safe TRAIN rows.');

    linear = fitLinearValue(Xtrain, actionTrain, ytrain, ...
        groupTrain, config);
    physics = fitPhysicsResidualValue(Xtrain, actionTrain, ytrain, ...
        groupTrain, featureNames, config);
    mlp = fitSmallMlpValue(Xtrain, actionTrain, ytrain, ...
        groupTrain, config, window);

    Xall = rows{:, cellstr(featureNames)};
    actionAll = rows.candidate_NQ;
    predLinear = predictLinear(linear, Xall, actionAll, config);
    predPhysics = predictPhysicsResidual(physics, Xall, actionAll, ...
        featureNames, config);
    predMlp = predictSmallMlp(mlp, Xall, actionAll, config);

    prediction = rows(:, {'state_id','group_id','transition_group', ...
        'split','window_ticks','window_ns','candidate_NQ', ...
        'objective_score','safe_mask','actual_safe'});
    prediction.pred_M3_LINEAR_VALUE = predLinear;
    prediction.pred_M4_PHYSICS_PLUS_RESIDUAL = predPhysics;
    prediction.pred_M5_SMALL_MLP_VALUE = predMlp;
    predictionTables{windowIndex} = prediction;

    importedPolicy = loadImportedPolicies(paths, window);
    metrics = evaluateModels(rows, prediction, importedPolicy, config);
    metricTables{windowIndex} = metrics;
    importanceTables{windowIndex} = coefficientImportance( ...
        window, linear, physics, featureNames);

    models(windowIndex).window_ticks = window;
    models(windowIndex).feature_names = featureNames;
    models(windowIndex).linear = linear;
    models(windowIndex).physics_residual = physics;
    models(windowIndex).small_mlp = mlp;
    models(windowIndex).training_row_count = nnz(trainMask);
    models(windowIndex).training_group_count = ...
        numel(unique(groupTrain));

    registryModels{end + 1, 1} = registryEntry(window, ...
        'M3_LINEAR_VALUE', 'ridge quadratic state-action interactions', ...
        linear.lambda, linear.cv_rmse, linear.parameter_count); %#ok<AGROW>
    registryModels{end + 1, 1} = registryEntry(window, ...
        'M4_PHYSICS_PLUS_RESIDUAL', ...
        'physics proxy ridge plus causal residual ridge', ...
        [physics.lambda_physics physics.lambda_residual], ...
        physics.cv_rmse, physics.parameter_count); %#ok<AGROW>
    registryModels{end + 1, 1} = registryEntry(window, ...
        'M5_SMALL_MLP_VALUE', ...
        'deterministic tanh random-feature MLP with ridge output', ...
        [mlp.hidden_units mlp.lambda], mlp.cv_rmse, ...
        mlp.parameter_count); %#ok<AGROW>
end

predictions = vertcat(predictionTables{:});
metrics = vertcat(metricTables{:});
importance = vertcat(importanceTables{:});
assert(all(metrics.false_safe_count == 0), ...
    'i6b2:FalseSafeModelSelection', ...
    'A model selected an action outside actual safety.');

windowComparison = compareWindows(metrics, config.windows_ticks);
predictionPath = fullfile(paths.results_dir, ...
    'ton_value_learning_predictions.csv');
metricPath = fullfile(paths.results_dir, ...
    'ton_value_learning_metrics.csv');
comparisonPath = fullfile(paths.results_dir, ...
    'ton_value_learning_window_comparison.csv');
importancePath = fullfile(paths.results_dir, ...
    'ton_value_learning_feature_importance.csv');
writetable(predictions, predictionPath);
writetable(metrics, metricPath);
writetable(windowComparison, comparisonPath);
writetable(importance, importancePath);
save(fullfile(paths.results_dir, 'ton_value_learning_models.mat'), ...
    'models', 'config', 'featureNames', '-v7.3');

registry = struct();
registry.schema_version = 'i6b2.value_model_registry.v1';
registry.execution_status = 'PASS';
registry.training_split = 'TRAIN';
registry.test_used_for_training_or_tuning = false;
registry.ood_used_for_training_or_tuning = false;
registry.group_preserving_internal_cv = true;
registry.random_seed = config.random_seed;
registry.models = vertcat(registryModels{:});
registry.online_decision = ...
    'argmin predicted objective over frozen safe_mask only';
registry.deployable_trigger_proven = false;
registry.generated_utc = utcNow();
registry.pass = true;
writeJson(fullfile(paths.results_dir, ...
    'ton_value_learning_model_registry.json'), registry);

report = struct();
report.schema_version = 'i6b2.value_training_summary.v1';
report.execution_status = 'PASS';
report.first_execution_failure = 'NONE';
report.first_scientific_failure = firstScientificFailure(metrics);
report.scientific_status = ternary(strcmp(report.first_scientific_failure, ...
    'NONE'), 'VALUE_MODEL_DOMINATES_RULE_BASELINE', ...
    'PARTIAL_HELDOUT_GAIN_NO_TRAIN_DOMINANCE');
report.window_count = numel(config.windows_ticks);
report.model_count_per_window = ...
    numel(unique(metrics.model(metrics.window_ticks == 0)));
report.prediction_pair_count = height(predictions);
report.metric_row_count = height(metrics);
report.false_safe_count = sum(metrics.false_safe_count);
report.test_used_for_training_or_tuning = false;
report.ood_used_for_training_or_tuning = false;
report.trigger_mode = config.trigger_mode;
report.deployable_trigger_proven = false;
report.window_comparison = table2struct(windowComparison);
report.generated_utc = utcNow();
report.pass = true;
writeJson(fullfile(paths.results_dir, ...
    'ton_value_learning_training_summary.json'), report);
fprintf('I6B2_VALUE_MODEL_WINDOWS=%d\n', numel(config.windows_ticks));
fprintf('I6B2_VALUE_METRIC_ROWS=%d\n', height(metrics));
fprintf('I6B2_VALUE_FALSE_SAFE=%d\n', report.false_safe_count);
fprintf('I6B2_VALUE_TRAINING=PASS\n');
end

function model = fitLinearValue(X, action, y, groups, config)
folds = groupFolds(groups, 5);
scores = zeros(numel(config.ridge_lambdas), 1);
for l = 1:numel(config.ridge_lambdas)
    errors = zeros(0, 1);
    for fold = unique(folds).'
        train = folds ~= fold; test = folds == fold;
        [mu, sigma] = standardizer(X(train, :));
        trainBasis = linearBasis(standardize(X(train,:),mu,sigma), ...
            actionScale(action(train), config));
        testBasis = linearBasis(standardize(X(test,:),mu,sigma), ...
            actionScale(action(test), config));
        beta = ridgeSolve(trainBasis, y(train), ...
            config.ridge_lambdas(l));
        errors = [errors; testBasis*beta-y(test)]; %#ok<AGROW>
    end
    scores(l) = sqrt(mean(errors.^2));
end
[model.cv_rmse, location] = min(scores);
model.lambda = config.ridge_lambdas(location);
[model.mu, model.sigma] = standardizer(X);
basis = linearBasis(standardize(X,model.mu,model.sigma), ...
    actionScale(action,config));
model.beta = ridgeSolve(basis,y,model.lambda);
model.parameter_count = numel(model.beta);
model.cv_scores = scores;
end

function prediction = predictLinear(model, X, action, config)
basis = linearBasis(standardize(X,model.mu,model.sigma), ...
    actionScale(action,config));
prediction = basis * model.beta;
end

function basis = linearBasis(Z, action)
basis = [ones(size(Z,1),1), Z, action, action.^2, ...
    Z.*action, Z.*(action.^2)];
end

function model = fitPhysicsResidualValue(X, action, y, groups, ...
        featureNames, config)
folds = groupFolds(groups, 5);
scores = Inf(numel(config.physics_lambdas), ...
    numel(config.residual_lambdas));
for p = 1:numel(config.physics_lambdas)
    for r = 1:numel(config.residual_lambdas)
        errors = zeros(0,1);
        for fold = unique(folds).'
            train = folds ~= fold; test = folds == fold;
            [muX,sigmaX] = standardizer(X(train,:));
            physicalTrainRaw = physicsRaw(X(train,:),action(train), ...
                featureNames,config);
            physicalTestRaw = physicsRaw(X(test,:),action(test), ...
                featureNames,config);
            [muP,sigmaP] = standardizer(physicalTrainRaw);
            Ptrain = [ones(nnz(train),1), ...
                standardize(physicalTrainRaw,muP,sigmaP)];
            Ptest = [ones(nnz(test),1), ...
                standardize(physicalTestRaw,muP,sigmaP)];
            betaP = ridgeSolve(Ptrain,y(train),config.physics_lambdas(p));
            residualTrain = y(train)-Ptrain*betaP;
            Rtrain = residualBasis(standardize(X(train,:),muX,sigmaX), ...
                actionScale(action(train),config));
            Rtest = residualBasis(standardize(X(test,:),muX,sigmaX), ...
                actionScale(action(test),config));
            betaR = ridgeSolve(Rtrain,residualTrain, ...
                config.residual_lambdas(r));
            errors = [errors; Ptest*betaP+Rtest*betaR-y(test)]; %#ok<AGROW>
        end
        scores(p,r)=sqrt(mean(errors.^2));
    end
end
[model.cv_rmse, linearLocation]=min(scores,[],'all','linear');
[pLocation,rLocation]=ind2sub(size(scores),linearLocation);
model.lambda_physics=config.physics_lambdas(pLocation);
model.lambda_residual=config.residual_lambdas(rLocation);
[model.muX,model.sigmaX]=standardizer(X);
physicalRaw=physicsRaw(X,action,featureNames,config);
[model.muP,model.sigmaP]=standardizer(physicalRaw);
P=[ones(size(X,1),1),standardize(physicalRaw,model.muP,model.sigmaP)];
model.beta_physics=ridgeSolve(P,y,model.lambda_physics);
residual=y-P*model.beta_physics;
R=residualBasis(standardize(X,model.muX,model.sigmaX), ...
    actionScale(action,config));
model.beta_residual=ridgeSolve(R,residual,model.lambda_residual);
model.parameter_count=numel(model.beta_physics)+numel(model.beta_residual);
model.cv_scores=scores;
model.physics_feature_names=["abs_vout_error";"signed_vout_error"; ...
    "load_estimate_A";"iave_A";"phase_current_max_A"; ...
    "current_imbalance_A";"ton_ns";"ideal_delta_il_A"; ...
    "signed_delta_il_A";"signed_delta_from_baseline_A"; ...
    "projected_peak_excess_sq";"action_effort_sq"; ...
    "action_distance";"load_current_mismatch_A"; ...
    "signed_action_load_mismatch"];
end

function prediction = predictPhysicsResidual(model,X,action,featureNames,config)
physicalRaw=physicsRaw(X,action,featureNames,config);
P=[ones(size(X,1),1),standardize(physicalRaw,model.muP,model.sigmaP)];
R=residualBasis(standardize(X,model.muX,model.sigmaX), ...
    actionScale(action,config));
prediction=P*model.beta_physics+R*model.beta_residual;
end

function raw = physicsRaw(X,action,featureNames,config)
get=@(name) X(:,find(featureNames==name,1));
direction=get("direction_code"); voutError=get("Vout_error_counts_at_decision");
loadA=get("causal_load_estimate_counts")/205;
iaveA=get("iave_counts_at_decision")/205;
phaseMaxA=get("phase_current_max_counts_at_decision")/205;
imbalanceA=get("current_imbalance_counts_at_decision")/205;
tonS=action/config.logic_clock_hz;
deltaI=(config.vin_V-config.vout_nominal_V).*tonS/config.inductance_H;
deltaBaseline=(config.vin_V-config.vout_nominal_V).* ...
    ((action-config.baseline_nq)/config.logic_clock_hz)/config.inductance_H;
mismatch=loadA-iaveA;
projected=max(phaseMaxA+max(direction,0).*deltaI- ...
    config.projected_peak_limit_A,0).^2;
a=actionScale(action,config);
raw=[abs(voutError),direction.*voutError,loadA,iaveA,phaseMaxA, ...
    imbalanceA,tonS*1e9,deltaI,direction.*deltaI, ...
    direction.*deltaBaseline,projected,a.^2,abs(a),mismatch, ...
    direction.*a.*mismatch];
end

function basis = residualBasis(Z,action)
basis=[ones(size(Z,1),1),Z,action,Z.*action];
end

function model = fitSmallMlpValue(X,action,y,groups,config,window)
folds=groupFolds(groups,5);
inputCount=size(X,2)+2;
rng(config.random_seed+window,'twister');
maxHidden=max(config.mlp_hidden_units);
W=randn(inputCount,maxHidden)/sqrt(inputCount);
bias=2*rand(1,maxHidden)-1;
scores=Inf(numel(config.mlp_hidden_units),numel(config.mlp_lambdas));
for h=1:numel(config.mlp_hidden_units)
    hidden=config.mlp_hidden_units(h);
    for l=1:numel(config.mlp_lambdas)
        errors=zeros(0,1);
        for fold=unique(folds).'
            train=folds~=fold; test=folds==fold;
            [mu,sigma]=standardizer(X(train,:));
            Ztrain=mlpInput(standardize(X(train,:),mu,sigma), ...
                actionScale(action(train),config));
            Ztest=mlpInput(standardize(X(test,:),mu,sigma), ...
                actionScale(action(test),config));
            Btrain=mlpBasis(Ztrain,W(:,1:hidden),bias(1:hidden));
            Btest=mlpBasis(Ztest,W(:,1:hidden),bias(1:hidden));
            beta=ridgeSolve(Btrain,y(train),config.mlp_lambdas(l));
            errors=[errors;Btest*beta-y(test)]; %#ok<AGROW>
        end
        scores(h,l)=sqrt(mean(errors.^2));
    end
end
[model.cv_rmse,linearLocation]=min(scores,[],'all','linear');
[hLocation,lLocation]=ind2sub(size(scores),linearLocation);
model.hidden_units=config.mlp_hidden_units(hLocation);
model.lambda=config.mlp_lambdas(lLocation);
model.W=W(:,1:model.hidden_units); model.bias=bias(1:model.hidden_units);
[model.mu,model.sigma]=standardizer(X);
Z=mlpInput(standardize(X,model.mu,model.sigma),actionScale(action,config));
B=mlpBasis(Z,model.W,model.bias);
model.beta=ridgeSolve(B,y,model.lambda);
model.parameter_count=numel(model.W)+numel(model.bias)+numel(model.beta);
model.cv_scores=scores;
end

function prediction=predictSmallMlp(model,X,action,config)
Z=mlpInput(standardize(X,model.mu,model.sigma),actionScale(action,config));
prediction=mlpBasis(Z,model.W,model.bias)*model.beta;
end
function Z=mlpInput(X,action), Z=[X,action,action.^2]; end
function B=mlpBasis(Z,W,bias)
hidden=tanh(Z*W+bias); B=[ones(size(Z,1),1),Z,hidden];
end

function policy=loadImportedPolicies(paths,window)
if window==0
    policy=readtable(fullfile(paths.i6a_results_dir, ...
        'ton_policy_baseline_results.csv'),TextType='string', ...
        VariableNamingRule='preserve');
    policy.window_ticks=zeros(height(policy),1);
else
    policy=readtable(fullfile(paths.i6b1_results_dir, ...
        'post_trigger_policy_results.csv'),TextType='string', ...
        VariableNamingRule='preserve');
end
policy.state_id=string(policy.state_id); policy.split=string(policy.split);
policy.policy=string(policy.policy); policy.fallback=logical(policy.fallback);
if ismember('abstain_required',policy.Properties.VariableNames)
    policy.abstain_required=logical(policy.abstain_required);
else
    policy.abstain_required=~isfinite(policy.selected_ton_nq);
end
end

function metrics=evaluateModels(rows,prediction,policy,config)
models=["M0_ORACLE","M1_FIXED46", ...
    "M2_B1_DIRECTION_FIXED_TON","M2_B2_DIRECTION_LOAD_LUT", ...
    "M2_B3_PHYSICS_TON_SELECTOR","M2_B4_ROBUST_MINMAX_TON", ...
    "M2_B5_NEAREST_NEIGHBOR_TON","M3_LINEAR_VALUE", ...
    "M4_PHYSICS_PLUS_RESIDUAL","M5_SMALL_MLP_VALUE"];
splits=["TRAIN","TEST_HELD_OUT","OOD"];
records=repmat(emptyMetric(),numel(models)*numel(splits),1); location=0;
for split=splits
    splitRows=rows(rows.split==split,:);
    splitPred=prediction(prediction.split==split,:);
    states=unique(splitRows.state_id);
    for model=models
        location=location+1;
        selectedObjective=NaN(numel(states),1); oracleObjective=NaN(numel(states),1);
        fixedObjective=NaN(numel(states),1); selectedCode=NaN(numel(states),1);
        oracleCode=NaN(numel(states),1); top2=false(numel(states),1);
        fallback=false(numel(states),1); abstain=false(numel(states),1);
        falseSafe=false(numel(states),1); safeCount=zeros(numel(states),1);
        for s=1:numel(states)
            stateRows=splitRows(splitRows.state_id==states(s),:);
            statePred=splitPred(splitPred.state_id==states(s),:);
            safe=logical(stateRows.safe_mask)&isfinite(stateRows.objective_score);
            safeRows=stateRows(safe,:); safePred=statePred(safe,:);
            safeCount(s)=height(safeRows);
            if isempty(safeRows), abstain(s)=true; continue; end
            [oracleObjective(s),best]=min(safeRows.objective_score);
            oracleCode(s)=safeRows.candidate_NQ(best);
            fixed=safeRows.candidate_NQ==config.baseline_nq;
            if any(fixed), fixedObjective(s)=safeRows.objective_score(find(fixed,1)); end
            [choice,scores,wasFallback,wasAbstain]=chooseAction( ...
                model,states(s),safeRows,safePred,policy,config);
            fallback(s)=wasFallback; abstain(s)=wasAbstain;
            if wasAbstain, continue; end
            match=safeRows.candidate_NQ==choice;
            assert(any(match),'i6b2:UnsafeSelection', ...
                'Model %s selected an action outside safe_mask.',model);
            selectedCode(s)=choice;
            selectedObjective(s)=safeRows.objective_score(find(match,1));
            falseSafe(s)=~logical(safeRows.actual_safe(find(match,1)));
            [~,order]=sort(scores,'ascend');
            topCodes=safeRows.candidate_NQ(order(1:min(2,numel(order))));
            top2(s)=any(topCodes==oracleCode(s));
        end
        valid=isfinite(selectedObjective);
        regret=selectedObjective-oracleObjective;
        retention=NaN(size(regret));
        denominator=fixedObjective-oracleObjective;
        retainMask=valid&isfinite(denominator)&denominator>1e-12;
        retention(retainMask)=(fixedObjective(retainMask)- ...
            selectedObjective(retainMask))./denominator(retainMask);
        fixedMean=mean(fixedObjective(isfinite(fixedObjective)),'omitnan');
        meanObjective=mean(selectedObjective(valid),'omitnan');
        record=emptyMetric(); record.window_ticks=rows.window_ticks(1);
        record.window_ns=rows.window_ns(1); record.split=split; record.model=model;
        record.sample_count=nnz(valid); record.state_count=numel(states);
        record.mean_objective=meanObjective;
        record.median_objective=median(selectedObjective(valid),'omitnan');
        record.mean_regret_vs_oracle=mean(regret(valid),'omitnan');
        record.median_regret_vs_oracle=median(regret(valid),'omitnan');
        record.p95_regret=percentile(regret(valid),95);
        record.worst_regret=max(regret(valid),[],'omitnan');
        record.gain_vs_fixed46=(fixedMean-meanObjective)/max(abs(fixedMean),eps);
        record.benefit_retention=mean(retention,'omitnan');
        record.oracle_agreement=mean(selectedCode(valid)==oracleCode(valid));
        record.top2_agreement=mean(top2(valid));
        record.fallback_count=nnz(fallback);
        record.abstain_count=nnz(abstain);
        record.safe_candidate_count_mean=mean(safeCount);
        record.false_safe_count=nnz(falseSafe);
        records(location)=record;
    end
end
metrics=struct2table(records,AsArray=true);
end

function [choice,scores,fallback,abstain]=chooseAction(model,state,safeRows,safePred,policy,config)
fallback=false; abstain=false; choice=NaN;
switch model
    case "M0_ORACLE"
        scores=safeRows.objective_score;
    case "M1_FIXED46"
        scores=abs(safeRows.candidate_NQ-config.baseline_nq);
        fallback=~any(safeRows.candidate_NQ==config.baseline_nq);
    case {"M2_B1_DIRECTION_FIXED_TON","M2_B2_DIRECTION_LOAD_LUT", ...
            "M2_B3_PHYSICS_TON_SELECTOR","M2_B4_ROBUST_MINMAX_TON", ...
            "M2_B5_NEAREST_NEIGHBOR_TON"}
        policyName=extractAfter(model,"M2_");
        match=policy.state_id==state & policy.policy==policyName;
        if ~any(match) || policy.abstain_required(find(match,1))
            scores=Inf(height(safeRows),1); abstain=true; return
        end
        desired=policy.selected_ton_nq(find(match,1));
        scores=abs(safeRows.candidate_NQ-desired);
        fallback=policy.fallback(find(match,1));
    case "M3_LINEAR_VALUE"
        scores=safePred.pred_M3_LINEAR_VALUE;
    case "M4_PHYSICS_PLUS_RESIDUAL"
        scores=safePred.pred_M4_PHYSICS_PLUS_RESIDUAL;
    case "M5_SMALL_MLP_VALUE"
        scores=safePred.pred_M5_SMALL_MLP_VALUE;
    otherwise
        error('i6b2:UnknownModel','Unknown model %s.',model);
end
[~,location]=min(scores); choice=safeRows.candidate_NQ(location);
end

function comparison=compareWindows(metrics,windows)
learned=["M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL", ...
    "M5_SMALL_MLP_VALUE"];
rules=["M2_B1_DIRECTION_FIXED_TON","M2_B2_DIRECTION_LOAD_LUT", ...
    "M2_B3_PHYSICS_TON_SELECTOR","M2_B4_ROBUST_MINMAX_TON", ...
    "M2_B5_NEAREST_NEIGHBOR_TON"];
records=repmat(struct('window_ticks',0,'selected_learned_model',"", ...
    'train_mean_regret',NaN,'test_mean_regret',NaN, ...
    'test_mean_objective',NaN,'test_gain_vs_fixed46',NaN, ...
    'test_oracle_agreement',NaN,'best_rule_model',"", ...
    'best_rule_test_mean_regret',NaN,'learned_minus_rule_test_regret',NaN, ...
    'selection_used_split',"TRAIN",'test_used_for_selection',false, ...
    'ood_used_for_selection',false),numel(windows),1);
for k=1:numel(windows)
    w=windows(k); train=metrics(metrics.window_ticks==w & ...
        metrics.split=="TRAIN",:);
    learnedTrain=train(ismember(train.model,learned),:);
    [~,best]=min(learnedTrain.mean_regret_vs_oracle);
    selected=learnedTrain.model(best);
    ruleTrain=train(ismember(train.model,rules),:);
    [~,bestRule]=min(ruleTrain.mean_regret_vs_oracle); rule=ruleTrain.model(bestRule);
    test=metrics(metrics.window_ticks==w & metrics.split=="TEST_HELD_OUT",:);
    selectedTest=test(test.model==selected,:); ruleTest=test(test.model==rule,:);
    records(k).window_ticks=w; records(k).selected_learned_model=selected;
    records(k).train_mean_regret=learnedTrain.mean_regret_vs_oracle(best);
    records(k).test_mean_regret=selectedTest.mean_regret_vs_oracle;
    records(k).test_mean_objective=selectedTest.mean_objective;
    records(k).test_gain_vs_fixed46=selectedTest.gain_vs_fixed46;
    records(k).test_oracle_agreement=selectedTest.oracle_agreement;
    records(k).best_rule_model=rule;
    records(k).best_rule_test_mean_regret=ruleTest.mean_regret_vs_oracle;
    records(k).learned_minus_rule_test_regret= ...
        selectedTest.mean_regret_vs_oracle-ruleTest.mean_regret_vs_oracle;
end
comparison=struct2table(records,AsArray=true);
end

function tableOut=coefficientImportance(window,linear,physics,featureNames)
count=numel(featureNames); linearImportance=zeros(count,1);
% beta: intercept, Z, a, a2, Z*a, Z*a2
for k=1:count
    indices=[1+k,1+count+2+k,1+count+2+count+k];
    linearImportance(k)=sum(abs(linear.beta(indices)));
end
physicsNames=physics.physics_feature_names;
physicsImportance=abs(physics.beta_physics(2:end));
tableOut=[table(repmat(window,count,1),repmat("M3_LINEAR_VALUE",count,1), ...
    featureNames,linearImportance,VariableNames={'window_ticks','model', ...
    'feature','importance'}); ...
    table(repmat(window,numel(physicsNames),1), ...
    repmat("M4_PHYSICS_PLUS_RESIDUAL",numel(physicsNames),1), ...
    physicsNames,physicsImportance,VariableNames={'window_ticks','model', ...
    'feature','importance'})];
end

function entry=registryEntry(window,name,algorithm,hyperparameters,cvRmse,count)
entry=struct('window_ticks',window,'model',name,'algorithm',algorithm, ...
    'hyperparameters',hyperparameters,'train_group_cv_rmse',cvRmse, ...
    'parameter_count',count,'training_split','TRAIN', ...
    'safe_mask_enforced_at_inference',true);
end

function folds=groupFolds(groups,k)
groups=string(groups); uniqueGroups=sort(unique(groups));
k=min(k,numel(uniqueGroups)); folds=zeros(numel(groups),1);
for index=1:numel(uniqueGroups)
    folds(groups==uniqueGroups(index))=mod(index-1,k)+1;
end
end
function [mu,sigma]=standardizer(X)
mu=mean(X,1); sigma=std(X,0,1); sigma(~isfinite(sigma)|sigma<1e-12)=1;
end
function Z=standardize(X,mu,sigma), Z=(X-mu)./sigma; end
function a=actionScale(action,config)
a=(double(action)-config.baseline_nq)/(max(config.ton_codebook)-min(config.ton_codebook));
end
function beta=ridgeSolve(X,y,lambda)
penalty=eye(size(X,2)); penalty(1,1)=0;
beta=(X.'*X+lambda*penalty)\(X.'*y);
end
function value=percentile(x,p)
x=sort(x(isfinite(x))); if isempty(x),value=NaN;return,end
position=1+(numel(x)-1)*p/100; lo=floor(position); hi=ceil(position);
if lo==hi,value=x(lo);else,value=x(lo)+(position-lo)*(x(hi)-x(lo));end
end
function token=firstScientificFailure(metrics)
if any(metrics.false_safe_count>0)
    token='SCIENTIFIC_MODEL_FAIL_FALSE_SAFE'; return
end
learned=["M3_LINEAR_VALUE","M4_PHYSICS_PLUS_RESIDUAL", ...
    "M5_SMALL_MLP_VALUE"];
rules=["M2_B1_DIRECTION_FIXED_TON","M2_B2_DIRECTION_LOAD_LUT", ...
    "M2_B3_PHYSICS_TON_SELECTOR","M2_B4_ROBUST_MINMAX_TON", ...
    "M2_B5_NEAREST_NEIGHBOR_TON"];
for window=unique(metrics.window_ticks).'
    train=metrics(metrics.window_ticks==window & metrics.split=="TRAIN",:);
    bestLearned=min(train.mean_regret_vs_oracle(ismember(train.model,learned)));
    bestRule=min(train.mean_regret_vs_oracle(ismember(train.model,rules)));
    if ~(bestLearned < bestRule)
        token='LEARNED_VALUE_MODEL_NOT_TRAIN_DOMINANT_OVER_BEST_RULE';
        return
    end
end
token='NONE';
end
function record=emptyMetric()
record=struct('window_ticks',0,'window_ns',0,'split',"",'model',"", ...
    'sample_count',0,'state_count',0,'mean_objective',NaN, ...
    'median_objective',NaN,'mean_regret_vs_oracle',NaN, ...
    'median_regret_vs_oracle',NaN,'p95_regret',NaN,'worst_regret',NaN, ...
    'gain_vs_fixed46',NaN,'benefit_retention',NaN,'oracle_agreement',NaN, ...
    'top2_agreement',NaN,'fallback_count',0,'abstain_count',0, ...
    'safe_candidate_count_mean',NaN,'false_safe_count',0);
end
function writeJson(path,value)
fid=fopen(path,'w','n','UTF-8'); assert(fid>=0,'i6b2:JsonOpen','Cannot open %s',path);
cleanup=onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));
end
function value=utcNow()
value=char(datetime('now',TimeZone='UTC',Format='yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
end
function out=ternary(condition,a,b), if condition,out=a;else,out=b;end,end
