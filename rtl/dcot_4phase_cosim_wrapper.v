`timescale 1ns / 1ps

// HDL Verifier wrapper for the tuned four-phase DCOT controller.
//
// The wrapper keeps the synthesizable design unchanged while freezing the
// parameter set used by the four_phase_dcot Simulink power-stage model.  The
// extra debug ports are simulation-only hierarchical probes; they make a
// first-divergence report substantially more useful without changing the DUT
// interface or state evolution.
module dcot_4phase_cosim_wrapper (
    input  wire                    clk,
    input  wire                    rst,
    input  wire signed [13:0]      V_FB,
    input  wire signed [13:0]      iL1,
    input  wire signed [13:0]      iL2,
    input  wire signed [13:0]      iL3,
    input  wire signed [13:0]      iL4,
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
    output wire        [3:0]       pwm_reset_bus_mon
);
    dcot_4phase_top #(
        .V_REF(14'sd4081),
        .VTH1(23'd2000000),
        .VTH2(23'd1500000),
        .VTH3(23'd1000000),
        .VTH4(23'd500000),
        .IAVE_SHIFT(0),
        .IAVE_DIV_SHIFT(2),
        .PULSE_TICKS(2),
        .TON_COUNT_MAX(44),
        .MIN_OFF_TICKS(20),
        .IL_PK_LIMIT(14'sd7175)
    ) u_dut (
        .clk(clk),
        .rst(rst),
        .V_FB(V_FB),
        .iL1(iL1),
        .iL2(iL2),
        .iL3(iL3),
        .iL4(iL4),
        .Q1(Q1),
        .Q2(Q2),
        .Q3(Q3),
        .Q4(Q4),
        .iave_mon(iave_mon),
        .state_mon(state_mon),
        .accumulator_mon(accumulator_mon)
    );

    assign vtr_bus_mon      = {u_dut.Vtr4, u_dut.Vtr3,
                               u_dut.Vtr2, u_dut.Vtr1};
    assign set_bus_mon      = {u_dut.set4, u_dut.set3,
                               u_dut.set2, u_dut.set1};
    assign ton_reset_bus_mon = {u_dut.reset4, u_dut.reset3,
                                u_dut.reset2, u_dut.reset1};
    assign ocp_bus_mon       = {u_dut.ocp4, u_dut.ocp3,
                                u_dut.ocp2, u_dut.ocp1};
    assign pwm_reset_bus_mon = {u_dut.pwm_reset4, u_dut.pwm_reset3,
                                u_dut.pwm_reset2, u_dut.pwm_reset1};
endmodule
