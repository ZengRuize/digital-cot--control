`timescale 1ns / 1ps

// Directed timing proof for the frozen production DCOT cell semantics.
// Inputs change on falling edges; outputs are sampled 1 ps after rising
// edges, after all nonblocking assignments settle.
module tb_q_timing;
    localparam integer TOTAL_CYCLES  = 140;
    localparam integer NORMAL_RISE   = 9;
    localparam integer NORMAL_FALL   = 55;
    localparam integer MINOFF_RISE   = 76;
    localparam integer OCP_FALL      = 86;
    localparam integer RESET_RISE    = 107;
    localparam integer RESET_FALL    = 124;

    reg  clk;
    reg  rst;
    reg  in_level;
    reg  ocp;
    wire set_pulse;
    wire ton_reset;
    wire pwm_reset;
    wire Q;

    integer csv_fd;
    integer status_fd;
    integer cycle;
    integer classification;
    integer rise_count;
    integer fall_count;
    integer first_rise;
    integer first_fall;
    integer second_rise;
    integer second_fall;
    integer third_rise;
    integer third_fall;
    reg     q_previous;
    reg     set_previous;
    integer set_run_length;
    integer set_run_count;
    integer bad_set_width_count;
    reg     failed;
    string  csv_path;
    string  status_path;

    dcot_pulse_gen #(.PULSE_TICKS(2)) u_pulse (
        .clk(clk), .rst(rst), .in_level(in_level),
        .out_pulse(set_pulse)
    );

    dcot_ton_gen #(.TON_COUNT_MAX(44)) u_ton (
        .clk(clk), .rst(rst), .Q(Q), .reset_pulse(ton_reset)
    );

    // This is the production connection: TON reset OR OCP, with reset
    // priority implemented inside dcot_pwm_latch.
    assign pwm_reset = ton_reset | ocp;

    dcot_pwm_latch #(.MIN_OFF_TICKS(20)) u_pwm (
        .clk(clk), .rst(rst), .set_pulse(set_pulse),
        .reset_pulse(pwm_reset), .Q(Q)
    );

    initial begin
        clk = 1'b0;
        forever begin
            #2083ps clk = 1'b1;
            #2084ps clk = 1'b0;
        end
    end

    task automatic drive_vector(input integer index);
        begin
            rst      = 1'b0;
            in_level = 1'b0;
            ocp      = 1'b0;

            // Eight sampled reset clocks.
            if (index < 8)
                rst = 1'b1;

            // Each request is exactly one input clock.  PULSE_TICKS=2 must
            // widen it to exactly two sampled set clocks.
            if (index == 8 || index == 57 || index == 61 ||
                    index == 65 || index == 69 || index == 75 ||
                    index == 106)
                in_level = 1'b1;

            // Ten normal high clocks follow the second Q rising edge.
            if (index == OCP_FALL)
                ocp = 1'b1;

            // The final active reset truncates Q after 17 high clocks and
            // remains asserted for exactly eight sampled clocks.
            if (index >= RESET_FALL && index < RESET_FALL + 8)
                rst = 1'b1;
        end
    endtask

    task automatic record_failure(input string message);
        begin
            failed = 1'b1;
            $display("Q_TIMING_FAIL cycle=%0d: %s", cycle, message);
        end
    endtask

    task automatic require_value(
        input bit condition,
        input string message
    );
        begin
            if (!condition)
                record_failure(message);
        end
    endtask

    initial begin
        rst            = 1'b1;
        in_level       = 1'b0;
        ocp            = 1'b0;
        csv_fd         = 0;
        status_fd      = 0;
        cycle          = 0;
        classification = 0;
        rise_count     = 0;
        fall_count     = 0;
        first_rise     = -1;
        first_fall     = -1;
        second_rise    = -1;
        second_fall    = -1;
        third_rise     = -1;
        third_fall     = -1;
        q_previous     = 1'b0;
        set_previous   = 1'b0;
        set_run_length = 0;
        set_run_count  = 0;
        bad_set_width_count = 0;
        failed         = 1'b0;
        csv_path       = "results/theory_validation/q_timing_rtl.csv";
        status_path    = "results/theory_validation/q_timing_rtl_status.txt";

        void'($value$plusargs("CSV=%s", csv_path));
        void'($value$plusargs("STATUS=%s", status_path));

        csv_fd = $fopen(csv_path, "w");
        if (csv_fd == 0) begin
            $display("Q_TIMING_FAIL: cannot open CSV: %s", csv_path);
            $finish(2);
        end
        $fdisplay(csv_fd,
            "cycle,rst,in_level,ocp,set_pulse,ton_reset,pwm_reset,Q,classification");

        for (cycle = 0; cycle < TOTAL_CYCLES; cycle = cycle + 1) begin
            @(negedge clk);
            drive_vector(cycle);
            @(posedge clk);
            #1ps;

            if ((^{rst, in_level, ocp, set_pulse, ton_reset,
                    pwm_reset, Q}) === 1'bx)
                record_failure("X/Z detected");

            if (Q && !q_previous) begin
                rise_count = rise_count + 1;
                case (rise_count)
                    1: first_rise  = cycle;
                    2: second_rise = cycle;
                    3: third_rise  = cycle;
                    default: record_failure("unexpected extra Q rising edge");
                endcase
            end
            if (!Q && q_previous) begin
                fall_count = fall_count + 1;
                case (fall_count)
                    1: first_fall  = cycle;
                    2: second_fall = cycle;
                    3: third_fall  = cycle;
                    default: record_failure("unexpected extra Q falling edge");
                endcase
            end

            if (set_pulse) begin
                if (!set_previous) begin
                    set_run_count = set_run_count + 1;
                    set_run_length = 1;
                end else begin
                    set_run_length = set_run_length + 1;
                end
            end else if (set_previous) begin
                if (set_run_length != 2) begin
                    bad_set_width_count = bad_set_width_count + 1;
                    record_failure("legal in_level request did not produce a two-clock set pulse");
                end
                set_run_length = 0;
            end

            if (cycle < 8 || (cycle >= RESET_FALL &&
                    cycle < RESET_FALL + 8))
                classification = 4; // reset
            else if (cycle >= NORMAL_RISE && cycle <= NORMAL_FALL)
                classification = 1; // normal TON pulse
            else if (cycle >= NORMAL_FALL && cycle <= MINOFF_RISE)
                classification = 2; // minimum-off proof
            else if (cycle >= MINOFF_RISE && cycle <= OCP_FALL)
                classification = 3; // OCP truncation
            else
                classification = 0;

            $fdisplay(csv_fd, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                cycle, rst, in_level, ocp, set_pulse, ton_reset,
                pwm_reset, Q, classification);
            q_previous = Q;
            set_previous = set_pulse;
        end

        require_value(rise_count == 3, "expected exactly three Q rises");
        require_value(fall_count == 3, "expected exactly three Q falls");
        require_value(set_run_count == 7,
            "expected exactly seven legal set-pulse runs");
        require_value(bad_set_width_count == 0,
            "one or more legal set pulses were not exactly two clocks");
        require_value(first_rise == NORMAL_RISE,
            "normal Q rising edge is not cycle 9");
        require_value(first_fall == NORMAL_FALL,
            "normal TON Q falling edge is not cycle 55");
        require_value(first_fall - first_rise == 46,
            "normal Q high width is not 46 clocks");
        require_value(second_rise == MINOFF_RISE,
            "Q did not restart only at fall+21");
        require_value(second_rise - first_fall == 21,
            "minimum legal Q low width is not 21 clocks");
        require_value(second_fall == OCP_FALL,
            "OCP falling edge is not Q-rise+10");
        require_value(second_fall - second_rise == 10,
            "OCP truncation width is not 10 clocks");
        require_value(third_rise == RESET_RISE,
            "post-OCP restart is not fall+21");
        require_value(third_rise - second_fall == 21,
            "post-OCP legal low interval is not 21 clocks");
        require_value(third_fall == RESET_FALL,
            "active-reset falling edge is not Q-rise+17");
        require_value(third_fall - third_rise == 17,
            "active-reset truncation width is not 17 clocks");

        $fclose(csv_fd);
        csv_fd = 0;

        status_fd = $fopen(status_path, "w");
        if (status_fd == 0) begin
            $display("Q_TIMING_FAIL: cannot open status: %s", status_path);
            $finish(2);
        end
        if (failed)
            $fdisplay(status_fd,
                "FAIL rises=%0d falls=%0d first=%0d,%0d second=%0d,%0d third=%0d,%0d",
                rise_count, fall_count, first_rise, first_fall,
                second_rise, second_fall, third_rise, third_fall);
        else
            $fdisplay(status_fd,
                "PASS high=46 low=21 set=2 ocp_high=10 reset_high=17 reset_hold=8");
        $fclose(status_fd);

        if (failed) begin
            $display("Q_TIMING_FAIL: directed timing checks failed");
            $finish(2);
        end

        $display(
            "Q_TIMING_RTL_PASS high=46 low=21 set=2 ocp_high=10 reset_high=17 reset_hold=8");
        $finish(0);
    end
endmodule
