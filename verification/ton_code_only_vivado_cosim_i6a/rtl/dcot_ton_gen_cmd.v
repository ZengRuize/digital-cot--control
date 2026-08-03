`timescale 1ns / 1ps

// Runtime-programmable constant-on-time counter.
//
// ton_nq_cmd is the implemented Q-high width in controller-clock ticks.
// The registered Ton reset is consumed by the registered PWM latch one
// clock later, so the compare threshold must be NQ-2.  The selected command
// is sampled only while Q is low; an active pulse therefore cannot be
// truncated or extended by a mid-pulse command change.
module dcot_ton_gen_cmd #(
    parameter [7:0] TON_NQ_DEFAULT = 8'd46,
    parameter [7:0] TON_NQ_MIN     = 8'd28,
    parameter [7:0] TON_NQ_MAX     = 8'd54
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        Q,
    input  wire        ton_override_enable,
    input  wire [7:0]  ton_nq_cmd,
    output reg         reset_pulse,
    output wire [7:0]  ton_cmd_clipped,
    output reg  [7:0]  ton_nq_latched,
    output wire [15:0] ton_counter_mon
);
    reg [15:0] counter;

    wire [7:0] clipped_override =
        (ton_nq_cmd < TON_NQ_MIN) ? TON_NQ_MIN :
        (ton_nq_cmd > TON_NQ_MAX) ? TON_NQ_MAX :
                                    ton_nq_cmd;
    wire [7:0] selected_nq =
        ton_override_enable ? clipped_override : TON_NQ_DEFAULT;
    wire [15:0] compare_threshold =
        {8'd0, ton_nq_latched} - 16'd2;

    assign ton_cmd_clipped = selected_nq;
    assign ton_counter_mon = counter;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            reset_pulse   <= 1'b0;
            counter       <= 16'd0;
            ton_nq_latched <= TON_NQ_DEFAULT;
        end else if (!Q) begin
            reset_pulse   <= 1'b0;
            counter       <= 16'd0;
            ton_nq_latched <= selected_nq;
        end else if (counter >= compare_threshold) begin
            reset_pulse <= 1'b1;
            counter     <= 16'd0;
        end else begin
            reset_pulse <= 1'b0;
            counter     <= counter + 1'b1;
        end
    end
endmodule
