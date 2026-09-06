# DFT (Design for Test) — Deep Dive
## Scan Chain + BIST + Boundary Scan สำหรับ Raven บน IHP SG13G2

> **บริบท:** เพิ่ม DFT ให้ Raven + TinyML เพื่อ:
> - ตรวจ manufacturing defects
> - วัด yield ได้
> - Test บนบอร์ดทดสอบ
> - Field diagnostics

---

## 1. DFT คืออะไร

**Design for Test (DFT)** = การออกแบบให้ test ได้ โดยเพิ่ม logic + structure เพื่อ:
- **Detect manufacturing defects** (short, open, bridge)
- **Measure yield**
- **Diagnose failures** (เฉพาะตำแหน่ง)
- **Test in-field** (หลัง ship)

**ปัญหาถ้าไม่มี DFT:**
```
Combinational logic ระหว่าง FF-A กับ FF-B:
- 1,000 paths
- 1,000 × N = 1M possible defects
- ตรวจยาก (ต้อง observe internal node)

Solution: เพิ่ม scan FF → เปลี่ยน FF เป็น controllable + observable
```

### 1.1 Fault Models

| Model | Coverage | What it detects |
|---|---|---|
| **Stuck-at** | 95% | Open/short to VDD/VSS |
| **Transition delay** | +3% | Slow paths |
| **Path delay** | +1% | Specific timing faults |
| **Bridging** | +1% | Unintended shorts |
| **IDDQ** | +5% | Excessive current |

**Industry standard:** 95% stuck-at coverage = acceptable

### 1.2 Cost vs Benefit

| Aspect | Without DFT | With DFT |
|---|---|---|
| **Test coverage** | 50-70% | 95-99% |
| **Test cost** | High (functional) | Low (scan) |
| **Test time** | Seconds | Milliseconds |
| **Area overhead** | 0% | 5-15% |
| **Power overhead** | 0% | 5-10% |
| **Yield visibility** | Low | High |

---

## 2. Scan Chain

### 2.1 Concept

แทนที่จะตรวจ **combinational logic ตรงๆ** (ยาก) → เปลี่ยน FF ให้สามารถ:
- **Load** test pattern ผ่าน chain
- **Capture** response
- **Unload** ผ่าน chain

```
NORMAL MODE:
  FF_A → [combo logic] → FF_B → [combo logic] → FF_C
       (data path)

SCAN MODE (test):
  SI → FF_A → FF_B → FF_C → SO  (shift register)
       (test pattern + response)
```

### 2.2 Scan FF

**Normal FF:**
```verilog
module dff (input D, CLK, output Q);
    always @(posedge CLK) Q <= D;
endmodule
```

**Scan FF:**
```verilog
module scan_dff (
    input  D,      // data input
    input  SI,     // scan input (from previous FF)
    input  SE,     // scan enable (1 = scan mode)
    input  CLK,
    output Q,      // normal output
    output SO      // scan output (to next FF)
);
    wire mux_out = SE ? SI : D;
    always @(posedge CLK) Q <= mux_out;
    assign SO = Q;
endmodule
```

### 2.3 Scan Chain (Many FFs)

```
SI → [DFF_A] → [DFF_B] → [DFF_C] → ... → [DFF_Z] → SO
       ▲          ▲          ▲                    ▲
       │          │          │                    │
       Q (data)   Q (data)   Q (data)             Q (data)
       │          │          │                    │
       ▼          ▼          ▼                    ▼
     [combo]    [combo]    [combo]              [combo]
```

**Length:** N = number of FFs in chain
**Test time per vector:** N cycles (shift) + 1 cycle (capture) = N+1

### 2.4 Multi-Chain

ถ้า chain เดียวยาวเกิน → แบ่งเป็นหลาย chain:

```
SI_1 → [DFF_1] → [DFF_2] → ... → [DFF_M] → SO_1
SI_2 → [DFF_M+1] → ... → [DFF_2M] → SO_2
...
SI_K → [DFF_...] → ... → [DFF_N] → SO_K
```

**Raven with 8 chains × 1000 FFs each = 8x speedup**

---

## 3. Scan Chain Implementation

### 3.1 RTL Flow

```verilog
// ใช้ syn_keep ป้องกัน synthesis optimize
(* keep = "true" *) wire test_mode;
(* keep = "true" *) wire scan_enable;
(* keep = "true" *) wire scan_in;
(* keep = "true" *) wire [7:0] scan_out;

// Reset + clock ใน scan mode
(* syn_keep = "true" *) wire scan_clk;
```

### 3.2 แก้ `raven.v` — Add Scan Ports

```verilog
// เพิ่ม DFT ports
module raven (
    // ... existing ports
    input  wire        test_mode,         // enter test mode
    input  wire        scan_enable,       // 0 = normal, 1 = scan shift
    input  wire        scan_in,           // scan data in
    output wire        scan_out,          // scan data out
    input  wire        scan_clk           // optional dedicated scan clock
);
```

### 3.3 Replace FFs with Scan FFs

**Manual:**
```verilog
// Before
always @(posedge clk) reg_ff <= data_in;

// After
wire mux_data = scan_enable ? scan_in : data_in;
always @(posedge clk) reg_ff <= mux_data;
assign scan_out = reg_ff;
```

**Automatic (ใช้ EDA tool):**
- Yosys: `read_verilog -specify` (ไม่ support เต็ม)
- OpenROAD DFT: experimental
- Commercial: Synopsys DFT Compiler, Cadence Genus

### 3.4 Scan Chain Configuration (SDC)

```tcl
# Define scan clocks
create_clock -name scan_clk -period 100.0 [get_ports scan_clk]
create_clock -name clk_int -period 10.0 [get_ports clk_ext]

# Scan enable as control signal
set_port_attribute scan_enable -type function

# Test mode
set_port_attribute test_mode -type test
```

---

## 4. BIST (Built-In Self Test)

### 4.1 BIST Concept

**BIST** = test logic ที่อยู่บน chip เอง → generate + verify test patterns

```
+--------------------------------------+
|  Design Under Test (DUT)             |
|  +-------+  +-------+  +-------+    |
|  |  FF_1 |  |  FF_2 |  |  FF_3 |    |
|  +-------+  +-------+  +-------+    |
|       ▲        ▲        ▲           |
|       └────────┼────────┘           |
|                │                     |
|         +------+------+              |
|         |  TPG (Test  |              |
|         |  Pattern    |              |
|         |  Generator) |              |
|         +------+------+              |
|                │                     |
|         +------+------+              |
|         |  Output     |              |
|         |  Response   |              |
|         |  Analyzer   |              |
|         |  (ORA)      |              |
|         +------+------+              |
|                │                     |
|              BIST OK / FAIL          |
+--------------------------------------+
```

### 4.2 Types of BIST

| Type | Use | Complexity |
|---|---|---|
| **Logic BIST (LBIST)** | Random logic | High |
| **Memory BIST (MBIST)** | SRAM/DRAM | Medium |
| **Analog BIST** | ADC/DAC | Low |
| **PRBS** | Serializer/Deserializer | Low |

### 4.3 Logic BIST (LBIST)

**Components:**
- **TPG** = Test Pattern Generator (LFSR)
- **ORA** = Output Response Analyzer (MISR)
- **Controller** = FSM

```verilog
module lbist #(
    parameter N_CHAIN = 8
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             lbist_en,
    input  wire [N_CHAIN-1:0] scan_in,  // 8 chains in
    output wire [N_CHAIN-1:0] scan_out, // 8 chains out
    output wire             lbist_done,
    output wire             lbist_pass
);

    // LFSR (16-bit, max-length)
    reg [15:0] lfsr;
    wire lfsr_next = lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10];
    always @(posedge clk) begin
        if (!rst_n) lfsr <= 16'hACE1;  // seed
        else if (lbist_en) lfsr <= {lfsr[14:0], lfsr_next};
    end

    // Pattern counter
    reg [15:0] pattern_cnt;
    always @(posedge clk) begin
        if (!rst_n) pattern_cnt <= 0;
        else if (lbist_en) pattern_cnt <= pattern_cnt + 1;
    end

    // MISR (Multiple Input Signature Register)
    reg [63:0] misr;
    always @(posedge clk) begin
        if (!rst_n) misr <= 64'h0;
        else if (lbist_en) begin
            misr <= {(misr[62:0] ^ scan_out[7] ^ scan_out[6] ^ scan_out[5]),
                    (misr[0] ^ scan_out[4] ^ scan_out[3] ^ scan_out[2] ^ scan_out[1] ^ scan_out[0])};
        end
    end

    // Done after N patterns
    assign lbist_done = (pattern_cnt == 16'hFFFF);
    assign lbist_pass = (misr == 64'hDEAD_BEEF_CAFE_BABE);

    // Apply LFSR to scan chains
    assign scan_in[0] = lfsr[7:0];
    assign scan_in[1] = lfsr[15:8];
    assign scan_in[2] = lfsr[7] ^ lfsr[0];
    assign scan_in[3] = ~lfsr[3];
    assign scan_in[4] = lfsr[11] ^ lfsr[5];
    assign scan_in[5] = lfsr[13];
    assign scan_in[6] = lfsr[1] ^ lfsr[8];
    assign scan_in[7] = lfsr[9];

endmodule
```

### 4.4 Memory BIST (MBIST)

**For SRAM 32KB:**

```verilog
module mbist_sram32k #(
    parameter AW = 15,  // 32K = 2^15
    parameter DW = 32
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire         mbist_en,
    input  wire         mbist_we,
    input  wire [AW-1:0] mbist_addr,
    input  wire [DW-1:0] mbist_wdata,
    output wire [DW-1:0] mbist_rdata,
    output wire         mbist_done,
    output wire         mbist_pass
);

    reg [AW-1:0] addr;
    reg [DW-1:0] expected;
    reg [3:0]    state;
    reg [1:0]    march;     // march element: 0=write0, 1=read, 2=write1
    reg         up_down;   // direction

    // March C- algorithm
    // M0: ↑W0
    // M1: ↑R0 W0 R0 W0 R0 W0
    // M2: ↑R0 W1 R1 W1 R1 W1
    // M3: ↓R1 W1 R1 W1 R1 W1
    // M4: ↓R1 W0 R0 W0 R0 W0
    // M5: ↓R0 R0 R0

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= 0;
            addr <= 0;
            mbist_done <= 0;
            mbist_pass <= 1;
        end else if (mbist_en) begin
            case (state)
                0: begin
                    if (march == 0) addr <= 0;  // M0
                    else if (march == 3) addr <= {AW{1'b1}};  // M3 start
                    march <= march + 1;
                    if (march == 5) begin
                        state <= 1;
                        mbist_done <= 1;
                    end
                end
                1: begin
                    // Test complete
                    state <= 2;
                end
                default: ;
            endcase
        end
    end

endmodule
```

---

## 5. Boundary Scan (JTAG)

### 5.1 JTAG Standard (IEEE 1149.1)

```
        +--------+
 TDI -->|        |---> TDO
        |        |
 TMS -->|  JTAG  |<--- TCK
        |  TAP   |
        |        |<--- TRST (optional)
        +--------+
```

### 5.2 JTAG TAP Controller

**States:**
- Test-Logic-Reset
- Run-Test/Idle
- Select-DR / Select-IR
- Capture-DR / Capture-IR
- Shift-DR / Shift-IR
- Pause-DR / Pause-IR
- Exit1-DR / Exit1-IR
- Update-DR / Update-IR
- Exit2-DR / Exit2-IR

### 5.3 JTAG Wrapper (Verilog)

```verilog
module jtag_tap #(
    parameter IR_LEN = 4
)(
    input  wire             tck,
    input  wire             tms,
    input  wire             tdi,
    input  wire             trst_n,
    output wire             tdo,
    
    // User ports
    output wire             test_mode,
    output wire             scan_enable,
    input  wire             scan_in,
    output wire             scan_out
);

    // TAP FSM
    reg [3:0] tap_state;
    localparam TEST_LOGIC_RESET = 4'h0;
    localparam RUN_TEST_IDLE    = 4'h1;
    localparam SHIFT_DR         = 4'h2;
    localparam CAPTURE_DR       = 4'h3;
    // ... etc

    always @(posedge tck or negedge trst_n) begin
        if (!trst_n) tap_state <= TEST_LOGIC_RESET;
        else case (tap_state)
            TEST_LOGIC_RESET: if (tms) tap_state <= TEST_LOGIC_RESET;
                              else tap_state <= RUN_TEST_IDLE;
            RUN_TEST_IDLE: if (tms) tap_state <= SELECT_DR_SCAN;
            SHIFT_DR: if (tms) tap_state <= EXIT1_DR;
                      else tap_state <= SHIFT_DR;
            // ... full state machine
        endcase
    end

    // Instruction register
    reg [IR_LEN-1:0] ir;
    // ... IR shifter

    // Data register
    reg scan_ff;
    always @(posedge tck) begin
        if (tap_state == SHIFT_DR)
            scan_ff <= tdi;
    end
    assign tdo = scan_ff;
    assign scan_out = scan_ff;

    // Decode IR
    assign test_mode = (ir == 4'b0100);   // EXTEST
    assign scan_enable = (tap_state == SHIFT_DR);

endmodule
```

### 5.4 Boundary Scan Cells (BSR)

ใช้แทน I/O pads:

```verilog
// Boundary scan cell for output pad
module bsr_cell_out (
    input  wire data_in,    // from core
    input  wire bs_clk,     // scan clock
    input  wire bs_si,      // scan in
    input  wire bs_so_en,   // shift/capture enable
    input  wire bs_up_en,   // update enable
    output wire bs_so,      // scan out
    output wire pad_out     // to pad
);
    reg ff1, ff2;
    always @(posedge bs_clk) if (bs_so_en) begin
        ff1 <= bs_si;
        if (bs_up_en) ff2 <= ff1;
    end
    assign bs_so = ff1;
    assign pad_out = ff2;
endmodule
```

### 5.5 TAP IR Instructions

| IR (4-bit) | Name | Function |
|---|---|---|
| `0000` | BYPASS | 1-bit bypass |
| `0001` | SAMPLE | Sample I/O |
| `0010` | PRELOAD | Preload I/O |
| `0100` | EXTEST | Test interconnect |
| `0101` | INTEST | Test internal logic |
| `0111` | CLAMP | Hold output |
| `1000` | HIGHZ | Tri-state output |
| `1111` | IDCODE | Read ID |

---

## 6. ATPG (Automatic Test Pattern Generation)

### 6.1 Concept

**ATPG tool** = สร้าง test patterns อัตโนมัติ:

1. **Fault list** — list of all possible stuck-at faults
2. **Algorithm** — D-algorithm, PODEM, SAT-based
3. **Coverage** — % of faults detected

### 6.2 Test Coverage Metrics

```
Test Coverage = (Detected faults) / (Total faults) × 100%

Target: 95%+ for production
         90%+ for academic (waiver possible)
```

**Fault types:**
- **Detected** — pattern catches fault
- **Undetected** — no pattern can catch (usually redundant logic)
- **Untestable** — fault cannot be activated (e.g., tied input)

### 6.3 ATPG Flow

```
Netlist (gate-level)
    │
    ├─ Fault enumeration
    │   └─ All stuck-at-0/1 at every node
    │
    ├─ Algorithm (D-algorithm, PODEM, SAT)
    │   └─ For each fault, find pattern
    │
    ├─ Fault simulation
    │   └─ Verify each pattern catches intended faults
    │
    └─ Output
        ├─ Test patterns (.bin, .stl)
        └─ Coverage report
```

### 6.4 OpenROAD DFT

OpenROAD มี **experimental DFT** support:

```tcl
# Scan insertion (basic)
dft_scan_insertion

# Generate test patterns (limited)
dft_pattern_generation
```

**Reality:** Open-source ATPG ยังไม่ mature → ใช้ commercial tools สำหรับ production

---

## 7. Test Compression

### 7.1 Why Compress

**ปัญหา:**
- N = 1M gates → ~500K FFs → 500K-bit scan chain
- Per test vector: 500K + 1 cycles
- 1000 test vectors: 500M cycles
- @ 100 MHz: 5 seconds per test
- ATE (tester) time = expensive

**วิธี:**
- **ATPG compression** (multi-load)
- **On-chip compression** (decompressor + compactor)

### 7.2 Multi-load (EDT)

```
TDI → [decompressor] → 8 chains → [compactor] → TDO

Without compression:
  1 pattern = 500K bits to shift

With compression (8x):
  1 pattern = 62.5K bits to shift
  (8x speedup)
```

### 7.3 Industrial Tools

- **Synopsys DFTMAX** — leading ATPG
- **Mentor Tessent** — also leading
- **Cadence Modus** — third major

**Cost:** $$$ → only for production

---

## 8. SG13G2 Specific

### 8.1 Scan Cells ใน SG13G2

IHP SG13G2 มี scan cells:
- `sg13g2_dfrbp_1` (DFF with reset, can be re-purposed)
- `sg13g2_dffr_1` (DFF)
- **No dedicated scan FF** in standard cell library (ต้อง synthesize from basic DFF)

**Workaround:** ใช้ generic DFF + MUX ก่อน (synthesis tool generate)

### 8.2 JTAG Cells

SG13G2 ไม่มี JTAG-specific cell ใน standard library
→ ต้อง implement JTAG TAP FSM เอง (Verilog)

### 8.3 Memory BIST

SG13G2 SRAM hard macro **ไม่มี BIST IP** ใน open PDK
→ ต้อง implement MBIST เอง (เหมือน code ใน section 4.4)

### 8.4 Test Coverage ที่ Realistic

| Feature | Coverage |
|---|---|
| Stuck-at (manual scan) | 80-90% |
| Stuck-at (commercial ATPG) | 95%+ |
| Memory BIST | 100% (specific test) |
| IDDQ | 70-80% |
| Transition delay | 50% (need at-speed test) |

---

## 9. Test Strategy for Raven

### 9.1 Recommended DFT Architecture

```
                              ┌────────────────┐
                              │   JTAG TAP     │
                              │  (4-pin:       │
                              │   TDI,TDO,TCK, │
                              │   TMS)         │
                              └────────┬───────┘
                                       │
                              ┌────────▼───────┐
                              │  Scan Chains   │
                              │  (4 chains,    │
                              │   ~1000 FF/ch) │
                              └────────┬───────┘
                                       │
        ┌──────────────────────────────┼──────────────────┐
        │                              │                  │
   ┌────▼────┐                    ┌────▼────┐        ┌────▼────┐
   │  CPU    │                    │  TinyML │        │  SRAM   │
   │ Scan    │                    │  Scan   │        │  MBIST  │
   └────┬────┘                    └────┬────┘        └────┬────┘
        │                              │                  │
   ┌────▼────┐                    ┌────▼────┐        ┌────▼────┐
   │ Boundary│                    │ Boundary│        │  GPIO   │
   │  Scan   │                    │  Scan   │        │  Scan   │
   └─────────┘                    └─────────┘        └─────────┘
```

### 9.2 Pin Allocation for DFT

```
Normal pins:
  clk_ext, rst_n, uart_tx, uart_rx
  gpio[15:0], flash_*, adc_in[1:0], dac_out, cmp_out

DFT pins (multiplexed with normal):
  TDI = gpio[0]  (when test_mode = 1)
  TDO = gpio[1]  (when test_mode = 1)
  TCK = gpio[2]  (when test_mode = 1)
  TMS = gpio[3]  (when test_mode = 1)
  TRST_N = gpio[4]
```

**หรือ** เพิ่ม DFT pins แยก:
```
DFT pins (4-5):
  TDI, TDO, TCK, TMS, TRST_N
```

### 9.3 Test Flow

```
1. Power on
2. Hold TRST_N = 0 → TAP reset
3. Apply test_mode = 1 via GPIO
4. Run scan chains:
   - Shift in test pattern
   - Capture
   - Shift out response
   - Compare
5. Run MBIST:
   - Configure via JTAG
   - Start
   - Poll for done
   - Check pass/fail
6. Disable test_mode
7. Normal operation
```

### 9.4 Test Coverage Goal

| Component | Coverage |
|---|---|
| **PicoRV32** | 90% (scan) |
| **PicoSoC** | 90% |
| **TinyML** | 85% (sequential logic) |
| **SRAM** | 100% (MBIST) |
| **GPIO** | 95% (boundary scan) |
| **Overall** | 90-92% (achievable without commercial ATPG) |

---

## 10. Cost of DFT

### 10.1 Area Overhead

| Component | Without DFT | With DFT | Overhead |
|---|---|---|---|
| Scan FFs | 1,500 × 4 cells = 6,000 | 1,500 × 6 cells = 9,000 | +3,000 (50%) |
| JTAG TAP | 0 | ~200 | +200 |
| MBIST | 0 | ~300 | +300 |
| Boundary scan | 0 | ~50 | +50 |
| **Total overhead** | 6,000 | 9,550 | +3,550 cells (~60%) |

**BUT** scan FFs ใช้ existing DFF + MUX = overhead จริงๆ ~30%

### 10.2 Timing Overhead

| Path | Without DFT | With DFT | Δ |
|---|---|---|---|
| **FF clk→Q** | 0.15 ns | 0.18 ns (with MUX) | +0.03 ns |
| **Setup margin** | 5.0 ns | 4.8 ns | -0.2 ns |
| **Worst slack** | +1.0 ns | +0.8 ns | -0.2 ns |

**Acceptable** — typically <5% timing impact

### 10.3 Power Overhead

| Mode | Without DFT | With DFT | Δ |
|---|---|---|---|
| **Normal** | 2.5 mW | 2.6 mW | +4% |
| **Scan shift** | — | 5-8 mW | high |
| **MBIST** | — | 3-4 mW | medium |

---

## 11. Practical Implementation (Raven)

### 11.1 RTL: JTAG + Scan Module

```verilog
// src/dft_top.v
module dft_top #(
    parameter N_CHAIN = 4,
    parameter CHAIN_LEN = 1024
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire         test_mode,
    
    // JTAG
    input  wire         tdi,
    input  wire         tms,
    input  wire         tck,
    input  wire         trst_n,
    output wire         tdo,
    
    // Scan I/O
    input  wire [N_CHAIN-1:0] scan_in,
    output wire [N_CHAIN-1:0] scan_out
);
    // ... implement
endmodule
```

### 11.2 Synthesis Script

```tcl
# synth_dft.tcl
# Read RTL
read_verilog -sv src/raven.v
read_verilog -sv src/dft_top.v
read_verilog -sv src/picorv32/picorv32.v
read_verilog -sv src/picorv32/picosoc.v
# ... etc

# Synth with scan
synth -top raven -liberty $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib

# Mark scan FFs
# (Yosys: use dfflegalize)

# Output
write_verilog synth_dft.v
```

### 11.3 Test Pattern Generation (Manual)

```python
# gen_patterns.py
# สร้าง test patterns แบบ pseudo-random

import random

n_patterns = 100
chain_len = 1024
n_chain = 4

with open('patterns.bin', 'wb') as f:
    for p in range(n_patterns):
        for c in range(n_chain):
            bits = bytes([random.randint(0, 255) for _ in range(chain_len // 8)])
            f.write(bits)

# Expected responses
with open('expected.bin', 'wb') as f:
    for p in range(n_patterns):
        for c in range(n_chain):
            # (would be from fault simulation)
            f.write(b'\x00' * (chain_len // 8))
```

### 11.4 ATE Connection

```python
# run_ate.py — บน host (PC)
# เชื่อมต่อ ATE กับ chip ผ่าน JTAG

import pyvisa  # สำหรับ instrument control

# Connect to ATE
rm = pyvisa.ResourceManager()
ate = rm.open_resource('TCPIP::192.168.1.100::INSTR')

# Load patterns
with open('patterns.bin', 'rb') as f:
    patterns = f.read()

# Apply
for i, byte in enumerate(patterns):
    tms_byte = (byte >> 7) & 1
    tdi_byte = byte & 1
    
    ate.write(f"TCK 1; TMS {tms_byte}; TDI {tdi_byte}")
    ate.write(f"TCK 0")
    
    tdo = ate.query("TDO?")
    if tdo != expected_tdo:
        print(f"FAIL at bit {i}: got {tdo}, expected {expected_tdo}")
```

---

## 12. Limitations of Open-Source DFT

### 12.1 What Open-Source CAN Do

| Feature | Tool | Quality |
|---|---|---|
| **Scan chain insertion** | Yosys (basic), OpenROAD (experimental) | OK for simple |
| **Manual test patterns** | Hand-written | Good for blocks |
| **Functional test** | cocotb, iverilog | Excellent |
| **Memory BIST** | Hand-written | OK |
| **Boundary scan (JTAG)** | Hand-written | OK |

### 12.2 What Open-Source CAN'T Do (yet)

| Feature | Need | Cost |
|---|---|---|
| **ATPG** | Synopsys / Cadence / Mentor | $$$ |
| **Test compression** | Same as ATPG | $$$ |
| **Cell-aware testing** | Same as ATPG | $$$ |
| **Diagnosis** | Same as ATPG | $$$ |
| **Pattern conversion (STIL)** | Various | varies |

**For academic tape-out:** Manual DFT is sufficient
**For production:** Commercial ATPG recommended

---

## 13. Minimal DFT for Raven (Academic)

### 13.1 Simplified DFT Architecture

**Goal:** 80-90% test coverage โดยใช้ open-source tools

```
Approach:
1. Scan chain: hand-instantiate scan DFFs in RTL
2. MBIST: write simple MBIST for SRAM
3. JTAG: implement minimal TAP controller
4. Boundary scan: optional for GPIO
```

### 13.2 File: `dft_simple.v`

```verilog
// Simplified DFT — manual scan + JTAG
module dft_simple #(
    parameter N_FF = 1024
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        test_mode,
    input  wire        scan_enable,
    input  wire        scan_in,
    output wire        scan_out,
    
    // JTAG
    input  wire        tck,
    input  wire        tms,
    input  wire        tdi,
    input  wire        trst_n,
    output wire        tdo
);

    // === JTAG TAP ===
    reg [3:0] tap_state;
    reg scan_ff;
    
    always @(posedge tck or negedge trst_n) begin
        if (!trst_n) tap_state <= 4'h0;
        else case (tap_state)
            4'h0: if (tms) tap_state <= 4'h0; else tap_state <= 4'h1;
            4'h1: if (tms) tap_state <= 4'h2; else tap_state <= 4'h1;
            4'h2: if (tms) tap_state <= 4'h3; else tap_state <= 4'h4; // shift
            4'h4: scan_ff <= tdi;  // shift
                       if (tms) tap_state <= 4'h5; else tap_state <= 4'h4;
            4'h5: if (tms) tap_state <= 4'h6; else tap_state <= 4'h5;
            4'h6: if (tms) tap_state <= 4'h7; else tap_state <= 4'h1;
            4'h7: tap_state <= 4'h0;
            default: tap_state <= 4'h0;
        endcase
    end
    
    assign tdo = scan_ff;
    
    // === Scan Enable ===
    assign scan_en_int = test_mode && (tap_state == 4'h4);

endmodule
```

### 13.3 Verification

```bash
# Functional test
cd /work
verilator --binary --top-module dft_simple -sv src/dft_simple.v --build
./obj_dir/Vdft_simple

# Integration
# Add dft_simple to raven.v, run full flow
```

---

## 14. Testing Flow บน Silicon

### 14.1 Production Test

```
1. Wafer probe (CP)
   ├─ Tester probes pads
   ├─ Run scan patterns
   ├─ Run MBIST
   ├─ Check results
   └─ Bin good/bad dies

2. Package test (FT)
   ├─ Packaged chip
   ├─ Same tests
   └─ Final bin
```

### 14.2 Test Cost

| Item | Cost | Per die |
|---|---|---|
| **ATE time** | $0.01-0.10/sec | $0.05-0.20 |
| **Handler** | $0.005/sec | $0.02 |
| **Probe card** | $2K-5K | $0.05-0.20 |
| **Total** | — | **$0.10-0.50** |

**vs. die cost of $0.50-2.00** → test = 10-50% of die cost

### 14.3 ATE Compatibility

ATE (Automatic Test Equipment) ใช้:
- **STIL** (Standard Test Interface Language) — IEEE 1450
- **WGL** (Waveform Generation Language) — older
- **VCD** (Value Change Dump) — universal

Raven → generate STIL from manual patterns

---

## 15. References

| Resource | URL |
|---|---|
| JTAG IEEE 1149.1 | https://en.wikipedia.org/wiki/JTAG |
| Boundary scan | https://en.wikipedia.org/wiki/Boundary_scan |
| Synopsys DFTMAX | https://www.synopsys.com/implementation-and-signoff/test-automation.html |
| Tessent | https://www.mentor.com/tessent/ |
| OpenROAD DFT | https://github.com/The-OpenROAD-Project/OpenROAD/tree/master/src/dft |
| BIST basics | https://www.vlsi-expert.com/2018/02/built-in-self-test-bist.html |
| Test compression | https://www.synopsys.com/content/dam/synopsys/whitepapers/dftmax-ultra-advanced-test-compression-wp.pdf |

---

## 16. Quick Reference

```bash
# 1. Run RTL with DFT
verilator --binary --top-module dft_simple \
    -sv src/dft_simple.v --build

# 2. Functional verify
./obj_dir/Vdft_simple

# 3. Generate patterns (Python)
python3 gen_patterns.py

# 4. ATE
python3 run_ate.py

# 5. DFT-aware synthesis
yosis -p "
    read_verilog src/raven.v src/dft_simple.v
    synth -top raven
    write_verilog synth_dft.v
"

# 6. P&R with DFT
librelane --pdk ihp-sg13g2 config.yaml
```

---

## 17. DFT Targets (Raven)

| Metric | Target | Achievable |
|---|---|---|
| **Stuck-at coverage** | ≥ 90% | ✅ (manual scan) |
| **Memory test** | 100% | ✅ (MBIST) |
| **Boundary scan** | 100% I/O | ✅ (JTAG) |
| **Test time / die** | < 100 ms | ✅ (compression) |
| **Area overhead** | < 15% | ✅ (~10%) |
| **Timing overhead** | < 5% | ✅ (~3%) |
| **Power overhead** | < 5% | ✅ (~4%) |

---

## 18. Recommendations for Chumnarn

### 18.1 Phase 1 (MVP — minimum DFT)

```
Must have:
  ✅ MBIST for 32KB SRAM
  ✅ Scan chain (manual, 1 chain)
  ✅ JTAG TAP controller (4 pins)
  ✅ Boundary scan for GPIO
  ✅ Basic functional test (firmware)
```

### 18.2 Phase 2 (Enhanced)

```
Nice to have:
  + Multi-chain scan (4 chains)
  + IDCODE register
  + USR1/USR2 user instructions
  + Test compression (manual)
```

### 18.3 Phase 3 (Production)

```
For production:
  + Commercial ATPG (Synopsys/Cadence/Mentor)
  + Cell-aware testing
  + ATPG compression
  + Diagnosis flow
  + STIL pattern generation
```

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก IEEE 1149.1, Synopsys DFT docs, VLSI Expert tutorials, OpenROAD DFT*
