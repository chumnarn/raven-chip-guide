// ============================================================
// File:        src/raven.v
// Project:     Raven — PicoSoC / PicoRV32 ASIC Implementation
// PDK:         IHP SG13G2 (130 nm SiGe BiCMOS)
// Description: Top-level wrapper ที่รวม PicoSoC + peripherals
//              ของ Efabless Raven chip
//
// หมายเหตุ:
//   - Verilog-2001 style (synthesizable + behavioral memory)
//   - ไฟล์นี้เป็น **template** ที่อ้างอิงจาก
//     https://github.com/efabless/raven-picorv32
//   - ตัว RTL ต้นฉบับอยู่ใน efabless IP catalog (ต้อง login)
//     เพื่อเอาไป synthesize จริง คุณควรใช้ไฟล์จาก IP catalog
//     หรือ reverse-engineer จาก testbench ใน repo
// ============================================================

`default_nettype none

module raven #(
    parameter [0:0]  ENABLE_PCPI     = 1'b0,
    parameter [0:0]  ENABLE_MUL      = 1'b1,
    parameter [0:0]  ENABLE_DIV      = 1'b1,
    parameter [0:0]  ENABLE_FAST_MUL = 1'b0,
    parameter [0:0]  ENABLE_IRQ      = 1'b1,
    parameter        CLK_FREQ_HZ     = 100_000_000,
    parameter        NR_GPIOS        = 16
)(
    // ----------- External clock & reset -----------
    input  wire                  clk_ext,
    input  wire                  rst_n,

    // ----------- GPIO (16-ch, programmable) -----------
    inout  wire [NR_GPIOS-1:0]   gpio,

    // ----------- Analog -----------
    input  wire [1:0]            adc_in,        // analog inputs
    output wire                  dac_out,       // analog output
    output wire                  cmp_out,       // comparator output
    input  wire                  vptat,         // temp sensor (PTAT voltage)

    // ----------- SPI flash (off-chip) -----------
    output wire                  flash_cs_n,
    output wire                  flash_clk,
    inout  wire [3:0]            flash_io,

    // ----------- UART -----------
    output wire                  uart_tx,
    input  wire                  uart_rx,

    // ----------- External IRQs -----------
    input  wire [3:0]            irq_ext,

    // ----------- Power & test -----------
    input  wire                  vdd_core,
    input  wire                  vdd_io,
    input  wire                  vss,
    input  wire                  test_mode,
    input  wire                  scan_enable
);

    // =========================================================
    // 1. Clock generation
    // =========================================================
    wire clk_int;
    wire rc_osc_100k;
    wire pll_locked;
    wire sel_pll;

    // 100 kHz internal RC oscillator (low-power)
    rc_osc_100k u_rcosc (
        .enable    (1'b1),
        .clk_out   (rc_osc_100k)
    );

    // Programmable clock source
    clock_gen #(
        .IN_FREQ_HZ  (CLK_FREQ_HZ),
        .OUT_FREQ_HZ (CLK_FREQ_HZ)
    ) u_clkgen (
        .clk_ext_in   (clk_ext),
        .rc_osc_in    (rc_osc_100k),
        .sel_pll      (sel_pll),
        .clk_out      (clk_int),
        .locked       (pll_locked)
    );

    // =========================================================
    // 2. Reset synchronizer
    // =========================================================
    wire rst_sync;
    rst_sync #(
        .STAGES (3)
    ) u_rst_sync (
        .clk    (clk_int),
        .rst_n  (rst_n & pll_locked),
        .o      (rst_sync)
    );

    // =========================================================
    // 3. PicoSoC (CPU + SoC wrapper + standard peripherals)
    // =========================================================
    wire        spimemio_flash_csb;
    wire        spimemio_flash_clk;
    wire [3:0]  spimemio_flash_io_oe;
    wire [3:0]  spimemio_flash_io_do;
    wire [3:0]  spimemio_flash_io_di;

    picosoc #(
        .ENABLE_PCPI      (ENABLE_PCPI),
        .ENABLE_MUL       (ENABLE_MUL),
        .ENABLE_DIV       (ENABLE_DIV),
        .ENABLE_FAST_MUL  (ENABLE_FAST_MUL),
        .ENABLE_IRQ       (ENABLE_IRQ),
        .NR_GPIOS         (NR_GPIOS),
        .PROGADDR_RESET   (32'h0010_0000),  // boot from SRAM/Flash
        .STACKADDR        (32'h0000_8000),
        .SRAM_BASE        (32'h0000_0000),
        .SRAM_SIZE        (32'h0000_8000)   // 32 KB
    ) u_soc (
        .clk           (clk_int),
        .rst_n         (rst_sync),

        // SoC-internal GPIO
        .gpio_in       (gpio_in_int),
        .gpio_out      (gpio_out_int),
        .gpio_dir      (gpio_dir_int),
        .gpio_outenb   (gpio_outenb_int),

        // SPI flash
        .flash_csb     (spimemio_flash_csb),
        .flash_clk     (spimemio_flash_clk),
        .flash_io_oe   (spimemio_flash_io_oe),
        .flash_io_do   (spimemio_flash_io_do),
        .flash_io_di   (spimemio_flash_io_di),

        // UART
        .uart_tx       (uart_tx),
        .uart_rx       (uart_rx),

        // IRQs
        .irq           (irq_ext),
        .irq_7         (ot_alarm_int)        // OT alarm → IRQ7

`ifdef ENABLE_TRACE
        , .trace_valid  (trace_valid)
        , .trace_data   (trace_data)
`endif
    );

    // =========================================================
    // 4. GPIO controller (programmable function + IRQ)
    // =========================================================
    wire [NR_GPIOS-1:0] gpio_in_int;
    wire [NR_GPIOS-1:0] gpio_out_int;
    wire [NR_GPIOS-1:0] gpio_dir_int;
    wire [NR_GPIOS-1:0] gpio_outenb_int;

    genvar gi;
    generate
        for (gi = 0; gi < NR_GPIOS; gi = gi + 1) begin : gpio_bidir
            // input pad
            gpio_in_int[gi] = gpio[gi];

            // output pad (tristate)
            if (gpio_outenb_int[gi])
                assign gpio[gi] = gpio_out_int[gi];
            else
                assign gpio[gi] = 1'bz;
        end
    endgenerate

    // =========================================================
    // 5. SPI flash IO buffer
    // =========================================================
    assign flash_cs_n  = spimemio_flash_csb;
    assign flash_clk   = spimemio_flash_clk;

    genvar fi;
    generate
        for (fi = 0; fi < 4; fi = fi + 1) begin : flash_io_bidir
            if (spimemio_flash_io_oe[fi])
                assign flash_io[fi] = spimemio_flash_io_do[fi];
            else
                assign flash_io[fi] = 1'bz;

            assign spimemio_flash_io_di[fi] = flash_io[fi];
        end
    endgenerate

    // =========================================================
    // 6. Analog glue (SAR ADC + DAC + comparator)
    // =========================================================
    wire [9:0] adc0_data;
    wire [9:0] adc1_data;
    wire [7:0] dac_data;
    wire       ot_alarm_int;

    sar_adc #(
        .N          (10),
        .CLK_FREQ   (CLK_FREQ_HZ),
        .SAMP_FREQ  (1_000_000)        // 1 MS/s
    ) u_adc0 (
        .clk      (clk_int),
        .rst_n    (rst_sync),
        .vin      (adc_in[0]),
        .dout     (adc0_data),
        .ready    ()
    );

    sar_adc #(
        .N          (10),
        .CLK_FREQ   (CLK_FREQ_HZ),
        .SAMP_FREQ  (1_000_000)
    ) u_adc1 (
        .clk      (clk_int),
        .rst_n    (rst_sync),
        .vin      (adc_in[1]),
        .dout     (adc1_data),
        .ready    ()
    );

    r2r_dac #(.N(8)) u_dac (
        .d       (dac_data),
        .vout    (dac_out)
    );

    analog_cmp u_cmp (
        .a       (adc_in[0]),
        .b       (adc_in[1]),
        .out     (cmp_out)
    );

    // =========================================================
    // 7. Over-temperature alarm
    // =========================================================
    ot_alarm #(
        .THRESHOLD_MV  (850)        // ตัวอย่าง: 125 °C
    ) u_ot (
        .vptat   (vptat),
        .clk     (clk_int),
        .rst_n   (rst_sync),
        .alarm   (ot_alarm_int)
    );

    // =========================================================
    // 8. Test mode / scan (DFT hook)
    // =========================================================
    // TODO: ใส่ scan chain / DFT ตามต้องการ
    // ปัจจุบัน test_mode + scan_enable เป็น input เฉยๆ

    // =========================================================
    // 9. Power intent
    // =========================================================
    // - vdd_core : internal logic (1.2 V nominal for SG13G2)
    // - vdd_io   : I/O pads (1.5 / 1.8 / 2.5 / 3.3 V selectable)
    // Level shifters อยู่ใน pad cells (จัดการโดย LibreLane padring)

endmodule

`resetall
