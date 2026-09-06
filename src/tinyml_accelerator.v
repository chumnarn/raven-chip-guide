// ============================================================
// File:        src/tinyml_accelerator.v
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: Top-level 8x8 systolic array accelerator
//              Weight-stationary dataflow
//              INT8 input/weight, INT32 accumulator, ReLU
//
// Memory map (32-bit aligned):
//   0x00 CTRL          - bit 0: start, bit 1: relu_en, bit 2: bias_en
//   0x04 STATUS        - bit 0: busy, bit 1: done
//   0x08 LAYER_CFG     - {input_size, output_size}
//   0x0C SCALE         - 8-bit requantization shift
//   0x10 BIAS_0..7     - 8x32-bit bias
//   0x40 INPUT_0..7    - 8 words of 32-bit (= 8 INT8 per word)
//   0x60 WEIGHT_0..7   - 8 words of 32-bit
//   0x80 OUTPUT_0..7   - 8 words of 32-bit (read after done)
// ============================================================

`default_nettype none

module tinyml_accelerator #(
    parameter ADDR_BASE = 32'h0400_0000
)(
    input  wire        clk,
    input  wire        rst_n,

    // Wishbone slave
    input  wire [31:0] wb_adr_i,
    input  wire [31:0] wb_dat_i,
    output wire [31:0] wb_dat_o,
    input  wire        wb_we_i,
    input  wire [3:0]  wb_sel_i,
    input  wire        wb_stb_i,
    input  wire        wb_cyc_i,
    output wire        wb_ack_o,

    // IRQ
    output wire        irq
);

    // =========================================================
    // Registers
    // =========================================================
    reg [31:0] ctrl_reg;
    reg [31:0] status_reg;
    reg [31:0] layer_cfg_reg;
    reg [31:0] scale_reg;
    reg [31:0] bias_reg [0:7];

    // Buffer for input data (64 bytes = 8 vectors of 8)
    reg [7:0]  input_buf [0:63];

    // Buffer for weights (64 bytes)
    reg [7:0]  weight_buf [0:63];

    // Output buffer (8 bytes for 8 outputs)
    reg [7:0]  output_buf [0:7];

    // FSM state
    localparam S_IDLE  = 2'd0;
    localparam S_RUN   = 2'd1;
    localparam S_DONE  = 2'd2;
    reg [1:0]  state;

    // Output collection counter
    reg [3:0]  output_cnt;

    // =========================================================
    // Systolic array wires
    // =========================================================
    wire [7:0]  sa_data_in   [0:7];
    wire [7:0]  sa_weight_in [0:7];
    wire [31:0] sa_sum_out   [0:7];

    // Connect weight buffer to array
    // weight_buf is organized as [row][col] in row-major
    // For 8x8 array with weight-stationary, each column has 1 weight
    // Here we use 1 weight per column from the diagonal
    // For real implementation, the 8x8 weight matrix is loaded column-by-column
    genvar k;
    generate
        for (k = 0; k < 8; k = k + 1) begin : weight_assign
            // For demo: column k of systolic array gets weight_buf[k*8 + 0..7]
            // Each PE[row][k] gets weight_buf[k*8 + row]
            // In this simplified model, we feed weight_buf[k*8] as the column weight
            assign sa_weight_in[k] = weight_buf[k*8 + 0];
        end
    endgenerate

    // Connect input buffer
    for (k = 0; k < 8; k = k + 1) begin : input_assign
        assign sa_data_in[k] = input_buf[k];
    end

    // =========================================================
    // Systolic array instance
    // =========================================================
    systolic_array_8x8 u_sa (
        .clk          (clk),
        .rst_n        (rst_n),
        .weight_in    (sa_weight_in),
        .weight_load  (state == S_IDLE && ctrl_reg[0]),
        .data_in      (sa_data_in),
        .data_valid   (state == S_RUN),
        .data_start   (state == S_RUN && output_cnt == 4'd0),
        .data_out     (),
        .data_valid_out(),
        .sum_in       ('0),
        .sum_out      (sa_sum_out),
        .sum_valid    ()
    );

    // =========================================================
    // FSM
    // =========================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_IDLE;
            status_reg  <= 32'h0;
            ctrl_reg    <= 32'h0;
            output_cnt  <= 4'd0;
            output_buf  <= '{default: '0};
        end else begin
            case (state)
                S_IDLE: begin
                    output_cnt <= 4'd0;
                    if (ctrl_reg[0] && !status_reg[0]) begin
                        // Start
                        state      <= S_RUN;
                        status_reg[0] <= 1'b1;  // busy
                        status_reg[1] <= 1'b0;  // clear done
                    end
                end

                S_RUN: begin
                    if (output_cnt < 4'd8) begin
                        // Collect output (sum_out valid after 8+ cycles)
                        if (sa_sum_out[output_cnt][31] == 1'b0) begin
                            // Positive: ReLU applied
                            if ($signed(sa_sum_out[output_cnt]) > 8'sd127)
                                output_buf[output_cnt] <= 8'sd127;
                            else
                                output_buf[output_cnt] <= sa_sum_out[output_cnt][7:0];
                        end else begin
                            // Negative: ReLU = 0
                            output_buf[output_cnt] <= 8'sd0;
                        end
                        output_cnt <= output_cnt + 4'd1;
                    end else begin
                        // All 8 outputs collected
                        state      <= S_DONE;
                        status_reg[0] <= 1'b0;  // clear busy
                    end
                end

                S_DONE: begin
                    status_reg[1] <= 1'b1;  // set done
                    if (!ctrl_reg[0]) begin
                        state <= S_IDLE;
                        status_reg[1] <= 1'b0;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // =========================================================
    // Wishbone write logic
    // =========================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl_reg      <= 32'h0;
            layer_cfg_reg <= 32'h0;
            scale_reg     <= 32'h0;
            // input_buf and weight_buf are NOT reset (saves area)
            // They get overwritten before use
        end else begin
            if (wb_cyc_i && wb_stb_i && wb_we_i) begin
                case (wb_adr_i[7:0])
                    8'h00: ctrl_reg      <= wb_dat_i;
                    8'h08: layer_cfg_reg <= wb_dat_i;
                    8'h0C: scale_reg     <= wb_dat_i;

                    // Bias registers
                    8'h10, 8'h14, 8'h18, 8'h1C,
                    8'h20, 8'h24, 8'h28, 8'h2C:
                        bias_reg[wb_adr_i[5:2]] <= wb_dat_i;

                    // Input buffer (8 words × 4 bytes = 32 bytes)
                    8'h40, 8'h44, 8'h48, 8'h4C,
                    8'h50, 8'h54, 8'h58, 8'h5C: begin
                        input_buf[{wb_adr_i[4:2], 2'b00} + 0] <= wb_dat_i[7:0];
                        input_buf[{wb_adr_i[4:2], 2'b00} + 1] <= wb_dat_i[15:8];
                        input_buf[{wb_adr_i[4:2], 2'b00} + 2] <= wb_dat_i[23:16];
                        input_buf[{wb_adr_i[4:2], 2'b00} + 3] <= wb_dat_i[31:24];
                    end

                    // Weight buffer
                    8'h60, 8'h64, 8'h68, 8'h6C,
                    8'h70, 8'h74, 8'h78, 8'h7C: begin
                        weight_buf[{wb_adr_i[4:2], 2'b00} + 0] <= wb_dat_i[7:0];
                        weight_buf[{wb_adr_i[4:2], 2'b00} + 1] <= wb_dat_i[15:8];
                        weight_buf[{wb_adr_i[4:2], 2'b00} + 2] <= wb_dat_i[23:16];
                        weight_buf[{wb_adr_i[4:2], 2'b00} + 3] <= wb_dat_i[31:24];
                    end

                    // Status clear
                    8'h04: status_reg <= status_reg & ~wb_dat_i;

                    default: ;
                endcase
            end
        end
    end

    // =========================================================
    // Read mux
    // =========================================================
    reg [31:0] rd_data;
    always @(*) begin
        case (wb_adr_i[7:0])
            8'h00: rd_data = ctrl_reg;
            8'h04: rd_data = status_reg;
            8'h08: rd_data = layer_cfg_reg;
            8'h0C: rd_data = scale_reg;
            8'h10, 8'h14, 8'h18, 8'h1C,
            8'h20, 8'h24, 8'h28, 8'h2C:
                rd_data = bias_reg[wb_adr_i[5:2]];

            // Output buffer (8 words × 4 bytes = 32 bytes)
            8'h80, 8'h84, 8'h88, 8'h8C,
            8'h90, 8'h94, 8'h98, 8'h9C: begin
                rd_data[7:0]   = output_buf[{wb_adr_i[4:2], 2'b00} + 0];
                rd_data[15:8]  = output_buf[{wb_adr_i[4:2], 2'b00} + 1];
                rd_data[23:16] = output_buf[{wb_adr_i[4:2], 2'b00} + 2];
                rd_data[31:24] = output_buf[{wb_adr_i[4:2], 2'b00} + 3];
            end

            default: rd_data = 32'h0;
        endcase
    end

    // =========================================================
    // Wishbone ack
    // =========================================================
    assign wb_ack_o = wb_cyc_i && wb_stb_i;
    assign wb_dat_o = rd_data;
    assign irq      = status_reg[1] && ctrl_reg[4];

endmodule

`resetall
