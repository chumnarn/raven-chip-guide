# Custom Peripheral Guide
## เพิ่ม IP ใหม่เข้า PicoSoC (PicoRV32) — บน IHP SG13G2

> **บริบท:** เพิ่ม custom IP block (AES-128, SHA-256, ADC controller, ฯลฯ) เข้า SoC
> ของ Efabless Raven แล้ว harden ใหม่บน IHP SG13G2

---

## 1. PicoSoC Architecture Review

### 1.1 Block Diagram

```
              ┌──────────────────────────────────┐
              │         PicoRV32 (CPU)           │
              │                                  │
              │    Wishbone Master (32-bit)      │
              │    + IRQ input (3 lines)         │
              └────────────┬─────────────────────┘
                           │
                           ▼
              ┌──────────────────────────────────┐
              │    PicoSoC Address Decoder       │
              │    + Wishbone interconnect       │
              │                                  │
              │    (ใน picosoc.v)                 │
              └────────────┬─────────────────────┘
                           │
        ┌──────────┬────────┴────────┬──────────┐
        ▼          ▼                 ▼          ▼
    ┌───────┐  ┌───────┐         ┌───────┐  ┌────────┐
    │ SRAM  │  │  UART │         │ GPIO  │  │ Custom │
    │ 32 KB │  │       │         │ 16-ch │  │   ⭐   │
    └───────┘  └───────┘         └───────┘  └────────┘
```

### 1.2 Default Memory Map

```verilog
// picosoc.v (default)
parameter [31:0] STACKADDR = 32'h0000_8000;  // top of SRAM
parameter [31:0] PROGADDR_RESET = 32'h0010_0000;  // boot from flash

// Address space allocation
32'h0000_0000 - 32'h0000_7FFF : SRAM (32 KB)        → 0x00000000
32'h0001_0000 - 32'h000F_FFFF : SPI Flash (XIP)    → 0x00100000
32'h0002_0000 - 32'h0002_0007 : UART (2 regs)      → 0x00200000
32'h0003_0000 - 32'h0003_0040 : GPIO (16+ctrl)      → 0x00300000
32'h0004_0000 - 32'h07FF_FFFF : *** AVAILABLE ***   → 0x00400000+
```

**พื้นที่ 0x00400000-0x07FFFFFF** = **16 MB** สำหรับ custom peripherals

---

## 2. Wishbone B4 Protocol

### 2.1 Signals

**Master → Slave:**
| Signal | Width | คำอธิบาย |
|---|---|---|
| `wb_adr_i` | 32 | Address |
| `wb_dat_i` | 32 | Write data |
| `wb_we_i` | 1 | Write enable (1 = write, 0 = read) |
| `wb_sel_i` | 4 | Byte enable (bit mask) |
| `wb_stb_i` | 1 | Strobe (transaction start) |
| `wb_cyc_i` | 1 | Cycle valid |

**Slave → Master:**
| Signal | Width | คำอธิบาย |
|---|---|---|
| `wb_dat_o` | 32 | Read data |
| `wb_ack_o` | 1 | Acknowledge (transaction complete) |
| `wb_err_o` | 1 | Error (optional) |
| `wb_rty_o` | 1 | Retry (optional) |
| `wb_stall_o` | 1 | Stall (optional) |

### 2.2 Classic Standard (ที่ PicoSoC ใช้)

```verilog
// Master: assert cyc + stb, wait for ack
// Single cycle (no wait state)
cyc=1, stb=1, adr=ADDR, we=WE, dat=WRITE_DATA
    ... wait ...
ack=1, dat=READ_DATA  // 1 cycle later
cyc=0, stb=0
```

---

## 3. Custom Peripheral Skeleton

### 3.1 Basic Template (Wishbone Slave)

```verilog
// custom_peripheral.v
module custom_peripheral #(
    parameter ADDR_WIDTH = 8,        // 256 byte address space
    parameter NB_CORES   = 1
)(
    input  wire         clk,
    input  wire         rst_n,
    
    // Wishbone slave
    input  wire [31:0]  wb_adr_i,
    input  wire [31:0]  wb_dat_i,
    output wire [31:0]  wb_dat_o,
    input  wire         wb_we_i,
    input  wire [3:0]   wb_sel_i,
    input  wire         wb_stb_i,
    input  wire         wb_cyc_i,
    output wire         wb_ack_o,
    
    // IRQ output
    output wire         irq,
    
    // External (optional)
    output wire [3:0]   debug_led
);

    // =========================================================
    // 1. Address decode (only respond to our slot)
    // =========================================================
    wire addr_match = wb_cyc_i && wb_stb_i && 
                      (wb_adr_i[31:8] == MY_BASE_ADDR[31:8]);
    
    // Or simpler: trust picosoc's decoder
    wire cs = wb_stb_i;  // already decoded upstream
    
    // =========================================================
    // 2. Register file
    // =========================================================
    reg [31:0] ctrl_reg;
    reg [31:0] status_reg;
    reg [31:0] data_in_reg [0:3];
    reg [31:0] data_out_reg [0:3];
    reg [31:0] key_reg [0:3];        // for crypto
    reg [31:0] result_reg [0:3];
    reg [31:0] state_reg;            // FSM state
    
    // =========================================================
    // 3. Write logic
    // =========================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl_reg  <= 32'h0;
            state_reg <= 32'h0;
            // ...
        end else begin
            if (cs && wb_we_i) begin
                case (wb_adr_i[7:0])
                    8'h00: begin  // CTRL
                        if (wb_sel_i[0]) ctrl_reg[7:0]   <= wb_dat_i[7:0];
                        if (wb_sel_i[1]) ctrl_reg[15:8]  <= wb_dat_i[15:8];
                        if (wb_sel_i[2]) ctrl_reg[23:16] <= wb_dat_i[23:16];
                        if (wb_sel_i[3]) ctrl_reg[31:24] <= wb_dat_i[31:24];
                    end
                    8'h04: data_in_reg[0] <= wb_dat_i;  // DATA_IN0
                    8'h08: data_in_reg[1] <= wb_dat_i;  // DATA_IN1
                    8'h0C: data_in_reg[2] <= wb_dat_i;  // DATA_IN2
                    8'h10: data_in_reg[3] <= wb_dat_i;  // DATA_IN3
                    8'h14: key_reg[0] <= wb_dat_i;      // KEY0
                    8'h18: key_reg[1] <= wb_dat_i;      // KEY1
                    // ... etc
                endcase
            end
        end
    end
    
    // =========================================================
    // 4. Read logic
    // =========================================================
    reg [31:0] rd_data;
    always @(*) begin
        case (wb_adr_i[7:0])
            8'h00:    rd_data = ctrl_reg;
            8'h04:    rd_data = status_reg;
            8'h20:    rd_data = result_reg[0];
            8'h24:    rd_data = result_reg[1];
            8'h28:    rd_data = result_reg[2];
            8'h2C:    rd_data = result_reg[3];
            default:  rd_data = 32'h0;
        endcase
    end
    
    // =========================================================
    // 5. Ack generation (combinational or registered)
    // =========================================================
    assign wb_ack_o = cs;  // single-cycle ack
    assign wb_dat_o = rd_data;
    
    // =========================================================
    // 6. Core algorithm (FSM + datapath)
    // =========================================================
    // ... your logic here ...
    
    // =========================================================
    // 7. IRQ generation
    // =========================================================
    assign irq = status_reg[0];  // done flag
    
    // =========================================================
    // 8. Debug
    // =========================================================
    assign debug_led = state_reg[3:0];

endmodule
```

### 3.2 Memory Map ตัวอย่าง

```
Offset  Register           Description
0x00    CTRL               Control: start, mode, soft_reset
0x04    STATUS             Status: busy, done, error
0x08    DATA_IN_0          Input data word 0
0x0C    DATA_IN_1          Input data word 1
0x10    DATA_IN_2          Input data word 2
0x14    DATA_IN_3          Input data word 3
0x18    KEY_0              Key/IV word 0
0x1C    KEY_1              Key/IV word 1
0x20    KEY_2              Key/IV word 2
0x24    KEY_3              Key/IV word 3
0x28    RESULT_0           Output data word 0
0x2C    RESULT_1           Output data word 1
0x30    RESULT_2           Output data word 2
0x34    RESULT_3           Output data word 3
0x38    IRQ_EN             Interrupt enable
0x3C    IRQ_STS            Interrupt status (write 1 to clear)
```

---

## 4. Integrate into PicoSoC

### 4.1 แก้ `picosoc.v`

```verilog
// picosoc.v (modify)
module picosoc #(
    // ... existing parameters
    parameter [0:0] ENABLE_CUSTOM = 1'b1
)(
    // ... existing ports
);

    // ... existing wires
    
    // =========================================================
    // Add custom peripheral bus
    // =========================================================
    wire [31:0] custom_adr;
    wire [31:0] custom_dat_mosi;   // master out, slave in
    wire [31:0] custom_dat_miso;   // master in, slave out
    wire        custom_we;
    wire [3:0]  custom_sel;
    wire        custom_stb;
    wire        custom_cyc;
    wire        custom_ack;
    wire        custom_irq;
    
    // =========================================================
    // Wishbone interconnect (modified)
    // =========================================================
    picosoc_interconnect u_interconnect (
        .clk(clk),
        .rst_n(rst_n),
        // Master
        .master_adr_i   (cpu_adr),
        .master_dat_i   (cpu_dat_o),
        .master_dat_o   (cpu_dat_i),
        .master_we_i    (cpu_we),
        .master_sel_i   (cpu_sel),
        .master_stb_i   (cpu_stb),
        .master_cyc_i   (cpu_cyc),
        .master_ack_o   (cpu_ack),
        // Slaves
        .ram_adr_o      (ram_adr),
        .ram_dat_o      (ram_dat_i),
        .ram_dat_i      (ram_dat_o),
        .ram_we_o       (ram_we),
        .ram_sel_o      (ram_sel),
        .ram_stb_o      (ram_stb),
        .ram_cyc_o      (ram_cyc),
        .ram_ack_i      (ram_ack),
        
        .uart_*_o (...),  // UART
        
        .gpio_*_o (...),  // GPIO
        
        .custom_adr_o    (custom_adr),
        .custom_dat_o    (custom_dat_mosi),
        .custom_dat_i    (custom_dat_miso),
        .custom_we_o     (custom_we),
        .custom_sel_o    (custom_sel),
        .custom_stb_o    (custom_stb),
        .custom_cyc_o    (custom_cyc),
        .custom_ack_i    (custom_ack)
    );
    
    // =========================================================
    // Instantiate custom peripheral
    // =========================================================
    custom_peripheral u_custom (
        .clk        (clk),
        .rst_n      (rst_n),
        .wb_adr_i   (custom_adr),
        .wb_dat_i   (custom_dat_mosi),
        .wb_dat_o   (custom_dat_miso),
        .wb_we_i    (custom_we),
        .wb_sel_i   (custom_sel),
        .wb_stb_i   (custom_stb),
        .wb_cyc_i   (custom_cyc),
        .wb_ack_o   (custom_ack),
        .irq        (custom_irq)
    );

endmodule
```

### 4.2 แก้ `picosoc_interconnect.v`

```verilog
// picosoc_interconnect.v
module picosoc_interconnect (
    // ... ports
);
    
    // Address decode
    reg ram_sel, uart_sel, gpio_sel, custom_sel;
    
    always @(*) begin
        ram_sel    = 1'b0;
        uart_sel   = 1'b0;
        gpio_sel   = 1'b0;
        custom_sel = 1'b0;
        
        if (master_adr_i[31:28] == 4'h0) begin
            if (master_adr_i[27] == 1'b0)
                ram_sel = 1'b1;  // 0x0000_0000 - 0x07FF_FFFF → SRAM
            else
                custom_sel = 1'b1;  // 0x0800_0000+ → custom
        end else if (master_adr_i[31:24] == 8'h01) begin
            uart_sel = 1'b1;   // 0x01xx_xxxx
        end else if (master_adr_i[31:24] == 8'h02) begin
            // ...
        end
        // ... more decode
    end
    
    // Mux to slaves
    assign ram_adr_o   = master_adr_i;
    assign ram_dat_o   = master_dat_i;
    assign ram_we_o    = master_we_i;
    assign ram_sel_o   = master_sel_i;
    assign ram_stb_o   = ram_sel   && master_stb_i;
    assign ram_cyc_o   = ram_sel   && master_cyc_i;
    
    assign custom_adr_o  = master_adr_i;
    assign custom_dat_o  = master_dat_i;
    assign custom_we_o   = master_we_i;
    assign custom_sel_o  = master_sel_i;
    assign custom_stb_o  = custom_sel && master_stb_i;
    assign custom_cyc_o  = custom_sel && master_cyc_i;
    
    // Mux from slaves
    assign master_dat_o  = ram_sel    ? ram_dat_i    :
                           custom_sel ? custom_dat_i :
                           32'h0;
    assign master_ack_o  = ram_sel    ? ram_ack_i    :
                           custom_sel ? custom_ack_i  :
                           1'b0;

endmodule
```

---

## 5. Example: AES-128 Peripheral

### 5.1 Specification

- **Block size:** 128 bits (4 × 32-bit words)
- **Key size:** 128 bits
- **Throughput:** 1 block / N cycles (depends on implementation)
- **API:** Memory-mapped via Wishbone
- **IRQ:** `done` flag

### 5.2 Memory Map

```
0x04_0000  CTRL            bit 0 = start, bit 1 = decrypt_mode
0x04_0004  STATUS          bit 0 = busy, bit 1 = done
0x04_0008  PLAINTEXT_0     input block word 0
0x04_000C  PLAINTEXT_1     input block word 1
0x04_0010  PLAINTEXT_2     input block word 2
0x04_0014  PLAINTEXT_3     input block word 3
0x04_0018  KEY_0           key word 0
0x04_001C  KEY_1           key word 1
0x04_0020  KEY_2           key word 2
0x04_0024  KEY_3           key word 3
0x04_0028  CIPHERTEXT_0    output word 0 (after done)
0x04_002C  CIPHERTEXT_1    output word 1
0x04_0030  CIPHERTEXT_2    output word 2
0x04_0034  CIPHERTEXT_3    output word 3
```

### 5.3 RTL Skeleton (Verilog)

```verilog
// aes128_peripheral.v
module aes128_peripheral #(
    parameter ADDR_BASE = 32'h0400_0000
)(
    input  wire         clk,
    input  wire         rst_n,
    
    // Wishbone slave
    input  wire [31:0]  wb_adr_i,
    input  wire [31:0]  wb_dat_i,
    output wire [31:0]  wb_dat_o,
    input  wire         wb_we_i,
    input  wire [3:0]   wb_sel_i,
    input  wire         wb_stb_i,
    input  wire         wb_cyc_i,
    output wire         wb_ack_o,
    
    // IRQ
    output wire         irq
);

    // =========================================================
    // Registers
    // =========================================================
    reg [31:0] ctrl_reg;
    reg [31:0] status_reg;
    reg [127:0] plaintext_reg;
    reg [127:0] key_reg;
    reg [127:0] ciphertext_reg;
    
    // =========================================================
    // AES core
    // =========================================================
    reg         aes_busy;
    reg [3:0]   round_cnt;
    reg [127:0] state_reg;
    reg [127:0] round_key_reg [0:10];
    
    // Instantiate AES core
    aes128_core u_aes (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (ctrl_reg[0] & ~aes_busy),
        .decrypt    (ctrl_reg[1]),
        .plaintext  (plaintext_reg),
        .key        (key_reg),
        .ciphertext (ciphertext_reg),
        .busy       (aes_busy),
        .round      (round_cnt)
    );
    
    // =========================================================
    // Write logic
    // =========================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl_reg     <= 32'h0;
            plaintext_reg <= 128'h0;
            key_reg      <= 128'h0;
            status_reg   <= 32'h0;
            aes_busy     <= 1'b0;
        end else begin
            if (wb_cyc_i && wb_stb_i && wb_we_i) begin
                case (wb_adr_i[7:0])
                    8'h00: ctrl_reg <= wb_dat_i;
                    8'h08: plaintext_reg[31:0]   <= wb_dat_i;
                    8'h0C: plaintext_reg[63:32]  <= wb_dat_i;
                    8'h10: plaintext_reg[95:64]  <= wb_dat_i;
                    8'h14: plaintext_reg[127:96] <= wb_dat_i;
                    8'h18: key_reg[31:0]   <= wb_dat_i;
                    8'h1C: key_reg[63:32]  <= wb_dat_i;
                    8'h20: key_reg[95:64]  <= wb_dat_i;
                    8'h24: key_reg[127:96] <= wb_dat_i;
                    8'h04: status_reg[0] <= 1'b0;  // clear done
                    default: ;
                endcase
            end
            
            if (aes_busy) begin
                status_reg[0] <= 1'b0;  // clear done when starting
            end
            
            if (~aes_busy & ctrl_reg[0] & ~status_reg[0]) begin
                // operation just finished
                status_reg[0] <= 1'b1;  // set done
                ctrl_reg[0]   <= 1'b0;  // clear start
            end
        end
    end
    
    // =========================================================
    // Read logic
    // =========================================================
    reg [31:0] rd_data;
    always @(*) begin
        case (wb_adr_i[7:0])
            8'h00: rd_data = ctrl_reg;
            8'h04: rd_data = status_reg;
            8'h28: rd_data = ciphertext_reg[31:0];
            8'h2C: rd_data = ciphertext_reg[63:32];
            8'h30: rd_data = ciphertext_reg[95:64];
            8'h34: rd_data = ciphertext_reg[127:96];
            default: rd_data = 32'h0;
        endcase
    end
    
    // =========================================================
    // Wishbone ack
    // =========================================================
    assign wb_ack_o = wb_cyc_i && wb_stb_i;
    assign wb_dat_o = rd_data;
    
    // =========================================================
    // IRQ
    // =========================================================
    assign irq = status_reg[0] & ctrl_reg[4];  // done & enabled
    
endmodule
```

### 5.4 AES-128 Core (ตัวอย่างง่ายๆ)

```verilog
// aes128_core.v
// Simplified AES-128 (encrypt only, key schedule in pre-round)
module aes128_core (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,
    input  wire         decrypt,
    input  wire [127:0] plaintext,
    input  wire [127:0] key,
    output reg  [127:0] ciphertext,
    output reg          busy,
    output reg  [3:0]   round
);

    // State
    reg [127:0] state;
    reg [127:0] round_key [0:10];
    reg [3:0]   round_cnt;
    reg         running;
    
    // S-Box (lookup table)
    function [7:0] sbox;
        input [7:0] in;
        begin
            case (in)
                8'h00: sbox = 8'h63;
                8'h01: sbox = 8'h7c;
                // ... full S-Box
                default: sbox = 8'h00;
            endcase
        end
    endfunction
    
    // Operations
    wire [127:0] state_after_subbytes;
    wire [127:0] state_after_shiftrows;
    wire [127:0] state_after_mixcolumns;
    wire [127:0] state_after_addroundkey;
    
    // ... AES operations
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            running   <= 1'b0;
            round_cnt <= 4'h0;
            busy      <= 1'b0;
        end else if (start & ~running) begin
            // Initialize
            state <= plaintext ^ round_key[0];
            round_cnt <= 4'h1;
            running <= 1'b1;
            busy <= 1'b1;
        end else if (running) begin
            // One round per cycle
            state <= state_after_addroundkey;
            round_cnt <= round_cnt + 1'b1;
            
            if (round_cnt == 4'hA) begin
                // Last round (no MixColumns)
                ciphertext <= state_after_addroundkey;
                running <= 1'b0;
                busy <= 1'b0;
            end
        end
    end

endmodule
```

### 5.5 Firmware Test (C)

```c
// aes_test.c
#include <stdint.h>
#include <stdio.h>

// Memory-mapped registers
#define AES_CTRL     (*(volatile uint32_t *)0x04000000)
#define AES_STATUS   (*(volatile uint32_t *)0x04000004)
#define AES_PT0      (*(volatile uint32_t *)0x04000008)
#define AES_PT1      (*(volatile uint32_t *)0x0400000C)
#define AES_PT2      (*(volatile uint32_t *)0x04000010)
#define AES_PT3      (*(volatile uint32_t *)0x04000014)
#define AES_KEY0     (*(volatile uint32_t *)0x04000018)
#define AES_KEY1     (*(volatile uint32_t *)0x0400001C)
#define AES_KEY2     (*(volatile uint32_t *)0x04000020)
#define AES_KEY3     (*(volatile uint32_t *)0x04000024)
#define AES_CT0      (*(volatile uint32_t *)0x04000028)
#define AES_CT1      (*(volatile uint32_t *)0x0400002C)
#define AES_CT2      (*(volatile uint32_t *)0x04000030)
#define AES_CT3      (*(volatile uint32_t *)0x04000034)

void aes_encrypt_block(uint32_t pt[4], uint32_t key[4], uint32_t ct[4]) {
    // Load plaintext
    AES_PT0 = pt[0];
    AES_PT1 = pt[1];
    AES_PT2 = pt[2];
    AES_PT3 = pt[3];
    
    // Load key
    AES_KEY0 = key[0];
    AES_KEY1 = key[1];
    AES_KEY2 = key[2];
    AES_KEY3 = key[3];
    
    // Start encryption
    AES_CTRL = 0x1;  // start
    
    // Wait for done
    while (!(AES_STATUS & 0x1));
    
    // Read ciphertext
    ct[0] = AES_CT0;
    ct[1] = AES_CT1;
    ct[2] = AES_CT2;
    ct[3] = AES_CT3;
}

int main() {
    // NIST test vector (FIPS-197)
    uint32_t pt[4] = { 0x3243f6a8, 0x885a308d, 0x313198a2, 0xe0370734 };
    uint32_t key[4] = { 0x2b7e1516, 0x28aed2a6, 0xabf71588, 0x09cf4f3c };
    uint32_t ct[4];
    
    aes_encrypt_block(pt, key, ct);
    
    // Expected: 0x3925841d, 0x02dc09fb, 0xdc118597, 0x196a0b32
    printf("CT: %08x %08x %08x %08x\n", ct[0], ct[1], ct[2], ct[3]);
    
    return 0;
}
```

### 5.6 Simulation Test (C++ / Verilator)

```cpp
// tb_aes_peripheral.cpp
#include "Vcustom_peripheral.h"
#include "verilated.h"
#include <iostream>
#include <cassert>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vcustom_peripheral* dut = new Vcustom_peripheral;
    
    dut->clk = 0;
    dut->rst_n = 0;
    dut->eval();
    dut->rst_n = 1;
    
    // Write plaintext
    dut->wb_adr_i = 0x08; dut->wb_dat_i = 0x3243f6a8;
    dut->wb_we_i = 1; dut->wb_stb_i = 1; dut->wb_cyc_i = 1;
    dut->wb_sel_i = 0xF; dut->eval();
    dut->clk = 1; dut->eval();
    dut->wb_stb_i = 0; dut->wb_cyc_i = 0;
    
    // ... etc
    
    delete dut;
    return 0;
}
```

---

## 6. Area & Timing Estimates (Raven + Custom IP)

### 6.1 Baseline (Raven เดิม)

| Component | Cells | Area (mm²) |
|---|---|---|
| PicoRV32 | 2,500 | 0.16 |
| PicoSoC | 500 | 0.03 |
| UART, SPI, GPIO | 800 | 0.05 |
| Raven peripherals | 600 | 0.04 |
| SRAM (32 KB) | 1,000 | 0.20 |
| **Total** | **~5,400** | **~0.48** |

### 6.2 Adding Custom IP

| Custom IP | Cell count | Area (mm²) | New total |
|---|---|---|---|
| **AES-128** | ~2,000 | ~0.13 | ~0.61 |
| **AES-128 + SHA-256** | ~3,500 | ~0.23 | ~0.71 |
| **FFT 256-pt** | ~5,000 | ~0.33 | ~0.81 |
| **TinyML INT8** | ~8,000 | ~0.53 | ~1.01 |
| **Multi-channel SAR ADC** | ~300 (digital) | ~0.10 (analog) | ~0.58 |
| **PLL (integer-N)** | ~200 (digital) | ~0.05 (analog) | ~0.53 |

**ถ้า +AES-128:**
- Total area ≈ 0.61 mm² → ใช้ shuttle 1.0×1.0 mm
- Die area = 1.0×1.0 mm (fits standard IHP slot)

**ถ้า +AES + FFT:**
- Total ≈ 0.81 mm² → ใช้ shuttle 1.5×1.5 mm (ถ้ามี)
- หรือ optimize FFT

---

## 7. Integration Checklist

### 7.1 RTL Layer

- [ ] Custom peripheral compiled (Verilator)
- [ ] Custom peripheral lint clean
- [ ] Custom peripheral self-test pass
- [ ] Wishbone conformance
- [ ] No latch inferred
- [ ] All FF have reset

### 7.2 Integration Layer

- [ ] Address decoder updated in `picosoc_interconnect.v`
- [ ] IRQ routing updated (if needed)
- [ ] Top-level wrapper instantiates both
- [ ] No address conflict (overlap with SRAM/Flash/UART/GPIO)

### 7.3 Firmware Layer

- [ ] C header สำหรับ custom peripheral
- [ ] Driver function (init, write, read)
- [ ] Test program
- [ ] Verify บน simulator (RISC-V spike)
- [ ] Verify บน gate-level simulation

### 7.4 ASIC Layer

- [ ] Synthesis run
- [ ] DRC pass
- [ ] LVS pass
- [ ] Antenna pass
- [ ] STA pass
- [ ] Gate-level sim pass (with custom peripheral)

---

## 8. Common Pitfalls

### 8.1 Address Conflict

**อาการ:** Write ไป peripheral หนึ่งไปอีกอัน

**สาเหตุ:** Address decoder ไม่ครอบคลุม

**แก้:**
```verilog
// ตรวจ address map ก่อน
casez (master_adr_i)
    32'b0000_????_????_????: ram_sel = 1'b1;  // 16 MB
    32'b0001_????_????_????: flash_sel = 1'b1;
    32'b0010_????_????_????: uart_sel = 1'b1;
    32'b0011_????_????_????: gpio_sel = 1'b1;
    32'b0100_????_????_????: custom_sel = 1'b1;  // ★
    default: no_sel = 1'b1;
endcase
```

### 8.2 Wishbone Stall

**อาการ:** CPU ค้าง

**สาเหตุ:** Slave ไม่ ack

**แก้:**
```verilog
// เช็คว่า ack ถูก generate
assign wb_ack_o = wb_cyc_i && wb_stb_i;  // single-cycle
```

### 8.3 Byte Enable

**อาการ:** เขียน 8-bit แต่ register เปลี่ยนทั้ง 32-bit

**แก้:**
```verilog
// ใช้ wb_sel_i
if (wb_sel_i[0]) reg[7:0]   <= wb_dat_i[7:0];
if (wb_sel_i[1]) reg[15:8]  <= wb_dat_i[15:8];
if (wb_sel_i[2]) reg[23:16] <= wb_dat_i[23:16];
if (wb_sel_i[3]) reg[31:24] <= wb_dat_i[31:24];
```

### 8.4 IRQ Storm

**อาการ:** Interrupt ทุก cycle

**สาเหตุ:** Status register ไม่ clear

**แก้:**
```verilog
// write 1 to clear
if (cs && wb_we_i && wb_adr_i == ADDR_STATUS)
    status_reg <= status_reg & ~wb_dat_i;  // W1C
```

---

## 9. References

| Resource | URL |
|---|---|
| Wishbone B4 spec | https://opencores.org/projects/wishbone |
| PicoRV32 (picosoc) | https://github.com/cliffordwolf/picorv32 |
| OpenCores IPs | https://opencores.org |
| Efabless IP catalog | https://efabless.com/marketplace |
| AES IP reference | https://github.com/kokke/tiny-AES-c |
| SHA-256 IP | various (github search) |
| Verilator | https://verilator.org |

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*เนื้อหาสำหรับ IHP Open MPW + Raven + Custom Peripheral*
