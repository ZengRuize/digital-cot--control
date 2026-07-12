`timescale 1ns / 1ps

module dcot_4phase_top #(
    parameter signed [13:0] V_REF          = 14'sd3932,
    parameter        [22:0] VTH1           = 23'd2000000,
    parameter        [22:0] VTH2           = 23'd1500000,
    parameter        [22:0] VTH3           = 23'd1000000,
    parameter        [22:0] VTH4           = 23'd500000,
    parameter integer        IAVE_SHIFT      = 1,
    parameter integer        IAVE_DIV_SHIFT  = 0,
    parameter integer        PULSE_TICKS    = 2,
    parameter integer        TON_COUNT_MAX  = 25,
    parameter integer        MIN_OFF_TICKS  = 10,
    parameter signed [13:0] IL_PK_LIMIT     = 14'sd7175
) (
    input  wire                   clk,
    input  wire                   rst,
    input  wire signed [13:0]     V_FB,
    input  wire signed [13:0]     iL1,
    input  wire signed [13:0]     iL2,
    input  wire signed [13:0]     iL3,
    input  wire signed [13:0]     iL4,
    output wire                   Q1,
    output wire                   Q2,
    output wire                   Q3,
    output wire                   Q4,
    output wire signed [13:0]     iave_mon,
    output wire        [2:0]      state_mon,
    output wire signed [22:0]     accumulator_mon
);
    wire [2:0] next_state;
    wire Vtr1, Vtr2, Vtr3, Vtr4;
    wire set1, set2, set3, set4;
    wire reset1, reset2, reset3, reset4;
    wire ocp1, ocp2, ocp3, ocp4;
    wire pwm_reset1, pwm_reset2, pwm_reset3, pwm_reset4;
    wire signed [13:0] Ve_mon;
    wire signed [10:0] Verr_mon;
    wire signed [16:0] iramp_mon;
    wire signed [16:0] k_iramp_mon;

    dcot_state_5cycle u_state (
        .clk(clk), .rst(rst), .state(state_mon), .next_state(next_state)
    );

    dcot_average_current_4phase u_average_current (
        .clk(clk), .rst(rst), .iL1(iL1), .iL2(iL2), .iL3(iL3), .iL4(iL4),
        .ilave(iave_mon)
    );

    dcot_control_4phase #(
        .V_REF(V_REF), .IAVE_SHIFT(IAVE_SHIFT),
        .IAVE_DIV_SHIFT(IAVE_DIV_SHIFT),
        .VTH1(VTH1), .VTH2(VTH2), .VTH3(VTH3), .VTH4(VTH4)
    ) u_control (
        .clk(clk), .rst(rst), .V_FB(V_FB), .iave(iave_mon), .state(state_mon),
        .Vtr1(Vtr1), .Vtr2(Vtr2), .Vtr3(Vtr3), .Vtr4(Vtr4),
        .Ve_r(Ve_mon), .Verr_r(Verr_mon), .Ving_r(accumulator_mon),
        .iramp_r(iramp_mon), .k_iramp_r(k_iramp_mon)
    );

    dcot_pulse_gen #(.PULSE_TICKS(PULSE_TICKS)) u_pulse1
        (.clk(clk), .rst(rst), .in_level(Vtr1), .out_pulse(set1));
    dcot_pulse_gen #(.PULSE_TICKS(PULSE_TICKS)) u_pulse2
        (.clk(clk), .rst(rst), .in_level(Vtr2), .out_pulse(set2));
    dcot_pulse_gen #(.PULSE_TICKS(PULSE_TICKS)) u_pulse3
        (.clk(clk), .rst(rst), .in_level(Vtr3), .out_pulse(set3));
    dcot_pulse_gen #(.PULSE_TICKS(PULSE_TICKS)) u_pulse4
        (.clk(clk), .rst(rst), .in_level(Vtr4), .out_pulse(set4));

    dcot_ton_gen #(.TON_COUNT_MAX(TON_COUNT_MAX)) u_ton1
        (.clk(clk), .rst(rst), .Q(Q1), .reset_pulse(reset1));
    dcot_ton_gen #(.TON_COUNT_MAX(TON_COUNT_MAX)) u_ton2
        (.clk(clk), .rst(rst), .Q(Q2), .reset_pulse(reset2));
    dcot_ton_gen #(.TON_COUNT_MAX(TON_COUNT_MAX)) u_ton3
        (.clk(clk), .rst(rst), .Q(Q3), .reset_pulse(reset3));
    dcot_ton_gen #(.TON_COUNT_MAX(TON_COUNT_MAX)) u_ton4
        (.clk(clk), .rst(rst), .Q(Q4), .reset_pulse(reset4));

    // Per-phase sampled over-current protection.  The comparison uses the
    // same normalized signed ADC codes as the control core.  Reset priority
    // is implemented in dcot_pwm_latch, so OCP wins over a simultaneous set.
    assign ocp1 = ($signed(iL1) >= $signed(IL_PK_LIMIT));
    assign ocp2 = ($signed(iL2) >= $signed(IL_PK_LIMIT));
    assign ocp3 = ($signed(iL3) >= $signed(IL_PK_LIMIT));
    assign ocp4 = ($signed(iL4) >= $signed(IL_PK_LIMIT));

    assign pwm_reset1 = reset1 | ocp1;
    assign pwm_reset2 = reset2 | ocp2;
    assign pwm_reset3 = reset3 | ocp3;
    assign pwm_reset4 = reset4 | ocp4;

    dcot_pwm_latch #(.MIN_OFF_TICKS(MIN_OFF_TICKS)) u_pwm1
        (.clk(clk), .rst(rst), .set_pulse(set1), .reset_pulse(pwm_reset1), .Q(Q1));
    dcot_pwm_latch #(.MIN_OFF_TICKS(MIN_OFF_TICKS)) u_pwm2
        (.clk(clk), .rst(rst), .set_pulse(set2), .reset_pulse(pwm_reset2), .Q(Q2));
    dcot_pwm_latch #(.MIN_OFF_TICKS(MIN_OFF_TICKS)) u_pwm3
        (.clk(clk), .rst(rst), .set_pulse(set3), .reset_pulse(pwm_reset3), .Q(Q3));
    dcot_pwm_latch #(.MIN_OFF_TICKS(MIN_OFF_TICKS)) u_pwm4
        (.clk(clk), .rst(rst), .set_pulse(set4), .reset_pulse(pwm_reset4), .Q(Q4));
endmodule
