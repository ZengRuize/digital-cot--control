`timescale 1ns / 1ps

// Frozen three-LTC2299 capture and 84-bit bundled-data CDC.
module dcot_3adc_cosim_wrapper (
    input  wire                    ctrl_clk,
    input  wire                    adc_clk_p,
    input  wire                    rst,
    input  wire signed [13:0]      V_FB_raw,
    input  wire signed [13:0]      iL1_raw,
    input  wire signed [13:0]      iL2_raw,
    input  wire signed [13:0]      iL3_raw,
    input  wire signed [13:0]      iL4_raw,
    output wire        [2:0]       adc_clk2299_bus_mon,
    output wire        [2:0]       adc_sample_valid_bus_mon,
    output wire                    adc_update_mon,
    output wire                    adc_ready_mon,
    output wire signed [13:0]      adc_vfb_mon,
    output wire signed [13:0]      adc_il1_mon,
    output wire signed [13:0]      adc_il2_mon,
    output wire signed [13:0]      adc_il3_mon,
    output wire signed [13:0]      adc_il4_mon,
    output wire signed [13:0]      adc_aux_mon
);
    wire [13:0] adc0_a;
    wire [13:0] adc0_b;
    wire [13:0] adc1_a;
    wire [13:0] adc1_b;
    wire [13:0] adc2_a;
    wire [13:0] adc2_b;
    wire [2:0]  adc_sample_valid;
    wire [83:0] adc_data_ctrl;
    wire        adc_update_ctrl;
    reg         adc_ready_ctrl;

    LTC2299_read u_adc0_vfb (
        .clk_p(adc_clk_p), .rst_n(~rst),
        .DataA(V_FB_raw), .OFA(1'b0),
        .DataB(14'd0), .OFB(1'b0),
        .CLK2299(adc_clk2299_bus_mon[0]),
        .DataA_buff(adc0_a), .DataB_buff(adc0_b),
        .sample_valid(adc_sample_valid[0])
    );

    LTC2299_read u_adc1_il12 (
        .clk_p(adc_clk_p), .rst_n(~rst),
        .DataA(iL1_raw), .OFA(1'b0),
        .DataB(iL2_raw), .OFB(1'b0),
        .CLK2299(adc_clk2299_bus_mon[1]),
        .DataA_buff(adc1_a), .DataB_buff(adc1_b),
        .sample_valid(adc_sample_valid[1])
    );

    LTC2299_read u_adc2_il34 (
        .clk_p(adc_clk_p), .rst_n(~rst),
        .DataA(iL3_raw), .OFA(1'b0),
        .DataB(iL4_raw), .OFB(1'b0),
        .CLK2299(adc_clk2299_bus_mon[2]),
        .DataA_buff(adc2_a), .DataB_buff(adc2_b),
        .sample_valid(adc_sample_valid[2])
    );

    dcot_adc_cdc_bridge #(.BUS_WIDTH(84)) u_adc_cdc (
        .ctrl_clk(ctrl_clk), .ctrl_rst(rst),
        .adc_sample_valid(adc_sample_valid[0]),
        .adc_data({adc2_b, adc2_a, adc1_b, adc1_a, adc0_b, adc0_a}),
        .ctrl_sample_valid(adc_update_ctrl),
        .ctrl_data(adc_data_ctrl)
    );

    always @(posedge ctrl_clk or posedge rst) begin
        if (rst)
            adc_ready_ctrl <= 1'b0;
        else if (adc_update_ctrl)
            adc_ready_ctrl <= 1'b1;
    end

    assign adc_sample_valid_bus_mon = adc_sample_valid;
    assign adc_update_mon = adc_update_ctrl;
    assign adc_ready_mon = adc_ready_ctrl;
    assign adc_vfb_mon = adc_data_ctrl[13:0];
    assign adc_aux_mon = adc_data_ctrl[27:14];
    assign adc_il1_mon = adc_data_ctrl[41:28];
    assign adc_il2_mon = adc_data_ctrl[55:42];
    assign adc_il3_mon = adc_data_ctrl[69:56];
    assign adc_il4_mon = adc_data_ctrl[83:70];
endmodule
