`timescale 1ns / 1ps

// Restores the five-state pipeline present in the historical compiled
// state.vvp. The current source state.v in the reference folder was later
// truncated to two states and cannot drive control.v states s2..s4.
module dcot_state_5cycle (
    input  wire       clk,
    input  wire       rst,
    output reg  [2:0] state,
    output reg  [2:0] next_state
);
    localparam [2:0] S0 = 3'd0;
    localparam [2:0] S1 = 3'd1;
    localparam [2:0] S2 = 3'd2;
    localparam [2:0] S3 = 3'd3;
    localparam [2:0] S4 = 3'd4;

    always @(posedge clk or posedge rst) begin
        if (rst)
            state <= S0;
        else
            state <= next_state;
    end

    always @* begin
        case (state)
            S0: next_state = S1;
            S1: next_state = S2;
            S2: next_state = S3;
            S3: next_state = S4;
            S4: next_state = S0;
            default: next_state = S0;
        endcase
    end
endmodule
