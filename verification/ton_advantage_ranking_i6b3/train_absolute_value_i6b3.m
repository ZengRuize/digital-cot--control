function model = train_absolute_value_i6b3(windowTicks)
%TRAIN_ABSOLUTE_VALUE_I6B3 Train/retrieve M3A using frozen i6B-2 definition.
if nargin<1,windowTicks=16;end, model=registryModel(windowTicks,"M3A_ABSOLUTE_VALUE");
end
function m=registryModel(w,n),i6b3_run_python_stage('compute');v=fileparts(mfilename('fullpath'));r=fileparts(fileparts(v));j=jsondecode(fileread(fullfile(r,'results','ton_advantage_ranking_i6b3','model_registry_i6b3.json')));x=j.models([j.models.window_ticks]==w & string({j.models.model})==n);m=x(1);end
