`timescale 1ns / 1ps

// Synchronous SR-PWM latch with the low-state lockout from pwm.v made
// explicit. Reset wins over set.
module dcot_pwm_latch #(
    parameter integer MIN_OFF_TICKS = 10
) (
    input  wire clk,
    input  wire rst,
    input  wire set_pulse,
    input  wire reset_pulse,
    output reg  Q
);
    reg [15:0] off_counter;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            Q           <= 1'b0;
            off_counter <= MIN_OFF_TICKS;
        end else if (Q) begin
            if (reset_pulse) begin
                Q           <= 1'b0;
                off_counter <= 16'd0;
            end
        end else begin
            if (off_counter < MIN_OFF_TICKS)
                off_counter <= off_counter + 1'b1;
            else if (set_pulse && !reset_pulse)
                Q <= 1'b1;
        end
    end
endmodule
