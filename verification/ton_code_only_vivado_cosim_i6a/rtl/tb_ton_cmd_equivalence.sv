`timescale 1ns / 1fs

module tb_ton_cmd_equivalence;
    localparam integer MIN_OFF_TICKS = 20;
    localparam integer MIN_Q_LOW_TICKS = 21;
    localparam real HALF_CLK_NS = 1000.0 / 480.0;

    reg clk;
    reg rst;
    reg set_pulse;
    reg ocp;
    reg ton_override_enable;
    reg [7:0] ton_nq_cmd;

    wire Q;
    wire ton_reset;
    wire pwm_reset;
    wire [7:0] ton_cmd_clipped;
    wire [7:0] ton_nq_latched;
    wire [15:0] ton_counter_mon;

    integer pulse_fd;
    integer summary_fd;
    integer tick_count;
    integer rise_tick;
    integer low_start_tick;
    integer current_expected_nq;
    integer pulse_id;
    integer normal_pulse_count;
    integer ocp_truncated_count;
    integer reset_truncated_count;
    integer normal_pulse_width_mismatch;
    integer midpulse_retiming_count;
    integer latch_boundary_error;
    integer clip_error;
    integer ocp_priority_violation;
    integer minimum_q_low_violation;
    integer set_reset_priority_violation;
    integer unexpected_truncation_count;
    integer unknown_count;
    integer coverage_error;
    integer first_failure_tick;
    integer first_failure_code;
    integer code_pulse_count [0:9];
    integer candidates [0:9];
    integer i;
    integer candidate_hit_index;
    integer seed;
    integer delay_ticks;
    integer low_tracking;
    integer pulse_active;

    reg q_pre;
    reg rst_pre;
    reg set_pre;
    reg ocp_pre;
    reg ton_reset_pre;
    reg [7:0] latch_pre;
    reg [7:0] selected_pre;
    integer off_pre;

    assign pwm_reset = ton_reset | ocp;

    dcot_ton_gen_cmd #(
        .TON_NQ_DEFAULT(8'd46),
        .TON_NQ_MIN(8'd28),
        .TON_NQ_MAX(8'd54)
    ) u_ton (
        .clk(clk),
        .rst(rst),
        .Q(Q),
        .ton_override_enable(ton_override_enable),
        .ton_nq_cmd(ton_nq_cmd),
        .reset_pulse(ton_reset),
        .ton_cmd_clipped(ton_cmd_clipped),
        .ton_nq_latched(ton_nq_latched),
        .ton_counter_mon(ton_counter_mon)
    );

    dcot_pwm_latch #(
        .MIN_OFF_TICKS(MIN_OFF_TICKS)
    ) u_pwm (
        .clk(clk),
        .rst(rst),
        .set_pulse(set_pulse),
        .reset_pulse(pwm_reset),
        .Q(Q)
    );

    function automatic [7:0] selected_nq(
        input reg enable_i,
        input reg [7:0] command_i
    );
        begin
            if (!enable_i)
                selected_nq = 8'd46;
            else if (command_i < 8'd28)
                selected_nq = 8'd28;
            else if (command_i > 8'd54)
                selected_nq = 8'd54;
            else
                selected_nq = command_i;
        end
    endfunction

    function automatic integer candidate_index(input integer nq);
        begin
            case (nq)
                28: candidate_index = 0;
                32: candidate_index = 1;
                36: candidate_index = 2;
                40: candidate_index = 3;
                44: candidate_index = 4;
                46: candidate_index = 5;
                48: candidate_index = 6;
                50: candidate_index = 7;
                52: candidate_index = 8;
                54: candidate_index = 9;
                default: candidate_index = -1;
            endcase
        end
    endfunction

    task automatic record_failure(input integer code);
        begin
            if (first_failure_tick < 0) begin
                first_failure_tick = tick_count;
                first_failure_code = code;
            end
        end
    endtask

    task automatic wait_low_ready;
        begin
            while ((Q !== 1'b0) || (u_pwm.off_counter < MIN_OFF_TICKS))
                @(negedge clk);
        end
    endtask

    task automatic issue_normal_pulse;
        begin
            wait_low_ready();
            @(negedge clk);
            set_pulse = 1'b1;
            @(negedge clk);
            set_pulse = 1'b0;
            wait (Q === 1'b1);
            wait (Q === 1'b0);
        end
    endtask

    task automatic issue_changed_pulse(
        input [7:0] old_nq,
        input [7:0] new_nq,
        input integer clocks_after_rise
    );
        begin
            ton_override_enable = 1'b1;
            ton_nq_cmd = old_nq;
            wait_low_ready();
            repeat (2) @(negedge clk);
            set_pulse = 1'b1;
            @(negedge clk);
            set_pulse = 1'b0;
            wait (Q === 1'b1);
            repeat (clocks_after_rise) @(posedge clk);
            @(negedge clk);
            ton_nq_cmd = new_nq;
            wait (Q === 1'b0);
            issue_normal_pulse();
        end
    endtask

    always begin
        #(HALF_CLK_NS) clk = ~clk;
    end

    // Sample pre-edge values, then inspect the registered result after NBA.
    always @(posedge clk) begin
        q_pre = Q;
        rst_pre = rst;
        set_pre = set_pulse;
        ocp_pre = ocp;
        ton_reset_pre = ton_reset;
        latch_pre = ton_nq_latched;
        selected_pre = selected_nq(ton_override_enable, ton_nq_cmd);
        off_pre = u_pwm.off_counter;
        #0.001;
        tick_count = tick_count + 1;

        if (rst_pre) begin
            pulse_active = 0;
            low_tracking = 0;
        end else begin
            if ($isunknown({Q, ton_reset, pwm_reset, ton_cmd_clipped,
                            ton_nq_latched, ton_counter_mon,
                            u_pwm.off_counter})) begin
                unknown_count = unknown_count + 1;
                record_failure(7);
            end

            // ton_cmd_clipped is combinational.  Compare it with the current
            // command after NBA rather than selected_pre: the stimulus may
            // legally update the next command immediately after a Q fall in
            // the same simulator time slot.
            if (ton_cmd_clipped !==
                selected_nq(ton_override_enable, ton_nq_cmd)) begin
                clip_error = clip_error + 1;
                record_failure(4);
            end

            if (q_pre && (ton_nq_latched !== latch_pre)) begin
                midpulse_retiming_count = midpulse_retiming_count + 1;
                record_failure(2);
            end

            if (!q_pre && (ton_nq_latched !== selected_pre)) begin
                latch_boundary_error = latch_boundary_error + 1;
                record_failure(3);
            end

            if (q_pre && ocp_pre && Q) begin
                ocp_priority_violation = ocp_priority_violation + 1;
                record_failure(5);
            end

            if (!q_pre && set_pre && (off_pre >= MIN_OFF_TICKS) &&
                (ton_reset_pre || ocp_pre) && Q) begin
                set_reset_priority_violation =
                    set_reset_priority_violation + 1;
                record_failure(8);
            end

            if (!q_pre && Q) begin
                rise_tick = tick_count;
                current_expected_nq = ton_nq_latched;
                pulse_active = 1;
                if (low_tracking) begin
                    if ((tick_count - low_start_tick) <
                        MIN_Q_LOW_TICKS) begin
                        minimum_q_low_violation =
                            minimum_q_low_violation + 1;
                        record_failure(6);
                    end
                    low_tracking = 0;
                end
            end

            if (q_pre && !Q) begin
                pulse_id = pulse_id + 1;
                if (ocp_pre) begin
                    ocp_truncated_count = ocp_truncated_count + 1;
                    $fwrite(pulse_fd, "%0d,%0d,%0d,%0d,%0d\n",
                            pulse_id, current_expected_nq,
                            tick_count - rise_tick, 1, tick_count);
                end else if (ton_reset_pre) begin
                    normal_pulse_count = normal_pulse_count + 1;
                    if ((tick_count - rise_tick) !=
                        current_expected_nq) begin
                        normal_pulse_width_mismatch =
                            normal_pulse_width_mismatch + 1;
                        record_failure(1);
                    end
                    candidate_hit_index =
                        candidate_index(current_expected_nq);
                    if (candidate_hit_index >= 0)
                        code_pulse_count[candidate_hit_index] =
                            code_pulse_count[candidate_hit_index] + 1;
                    $fwrite(pulse_fd, "%0d,%0d,%0d,%0d,%0d\n",
                            pulse_id, current_expected_nq,
                            tick_count - rise_tick, 0, tick_count);
                end else begin
                    unexpected_truncation_count =
                        unexpected_truncation_count + 1;
                    record_failure(9);
                    $fwrite(pulse_fd, "%0d,%0d,%0d,%0d,%0d\n",
                            pulse_id, current_expected_nq,
                            tick_count - rise_tick, 3, tick_count);
                end
                pulse_active = 0;
                low_start_tick = tick_count;
                low_tracking = 1;
            end
        end
    end

    initial begin
        clk = 1'b0;
        rst = 1'b0;
        set_pulse = 1'b0;
        ocp = 1'b0;
        ton_override_enable = 1'b0;
        ton_nq_cmd = 8'd46;
        tick_count = 0;
        rise_tick = 0;
        low_start_tick = 0;
        current_expected_nq = 46;
        pulse_id = 0;
        normal_pulse_count = 0;
        ocp_truncated_count = 0;
        reset_truncated_count = 0;
        normal_pulse_width_mismatch = 0;
        midpulse_retiming_count = 0;
        latch_boundary_error = 0;
        clip_error = 0;
        ocp_priority_violation = 0;
        minimum_q_low_violation = 0;
        set_reset_priority_violation = 0;
        unexpected_truncation_count = 0;
        unknown_count = 0;
        coverage_error = 0;
        first_failure_tick = -1;
        first_failure_code = 0;
        low_tracking = 0;
        pulse_active = 0;
        seed = 32'h614A_2026;
        candidates[0] = 28;
        candidates[1] = 32;
        candidates[2] = 36;
        candidates[3] = 40;
        candidates[4] = 44;
        candidates[5] = 46;
        candidates[6] = 48;
        candidates[7] = 50;
        candidates[8] = 52;
        candidates[9] = 54;
        for (i = 0; i < 10; i = i + 1)
            code_pulse_count[i] = 0;

        pulse_fd = $fopen("ton_cmd_unit_pulses.csv", "w");
        summary_fd = $fopen("ton_cmd_unit_summary.csv", "w");
        if ((pulse_fd == 0) || (summary_fd == 0))
            $fatal(1, "Unable to create required CSV evidence");
        $fwrite(pulse_fd,
                "pulse_id,latched_nq,measured_high_ticks,cause_code,fall_tick\n");

        // Deterministic reset and default-disabled baseline.
        #0.100;
        rst = 1'b1;
        repeat (4) @(negedge clk);
        rst = 1'b0;
        ton_override_enable = 1'b0;
        ton_nq_cmd = 8'd28;
        repeat (2) issue_normal_pulse();

        // Ten candidate codes, at least twenty normal pulses per code.
        ton_override_enable = 1'b1;
        for (i = 0; i < 10; i = i + 1) begin
            ton_nq_cmd = candidates[i][7:0];
            repeat (20) issue_normal_pulse();
        end

        // Clip checks.
        ton_nq_cmd = 8'd0;
        repeat (2) issue_normal_pulse();
        ton_nq_cmd = 8'd255;
        repeat (2) issue_normal_pulse();

        // Q-high command changes: first, middle, and last portions.
        issue_changed_pulse(8'd46, 8'd32, 0);
        issue_changed_pulse(8'd32, 8'd54, 16);
        issue_changed_pulse(8'd54, 8'd28, 52);

        // Q-low first-tick change.
        ton_nq_cmd = 8'd40;
        issue_normal_pulse();
        @(negedge clk);
        ton_nq_cmd = 8'd48;
        issue_normal_pulse();

        // Override enable/disable boundary.
        ton_nq_cmd = 8'd28;
        ton_override_enable = 1'b0;
        issue_normal_pulse();
        ton_override_enable = 1'b1;
        issue_normal_pulse();

        // OCP coincident with an already-registered Ton reset.
        ton_nq_cmd = 8'd28;
        wait_low_ready();
        @(negedge clk);
        set_pulse = 1'b1;
        @(negedge clk);
        set_pulse = 1'b0;
        wait (ton_reset === 1'b1);
        @(negedge clk);
        ocp = 1'b1;
        @(negedge clk);
        ocp = 1'b0;
        wait (Q === 1'b0);

        // Set and reset on the same legal set boundary: reset must win.
        wait_low_ready();
        @(negedge clk);
        set_pulse = 1'b1;
        ocp = 1'b1;
        @(negedge clk);
        if (Q !== 1'b0) begin
            set_reset_priority_violation =
                set_reset_priority_violation + 1;
            record_failure(8);
        end
        set_pulse = 1'b0;
        ocp = 1'b0;

        // Dense legal set: implemented shortest Q-low interval is 21 clocks.
        ton_nq_cmd = 8'd28;
        wait_low_ready();
        @(negedge clk);
        set_pulse = 1'b1;
        wait (Q === 1'b1);
        wait (Q === 1'b0);
        wait (Q === 1'b1);
        @(negedge clk);
        set_pulse = 1'b0;
        wait (Q === 1'b0);

        // Reset truncation is classified separately from normal Ton width.
        ton_nq_cmd = 8'd54;
        wait_low_ready();
        @(negedge clk);
        set_pulse = 1'b1;
        @(negedge clk);
        set_pulse = 1'b0;
        wait (Q === 1'b1);
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b1;
        #0.001;
        if ((Q !== 1'b0) || (ton_nq_latched !== 8'd46)) begin
            coverage_error = coverage_error + 1;
            record_failure(10);
        end
        reset_truncated_count = reset_truncated_count + 1;
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // Deterministic random commands and mid-pulse updates.
        ton_override_enable = 1'b1;
        for (i = 0; i < 50; i = i + 1) begin
            ton_nq_cmd = $urandom(seed);
            wait_low_ready();
            @(negedge clk);
            set_pulse = 1'b1;
            @(negedge clk);
            set_pulse = 1'b0;
            wait (Q === 1'b1);
            delay_ticks = $urandom(seed) % 12;
            repeat (delay_ticks) @(posedge clk);
            @(negedge clk);
            ton_nq_cmd = $urandom(seed);
            wait (Q === 1'b0);
        end

        repeat (4) @(posedge clk);
        for (i = 0; i < 10; i = i + 1) begin
            if (code_pulse_count[i] < 20) begin
                coverage_error = coverage_error + 1;
                record_failure(11);
            end
        end
        if (ocp_truncated_count < 1) begin
            coverage_error = coverage_error + 1;
            record_failure(12);
        end
        if (reset_truncated_count < 1) begin
            coverage_error = coverage_error + 1;
            record_failure(13);
        end

        $fwrite(summary_fd, "metric,value\n");
        $fwrite(summary_fd, "normal_pulse_count,%0d\n",
                normal_pulse_count);
        $fwrite(summary_fd, "ocp_truncated_count,%0d\n",
                ocp_truncated_count);
        $fwrite(summary_fd, "reset_truncated_count,%0d\n",
                reset_truncated_count);
        $fwrite(summary_fd, "normal_pulse_width_mismatch,%0d\n",
                normal_pulse_width_mismatch);
        $fwrite(summary_fd, "midpulse_retiming_count,%0d\n",
                midpulse_retiming_count);
        $fwrite(summary_fd, "latch_boundary_error,%0d\n",
                latch_boundary_error);
        $fwrite(summary_fd, "clip_error,%0d\n", clip_error);
        $fwrite(summary_fd, "ocp_priority_violation,%0d\n",
                ocp_priority_violation);
        $fwrite(summary_fd, "minimum_q_low_violation,%0d\n",
                minimum_q_low_violation);
        $fwrite(summary_fd, "set_reset_priority_violation,%0d\n",
                set_reset_priority_violation);
        $fwrite(summary_fd, "unexpected_truncation_count,%0d\n",
                unexpected_truncation_count);
        $fwrite(summary_fd, "unknown_count,%0d\n", unknown_count);
        $fwrite(summary_fd, "coverage_error,%0d\n", coverage_error);
        $fwrite(summary_fd, "first_failure_tick,%0d\n",
                first_failure_tick);
        $fwrite(summary_fd, "first_failure_code,%0d\n",
                first_failure_code);
        for (i = 0; i < 10; i = i + 1)
            $fwrite(summary_fd, "normal_pulses_nq_%0d,%0d\n",
                    candidates[i], code_pulse_count[i]);
        $fclose(pulse_fd);
        $fclose(summary_fd);

        $display("NORMAL_PULSE_WIDTH_MISMATCH=%0d",
                 normal_pulse_width_mismatch);
        $display("MIDPULSE_RETIMING_COUNT=%0d",
                 midpulse_retiming_count);
        $display("LATCH_BOUNDARY_ERROR=%0d", latch_boundary_error);
        $display("CLIP_ERROR=%0d", clip_error);
        $display("OCP_PRIORITY_VIOLATION=%0d", ocp_priority_violation);
        $display("MINIMUM_Q_LOW_VIOLATION=%0d",
                 minimum_q_low_violation);
        $display("UNKNOWN_COUNT=%0d", unknown_count);

        if ((normal_pulse_width_mismatch != 0) ||
            (midpulse_retiming_count != 0) ||
            (latch_boundary_error != 0) ||
            (clip_error != 0) ||
            (ocp_priority_violation != 0) ||
            (minimum_q_low_violation != 0) ||
            (set_reset_priority_violation != 0) ||
            (unexpected_truncation_count != 0) ||
            (unknown_count != 0) ||
            (coverage_error != 0))
            $fatal(1, "TON_CMD_UNIT_PASS=0 first_tick=%0d code=%0d",
                   first_failure_tick, first_failure_code);
        else begin
            $display("TON_CMD_UNIT_PASS=1");
            $finish;
        end
    end
endmodule
