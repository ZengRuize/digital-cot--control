function paths = theory_logic_paths()
%THEORY_LOGIC_PATHS Canonical paths for the constant-u theory suite.

% Keep every generated artifact below results/theory_validation.  The
% published RTL and SLX files are read-only evidence sources.

paths.project = fileparts(fileparts(fileparts(mfilename('fullpath'))));
paths.theory = fullfile(paths.project, 'verification', 'theory');
paths.results = fullfile(paths.project, 'results', 'theory_validation');
paths.model = fullfile(paths.project, 'model', ...
    'four_phase_dcot_logic_equiv.slx');
paths.native_model = fullfile(paths.project, 'model', ...
    'four_phase_dcot_logic_native.slx');
paths.wrapper = fullfile(paths.project, 'rtl', ...
    'dcot_4phase_cosim_wrapper.v');
paths.version = fullfile(paths.project, 'VERSION');
paths.cache = fullfile(paths.results, 'constant_u_harness.mat');

paths.event_csv = fullfile(paths.results, 'event_frequency.csv');
paths.event_json = fullfile(paths.results, ...
    'event_frequency_summary.json');
paths.event_mat = fullfile(paths.results, 'event_frequency.mat');
paths.event_png = fullfile(paths.results, 'event_frequency.png');

paths.phase_csv = fullfile(paths.results, 'phase_slots.csv');
paths.phase_json = fullfile(paths.results, 'phase_slots_summary.json');
paths.phase_mat = fullfile(paths.results, 'phase_slots.mat');
paths.phase_png = fullfile(paths.results, 'phase_slots.png');

paths.area_csv = fullfile(paths.results, 'accumulated_area.csv');
paths.area_json = fullfile(paths.results, ...
    'accumulated_area_summary.json');
paths.area_mat = fullfile(paths.results, 'accumulated_area.mat');
paths.area_png = fullfile(paths.results, 'accumulated_area.png');

if ~isfolder(paths.results)
    mkdir(paths.results);
end
end
