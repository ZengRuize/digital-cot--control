`timescale 1ns / 1ps

// Four-phase conversion of the reference control.v accumulator scheduler.
// Eight thresholds spaced by 250000 counts become four thresholds spaced by
// 500000 counts over the same 0..2000000 accumulator range.
module dcot_control_4phase #(
    parameter signed [13:0] V_REF      = 14'sd3932,
    parameter signed [13:0] ERR_HIGH   = 14'sd500,
    parameter signed [13:0] ERR_LOW    = -14'sd500,
    parameter integer       IAVE_SHIFT = 1,
    parameter integer       IAVE_DIV_SHIFT = 0,
    parameter        [22:0] VTH1       = 23'd2000000,
    parameter        [22:0] VTH2       = 23'd1500000,
    parameter        [22:0] VTH3       = 23'd1000000,
    parameter        [22:0] VTH4       = 23'd500000
) (
    input  wire                    clk,
    input  wire                    rst,
    input  wire signed [13:0]      V_FB,
    input  wire signed [13:0]      iave,
    input  wire        [2:0]       state,
    output reg                     Vtr1,
    output reg                     Vtr2,
    output reg                     Vtr3,
    output reg                     Vtr4,
    output reg  signed [13:0]      Ve_r,
    output reg  signed [10:0]      Verr_r,
    output reg  signed [22:0]      Ving_r,
    output reg  signed [16:0]      iramp_r,
    output reg  signed [16:0]      k_iramp_r
);
    localparam [2:0] S0 = 3'd0;
    localparam [2:0] S1 = 3'd1;
    localparam [2:0] S2 = 3'd2;
    localparam [2:0] S3 = 3'd3;
    localparam [2:0] S4 = 3'd4;

    wire signed [13:0] Ve_w;
    reg  signed [10:0] Verr_w;
    wire signed [17:0] Ve_amp;
    wire signed [17:0] iave_amp;
    wire signed [17:0] iramp_temp;
    wire signed [16:0] iramp_w;
    wire signed [22:0] Ving_w;
    reg                       clear_Ving;

    assign Ve_w       = V_REF - V_FB;
    assign Ve_amp     = {Verr_w, 7'b0};
    // The 8-phase source used 4*iave. At equal total load, four phases have
    // twice the per-phase average current, so 2*iave preserves the original
    // total-load feedback weight. IAVE_SHIFT remains tunable.
    assign iave_amp   = ($signed({{4{iave[13]}}, iave}) <<< IAVE_SHIFT)
                      >>> IAVE_DIV_SHIFT;
    assign iramp_temp = Ve_amp - iave_amp;
    assign iramp_w    = iramp_temp[17] ? 17'sd0 : iramp_temp[16:0];
    assign Ving_w     = Ving_r + {{6{k_iramp_r[16]}}, k_iramp_r};

    always @* begin
        if (Ve_w > ERR_HIGH)
            Verr_w = ERR_HIGH[10:0];
        else if (Ve_w < ERR_LOW)
            Verr_w = ERR_LOW[10:0];
        else
            Verr_w = Ve_w[10:0];
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            Ve_r <= 14'sd0;
        else if (state == S0)
            Ve_r <= Ve_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            Verr_r <= 11'sd0;
        else if (state == S1)
            Verr_r <= Verr_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            iramp_r <= 17'sd0;
        else if (state == S2)
            iramp_r <= iramp_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            k_iramp_r <= 17'sd0;
        else if (state == S3)
            k_iramp_r <= iramp_r;
    end

    always @(posedge clk or posedge rst) begin
        if (rst || clear_Ving)
            Ving_r <= 23'sd0;
        else if (state == S4)
            Ving_r <= Ving_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            Vtr1       <= 1'b0;
            Vtr2       <= 1'b0;
            Vtr3       <= 1'b0;
            Vtr4       <= 1'b0;
            clear_Ving <= 1'b0;
        end else begin
            Vtr1       <= (Ving_r >= $signed(VTH1));
            Vtr2       <= (Ving_r >= $signed(VTH2));
            Vtr3       <= (Ving_r >= $signed(VTH3));
            Vtr4       <= (Ving_r >= $signed(VTH4));
            clear_Ving <= (Ving_r >= $signed(VTH1));
        end
    end
endmodule
