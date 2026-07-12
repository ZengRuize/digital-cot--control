`timescale 1ns / 1ps

// Cycle-accurate trace generator for RTL-vs-Simulink equivalence checks.
//
// Input vectors are changed only on the falling clock edge.  Every row is
// sampled one simulator precision step (1 ps) after the rising edge so all
// nonblocking assignments from that edge have settled.  The default run is
// deterministic: 12000 cycles and xorshift32 seed 0x13579BDF.
module tb_dcot_equivalence;
    localparam integer DEFAULT_CYCLES = 12000;
    localparam [31:0]  DEFAULT_SEED   = 32'h1357_9BDF;

    reg                     clk;
    reg                     rst;
    reg signed [13:0]       V_FB;
    reg signed [13:0]       iL1;
    reg signed [13:0]       iL2;
    reg signed [13:0]       iL3;
    reg signed [13:0]       iL4;

    wire                    Q1;
    wire                    Q2;
    wire                    Q3;
    wire                    Q4;
    wire signed [13:0]      iave_mon;
    wire        [2:0]       state_mon;
    wire signed [22:0]      accumulator_mon;
    wire        [3:0]       vtr_bus_mon;
    wire        [3:0]       set_bus_mon;
    wire        [3:0]       ton_reset_bus_mon;
    wire        [3:0]       ocp_bus_mon;
    wire        [3:0]       pwm_reset_bus_mon;

    integer                 csv_fd;
    integer                 status_fd;
    integer                 cycle;
    integer                 cycles_to_run;
    integer                 random_vectors;
    integer                 negative_vectors;
    integer                 edge_q1;
    integer                 edge_q2;
    integer                 edge_q3;
    integer                 edge_q4;
    integer                 tmp_int;
    reg [31:0]              prng_state;
    reg [31:0]              seed_used;
    reg [3:0]               q_previous;
    string                  csv_path;
    string                  status_path;

    dcot_4phase_cosim_wrapper dut (
        .clk(clk),
        .rst(rst),
        .V_FB(V_FB),
        .iL1(iL1),
        .iL2(iL2),
        .iL3(iL3),
        .iL4(iL4),
        .Q1(Q1),
        .Q2(Q2),
        .Q3(Q3),
        .Q4(Q4),
        .iave_mon(iave_mon),
        .state_mon(state_mon),
        .accumulator_mon(accumulator_mon),
        .vtr_bus_mon(vtr_bus_mon),
        .set_bus_mon(set_bus_mon),
        .ton_reset_bus_mon(ton_reset_bus_mon),
        .ocp_bus_mon(ocp_bus_mon),
        .pwm_reset_bus_mon(pwm_reset_bus_mon)
    );

    // The requested 4.1666667 ns period is rounded to the nearest 1 ps:
    // 2083 ps high-to-low plus 2084 ps low-to-high = 4167 ps. Equivalence is
    // checked by cycle number, and #1ps remains an unambiguous post-edge
    // sample delay.
    initial begin
        clk = 1'b0;
        forever begin
            #2083ps clk = 1'b1;
            #2084ps clk = 1'b0;
        end
    end

    task automatic advance_prng;
        begin
            // Explicit xorshift32 avoids simulator-dependent $random streams.
            prng_state = prng_state ^ (prng_state << 13);
            prng_state = prng_state ^ (prng_state >> 17);
            prng_state = prng_state ^ (prng_state << 5);
        end
    endtask

    task automatic drive_vector(input integer index);
        begin
            rst  = 1'b0;
            V_FB = 14'sd4081;
            iL1  = 14'sd0;
            iL2  = 14'sd0;
            iL3  = 14'sd0;
            iL4  = 14'sd0;

            // Initial and in-run reset exercise startup and asynchronous
            // clearing without changing inputs on an active clock edge.
            if (index < 8) begin
                rst = 1'b1;
            end else if (index < 32) begin
                // Ve = 0.
                V_FB = 14'sd4081;
            end else if (index < 64) begin
                // Positive clamp boundary: Ve = +499.
                V_FB = 14'sd3582;
            end else if (index < 96) begin
                // Positive clamp boundary: Ve = +500 (comparison is >).
                V_FB = 14'sd3581;
            end else if (index < 128) begin
                // One count outside the positive clamp: Ve = +501.
                V_FB = 14'sd3580;
            end else if (index < 160) begin
                // Negative clamp boundary: Ve = -499.
                V_FB = 14'sd4580;
            end else if (index < 192) begin
                // Negative clamp boundary: Ve = -500 (comparison is <).
                V_FB = 14'sd4581;
            end else if (index < 224) begin
                // One count outside the negative clamp: Ve = -501.
                V_FB = 14'sd4582;
            end else if (index < 256) begin
                // Small positive error long enough to traverse the five-state
                // pipeline repeatedly and accumulate multiple increments.
                V_FB = 14'sd4071;
            end else if (index < 288) begin
                // All-negative currents verify signed sum and >>> 2 behavior.
                iL1 = -14'sd1;
                iL2 = -14'sd2;
                iL3 = -14'sd3;
                iL4 = -14'sd4;
            end else if (index < 320) begin
                // Mixed signed extremes keep the 16-bit sum near zero.
                iL1 = -14'sd8192;
                iL2 = -14'sd4096;
                iL3 =  14'sd4095;
                iL4 =  14'sd8191;
            end else if (index < 352) begin
                // Directed average-current rounding around zero.
                if ((index & 1) == 0) begin
                    iL1 = 14'sd1;
                    iL2 = 14'sd1;
                    iL3 = 14'sd1;
                    iL4 = 14'sd0;       // +3 >>> 2 = 0
                end else begin
                    iL1 = -14'sd1;
                    iL2 =  14'sd0;
                    iL3 =  14'sd0;
                    iL4 =  14'sd0;      // -1 >>> 2 = -1
                end
            end else if (index < 384) begin
                // Full-scale V_FB values exercise signed error arithmetic.
                if ((index & 1) == 0)
                    V_FB = -14'sd8192;
                else
                    V_FB =  14'sd8191;
            end else if (index < 400) begin
                V_FB = 14'sd4080;
                iL1  = 14'sd100;
                iL2  = 14'sd101;
                iL3  = 14'sd102;
                iL4  = 14'sd103;
            end else if (index < 408) begin
                rst  = 1'b1;
                V_FB = 14'sd3580;
                iL1  = -14'sd128;
                iL2  =  14'sd64;
                iL3  = -14'sd32;
                iL4  =  14'sd16;
            end else if (index < 448) begin
                // Post-reset restart with a known positive ramp command.
                V_FB = 14'sd4000;
            end else if (index < 512) begin
                // Deterministic sawtooth around the reference.
                V_FB = 14'sd4081 + (index - 480);
                iL1  = index - 480;
                iL2  = 480 - index;
                iL3  = (index & 15) - 8;
                iL4  = 8 - (index & 15);
            end else begin
                random_vectors = random_vectors + 1;

                // Every 64th random vector injects full-scale signed values;
                // the remaining vectors cover a realistic V_FB neighborhood
                // while still spanning positive and negative phase currents.
                if ((index & 63) == 0) begin
                    V_FB = -14'sd8192;
                    iL1  = -14'sd8192;
                    iL2  =  14'sd8191;
                    iL3  = -14'sd1;
                    iL4  =  14'sd0;
                end else if ((index & 63) == 1) begin
                    V_FB = 14'sd8191;
                    iL1  = 14'sd8191;
                    iL2  = 14'sd8191;
                    iL3  = 14'sd8191;
                    iL4  = 14'sd8191;
                end else begin
                    advance_prng();
                    tmp_int = prng_state[10:0] % 1401;
                    V_FB = 14'sd3381 + tmp_int;

                    advance_prng();
                    iL1 = $signed(prng_state[12:0]);
                    advance_prng();
                    iL2 = $signed(prng_state[12:0]);
                    advance_prng();
                    iL3 = $signed(prng_state[12:0]);
                    advance_prng();
                    iL4 = $signed(prng_state[12:0]);
                end
            end

            if (iL1 < 0 || iL2 < 0 || iL3 < 0 || iL4 < 0)
                negative_vectors = negative_vectors + 1;
        end
    endtask

    task automatic fail_test(input string message);
        begin
            $display("FAIL tb_dcot_equivalence: %s", message);
            if (csv_fd != 0)
                $fclose(csv_fd);
            $finish(2);
        end
    endtask

    initial begin
        rst              = 1'b1;
        V_FB             = 14'sd4081;
        iL1              = 14'sd0;
        iL2              = 14'sd0;
        iL3              = 14'sd0;
        iL4              = 14'sd0;
        cycles_to_run    = DEFAULT_CYCLES;
        prng_state       = DEFAULT_SEED;
        random_vectors   = 0;
        negative_vectors = 0;
        edge_q1          = 0;
        edge_q2          = 0;
        edge_q3          = 0;
        edge_q4          = 0;
        q_previous       = 4'b0000;
        csv_fd           = 0;
        status_fd        = 0;
        csv_path         = "results/rtl_equivalence_trace.csv";
        status_path      = "results/rtl_equivalence_status.txt";

        void'($value$plusargs("CYCLES=%d", cycles_to_run));
        void'($value$plusargs("SEED=%d", prng_state));
        void'($value$plusargs("CSV=%s", csv_path));
        void'($value$plusargs("STATUS=%s", status_path));

        if (cycles_to_run < 10000)
            fail_test("CYCLES must be at least 10000");
        if (prng_state == 32'd0)
            fail_test("xorshift32 seed must be non-zero");
        seed_used = prng_state;

        csv_fd = $fopen(csv_path, "w");
        if (csv_fd == 0)
            fail_test({"cannot open CSV output: ", csv_path});

        $fdisplay(csv_fd,
            "cycle,rst,V_FB,iL1,iL2,iL3,iL4,Q1,Q2,Q3,Q4,state,iave,acc,vtr,set,ton_reset,ocp,pwm_reset");

        for (cycle = 0; cycle < cycles_to_run; cycle = cycle + 1) begin
            @(negedge clk);
            drive_vector(cycle);
            @(posedge clk);
            #1ps;

            if ((^({Q1, Q2, Q3, Q4, state_mon, iave_mon,
                    accumulator_mon, vtr_bus_mon, set_bus_mon,
                    ton_reset_bus_mon, ocp_bus_mon,
                    pwm_reset_bus_mon})) === 1'bx)
                fail_test("X/Z detected in sampled RTL outputs");

            $fdisplay(csv_fd,
                "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                cycle, rst, $signed(V_FB), $signed(iL1), $signed(iL2),
                $signed(iL3), $signed(iL4), Q1, Q2, Q3, Q4,
                state_mon, $signed(iave_mon), $signed(accumulator_mon),
                vtr_bus_mon, set_bus_mon, ton_reset_bus_mon,
                ocp_bus_mon, pwm_reset_bus_mon);

            if (!rst) begin
                if (Q1 && !q_previous[0]) edge_q1 = edge_q1 + 1;
                if (Q2 && !q_previous[1]) edge_q2 = edge_q2 + 1;
                if (Q3 && !q_previous[2]) edge_q3 = edge_q3 + 1;
                if (Q4 && !q_previous[3]) edge_q4 = edge_q4 + 1;
            end
            q_previous = {Q4, Q3, Q2, Q1};
        end

        $fclose(csv_fd);
        csv_fd = 0;

        if (random_vectors != (cycles_to_run - 512))
            fail_test("random-vector count does not match requested cycles");
        if (negative_vectors == 0)
            fail_test("negative-current coverage was not reached");
        if (edge_q1 == 0 || edge_q2 == 0 || edge_q3 == 0 || edge_q4 == 0)
            fail_test("one or more phases never produced a rising Q edge");

        status_fd = $fopen(status_path, "w");
        if (status_fd == 0)
            fail_test({"cannot open status output: ", status_path});
        $fdisplay(status_fd,
            "PASS cycles=%0d seed=0x%08x random=%0d negative=%0d q_edges=%0d,%0d,%0d,%0d",
            cycles_to_run, seed_used, random_vectors, negative_vectors,
            edge_q1, edge_q2, edge_q3, edge_q4);
        $fclose(status_fd);

        $display(
            "PASS tb_dcot_equivalence cycles=%0d random=%0d negative=%0d q_edges=%0d,%0d,%0d,%0d",
            cycles_to_run, random_vectors, negative_vectors,
            edge_q1, edge_q2, edge_q3, edge_q4);
        $finish(0);
    end
endmodule
