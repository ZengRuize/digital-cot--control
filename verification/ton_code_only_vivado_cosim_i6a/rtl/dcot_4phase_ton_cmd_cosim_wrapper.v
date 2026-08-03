`timescale 1ns / 1ps

// HDL Verifier interface for the research-only dynamic-NQ controller.
// Monitor outputs are observational only and never feed the control path.
module dcot_4phase_ton_cmd_cosim_wrapper (
    input  wire                    clk,
    input  wire                    rst,
    input  wire signed [13:0]      V_FB,
    input  wire signed [13:0]      iL1,
    input  wire signed [13:0]      iL2,
    input  wire signed [13:0]      iL3,
    input  wire signed [13:0]      iL4,
    input  wire                    ton_override_enable,
    input  wire        [7:0]       ton_nq_cmd,
    output wire                    Q1,
    output wire                    Q2,
    output wire                    Q3,
    output wire                    Q4,
    output wire signed [13:0]      iave_mon,
    output wire        [2:0]       state_mon,
    output wire signed [22:0]      accumulator_mon,
    output wire        [3:0]       vtr_bus_mon,
    output wire        [3:0]       set_bus_mon,
    output wire        [3:0]       ton_reset_bus_mon,
    output wire        [3:0]       ocp_bus_mon,
    output wire        [3:0]       pwm_reset_bus_mon,
    output wire        [7:0]       ton_cmd_clipped_mon,
    output wire        [7:0]       ton_latched1_mon,
    output wire        [7:0]       ton_latched2_mon,
    output wire        [7:0]       ton_latched3_mon,
    output wire        [7:0]       ton_latched4_mon,
    output wire        [15:0]      ton_counter1_mon,
    output wire        [15:0]      ton_counter2_mon,
    output wire        [15:0]      ton_counter3_mon,
    output wire        [15:0]      ton_counter4_mon,
    output wire        [15:0]      off_counter1_mon,
    output wire        [15:0]      off_counter2_mon,
    output wire        [15:0]      off_counter3_mon,
    output wire        [15:0]      off_counter4_mon,
    output wire signed [23:0]      pi_integral_mon,
    output wire signed [10:0]      pi_error_mon,
    output wire signed [16:0]      pi_iramp_mon
);
    dcot_4phase_ton_cmd_top #(
        .V_REF(14'sd3932),
        .VTH1(23'd2000000), .VTH2(23'd1500000),
        .VTH3(23'd1000000), .VTH4(23'd500000),
        .IAVE_SHIFT(0), .IAVE_DIV_SHIFT(2),
        .KP_SHIFT(7), .KI_NUM(20), .PI_FRAC_BITS(8),
        .PI_BIAS(24'sd21000), .PULSE_TICKS(2),
        .TON_NQ_DEFAULT(8'd46), .TON_NQ_MIN(8'd28),
        .TON_NQ_MAX(8'd54), .MIN_OFF_TICKS(20),
        .IL_PK_LIMIT(14'sd7175)
    ) u_dut (
        .clk(clk), .rst(rst), .V_FB(V_FB),
        .iL1(iL1), .iL2(iL2), .iL3(iL3), .iL4(iL4),
        .ton_override_enable(ton_override_enable),
        .ton_nq_cmd(ton_nq_cmd),
        .Q1(Q1), .Q2(Q2), .Q3(Q3), .Q4(Q4),
        .iave_mon(iave_mon), .state_mon(state_mon),
        .accumulator_mon(accumulator_mon),
        .pi_integral_mon(pi_integral_mon),
        .pi_error_mon(pi_error_mon), .pi_iramp_mon(pi_iramp_mon),
        .ton_cmd_clipped_mon(ton_cmd_clipped_mon),
        .ton_latched1_mon(ton_latched1_mon),
        .ton_latched2_mon(ton_latched2_mon),
        .ton_latched3_mon(ton_latched3_mon),
        .ton_latched4_mon(ton_latched4_mon),
        .ton_counter1_mon(ton_counter1_mon),
        .ton_counter2_mon(ton_counter2_mon),
        .ton_counter3_mon(ton_counter3_mon),
        .ton_counter4_mon(ton_counter4_mon)
    );

    assign vtr_bus_mon = {u_dut.Vtr4, u_dut.Vtr3,
                          u_dut.Vtr2, u_dut.Vtr1};
    assign set_bus_mon = {u_dut.set4, u_dut.set3,
                          u_dut.set2, u_dut.set1};
    assign ton_reset_bus_mon = {u_dut.reset4, u_dut.reset3,
                                u_dut.reset2, u_dut.reset1};
    assign ocp_bus_mon = {u_dut.ocp4, u_dut.ocp3,
                          u_dut.ocp2, u_dut.ocp1};
    assign pwm_reset_bus_mon = {u_dut.pwm_reset4, u_dut.pwm_reset3,
                                u_dut.pwm_reset2, u_dut.pwm_reset1};
    assign off_counter1_mon = u_dut.u_pwm1.off_counter;
    assign off_counter2_mon = u_dut.u_pwm2.off_counter;
    assign off_counter3_mon = u_dut.u_pwm3.off_counter;
    assign off_counter4_mon = u_dut.u_pwm4.off_counter;
endmodule
