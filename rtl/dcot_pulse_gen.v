`timescale 1ns / 1ps

// Synchronous, synthesizable equivalent of pulse_gen.v. A rising threshold
// crossing is widened to PULSE_TICKS controller clocks.
module dcot_pulse_gen #(
    parameter integer PULSE_TICKS = 2
) (
    input  wire clk,
    input  wire rst,
    input  wire in_level,
    output reg  out_pulse
);
    reg       in_d;
    reg [7:0] ticks_left;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            in_d       <= 1'b0;
            out_pulse  <= 1'b0;
            ticks_left <= 8'd0;
        end else begin
            in_d <= in_level;
            if (in_level && !in_d) begin
                out_pulse  <= 1'b1;
                ticks_left <= (PULSE_TICKS > 1) ? PULSE_TICKS - 1 : 0;
            end else if (out_pulse && ticks_left != 0) begin
                ticks_left <= ticks_left - 1'b1;
            end else begin
                out_pulse  <= 1'b0;
                ticks_left <= 8'd0;
            end
        end
    end
endmodule
