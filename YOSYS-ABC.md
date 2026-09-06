# Yosys + ABC — Deep Dive
## Synthesis Frontend + Technology Mapper ใน LibreLane Flow บน IHP SG13G2

> **บริบท:** แปลง RTL (Verilog) ของ `raven` (PicoSoC + PicoRV32) เป็น **gate-level netlist**
> โดยใช้ stdcell library `sg13g2_stdcell` ก่อนส่งเข้า P&R

---

## 1. ภาพรวม Yosys + ABC

### 1.1 ทำไมต้องมี 2 ตัว?

**Yosys** และ **ABC** ทำงานคนละหน้าที่ — แต่ทำงานเป็น **pipeline** ต่อกัน:

```
                    Yosys                          ABC
              ┌─────────────────┐          ┌──────────────────┐
              │ RTL analysis    │          │ Logic optimiza-  │
              │ RTL → generic   │   ────▶  │ tion + tech map  │
              │ gates (AND/OR/  │  .blif   │ to SG13G2 std-   │
              │ NOT/mux/latch)  │  or      │ cells (sg13g2_   │
              │                 │  .aig    │ buf, sg13g2_inv, │
              │                 │          │ sg13g2_nand...)  │
              └─────────────────┘          └──────────────────┘
                  Stage 1-9                       Stage 10
```

**หน้าที่หลัก:**

| Tool | หน้าที่ |
|---|---|
| **Yosys** | Verilog parsing, hierarchy, FSM, generic synthesis |
| **ABC** | Combinational + sequential optimization, technology mapping |
| **Yosys+ABC** | Final gate-level netlist (synth.v) + statistics (synth.stat) |

### 1.2 ประวัติ

- **Yosys** — Clifford Wolf (Austria), เริ่ม 2012, **ISC license**
- **ABC** — University of California Berkeley (Alan Mishchenko et al.), เริ่ม 2005, **MIT license**
- **Yosys + ABC integration** — ใช้ร่วมกันมาตั้งแต่ 2014 เป็น default synthesis combo ใน OpenROAD, LibreLane, OpenLane

### 1.3 จุดเด่น

- **Open-source** ทั้งคู่
- **Production-proven** — ใช้ใน Efabless MPW, TinyTapeout, IHP shuttle
- **Fast** — 5-15 นาทีสำหรับ design ขนาด PicoSoC
- **Optimized** — ABC มี algorithm ที่ดี (LUT mapping, AIG, retiming)
- **Multi-corner support** — รองรับ Liberty slow/fast/typical

---

## 2. Yosys — RTL Synthesis Frontend

### 2.1 Synthesis Flow ภายใน Yosys

```
Verilog (.v)
    │
    ▼ [read_verilog]                                  Stage 1
Elaborated RTL (AST)
    │
    ▼ [hierarchy -check]                              Stage 2
Hierarchical modules
    │
    ▼ [proc; opt; fsm; opt]                           Stage 3
Clean RTL (no always, no if/case)
    │
    ▼ [memory_collect; memory_bram; ...]              Stage 4
Memory mapped to $mem / inferred BRAM
    │
    ▼ [techmap -map +/adff2dff.v]                     Stage 5
Flops with async reset → sync reset
    │
    ▼ [synth -top raven]                              Stage 6
Generic gates (RTLIL: $_AND_, $_OR_, $_MUX_, $_DFF_)
    │
    ▼ [abc -liberty sg13g2_stdcell.lib]               Stage 7
Mapped to SG13G2 cells + optimized
    │
    ▼ [clean; check]                                  Stage 8
Final gate-level netlist
    │
    ▼ [write_verilog]                                 Stage 9
synth.v + synth.lef
```

### 2.2 Yosys Pass สำคัญ (ภายใน `synth` command)

| Pass | หน้าที่ |
|---|---|
| `proc` | `always` → `case`/`if` (clean RTL) |
| `opt` | Constant folding, dead-code elimination |
| `fsm` | FSM detection + encoding (binary/one-hot/gray) |
| `memory` | RAM/ROM inference |
| `techmap` | Map RTLIL → tech cells |
| `dfflegalize` | Verify FF cells available in lib |
| `abc` | Optimization + technology mapping (call ABC) |
| `clean` | Remove unused wires/cells |
| `check` | Verify no latch, no undefined signals |

### 2.3 Yosys Verilog Attributes

ใช้ควบคุม synthesis:

```verilog
(* keep = "true" *) wire enable_reg;        // ห้าม optimize ทิ้ง
(* dont_touch = "true" *) module my_module;  // ไม่แตะ module
(* syn_keep = "true" *) reg [7:0] counter;
(* ram_style = "block" *) reg [31:0] mem [...];  // ใช้ BRAM
(* rom_style = "block" *) reg [7:0] rom [...];
(* full_case *) case (sel) ... endcase      // ทุก case ครบ
(* parallel_case *) case (sel) ... endcase  // ไม่มี priority encoder
```

สำหรับ Raven:
```verilog
// src/raven.v — top-level
(* top = "true" *) module raven(...);   // optional, ช่วย identify top

// PicoRV32's regfile — ต้อง keep
(* keep = "true" *) reg [31:0] regfile [0:31];

// SRAM interface — ใช้ block memory
(* ram_style = "block" *) reg [31:0] sram [0:8191];
```

### 2.4 Memory Inference

Yosys รู้จัก:
- `reg [W-1:0] mem [0:N-1]` → inferred as $mem
- `case (addr)` with `mem[addr] = ...` → **distributed RAM** (FF-based)
- `initial begin mem[i] = ... end` → **ROM** (constant)

สำหรับ SG13G2 (ไม่มี compiler BRAM ใน open PDK):
```yaml
# config.yaml — ใช้ behavioral memory แทน
VERILOG_DEFINES:
    - USE_BEHAVIORAL_SRAM=1
```

หรือ map เป็น `sg13g2_sram` hard macro (ถ้ามี):
```yaml
EXTRA_LEFS:
    - $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.lef
```

---

## 3. ABC — Technology Mapper & Optimizer

### 3.1 ABC ทำอะไร?

**ABC** รับ **AIG (And-Inverter Graph)** จาก Yosys แล้ว:

1. **Optimization** — minimize area / delay / power
2. **Technology mapping** — map AIG → SG13G2 cells (AND → NAND, INV, etc.)
3. **Retiming** — ย้าย register เพื่อ optimize timing (optional)
4. **Sequential optimization** — sweep, dc2, ifraig, etc.

### 3.2 ABC Flow ภายใน

```
AIG (from Yosys)
    │
    ▼ [strash; dretime; compress2rs]
Optimized AIG
    │
    ▼ [&get; &nf; &put] (network manipulation)
Boolean network
    │
    ▼ [&nf; &capd; &flow; &nf; &capd; &flow]   ← mapping
Mapped to SG13G2 cells
    │
    ▼ [buffer; upsize; balance]
Final mapped netlist
    │
    ▼ [write_verilog]   ← actually Yosys writes
synth.v (gate-level)
```

### 3.3 ABC Script (`abc.script`)

LibreLane generate `abc.script` ให้อัตโนมัติ:

```
# runs/RUN_*/01_yosys_synthesis/scripts/abc.script
read -m /path/to/synth_map.ckt
strash
ifraig
dretime
dch -f
nf
map -B 0.2 -A 1.5 -M 1
topo
upsize -D 0.1
dnsize -D 0.1
buffer -N 2 -c
topo
stime -p
print_stats
```

**Parameters ที่ส่งผลต่อ quality:**

| Param | ความหมาย | Default |
|---|---|---|
| `-B <beta>` | delay vs area trade-off (delay) | 0.2 |
| `-A <alpha>` | area vs delay trade-off (area) | 1.5 |
| `-M <mode>` | mapping mode (1 = delay-driven) | 1 |
| `upsize -D` | upsize cells for delay (delay slack) | 0.1 |
| `dnsize -D` | downsize cells to fix hold (delay) | 0.1 |
| `buffer -N` | max fanout load | 2 |

### 3.4 ABC Optimization Passes

| Pass | คำอธิบาย |
|---|---|
| `strash` | AIG structural hashing |
| `ifraig` | Combinational Fraig (functional reduction) |
| `dretime` | Delay-aware retiming |
| `dch` | Don't-care-based optimization |
| `nf` | Normalize network |
| `map` | Technology mapping to library |
| `buffer` | Buffer/slew repair |
| `upsize` | Increase cell drive |
| `dnsize` | Decrease cell drive (fix hold) |
| `stime` | Show timing |
| `ps` | Print statistics |

---

## 4. Synthesis Flow ใน LibreLane

### 4.1 ลำดับขั้น

```
01_yosys_synthesis/
    │
    ├─ check_manifest
    │   └─ ตรวจ VERILOG_FILES, TOP, CLOCK_PORT ครบ
    │
    ├─ yosys_synthesis.tcl
    │   ├─ read_verilog + hierarchy
    │   ├─ synth -top raven
    │   ├─ abc -liberty sg13g2_stdcell.lib
    │   ├─ write_verilog synth.v
    │   └─ write_lef synth.lef (synth cell สำหรับ P&R)
    │
    └─ Output:
        ├─ synth.v          ← gate-level Verilog
        ├─ synth.lef        ← LEAF macro for P&R
        ├─ synth.stat       ← area / cell stats
        └─ synth.chk        ← assertions check
```

### 4.2 Config ใน LibreLane

#### Minimal

```yaml
DESIGN_NAME: raven
VERILOG_FILES:
    - dir::src/raven.v
    - dir::src/picorv32/picorv32.v
    - dir::src/picorv32/picosoc.v
    - dir::src/picorv32/spimemio.v
    - dir::src/picorv32/simpleuart.v
    - dir::src/picorv32/spiflash.v
CLOCK_PORT: clk_ext
CLOCK_NET:  clk_int
CLOCK_PERIOD: 10.0
```

#### Full (แนะนำสำหรับ Raven)

```yaml
# === Synthesis — Yosys + ABC ===

# Sources
DESIGN_NAME: raven
VERILOG_FILES:
    - dir::src/raven.v
    - dir::src/picorv32/picorv32.v
    - dir::src/picorv32/picosoc.v
    - dir::src/picorv32/spimemio.v
    - dir::src/picorv32/simpleuart.v
    - dir::src/picorv32/spiflash.v
    - dir::src/sram_32x1024.v
    - dir::src/gpio_ctrl.v
    - dir::src/sar_adc.v
    - dir::src/r2r_dac.v
    - dir::src/analog_cmp.v
    - dir::src/ot_alarm.v

VERILOG_DEFINES:
    - ENABLE_PCPI=0
    - ENABLE_MUL=1
    - ENABLE_DIV=1
    - ENABLE_IRQ=1

VERILOG_INCLUDE_DIRS:
    - dir::src/include
    - dir::src/picorv32

# Synthesis strategy
SYNTH_STRATEGY: AREA 0           # AREA 0..3, DELAY 0..3
SYNTH_MAX_FANOUT: 8              # max fanout per gate
SYNTH_BUFFERING: true            # auto buffer insertion
SYNTH_SHARE_RESOURCES: true      # share resources (mults, adders)
SYNTH_NO_FLAT: false             # flatten hierarchy (false = debug easier)

# Optimization
SYNTH_DFF_OPT: true              # optimize FF chains
SYNTH_RETIME: false              # move FFs (risky)

# Cell usage
SYNTH_TIEHI_CELL: sg13g2_tiehi
SYNTH_TIELO_CELL: sg13g2_tielo

# Reporting
SYNTH_REPORT_TIMING: true
SYNTH_REPORT_AREA: true
SYNTH_REPORT_POWER: true

# Output
SYNTH_OUTPUT_NAMING: long        # instance names readable
```

### 4.3 `SYNTH_STRATEGY` ค่าต่างๆ

LibreLane มี **4 AREA strategies** + **4 DELAY strategies**:

```yaml
SYNTH_STRATEGY: AREA 0    # ← ดีที่สุด (เน้น area)
SYNTH_STRATEGY: AREA 1
SYNTH_STRATEGY: AREA 2
SYNTH_STRATEGY: AREA 3    # ← worst area, best delay
SYNTH_STRATEGY: DELAY 0   # ← ดีที่สุด (เน้น delay)
SYNTH_STRATEGY: DELAY 3   # ← worst delay, best area
```

**Mapping ไปยัง ABC script:**

| Strategy | ABC params | เหมาะกับ |
|---|---|---|
| AREA 0 | minimal buffer, dnsize | tape-out, low-power |
| AREA 1 | | |
| AREA 2 | | |
| AREA 3 | aggressive buffer | |
| DELAY 0 | max buffer, upsize | high-speed |
| DELAY 1 | | |
| DELAY 2 | | |
| DELAY 3 | minimal | |

**สำหรับ Raven (100 MHz, ไม่ aggressive):**
- เริ่มที่ `AREA 0` (ประหยัด area)
- ถ้า timing ไม่ผ่าน → เปลี่ยนเป็น `AREA 2` → `AREA 3` → `DELAY 1`

---

## 5. Output Files (สำคัญมาก)

### 5.1 `synth.v` (Gate-level Verilog)

ตัวอย่าง fragment:
```verilog
// runs/RUN_*/01_yosys_synthesis/synth.v
module raven (...);
    wire \u_soc.clk_int ;
    
    sg13g2_buf_8 \u_clkgen.u_buf  (
        .X (\u_soc.clk_int ),
        .A (clk_ext)
    );
    
    sg13g2_dfrbp_1 \u_soc.cpu.u_pc_reg[0]  (
        .Q  (\u_soc.cpu.pc[0] ),
        .D  (\u_soc.cpu.pc_next[0] ),
        .CLK(\u_soc.clk_int ),
        .RESET(rst_sync)
    );
    
    // ... thousands more cells
endmodule
```

**สิ่งที่ต้องตรวจ:**
- ทุก cell มาจาก SG13G2 library
- ไม่มี `assign` + `always` ผสม (อาจเป็น latch)
- มี `sg13g2_tiehi` / `sg13g2_tielo` สำหรับ constant
- ไม่มี `initial` block (ยกเว้น memory)

### 5.2 `synth.lef` (LEF for P&R)

```lef
MACRO sg13g2_buf_8
    CLASS CORE ;
    FOREIGN sg13g2_buf_8 0 0 ;
    ORIGIN 0 0 ;
    SYMMETRY X Y ;
    SITE sg13g2_site ;
    PIN A DIRECTION INPUT ;
    PIN X DIRECTION OUTPUT ;
    OBS ...
END sg13g2_buf_8
```

**ใช้ในขั้นตอน P&R** เพื่อรู้ว่าแต่ละ cell มี pin อยู่ตรงไหน

### 5.3 `synth.stat`

```
=== raven ===
   Number of cells: 4521
     sg13g2_buf_8: 23
     sg13g2_buf_4: 156
     sg13g2_buf_2: 412
     sg13g2_buf_1: 289
     sg13g2_inv_*: 678
     sg13g2_nand2_1: 1245
     sg13g2_nor2_1: 234
     sg13g2_dfrbp_1: 1023
     sg13g2_tiehi: 1
     sg13g2_tielo: 1
     ...
   Number of wires: 4123
   Number of public wires: 89
   Critical path delay: 2.34 ns
   Estimated area: 0.215 mm²
   Sky130 → SG13G2 mapping: 100% cells mapped
```

**อ่านยังไง:**
- `Number of cells` → gate count
- `sg13g2_dfrbp_1: 1023` → FF count (DFF with reset)
- `Critical path delay: 2.34 ns` → ต้อง < clock period (10 ns) ✓
- `100% cells mapped` → ไม่มี cell unmapped ✓

### 5.4 `synth.chk` (Assertions)

```
Running check on raven:
  - No latch inferred: PASS
  - No assign/always conflict: PASS
  - All cells have lib: PASS
  - All nets driven: PASS
  - No undriven nets: PASS
```

ถ้า fail → ต้องแก้ RTL ก่อนไปต่อ

---

## 6. Debug Synthesis Issues

### 6.1 ดู Log แบบละเอียด

```bash
# ดู synthesis log
cat runs/RUN_*/01_yosys_synthesis/logs/synthesis.log | less

# ดูเฉพาะ warnings
grep -i "warning" runs/RUN_*/01_yosys_synthesis/logs/synthesis.log

# ดูเฉพาะ errors
grep -i "error" runs/RUN_*/01_yosys_synthesis/logs/synthesis.log
```

### 6.2 รัน Yosys แยก (manual debug)

```bash
# เข้า LibreLane shell
cd raven-ihp
librelane --pdk ihp-sg13g2 config.yaml --from-yosys --to-yosys

# หรือรัน Yosys ตรงๆ
yosys -p "
    read_verilog src/raven.v src/picorv32/picorv32.v src/picorv32/picosoc.v
    hierarchy -check -top raven
    proc; opt; fsm; opt
    synth -top raven -liberty $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
    stat
    write_verilog synth_debug.v
"
```

### 6.3 ดู Synthesis Statistics

```bash
cat runs/RUN_*/01_yosys_synthesis/synth.stat
```

หรือใน `synth.log`:
```bash
grep -A 50 "Printing statistics" runs/RUN_*/01_yosys_synthesis/logs/synthesis.log
```

### 6.4 Specific Errors

| Error | สาเหตุ | วิธีแก้ |
|---|---|---|
| `ERROR: Module picosoc not found` | ไม่ได้ list ใน VERILOG_FILES | เพิ่ม path ใน config.yaml |
| `ERROR: Found latch in ...` | RTL ไม่กำหนด else branch | แก้ RTL ใส่ else |
| `ERROR: No license` | Library ไม่ free | ตรวจ Liberty เป็น open-source |
| `WARNING: cell sg13g2_X not in library` | Library ขาด cell | ตรวจ `sg13g2_stdcell.lib` version |
| `ERROR: ABC: cannot map` | Logic ซับซ้อนเกินไป | ลด hierarchy, refactor RTL |
| `WARNING: large fanout 50+` | Single driver ต่อ load เยอะ | ใส่ buffer manually, เพิ่ม `SYNTH_MAX_FANOUT` |
| `ERROR: $readmem file not found` | RAM init file ขาด | สร้าง `.hex` file ใน `src/` |
| `WARNING: initial value ignored` | `initial begin x = 0 end` | ใช้ `initial` เฉพาะ memory |

---

## 7. Optimization Techniques (Advanced)

### 7.1 Resource Sharing

เมื่อมี multiplier/addder ซ้ำหลายตัว — แชร์กันได้:

```yaml
SYNTH_SHARE_RESOURCES: true
```

**Raven:** `picosoc/picorv32` มี multiplier 1 ตัว — share ไม่ได้มาก

### 7.2 DFF Optimization

```yaml
SYNTH_DFF_OPT: true
```

Yosys optimize FF chains (เช่น 2 FFs ต่อกัน → 1 FF)

### 7.3 Retiming (อันตราย)

```yaml
SYNTH_RETIME: true   # ⚠️ ระวัง — เปลี่ยน behavior
```

ย้าย FFs ข้าม combinational logic เพื่อ optimize timing — อาจ break pipeline semantics

**สำหรับ Raven:** ปิดไว้ เพราะ PicoRV32 pipeline เป็น FSM state

### 7.4 Hierarchy Preservation

```yaml
SYNTH_NO_FLAT: true
```

เก็บ module hierarchy ไว้ — debug ง่ายขึ้น, gate-level netlist อ่านง่าย

### 7.5 Custom Techmap (สำหรับ SG13G2 specific)

ถ้ามี cell เฉพาะ (เช่น `sg13g2_dio_ant`):

```tcl
# custom_techmap.v
module antenna_dio (input A, output X);
    sg13g2_dio_ant inst (.A(A), .X(X));
endmodule
```

แล้วใน Yosys:
```tcl
techmap -map custom_techmap.v
```

---

## 8. Raven-specific Synthesis

### 8.1 PicoRV32 Synthesis Tips

PicoRV32 มี option มากมาย (ENABLE_MUL, ENABLE_DIV, etc.) — แต่ละอันส่งผลต่อ size:

| Config | FF count | Area (SG13G2) |
|---|---|---|
| Minimal (RV32I only) | ~750 | ~0.05 mm² |
| + MUL (default) | ~2000 | ~0.13 mm² |
| + DIV | ~2500 | ~0.16 mm² |
| + MUL + DIV + IRQ | ~3000 | ~0.20 mm² |
| + PCPI (co-processor) | ~4000 | ~0.27 mm² |
| Full | ~5000 | ~0.34 mm² |

**คำแนะนำ:**
- เปิดแค่ที่ใช้
- `ENABLE_PCPI=0` (ถ้าไม่มี co-processor) — ประหยัดพื้นที่
- `ENABLE_MUL=1, ENABLE_DIV=1` (ต้องการจริง) — ตาม default

### 8.2 PicoSoC

ประกอบด้วย:
- PicoRV32
- Simple memory controller
- spimemio (SPI flash I/O)
- simpleuart (UART)
- IRQ controller

มี SRAM 32 KB (จาก config) — ต้องการ memory จริง:

```yaml
# ใช้ hard macro (ถ้ามี)
EXTRA_LEFS:
    - $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.lef
EXTRA_GDS_FILES:
    - $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.gds
MACROS:
    - name: sram_32x1024
      verilog: $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.v
      lef: $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.lef
      gds: $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.gds

# หรือ behavioral (default ในกรณีไม่มี macro)
# → ตัวนี้ใช้ FF-based memory — ใช้พื้นที่มาก
```

### 8.3 Synthesis Strategy ที่แนะนำ

```yaml
# config.yaml — Raven synthesis profile
SYNTH_STRATEGY: AREA 0         # เริ่มที่ area-first
SYNTH_MAX_FANOUT: 8            # SG13G2 stdcell drive
SYNTH_SHARE_RESOURCES: true
SYNTH_DFF_OPT: true
SYNTH_RETIME: false            # ⚠️ ปิด — ไม่ปลอดภัยสำหรับ FSM

VERILOG_DEFINES:
    - ENABLE_PCPI=0           # ปิด co-processor
    - ENABLE_MUL=1            # เปิด
    - ENABLE_DIV=1            # เปิด
    - ENABLE_FAST_MUL=0       # ไม่ใช้ large MUL
    - ENABLE_IRQ=1            # เปิด
```

**ผลที่คาดหวัง:**
- Cell count: 5,000 - 8,000
- Area: 0.30 - 0.50 mm² (ยังไม่รวม macro)
- Critical path: 4-6 ns
- Setup slack: ≥ 3-5 ns (100 MHz target)

---

## 9. Common Synthesis Issues (Raven)

### 9.1 `picosoc` Memory Map Mismatch

**อาการ:** `synth.stat` มี memory block ขนาด 8 KB แต่ที่อื่นเขียนถึง 32 KB

**แก้:** ตรวจ `picosoc.v`:
```verilog
parameter integer MEM_WORDS = 8192;   // 32 KB = 8192 words × 4 bytes
```

### 9.2 `picorv32` Latch ใน FSM

**อาการ:** `WARNING: Found latch in module picorv32`

**สาเหตุ:** Default config ใช้ `two_cycle_state = 1` — ไม่มีปัญหา
แต่ถ้าเปิด `TWO_CYCLE_COMPARE`, `TWO_CYCLE_ALU`, ... → ต้องมี reset ครบ

**แก้:**
```verilog
// ใน picorv32.v
always @(*) begin
    case (state)
        S_IDLE:    next = ...;
        S_FETCH:   next = ...;
        S_EXEC:    next = ...;
        default:   next = S_IDLE;   // ← ★ ต้องมี default
    endcase
end
```

### 9.3 Multiplier Synthesis ช้า

**อาการ:** Synthesis ใช้เวลา 30+ นาที

**แก้:**
```yaml
# ลด priority ของ large multiplier
SYNTH_STRATEGY: AREA 0    # AREA-first → ไม่สร้างกำลังสอง
ENABLE_FAST_MUL: 0        # ปิด large MUL
ENABLE_DIV: 0             # ถ้าไม่ใช้ — ปิด
```

### 9.4 Tie Cell ไม่ถูก Insert

**อาการ:** Input ของ buf/inv ค้างเป็น `1'b0` หรือ `1'b1` แทน `sg13g2_tiehi/tielo`

**แก้:**
```yaml
SYNTH_TIEHI_CELL: sg13g2_tiehi
SYNTH_TIELO_CELL: sg13g2_tielo
```

และตรวจ Liberty:
```bash
grep -E "cell.*tie" $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
# ถ้าไม่มี → ใช้ buffer แทน (less ideal)
```

### 9.5 Critical Path ช้า

**อาการ:** `Critical path delay: 12 ns` (clock period 10 ns)

**แก้ 1:** เปลี่ยน strategy:
```yaml
SYNTH_STRATEGY: DELAY 1
```

**แก้ 2:** Pipeline RTL:
```verilog
// เดิม
always @(*) begin
    result = (a * b) + (c * d);
end

// pipeline
reg [31:0] mul1, mul2;
always @(posedge clk) begin
    mul1 <= a * b;
    mul2 <= c * d;
    result <= mul1 + mul2;   // ต้อง pipeline ทั้ง 2
end
```

**แก้ 3:** ลดจำนวน logic levels:
- ใช้ `case` แทน `if-else` chain ที่ลึก
- แยก critical path ออกมาเป็น module ที่ synthesize แยก

---

## 10. Yosys / ABC Performance

### 10.1 เวลา Synthesis (typical)

| Design size | Yosys | ABC | Total |
|---|---|---|---|
| Small (< 5K cells) | 30s | 1 min | 2 min |
| Medium (5-50K cells) | 2-5 min | 3-10 min | 5-15 min |
| Large (50-500K cells) | 10-30 min | 30-120 min | 1-2 hr |
| Very large (> 500K) | 30-60 min | 2-8 hr | 4-10 hr |

**Raven (≈ 5-8K cells) → 2-5 นาที**

### 10.2 Memory

| Design size | Peak RAM |
|---|---|
| Small | 1-2 GB |
| Medium | 2-8 GB |
| Large | 16-32 GB |
| Very large | 64+ GB |

### 10.3 CPU

Yosys + ABC ใช้ **multi-threading ได้** (Yosys รองรับ `-j N`):
```yaml
SYNTH_JOBS: 8   # ใช้ 8 cores
```

(ไม่ใช่ทุก pass — แต่ ABC sequential ก็พอ)

---

## 11. References

| Resource | URL |
|---|---|
| Yosys manual | https://yosyshq.readthedocs.io/projects/yosys/en/latest/ |
| Yosys synthesis cookbook | https://yosyshq.readthedocs.io/projects/yosys/en/latest/coding/yosys_coding.html |
| ABC | https://people.eecs.berkeley.edu/~alanmi/abc/ |
| ABC paper (FMCAD 2014) | https://people.eecs.berkeley.edu/~alanmi/abc/abc.pdf |
| OpenROAD synthesis | https://openroad.readthedocs.io/en/latest/main/src/yosys/README.html |
| LibreLane synth scripts | `librelane/scripts/yosys/` |
| SG13G2 stdcell | `$PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib` |

---

## 12. Quick Reference: คำสั่ง

```bash
# 1. ดู synth stats
cat runs/RUN_*/01_yosys_synthesis/synth.stat

# 2. ดู critical path
grep "Critical path" runs/RUN_*/01_yosys_synthesis/synth.stat

# 3. ดูเซลล์ top 10 ที่ใช้
grep -A 20 "Printing statistics" runs/RUN_*/01_yosys_synthesis/synth.stat | head -25

# 4. นับ FF
grep "sg13g2_dff" runs/RUN_*/01_yosys_synthesis/synth.v | wc -l

# 5. ดู log warnings
grep -i "warning" runs/RUN_*/01_yosys_synthesis/logs/synthesis.log | head -20

# 6. รัน Yosys แยก
yosys -p "read_verilog src/raven.v; synth -top raven; stat"

# 7. ดู gate-level netlist
head -100 runs/RUN_*/01_yosys_synthesis/synth.v
```

---

## 13. Synthesis Targets สำหรับ Raven

| Metric | Target | เกต |
|---|---|---|
| **Cell count** | 5,000-8,000 | (เฉพาะ digital, ไม่รวม SRAM macro) |
| **DFF count** | 1,500-2,500 | PicoRV32 regfile + control |
| **Area** | 0.30-0.50 mm² | (no SRAM) |
| **Critical path** | ≤ 6 ns | (target period 10 ns) |
| **Slack (Setup)** | ≥ 3 ns | เร็วกว่า target 30%+ |
| **Slack (Hold)** | ≥ 0 ns | หลัง CTS |
| **Memory mapped** | 100% | behavioral / hard macro |
| **Latch inferred** | 0 | ต้องไม่มี |

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก Yosys manual, ABC docs, OpenROAD docs, LibreLane scripts*
