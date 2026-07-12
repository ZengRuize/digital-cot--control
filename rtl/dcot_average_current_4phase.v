`timescale 1ns / 1ps

// Four-phase conversion of the reference average_current.v.
// The registered sum preserves the original one-clock latency.
module dcot_average_current_4phase (
    input  wire                    clk,
    input  wire                    rst,
    input  wire signed [13:0]      iL1,
    input  wire signed [13:0]      iL2,
    input  wire signed [13:0]      iL3,
    input  wire signed [13:0]      iL4,
    output wire signed [13:0]      ilave
);
    wire signed [15:0] iL_sum_w;
    reg  signed [15:0] iL_sum_r;

    assign iL_sum_w = {{2{iL1[13]}}, iL1}
                    + {{2{iL2[13]}}, iL2}
                    + {{2{iL3[13]}}, iL3}
                    + {{2{iL4[13]}}, iL4};
    assign ilave = iL_sum_r >>> 2;

    always @(posedge clk or posedge rst) begin
        if (rst)
            iL_sum_r <= 16'sd0;
        else
            iL_sum_r <= iL_sum_w;
    end
endmodule
