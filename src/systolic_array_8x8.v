// ============================================================
// File:        src/systolic_array_8x8.v
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: 8x8 systolic array — weight-stationary dataflow
//              Each PE performs INT8 * INT8 → INT32 MAC
//              Output is 8 partial sums (one per column)
//
// Dataflow:
//   - Weights: preloaded column-by-column, stay in PE
//   - Inputs:  flow left-to-right, 8 cycles per tile
//   - Sums:    accumulate top-to-bottom
//   - Output:  8 partial sums (8 cycles latency)
//
// Cell count: ~1,800 cells in SG13G2
// Timing:     ~5 ns critical path @ 100 MHz target
// ============================================================

`default_nettype none

module systolic_array_8x8 #(
    parameter WIDTH = 8,
    parameter ARRAY_DIM = 8
)(
    input  wire                       clk,
    input  wire                       rst_n,

    // Weight loading (one column at a time, broadcast)
    input  wire [WIDTH-1:0]           weight_in   [0:ARRAY_DIM-1],
    input  wire                       weight_load,

    // Data input (top row of PEs)
    input  wire [WIDTH-1:0]           data_in     [0:ARRAY_DIM-1],
    input  wire                       data_valid,
    input  wire                       data_start,

    // Data output (rightmost column)
    output wire [WIDTH-1:0]           data_out    [0:ARRAY_DIM-1],
    output wire                       data_valid_out [0:ARRAY_DIM-1],

    // Sum input (top, zero)
    input  wire [31:0]                sum_in      [0:ARRAY_DIM-1],

    // Sum output (bottom — final 8 outputs)
    output wire [31:0]                sum_out     [0:ARRAY_DIM-1],
    output wire                       sum_valid   [0:ARRAY_DIM-1]
);

    // =========================================================
    // Internal mesh wires
    // =========================================================
    wire [WIDTH-1:0] pe_data   [0:ARRAY_DIM-1][0:ARRAY_DIM-1];
    wire             pe_valid  [0:ARRAY_DIM-1][0:ARRAY_DIM-1];
    wire [31:0]      pe_sum    [0:ARRAY_DIM-1][0:ARRAY_DIM-1];

    // =========================================================
    // Generate PE array
    // =========================================================
    genvar i, j;
    generate
        for (i = 0; i < ARRAY_DIM; i = i + 1) begin : row
            for (j = 0; j < ARRAY_DIM; j = j + 1) begin : col
                wire [WIDTH-1:0] d_in, d_out;
                wire             v_in, v_out;
                wire [31:0]      s_in, s_out;

                // Data flow: left → right
                if (j == 0) begin : g_data_in
                    assign d_in = data_in[i];
                    assign v_in = data_valid;
                end else begin : g_data_in
                    assign d_in = pe_data[i][j-1];
                    assign v_in = pe_valid[i][j-1];
                end

                // Sum flow: top → bottom
                if (i == 0) begin : g_sum_in
                    assign s_in = sum_in[j];
                end else begin : g_sum_in
                    assign s_in = pe_sum[i-1][j];
                end

                // PE instance
                pe #(.WIDTH(WIDTH)) u_pe (
                    .clk            (clk),
                    .rst_n          (rst_n),
                    .en             (1'b1),
                    .weight_in      (weight_in[j]),  // broadcast column weight
                    .weight_load    (weight_load),
                    .data_in        (d_in),
                    .data_valid_in  (v_in),
                    .data_out       (d_out),
                    .data_valid_out (v_out),
                    .sum_in         (s_in),
                    .sum_out        (s_out),
                    .flush          (1'b0)
                );

                // Wire outputs
                assign pe_data[i][j]  = d_out;
                assign pe_valid[i][j] = v_out;
                assign pe_sum[i][j]   = s_out;
            end
        end
    endgenerate

    // =========================================================
    // Top-level output
    // =========================================================
    for (i = 0; i < ARRAY_DIM; i = i + 1) begin : output_assign
        assign data_out[i]      = pe_data[i][ARRAY_DIM-1];
        assign data_valid_out[i] = pe_valid[i][ARRAY_DIM-1];
        assign sum_out[i]       = pe_sum[ARRAY_DIM-1][i];
        // sum_valid is data_valid delayed by ARRAY_DIM cycles
        assign sum_valid[i]     = pe_valid[ARRAY_DIM-1][i];
    end

endmodule

`resetall
