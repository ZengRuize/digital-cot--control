%% Shared initialization for the Vivado three-ADC and PI variants
% The generated models execute this file inside their model workspace.
model_dir = fileparts(mfilename('fullpath'));
addpath(model_dir);
run(fullfile(model_dir, 'init_four_phase_dcot.m'));

%% True 1.000 V reference
DCOT_VREF_V = 1.0;
DCOT_VREF_COUNTS = round(DCOT_VREF_V * DCOT_VFB_COUNTS_PER_V);

%% LTC2299 timing
ADC_CLK_HZ = 100e6;
Ts_adc_clk = 1 / ADC_CLK_HZ;
ADC_SAMPLE_DIV = 4;
ADC_SAMPLE_TIME = ADC_SAMPLE_DIV * Ts_adc_clk;

%% Fixed-point PI outer-loop parameters
PI_KP_SHIFT = 7;
PI_FRAC_BITS = 8;
% Conservatively tuned against buck34.slx on the common
% 10->60->100->50->20 A profile. Ki/update = 20/256 = 0.078125;
% Kp remains 128 to avoid a 2x gain jump.
PI_KI_NUM = 20;
PI_BIAS = 21000;
PI_INT_MIN = 0;
PI_INT_MAX = 65535;
PI_IRAMP_MIN = 0;
PI_IRAMP_MAX = 65535;

fprintf(['Vivado ADC variants: VREF=%d counts, ADC clk=%.1f MHz, ', ...
    'sample=%.1f ns, PI Kp=%d, Ki/update=%.5f, bias=%d\n'], ...
    DCOT_VREF_COUNTS, ADC_CLK_HZ/1e6, ADC_SAMPLE_TIME*1e9, ...
    2^PI_KP_SHIFT, PI_KI_NUM/2^PI_FRAC_BITS, PI_BIAS);
