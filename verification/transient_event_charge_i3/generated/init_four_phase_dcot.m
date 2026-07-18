%% Topology and electrical specification
N = 4;
Vin = 12;
Vo_ref = 1.0;
Iout_nominal = 40;
Iph_nominal = Iout_nominal / N;

%% v0033 switching target and loss-aware on-time
fsw_ph = 500e3;
Tsw = 1 / fsw_ph;
Tslot = Tsw / N;
D = Vo_ref / Vin;
Ton_gain = 1.060;
Ton = Ton_gain * D * Tsw;
Tdead = 10e-9;
Ton_cmd = Ton + Tdead;
Toff_min = 80e-9;

%% Power stage: preserved from v0033
L = 200e-9;
DCR_L1 = 10e-3;
DCR_L2 = 10e-3;
DCR_L3 = 10e-3;
DCR_L4 = 10e-3;
DCR_L = mean([DCR_L1, DCR_L2, DCR_L3, DCR_L4]);

Cout = 7.26e-3;
ESR_C = 90e-6;
Cin = 100e-6;
ESR_in = 2e-3;

Ron_HS = 1e-3;
Ron_LS = 1e-3;
Rd_body = 0.1;
Vfd_body = 0;
Rs_snubber = 1e5;
Cs_snubber = inf;

%% Preserved v0033 sampling and solver boundaries
Ts_ctrl = 40e-9;          % ADC/ZOH sample time retained from v0033
Ts_logic = 1 / 240e6;     % HDL clock from the 8-phase digital reference
RESET_TICKS = 8;          % common startup reset for native and RTL controllers
powergui_Ts = 2e-9;
max_step_cont = 2e-9;

%% Four-phase conversion of the 8-phase digital demand accumulator
DCOT_VTH1 = 2.00e6;
DCOT_VTH2 = 1.50e6;
DCOT_VTH3 = 1.00e6;
DCOT_VTH4 = 0.50e6;
DCOT_ERR_LIMIT = 500;
DCOT_ERROR_GAIN = 128;
% The RTL keeps 2 as the architecture-faithful starting point.  The plant
% model uses a lower tunable gain to reduce static load-line droop across
% 10 A..100 A while retaining current feed-forward.
DCOT_IAVE_GAIN = 0.25;
DCOT_AVG_GAIN = 1 / N;

% The 8-phase ADC reference uses 3932 counts at 1 V.  A modest reference
% offset compensates the intentional current-feedforward load line so the
% 10 A..100 A operating range remains centered on 1 V.
DCOT_VFB_COUNTS_PER_V = 3932 / Vo_ref;
DCOT_VREF_V = 1.038;
DCOT_VREF_COUNTS = round(DCOT_VREF_V * DCOT_VFB_COUNTS_PER_V);

DCOT_TON_TICKS = max(1, round(Ton_cmd / Ts_logic));
DCOT_TON_COUNT_MAX = DCOT_TON_TICKS - 1;
DCOT_MIN_OFF_TICKS = max(0, ceil(Toff_min / Ts_logic));
DCOT_PULSE_TICKS = 2;
DCOT_Q_HIGH_TICKS = DCOT_TON_COUNT_MAX + 2;
DCOT_EFFECTIVE_MIN_OFF_TICKS = DCOT_MIN_OFF_TICKS + 1;

%% Current ADC scaling retained from v0033
IL_adc_counts_per_A = 205;
IL_pk_limit = 35;
IL_pk_limit_adc_pos = IL_pk_limit * IL_adc_counts_per_A;
IL_pk_limit_adc_neg = -IL_pk_limit * IL_adc_counts_per_A;

%% Function-free transient load profile
load_I1 = 10;
load_I2 = 60;
load_I3 = 100;
load_I4 = 50;
load_I5 = 20;
load_slope = 10 / 1e-6;
load_t1 = 1.200e-3;
load_t2 = 1.405e-3;
load_t3 = 1.609e-3;
load_t4 = 1.814e-3;
load_stop_time = 2.05e-3;

fprintf(['DCOT: Ts_logic=%.6f ns, ADC Ts=%.3f ns, ', ...
    'TON_COUNT_MAX=%d, registered Q-high=%d ticks (%.3f ns), ', ...
    'effective min-off=%d ticks\n'], ...
    Ts_logic*1e9, Ts_ctrl*1e9, DCOT_TON_COUNT_MAX, ...
    DCOT_Q_HIGH_TICKS, DCOT_Q_HIGH_TICKS*Ts_logic*1e9, ...
    DCOT_EFFECTIVE_MIN_OFF_TICKS);
