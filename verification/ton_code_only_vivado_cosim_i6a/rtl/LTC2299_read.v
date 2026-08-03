`timescale 1ns / 1ps

// Frozen LTC2299 behavioral capture copied from the validated Vivado ADC
// source model.  This research copy prevents an external source dependency.
module LTC2299_read(
    input clk_p,
    input wire rst_n,
    input wire [13:0] DataA,
    input wire OFA,
    input wire [13:0] DataB,
    input wire OFB,

    output reg CLK2299,
    output reg [13:0] DataA_buff,
    output reg [13:0] DataB_buff,
    output reg sample_valid
    );

reg [7:0] cnt_20ns;

always @(posedge clk_p or negedge rst_n)
begin
    if (rst_n == 0) begin
        cnt_20ns <= 0;
        CLK2299 <= 0;
    end
    else if (cnt_20ns == 2 - 1) begin
        cnt_20ns <= 0;
        CLK2299 <= ~CLK2299;
    end
    else begin
        cnt_20ns <= cnt_20ns + 1;
        CLK2299 <= CLK2299;
    end
end

always @(posedge clk_p or negedge rst_n)
begin
    if (rst_n == 0) begin
        DataA_buff <= 0;
        DataB_buff <= 0;
        sample_valid <= 0;
    end
    else begin
        if (cnt_20ns == 1 && CLK2299 == 1) begin
            DataA_buff <= DataA;
            DataB_buff <= DataB;
            sample_valid <= 1;
        end
        else begin
            DataA_buff <= DataA_buff;
            DataB_buff <= DataB_buff;
            sample_valid <= 0;
        end
    end
end

endmodule
