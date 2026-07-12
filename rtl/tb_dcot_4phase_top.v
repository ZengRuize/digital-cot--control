`timescale 1ns / 1ps

module tb_dcot_4phase_top;
    reg clk = 1'b0;
    reg rst = 1'b1;
    reg signed [13:0] V_FB = 14'sd999;
    reg signed [13:0] iL1 = 14'sd4;
    reg signed [13:0] iL2 = 14'sd8;
    reg signed [13:0] iL3 = 14'sd12;
    reg signed [13:0] iL4 = 14'sd16;
    wire Q1, Q2, Q3, Q4;
    wire signed [13:0] iave_mon;
    wire [2:0] state_mon;
    wire signed [22:0] accumulator_mon;
    integer edges1 = 0;
    integer edges2 = 0;
    integer edges3 = 0;
    integer edges4 = 0;
    reg q1d = 0, q2d = 0, q3d = 0, q4d = 0;

    always #2 clk = ~clk;

    dcot_4phase_top #(
        .V_REF(14'sd1000),
        .VTH1(23'd512), .VTH2(23'd384),
        .VTH3(23'd256), .VTH4(23'd128),
        .PULSE_TICKS(1), .TON_COUNT_MAX(3), .MIN_OFF_TICKS(0)
    ) dut (
        .clk(clk), .rst(rst), .V_FB(V_FB),
        .iL1(iL1), .iL2(iL2), .iL3(iL3), .iL4(iL4),
        .Q1(Q1), .Q2(Q2), .Q3(Q3), .Q4(Q4),
        .iave_mon(iave_mon), .state_mon(state_mon),
        .accumulator_mon(accumulator_mon)
    );

    always @(posedge clk) begin
        if (!rst) begin
            if (Q1 && !q1d) edges1 = edges1 + 1;
            if (Q2 && !q2d) edges2 = edges2 + 1;
            if (Q3 && !q3d) edges3 = edges3 + 1;
            if (Q4 && !q4d) edges4 = edges4 + 1;
        end
        q1d <= Q1; q2d <= Q2; q3d <= Q3; q4d <= Q4;
    end

    initial begin
        repeat (4) @(posedge clk);
        rst <= 1'b0;
        repeat (3) @(posedge clk);
        if (iave_mon !== 14'sd10) begin
            $display("FAIL average current: %0d", iave_mon);
            $finish(2);
        end
        iL1 <= 0; iL2 <= 0; iL3 <= 0; iL4 <= 0;
        repeat (300) @(posedge clk);
        if (edges1 < 2 || edges2 < 2 || edges3 < 2 || edges4 < 2) begin
            $display("FAIL phase activity: %0d %0d %0d %0d",
                     edges1, edges2, edges3, edges4);
            $finish(2);
        end
        if ((edges1-edges2 > 1) || (edges2-edges1 > 1) ||
            (edges1-edges3 > 1) || (edges3-edges1 > 1) ||
            (edges1-edges4 > 1) || (edges4-edges1 > 1)) begin
            $display("FAIL phase balance: %0d %0d %0d %0d",
                     edges1, edges2, edges3, edges4);
            $finish(2);
        end
        $display("PASS phase_edges=%0d,%0d,%0d,%0d",
                 edges1, edges2, edges3, edges4);
        $finish(0);
    end
endmodule
