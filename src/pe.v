// ============================================================
// File:        src/pe.v
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: Processing Element (PE) of 8x8 systolic array
//              Performs: output = input * weight + sum_in
//              Stores weight in register (weight-stationary)
//
// Cell count: ~28 cells in SG13G2
// ============================================================

`default_nettype none

module pe #(
    parameter WIDTH = 8,
    parameter ACC_WIDTH = 32
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire                   en,

    // Weight interface (broadcast)
    input  wire [WIDTH-1:0]       weight_in,
    input  wire                   weight_load,

    // Data flow interface (left ↔ right)
    input  wire [WIDTH-1:0]       data_in,
    input  wire                   data_valid_in,
    output wire [WIDTH-1:0]       data_out,
    output wire                   data_valid_out,

    // Sum flow interface (top ↔ bottom)
    input  wire [ACC_WIDTH-1:0]   sum_in,
    output wire [ACC_WIDTH-1:0]   sum_out,

    // Control
    input  wire                   flush
);

    // =========================================================
    // Registers
    // =========================================================
    reg [WIDTH-1:0]     weight_reg;
    reg [WIDTH-1:0]     data_skid;
    reg                 valid_reg;
    reg [ACC_WIDTH-1:0] sum_reg;

    // =========================================================
    // Multiplier + Adder
    // =========================================================
    wire [2*WIDTH-1:0]  product;
    wire [ACC_WIDTH-1:0] sum_next;

    assign product  = $signed(data_in) * $signed(weight_reg);
    assign sum_next = sum_reg + $signed(product);

    // =========================================================
    // Sequential logic
    // =========================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            weight_reg  <= {WIDTH{1'b0}};
            data_skid   <= {WIDTH{1'b0}};
            valid_reg   <= 1'b0;
            sum_reg     <= {ACC_WIDTH{1'b0}};
        end else begin
            // Weight load (one-time per tile)
            if (weight_load) begin
                weight_reg <= weight_in;
            end

            // Data flow
            if (flush) begin
                valid_reg <= 1'b0;
            end else if (en) begin
                data_skid <= data_in;
                valid_reg <= data_valid_in;
                sum_reg   <= sum_in + $signed(product);
            end
        end
    end

    // =========================================================
    // Outputs
    // =========================================================
    assign data_out       = data_skid;
    assign data_valid_out = valid_reg;
    assign sum_out        = sum_reg;

endmodule

`resetall
