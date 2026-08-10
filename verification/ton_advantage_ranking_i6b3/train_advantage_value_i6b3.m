function model = train_advantage_value_i6b3(windowTicks)
%TRAIN_ADVANTAGE_VALUE_I6B3 Train/retrieve M3B fixed46 advantage model.
if nargin<1,windowTicks=16;end, model=registryModel(windowTicks,"M3B_FIXED46_ADVANTAGE");
end
function m=registryModel(w,n),i6b3_run_python_stage('compute');v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));j=jsondecode(fileread(fullfile(r,'results','ton_advantage_ranking_i6b3','model_registry_i6b3.json')));x=j.models([j.models.window_ticks]==w & string({j.models.model})==n);m=x(1);end
