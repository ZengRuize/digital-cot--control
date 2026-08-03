`timescale 1ns / 1fs

module tb_disabled_logic_equivalence;
    localparam integer TARGET_CYCLES = 12000;
    localparam real HALF_CLK_NS = 1000.0 / 480.0;

    reg clk;
    reg rst;
    reg signed [13:0] V_FB;
    reg signed [13:0] iL1;
    reg signed [13:0] iL2;
    reg signed [13:0] iL3;
    reg signed [13:0] iL4;
    reg ton_override_enable;
    reg [7:0] ton_nq_cmd;

    wire q1_a, q2_a, q3_a, q4_a;
    wire signed [13:0] iave_a;
    wire [2:0] state_a;
    wire signed [22:0] accumulator_a;
    wire signed [23:0] pi_integral_a;
    wire signed [10:0] pi_error_a;
    wire signed [16:0] pi_iramp_a;

    wire q1_b, q2_b, q3_b, q4_b;
    wire signed [13:0] iave_b;
    wire [2:0] state_b;
    wire signed [22:0] accumulator_b;
    wire signed [23:0] pi_integral_b;
    wire signed [10:0] pi_error_b;
    wire signed [16:0] pi_iramp_b;
    wire [7:0] ton_cmd_clipped_b;
    wire [7:0] ton_latched1_b;
    wire [7:0] ton_latched2_b;
    wire [7:0] ton_latched3_b;
    wire [7:0] ton_latched4_b;
    wire [15:0] ton_counter1_b;
    wire [15:0] ton_counter2_b;
    wire [15:0] ton_counter3_b;
    wire [15:0] ton_counter4_b;

    wire [3:0] q_bus_a = {q4_a, q3_a, q2_a, q1_a};
    wire [3:0] q_bus_b = {q4_b, q3_b, q2_b, q1_b};
    wire [3:0] vtr_bus_a = {dut_a.Vtr4, dut_a.Vtr3,
                            dut_a.Vtr2, dut_a.Vtr1};
    wire [3:0] vtr_bus_b = {dut_b.Vtr4, dut_b.Vtr3,
                            dut_b.Vtr2, dut_b.Vtr1};
    wire [3:0] set_bus_a = {dut_a.set4, dut_a.set3,
                            dut_a.set2, dut_a.set1};
    wire [3:0] set_bus_b = {dut_b.set4, dut_b.set3,
                            dut_b.set2, dut_b.set1};
    wire [3:0] ton_reset_bus_a = {dut_a.reset4, dut_a.reset3,
                                  dut_a.reset2, dut_a.reset1};
    wire [3:0] ton_reset_bus_b = {dut_b.reset4, dut_b.reset3,
                                  dut_b.reset2, dut_b.reset1};
    wire [3:0] ocp_bus_a = {dut_a.ocp4, dut_a.ocp3,
                            dut_a.ocp2, dut_a.ocp1};
    wire [3:0] ocp_bus_b = {dut_b.ocp4, dut_b.ocp3,
                            dut_b.ocp2, dut_b.ocp1};
    wire [3:0] pwm_reset_bus_a = {dut_a.pwm_reset4, dut_a.pwm_reset3,
                                  dut_a.pwm_reset2, dut_a.pwm_reset1};
    wire [3:0] pwm_reset_bus_b = {dut_b.pwm_reset4, dut_b.pwm_reset3,
                                  dut_b.pwm_reset2, dut_b.pwm_reset1};

    integer total_mismatch;
    integer unknown_count;
    integer checked_cycles;
    integer input_fd;
    integer summary_fd;
    integer cycle_index;
    integer seed;
    integer set_event_count;
    integer ton_reset_event_count;
    integer ocp_event_count;
    integer accepted_set_boundary_count;
    integer blocked_set_count;
    integer first_divergence_cycle;
    string first_divergence_signal;
    reg [31:0] random_word;

    dcot_4phase_top_pi_fixed_ref #(
        .V_REF(14'sd3932),
        .VTH1(23'd2000000), .VTH2(23'd1500000),
        .VTH3(23'd1000000), .VTH4(23'd500000),
        .IAVE_SHIFT(0), .IAVE_DIV_SHIFT(2),
        .KP_SHIFT(7), .KI_NUM(20), .PI_FRAC_BITS(8),
        .PI_BIAS(24'sd21000), .PULSE_TICKS(2),
        .TON_COUNT_MAX(44), .MIN_OFF_TICKS(20),
        .IL_PK_LIMIT(14'sd7175)
    ) dut_a (
        .clk(clk), .rst(rst), .V_FB(V_FB),
        .iL1(iL1), .iL2(iL2), .iL3(iL3), .iL4(iL4),
        .Q1(q1_a), .Q2(q2_a), .Q3(q3_a), .Q4(q4_a),
        .iave_mon(iave_a), .state_mon(state_a),
        .accumulator_mon(accumulator_a),
        .pi_integral_mon(pi_integral_a),
        .pi_error_mon(pi_error_a), .pi_iramp_mon(pi_iramp_a)
    );

    dcot_4phase_ton_cmd_top #(
        .V_REF(14'sd3932),
        .VTH1(23'd2000000), .VTH2(23'd1500000),
        .VTH3(23'd1000000), .VTH4(23'd500000),
        .IAVE_SHIFT(0), .IAVE_DIV_SHIFT(2),
        .KP_SHIFT(7), .KI_NUM(20), .PI_FRAC_BITS(8),
        .PI_BIAS(24'sd21000), .PULSE_TICKS(2),
        .TON_NQ_DEFAULT(8'd46), .TON_NQ_MIN(8'd28),
        .TON_NQ_MAX(8'd54), .MIN_OFF_TICKS(20),
        .IL_PK_LIMIT(14'sd7175)
    ) dut_b (
        .clk(clk), .rst(rst), .V_FB(V_FB),
        .iL1(iL1), .iL2(iL2), .iL3(iL3), .iL4(iL4),
        .ton_override_enable(ton_override_enable),
        .ton_nq_cmd(ton_nq_cmd),
        .Q1(q1_b), .Q2(q2_b), .Q3(q3_b), .Q4(q4_b),
        .iave_mon(iave_b), .state_mon(state_b),
        .accumulator_mon(accumulator_b),
        .pi_integral_mon(pi_integral_b),
        .pi_error_mon(pi_error_b), .pi_iramp_mon(pi_iramp_b),
        .ton_cmd_clipped_mon(ton_cmd_clipped_b),
        .ton_latched1_mon(ton_latched1_b),
        .ton_latched2_mon(ton_latched2_b),
        .ton_latched3_mon(ton_latched3_b),
        .ton_latched4_mon(ton_latched4_b),
        .ton_counter1_mon(ton_counter1_b),
        .ton_counter2_mon(ton_counter2_b),
        .ton_counter3_mon(ton_counter3_b),
        .ton_counter4_mon(ton_counter4_b)
    );

    task automatic record_mismatch(input string signal_name);
        begin
            total_mismatch = total_mismatch + 1;
            if (first_divergence_cycle < 0) begin
                first_divergence_cycle = checked_cycles;
                first_divergence_signal = signal_name;
            end
        end
    endtask

    task automatic compare_registered_state;
        begin
            if (q_bus_a !== q_bus_b)
                record_mismatch("Q");
            if (state_a !== state_b)
                record_mismatch("state");
            if (iave_a !== iave_b)
                record_mismatch("iave");
            if (accumulator_a !== accumulator_b)
                record_mismatch("accumulator");
            if (vtr_bus_a !== vtr_bus_b)
                record_mismatch("Vtr");
            if (set_bus_a !== set_bus_b)
                record_mismatch("set");
            if (ton_reset_bus_a !== ton_reset_bus_b)
                record_mismatch("ton_reset");
            if (ocp_bus_a !== ocp_bus_b)
                record_mismatch("ocp");
            if (pwm_reset_bus_a !== pwm_reset_bus_b)
                record_mismatch("pwm_reset");
            if (pi_integral_a !== pi_integral_b)
                record_mismatch("pi_integral");
            if (pi_error_a !== pi_error_b)
                record_mismatch("pi_error");
            if (pi_iramp_a !== pi_iramp_b)
                record_mismatch("pi_iramp");
            if (dut_a.u_pwm1.off_counter !== dut_b.u_pwm1.off_counter)
                record_mismatch("off_counter1");
            if (dut_a.u_pwm2.off_counter !== dut_b.u_pwm2.off_counter)
                record_mismatch("off_counter2");
            if (dut_a.u_pwm3.off_counter !== dut_b.u_pwm3.off_counter)
                record_mismatch("off_counter3");
            if (dut_a.u_pwm4.off_counter !== dut_b.u_pwm4.off_counter)
                record_mismatch("off_counter4");
            if ($isunknown({q_bus_a, q_bus_b, state_a, state_b,
                            iave_a, iave_b, accumulator_a, accumulator_b,
                            vtr_bus_a, vtr_bus_b, set_bus_a, set_bus_b,
                            ton_reset_bus_a, ton_reset_bus_b,
                            ocp_bus_a, ocp_bus_b,
                            pwm_reset_bus_a, pwm_reset_bus_b,
                            pi_integral_a, pi_integral_b,
                            pi_error_a, pi_error_b,
                            pi_iramp_a, pi_iramp_b,
                            ton_cmd_clipped_b,
                            ton_latched1_b, ton_latched2_b,
                            ton_latched3_b, ton_latched4_b,
                            ton_counter1_b, ton_counter2_b,
                            ton_counter3_b, ton_counter4_b,
                            dut_a.u_pwm1.off_counter,
                            dut_a.u_pwm2.off_counter,
                            dut_a.u_pwm3.off_counter,
                            dut_a.u_pwm4.off_counter,
                            dut_b.u_pwm1.off_counter,
                            dut_b.u_pwm2.off_counter,
                            dut_b.u_pwm3.off_counter,
                            dut_b.u_pwm4.off_counter}))
                unknown_count = unknown_count + 1;
        end
    endtask

    always begin
        #(HALF_CLK_NS) clk = ~clk;
    end

    always @(posedge clk) begin
        #0.001;
        if (!rst) begin
            checked_cycles = checked_cycles + 1;
            compare_registered_state();
            if (set_bus_a != 4'b0000)
                set_event_count = set_event_count + 1;
            if (ton_reset_bus_a != 4'b0000)
                ton_reset_event_count = ton_reset_event_count + 1;
            if (ocp_bus_a != 4'b0000)
                ocp_event_count = ocp_event_count + 1;
            if ((set_bus_a[0] &&
                 (dut_a.u_pwm1.off_counter >= 20)) ||
                (set_bus_a[1] &&
                 (dut_a.u_pwm2.off_counter >= 20)) ||
                (set_bus_a[2] &&
                 (dut_a.u_pwm3.off_counter >= 20)) ||
                (set_bus_a[3] &&
                 (dut_a.u_pwm4.off_counter >= 20)))
                accepted_set_boundary_count =
                    accepted_set_boundary_count + 1;
            if ((set_bus_a[0] &&
                 (dut_a.u_pwm1.off_counter < 20)) ||
                (set_bus_a[1] &&
                 (dut_a.u_pwm2.off_counter < 20)) ||
                (set_bus_a[2] &&
                 (dut_a.u_pwm3.off_counter < 20)) ||
                (set_bus_a[3] &&
                 (dut_a.u_pwm4.off_counter < 20)))
                blocked_set_count = blocked_set_count + 1;
        end
    end

    initial begin
        clk = 1'b0;
        rst = 1'b0;
        V_FB = 14'sd3932;
        iL1 = 14'sd2000;
        iL2 = 14'sd2000;
        iL3 = 14'sd2000;
        iL4 = 14'sd2000;
        ton_override_enable = 1'b0;
        ton_nq_cmd = 8'd28;
        total_mismatch = 0;
        unknown_count = 0;
        checked_cycles = 0;
        set_event_count = 0;
        ton_reset_event_count = 0;
        ocp_event_count = 0;
        accepted_set_boundary_count = 0;
        blocked_set_count = 0;
        first_divergence_cycle = -1;
        first_divergence_signal = "NONE";
        seed = 32'h6A12_0001;

        input_fd = $fopen("disabled_logic_inputs.csv", "w");
        summary_fd = $fopen("disabled_logic_summary.csv", "w");
        if ((input_fd == 0) || (summary_fd == 0))
            $fatal(1, "Unable to create disabled-equivalence CSV evidence");
        $fwrite(input_fd,
                "cycle,V_FB,iL1,iL2,iL3,iL4,override_enable,ton_nq_cmd\n");

        #0.100;
        rst = 1'b1;
        repeat (8) @(negedge clk);
        rst = 1'b0;

        for (cycle_index = 0;
             cycle_index < TARGET_CYCLES;
             cycle_index = cycle_index + 1) begin
            @(negedge clk);
            random_word = $urandom(seed);

            // Directed high-demand windows create dense scheduler events.
            if ((cycle_index >= 400 && cycle_index < 1800) ||
                (cycle_index >= 6000 && cycle_index < 7600))
                V_FB = 14'sd3520 + (random_word % 81);
            else if ((cycle_index >= 3000 && cycle_index < 4100) ||
                     (cycle_index >= 9000 && cycle_index < 10000))
                V_FB = 14'sd4100 + (random_word % 121);
            else
                V_FB = 14'sd3750 + (random_word % 401);

            random_word = $urandom(seed);
            iL1 = 14'sd1200 + (random_word % 4800);
            random_word = $urandom(seed);
            iL2 = 14'sd1200 + (random_word % 4800);
            random_word = $urandom(seed);
            iL3 = 14'sd1200 + (random_word % 4800);
            random_word = $urandom(seed);
            iL4 = 14'sd1200 + (random_word % 4800);

            // Deterministic directed OCP samples on all four phases.
            case (cycle_index)
                2200, 8200: iL1 = 14'sd7300;
                2400, 8400: iL2 = 14'sd7350;
                2600, 8600: iL3 = 14'sd7400;
                2800, 8800: iL4 = 14'sd7450;
                default: begin end
            endcase

            // The command is deliberately noisy while override is disabled.
            ton_override_enable = 1'b0;
            ton_nq_cmd = random_word[7:0];

            $fwrite(input_fd, "%0d,%0d,%0d,%0d,%0d,%0d,0,%0d\n",
                    cycle_index, V_FB, iL1, iL2, iL3, iL4,
                    ton_nq_cmd);
        end

        @(posedge clk);
        #0.010;
        $fwrite(summary_fd, "metric,value\n");
        $fwrite(summary_fd, "target_cycles,%0d\n", TARGET_CYCLES);
        $fwrite(summary_fd, "checked_cycles,%0d\n", checked_cycles);
        $fwrite(summary_fd, "input_seed,%0d\n", 32'h6A12_0001);
        $fwrite(summary_fd, "total_mismatch,%0d\n", total_mismatch);
        $fwrite(summary_fd, "unknown_count,%0d\n", unknown_count);
        $fwrite(summary_fd, "first_divergence_cycle,%0d\n",
                first_divergence_cycle);
        $fwrite(summary_fd, "first_divergence_signal,%s\n",
                first_divergence_signal);
        $fwrite(summary_fd, "set_event_count,%0d\n", set_event_count);
        $fwrite(summary_fd, "ton_reset_event_count,%0d\n",
                ton_reset_event_count);
        $fwrite(summary_fd, "ocp_event_count,%0d\n", ocp_event_count);
        $fwrite(summary_fd, "accepted_set_boundary_count,%0d\n",
                accepted_set_boundary_count);
        $fwrite(summary_fd, "blocked_set_count,%0d\n",
                blocked_set_count);
        $fclose(input_fd);
        $fclose(summary_fd);

        $display("TOTAL_MISMATCH=%0d", total_mismatch);
        $display("UNKNOWN_COUNT=%0d", unknown_count);
        $display("FIRST_DIVERGENCE=%s", first_divergence_signal);
        $display("CHECKED_CYCLES=%0d", checked_cycles);
        $display("SET_EVENT_COUNT=%0d", set_event_count);
        $display("TON_RESET_EVENT_COUNT=%0d", ton_reset_event_count);
        $display("OCP_EVENT_COUNT=%0d", ocp_event_count);
        $display("ACCEPTED_SET_BOUNDARY_COUNT=%0d",
                 accepted_set_boundary_count);
        $display("BLOCKED_SET_COUNT=%0d", blocked_set_count);

        // blocked_set_count is diagnostic only.  The frozen scheduler may
        // naturally avoid redundant set pulses during the lockout window;
        // the mandatory dense-set/min-off behavior is exercised directly
        // by tb_ton_cmd_equivalence.  Do not turn absence of a redundant
        // controller event into a false disabled-equivalence failure.
        if ((checked_cycles < TARGET_CYCLES) ||
            (total_mismatch != 0) ||
            (unknown_count != 0) ||
            (set_event_count == 0) ||
            (ton_reset_event_count == 0) ||
            (ocp_event_count == 0) ||
            (accepted_set_boundary_count == 0))
            $fatal(1, "DISABLED_LOGIC_EQUIVALENCE_PASS=0");
        else begin
            $display("DISABLED_LOGIC_EQUIVALENCE_PASS=1");
            $finish;
        end
    end
endmodule
