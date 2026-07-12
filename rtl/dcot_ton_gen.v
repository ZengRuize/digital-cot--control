`timescale 1ns / 1ps

// Constant-on-time counter converted from Ton_gen.v.
module dcot_ton_gen #(
    parameter integer TON_COUNT_MAX = 25
) (
    input  wire clk,
    input  wire rst,
    input  wire Q,
    output reg  reset_pulse
);
    reg [15:0] counter;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            reset_pulse <= 1'b0;
            counter     <= 16'd0;
        end else if (!Q) begin
            reset_pulse <= 1'b0;
            counter     <= 16'd0;
        end else if (counter >= TON_COUNT_MAX) begin
            reset_pulse <= 1'b1;
            counter     <= 16'd0;
        end else begin
            reset_pulse <= 1'b0;
            counter     <= counter + 1'b1;
        end
    end
endmodule
