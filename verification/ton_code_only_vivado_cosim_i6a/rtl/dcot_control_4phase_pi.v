`timescale 1ns / 1ps

// Frozen copy of the PI demand-ramp controller used by the two user-supplied
// Vivado models.  i6A does not tune any parameter or alter this logic.
module dcot_control_4phase_pi #(
    parameter signed [13:0] V_REF         = 14'sd3932,
    parameter signed [13:0] ERR_HIGH      = 14'sd500,
    parameter signed [13:0] ERR_LOW       = -14'sd500,
    parameter integer       KP_SHIFT      = 7,
    parameter integer       KI_NUM        = 20,
    parameter integer       PI_FRAC_BITS  = 8,
    parameter signed [23:0] PI_BIAS       = 24'sd21000,
    parameter signed [23:0] PI_INT_MIN    = 24'sd0,
    parameter signed [23:0] PI_INT_MAX    = 24'sd65535,
    parameter integer       IAVE_SHIFT    = 0,
    parameter integer       IAVE_DIV_SHIFT = 2,
    parameter        [22:0] VTH1          = 23'd2000000,
    parameter        [22:0] VTH2          = 23'd1500000,
    parameter        [22:0] VTH3          = 23'd1000000,
    parameter        [22:0] VTH4          = 23'd500000
) (
    input  wire                    clk,
    input  wire                    rst,
    input  wire signed [13:0]      V_FB,
    input  wire signed [13:0]      iave,
    input  wire        [2:0]       state,
    output reg                     Vtr1,
    output reg                     Vtr2,
    output reg                     Vtr3,
    output reg                     Vtr4,
    output reg  signed [13:0]      Ve_r,
    output reg  signed [10:0]      Verr_r,
    output reg  signed [22:0]      Ving_r,
    output reg  signed [16:0]      iramp_r,
    output reg  signed [16:0]      k_iramp_r,
    output wire signed [23:0]      pi_integral_mon
);
    localparam [2:0] S0 = 3'd0;
    localparam [2:0] S1 = 3'd1;
    localparam [2:0] S2 = 3'd2;
    localparam [2:0] S3 = 3'd3;
    localparam [2:0] S4 = 3'd4;

    wire signed [13:0] Ve_w;
    reg  signed [10:0] Verr_w;
    wire signed [23:0] verr_ext_w;
    wire signed [23:0] p_term_w;
    wire signed [23:0] iave_ext_w;
    wire signed [23:0] iave_term_w;
    wire signed [31:0] integral_cmd_w;
    wire signed [32:0] iramp_calc_w;
    reg  signed [16:0] iramp_clamped_w;
    reg  signed [31:0] pi_integral_acc_r;
    wire signed [31:0] integral_delta_w;
    wire signed [31:0] integral_candidate_w;
    wire signed [31:0] integral_min_q_w;
    wire signed [31:0] integral_max_q_w;
    wire signed [31:0] integral_bias_q_w;
    wire signed [22:0] Ving_w;
    reg clear_Ving;

    assign Ve_w = V_REF - V_FB;

    always @* begin
        if (Ve_r > ERR_HIGH)
            Verr_w = ERR_HIGH[10:0];
        else if (Ve_r < ERR_LOW)
            Verr_w = ERR_LOW[10:0];
        else
            Verr_w = Ve_r[10:0];
    end

    assign verr_ext_w = {{13{Verr_r[10]}}, Verr_r};
    assign p_term_w = verr_ext_w <<< KP_SHIFT;
    assign iave_ext_w = {{10{iave[13]}}, iave};
    assign iave_term_w = (iave_ext_w <<< IAVE_SHIFT) >>> IAVE_DIV_SHIFT;
    assign integral_cmd_w = pi_integral_acc_r >>> PI_FRAC_BITS;
    assign iramp_calc_w = $signed({integral_cmd_w[31], integral_cmd_w})
                        + $signed({{9{p_term_w[23]}}, p_term_w})
                        - $signed({{9{iave_term_w[23]}}, iave_term_w});

    always @* begin
        if (iramp_calc_w <= 33'sd0)
            iramp_clamped_w = 17'sd0;
        else if (iramp_calc_w >= 33'sd65535)
            iramp_clamped_w = 17'sd65535;
        else
            iramp_clamped_w = iramp_calc_w[16:0];
    end

    assign integral_delta_w = $signed(Verr_r) * $signed(KI_NUM);
    assign integral_candidate_w = pi_integral_acc_r + integral_delta_w;
    assign integral_min_q_w = $signed({{8{PI_INT_MIN[23]}}, PI_INT_MIN})
                            <<< PI_FRAC_BITS;
    assign integral_max_q_w = $signed({{8{PI_INT_MAX[23]}}, PI_INT_MAX})
                            <<< PI_FRAC_BITS;
    assign integral_bias_q_w = $signed({{8{PI_BIAS[23]}}, PI_BIAS})
                             <<< PI_FRAC_BITS;
    assign pi_integral_mon = integral_cmd_w[23:0];

    always @(posedge clk or posedge rst) begin
        if (rst)
            pi_integral_acc_r <= integral_bias_q_w;
        else if (state == S4) begin
            if ((iramp_calc_w >= 33'sd65535 && Verr_r > 0) ||
                (iramp_calc_w <= 33'sd0 && Verr_r < 0))
                pi_integral_acc_r <= pi_integral_acc_r;
            else if (integral_candidate_w > integral_max_q_w)
                pi_integral_acc_r <= integral_max_q_w;
            else if (integral_candidate_w < integral_min_q_w)
                pi_integral_acc_r <= integral_min_q_w;
            else
                pi_integral_acc_r <= integral_candidate_w;
        end
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            Ve_r <= 14'sd0;
        else if (state == S0)
            Ve_r <= Ve_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            Verr_r <= 11'sd0;
        else if (state == S1)
            Verr_r <= Verr_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            iramp_r <= 17'sd0;
        else if (state == S2)
            iramp_r <= iramp_clamped_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            k_iramp_r <= 17'sd0;
        else if (state == S3)
            k_iramp_r <= iramp_r;
    end

    assign Ving_w = Ving_r + {{6{k_iramp_r[16]}}, k_iramp_r};

    always @(posedge clk or posedge rst) begin
        if (rst || clear_Ving)
            Ving_r <= 23'sd0;
        else if (state == S4)
            Ving_r <= Ving_w;
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            Vtr1       <= 1'b0;
            Vtr2       <= 1'b0;
            Vtr3       <= 1'b0;
            Vtr4       <= 1'b0;
            clear_Ving <= 1'b0;
        end else begin
            Vtr1       <= (Ving_r >= $signed(VTH1));
            Vtr2       <= (Ving_r >= $signed(VTH2));
            Vtr3       <= (Ving_r >= $signed(VTH3));
            Vtr4       <= (Ving_r >= $signed(VTH4));
            clear_Ving <= (Ving_r >= $signed(VTH1));
        end
    end
endmodule
