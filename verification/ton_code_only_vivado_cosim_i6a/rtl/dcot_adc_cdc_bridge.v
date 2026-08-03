`timescale 1ns / 1ps

// Frozen bundled-data CDC from the validated Vivado three-ADC design.
module dcot_adc_cdc_bridge #(
    parameter integer BUS_WIDTH = 28
) (
    input  wire                 ctrl_clk,
    input  wire                 ctrl_rst,
    input  wire                 adc_sample_valid,
    input  wire [BUS_WIDTH-1:0] adc_data,
    output reg                  ctrl_sample_valid,
    output reg  [BUS_WIDTH-1:0] ctrl_data
);
    reg valid_meta;
    reg valid_sync;
    reg valid_sync_d;

    always @(posedge ctrl_clk or posedge ctrl_rst) begin
        if (ctrl_rst) begin
            valid_meta        <= 1'b0;
            valid_sync        <= 1'b0;
            valid_sync_d      <= 1'b0;
            ctrl_sample_valid <= 1'b0;
            ctrl_data         <= {BUS_WIDTH{1'b0}};
        end else begin
            valid_meta        <= adc_sample_valid;
            valid_sync        <= valid_meta;
            valid_sync_d      <= valid_sync;
            ctrl_sample_valid <= valid_sync & ~valid_sync_d;

            if (valid_sync & ~valid_sync_d)
                ctrl_data <= adc_data;
        end
    end
endmodule
