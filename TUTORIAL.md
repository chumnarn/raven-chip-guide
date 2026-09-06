# Hands-on Tutorial — Raven on IHP SG13G2
## ตั้งแต่ Setup จนถึง GDS ใน 1 วัน

> **Goal:** รัน design ตัวอย่าง (PicoSoC + TinyML) ให้ผ่าน end-to-end
> **Tools:** Docker + IIC-OSIC-TOOLS + LibreLane + IHP SG13G2
> **Outcome:** GDS file พร้อมส่ง shuttle + report ครบทุก sign-off

---

## 1. Tutorial Roadmap

```
Phase 0  — Environment setup         (1-2 hours)
Phase 1  — Run pre-built example     (30 min)
Phase 2  — Harden PicoSoC baseline   (2-3 hours)
Phase 3  — Add TinyML + integrate    (3-4 hours)
Phase 4  — Sign-off (DRC/LVS/STA)    (2-3 hours)
Phase 5  — Power analysis            (1-2 hours)
Phase 6  — Package + submit-ready    (1 hour)

Total: 10-15 hours (~1-2 days)
```

**Expected outcomes per phase:**

| Phase | Output | Time |
|---|---|---|
| 0 | Docker container running | 1-2h |
| 1 | GDS of "blinky" (~0.1 mm²) | 30 min |
| 2 | GDS of PicoSoC (~0.5 mm²) | 2-3h |
| 3 | GDS of PicoSoC + TinyML (~0.7 mm²) | 3-4h |
| 4 | DRC/LVS/STA PASS | 2-3h |
| 5 | Power report | 1-2h |
| 6 | Tape-out package | 1h |

---

## 2. Phase 0 — Environment Setup

### 2.1 Choose Setup Method

| Method | Difficulty | Best for |
|---|---|---|
| **Docker (IIC-OSIC-TOOLS)** | ⭐ Easy | **Recommended** — all-in-one |
| **Nix + LibreLane** | ⭐⭐ Medium | Linux native |
| **pip + manual** | ⭐⭐⭐ Hard | Custom setup |

**We'll use Docker.**

### 2.2 Install Docker

#### Windows
```powershell
# Install Docker Desktop
winget install Docker.DockerDesktop
# หรือ download จาก https://www.docker.com/products/docker-desktop
```

#### macOS
```bash
brew install --cask docker
```

#### Linux
```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER
```

### 2.3 Pull IIC-OSIC-TOOLS

```bash
# Pull container (ขนาด ~5 GB)
docker pull hpretl/iic-osic-tools:2026.07

# ตรวจ
docker images | grep iic-osic
# ควรเห็น: hpretl/iic-osic-tools  2026.07  ...
```

### 2.4 Create Project Directory

```bash
mkdir -p ~/raven-ihp
cd ~/raven-ihp
mkdir -p src test runs pdk
```

### 2.5 Run Container (ตัวอย่าง)

```bash
# ตัวแปร
WORKDIR=$(pwd)
PDKDIR=$WORKDIR/pdk

# Run container
docker run -it --rm \
    --name raven-dev \
    -v $WORKDIR:/work \
    -v $PDKDIR:/opt/pdk \
    -e PDK_ROOT=/opt/pdk \
    -e PDK=ihp-sg13g2 \
    hpretl/iic-osic-tools:2026.07 bash
```

**ใน container** ตรวจ:
```bash
# ตรวจ tools
which librelane yosys openroad klayout netgen
librelane --version
openroad -version
yosys -V
```

### 2.6 Clone IHP-Open-PDK (ใน container)

```bash
cd /opt/pdk
git clone --branch dev --recurse-submodules \
    https://github.com/IHP-GmbH/IHP-Open-PDK.git

# ตรวจ
ls $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/
# ควรเห็น: sg13g2_stdcell.lib, ...
```

### 2.7 Verify LibreLane + PDK

```bash
cd /work
librelane --pdk ihp-sg13g2 --smoke-test
```

**Expected output:**
```
[INFO] Loading configuration...
[INFO] Selected PDK: ihp-sg13g2
[INFO] Verifying tools...
[OK] yosys 0.55
[OK] openroad 2.0
[OK] klayout 0.29
[OK] netgen 1.5
[SUCCESS] All checks passed!
```

### 2.8 ✅ Checkpoint

```bash
# ตรวจ
echo "PDK_ROOT=$PDK_ROOT"
echo "PDK=$PDK"
test -f $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib && echo "OK: Liberty found"
which librelane
```

✅ **Output:** Tools ready, PDK accessible
⏱️ **Time:** 1-2 hours

---

## 3. Phase 1 — Pre-built Example (Blinky)

### 3.1 Goal

Run a pre-built "blinky" design end-to-end เพื่อ verify toolchain ทำงานครบ

### 3.2 RTL: `src/blinky.v`

```verilog
// src/blinky.v
`default_nettype none
module blinky #(
    parameter N = 24
)(
    input  wire clk,
    input  wire rst_n,
    output wire led
);
    reg [N-1:0] counter;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) counter <= 0;
        else counter <= counter + 1;
    end

    assign led = counter[N-1];
endmodule
`resetall
```

### 3.3 Config: `config_blinky.yaml`

```yaml
DESIGN_NAME: blinky
VERILOG_FILES:
    - dir::src/blinky.v
CLOCK_PORT: clk
CLOCK_PERIOD: 10.0           # 100 MHz
DIE_AREA: 0 0 500 500        # 0.5 × 0.5 mm
CORE_AREA: 20 20 480 480
```

### 3.4 Run

```bash
# ใน container
librelane --pdk ihp-sg13g2 config_blinky.yaml
```

**Expected runtime:** 5-10 minutes

### 3.5 ✅ Checkpoint

```bash
# ดู output
ls runs/RUN_*/06_final/gds/
# ควรเห็น: blinky.gds

# ดู size
ls -la runs/RUN_*/06_final/gds/blinky.gds

# Verify DRC/LVS
cat runs/RUN_*/06_final/klayout_drc/*.rpt | head -10
# ควรเห็น: 0 errors

cat runs/RUN_*/06_final/lvs/*.lvs.rpt | head -10
# ควรเห็น: SUCCESS
```

✅ **Output:** `blinky.gds` (~0.05 mm², DRC/LVS PASS)
⏱️ **Time:** 5-10 minutes

### 3.6 ดูใน KLayout

```bash
# เปิด GUI
librelane --pdk ihp-sg13g2 config_blinky.yaml --last-run --flow OpenInKLayout
```

หรือ:
```bash
klayout -e runs/RUN_*/06_final/gds/blinky.gds
```

---

## 4. Phase 2 — Harden PicoSoC

### 4.1 Goal

Run **PicoRV32 + PicoSoC** ผ่าน end-to-end โดยไม่เพิ่ม peripheral

### 4.2 Clone PicoRV32

```bash
cd /work
mkdir -p src
cd src
git clone https://github.com/cliffordwolf/picorv32.git

# ดูไฟล์
ls picorv32/
# picorv32.v, picosoc.v, spimemio.v, simpleuart.v, spiflash.v, ...
```

### 4.3 สร้าง Top-Level `picosoc_top.v`

```verilog
// src/picosoc_top.v
`default_nettype none
module picosoc_top #(
    parameter [0:0] ENABLE_MUL = 1'b1,
    parameter [0:0] ENABLE_DIV = 1'b1
)(
    input  wire        clk,
    input  wire        rst_n,
    output wire        uart_tx,
    input  wire        uart_rx,
    output wire [15:0] led,
    output wire        flash_cs_n,
    output wire        flash_clk,
    inout  wire [3:0]  flash_io
);

    picosoc #(
        .ENABLE_PCPI(0),
        .ENABLE_MUL(ENABLE_MUL),
        .ENABLE_DIV(ENABLE_DIV),
        .ENABLE_FAST_MUL(0),
        .ENABLE_IRQ(1)
    ) u_soc (
        .clk(clk),
        .rst_n(rst_n),
        .uart_tx(uart_tx),
        .uart_rx(uart_rx),
        .gpio({12'h0, led[3:0]}),
        .flash_csb(flash_cs_n),
        .flash_clk(flash_clk),
        .flash_io_oe(),
        .flash_io_do(),
        .flash_io_di(4'b0)
    );

    assign led[15:4] = 12'h0;
endmodule
`resetall
```

### 4.4 Config: `config_picosoc.yaml`

```yaml
DESIGN_NAME: picosoc_top
VERILOG_FILES:
    - dir::src/picosoc_top.v
    - dir::src/picorv32/picorv32.v
    - dir::src/picorv32/picosoc.v
    - dir::src/picorv32/spimemio.v
    - dir::src/picorv32/simpleuart.v
    - dir::src/picorv32/spiflash.v

VERILOG_DEFINES:
    - ENABLE_MUL=1
    - ENABLE_DIV=1

CLOCK_PORT: clk
CLOCK_PERIOD: 10.0
DIE_AREA: 0 0 1000 1000
CORE_AREA: 50 50 950 950

PL_TARGET_DENSITY: 0.50
CTS_TARGET_SKEW: 0.10

# Sign-off
RUN_KLAYOUT_DRC: true
RUN_KLAYOUT_LVS: true
RUN_KLAYOUT_ANTENNA_CHECK: true
```

### 4.5 Run

```bash
cd /work
librelane --pdk ihp-sg13g2 config_picosoc.yaml 2>&1 | tee picosoc_run.log
```

**Expected runtime:** 20-40 minutes

### 4.6 Monitor Progress

```bash
# ใน terminal อีก
watch -n 10 'ls runs/RUN_*/log*/ 2>/dev/null | tail -5; tail -3 runs/RUN_*/logs/0*.log 2>/dev/null | head'
```

### 4.7 ✅ Checkpoint

```bash
# ดู results
ls runs/RUN_*/06_final/gds/      # picosoc_top.gds
ls runs/RUN_*/06_final/reports/  # *.rpt

# ดู cell count
grep "Number of cells" runs/RUN_*/01_yosys_synthesis/synth.stat

# ดู area
grep "Chip area" runs/RUN_*/03_place/reports/*.rpt

# ดู STA
cat runs/RUN_*/06_final/reports/sta_summary.rpt
```

**Expected:**
- DRC errors: 0
- LVS errors: 0
- Cell count: 3,000-5,000
- Area: 0.2-0.4 mm²
- Worst setup slack: ≥ 0
- Worst hold slack: ≥ 0

⏱️ **Time:** 20-40 minutes

### 4.8 Debug ถ้า Fail

**ถ้า DRC fail:**
```bash
# 1. เปิด GUI
librelane --pdk ihp-sg13g2 config_picosoc.yaml --last-run --flow OpenInKLayout

# 2. ดู violations ใน marker browser
# 3. Fix:
#    - เพิ่ม FP_PDN pitch
#    - ลด PL_TARGET_DENSITY
#    - เพิ่ม antenna diode
```

**ถ้า STA fail:**
```bash
# 1. OpenROAD GUI
librelane --pdk ihp-sg13g2 config_picosoc.yaml --last-run --flow OpenInOpenROAD

# 2. Report timing
openroad -gui
> read_db runs/RUN_*/04_cts/odb/picosoc_top.odb
> report_timing -delay max -max_paths 5

# 3. Fix: เพิ่ม CLOCK_PERIOD หรือ optimize critical path
```

---

## 5. Phase 3 — Add TinyML + Integrate

### 5.1 Goal

Add **TinyML INT8 accelerator** เข้า PicoSoC แล้ว harden

### 5.2 Copy TinyML files

```bash
# ใน container
cp /path/to/raven-chip-guide/src/tinyml_accelerator.v src/
cp /path/to/raven-chip-guide/src/systolic_array_8x8.v src/
cp /path/to/raven-chip-guide/src/pe.v src/
```

### 5.3 แก้ `picosoc_top.v` — Add TinyML

```verilog
// Add to picosoc_top.v
module picosoc_top (
    // ... existing ports
    output wire tinyml_irq
);

    // ... existing PicoSoC instance

    // =========================================================
    // TinyML accelerator instance
    // =========================================================
    wire        tinyml_wb_cyc;
    wire        tinyml_wb_stb;
    wire        tinyml_wb_we;
    wire [31:0] tinyml_wb_adr;
    wire [31:0] tinyml_wb_dat_mosi;
    wire [31:0] tinyml_wb_dat_miso;
    wire [3:0]  tinyml_wb_sel;
    wire        tinyml_wb_ack;

    tinyml_accelerator u_tinyml (
        .clk        (clk),
        .rst_n      (rst_n),
        .wb_adr_i   (tinyml_wb_adr),
        .wb_dat_i   (tinyml_wb_dat_mosi),
        .wb_dat_o   (tinyml_wb_dat_miso),
        .wb_we_i    (tinyml_wb_we),
        .wb_sel_i   (tinyml_wb_sel),
        .wb_stb_i   (tinyml_wb_stb),
        .wb_cyc_i   (tinyml_wb_cyc),
        .wb_ack_o   (tinyml_wb_ack),
        .irq        (tinyml_irq)
    );

    // Memory map: 0x04000000
    // TODO: integrate into picosoc.v's Wishbone interconnect

endmodule
```

### 5.4 แก้ `picosoc.v` — Add Address Decode

ใน `picosoc.v` หา address decoder (ใน `picosoc_interconnect.v`):

```verilog
// เพิ่มบรรทัดนี้
if (master_adr_i[31:24] == 8'h04)  // 0x04000000
    tinyml_sel = 1'b1;
```

และ wire:
```verilog
wire tinyml_sel;
assign tinyml_wb_cyc = tinyml_sel & master_cyc_i;
assign tinyml_wb_stb = tinyml_sel & master_stb_i;
assign tinyml_wb_we  = master_we_i;
assign tinyml_wb_adr = master_adr_i;
assign tinyml_wb_dat_mosi = master_dat_i;
assign tinyml_wb_sel = master_sel_i;
assign master_dat_o = tinyml_sel ? tinyml_wb_dat_miso : '0;
assign master_ack_o = tinyml_sel ? tinyml_wb_ack : '0;
```

### 5.5 Config: `config_raven_full.yaml`

```yaml
DESIGN_NAME: picosoc_top
VERILOG_FILES:
    - dir::src/picosoc_top.v
    - dir::src/picorv32/picorv32.v
    - dir::src/picorv32/picosoc.v
    - dir::src/picorv32/spimemio.v
    - dir::src/picorv32/simpleuart.v
    - dir::src/picorv32/spiflash.v
    - dir::src/tinyml_accelerator.v
    - dir::src/systolic_array_8x8.v
    - dir::src/pe.v

VERILOG_DEFINES:
    - ENABLE_MUL=1
    - ENABLE_DIV=1

CLOCK_PORT: clk
CLOCK_PERIOD: 10.0

# Larger die (now with TinyML)
DIE_AREA: 0 0 1500 1500
CORE_AREA: 50 50 1450 1450

PL_TARGET_DENSITY: 0.45       # ลดลงเพราะ TinyML ใหญ่

# Sign-off
RUN_KLAYOUT_DRC: true
RUN_KLAYOUT_LVS: true
RUN_KLAYOUT_ANTENNA_CHECK: true
RUN_KLAYOUT_XOR: false
```

### 5.6 Run

```bash
librelane --pdk ihp-sg13g2 config_raven_full.yaml 2>&1 | tee raven_run.log
```

**Expected runtime:** 30-60 minutes (ใหญ่กว่าเดิม)

### 5.7 ✅ Checkpoint

```bash
# ดู cell count (should be larger)
grep "Number of cells" runs/RUN_*/01_yosys_synthesis/synth.stat
# Expected: 5,000-8,000

# ดู area
grep "Chip area" runs/RUN_*/03_place/reports/*.rpt
# Expected: 0.5-0.7 mm²

# ดู STA
cat runs/RUN_*/06_final/reports/sta_summary.rpt
# Expected: setup slack ≥ 0.3 ns, hold slack ≥ 0.05 ns

# Verify LVS
cat runs/RUN_*/06_final/lvs/*.lvs.rpt | head
# Expected: SUCCESS
```

⏱️ **Time:** 30-60 minutes

### 5.8 Functional Verify (Testbench)

```bash
# ใช้ testbench จาก test/tb_tinyml.cpp
cd /work
cp /path/to/raven-chip-guide/test/tb_tinyml.cpp test/
cp /path/to/raven-chip-guide/test/tinyml.h test/
cp /path/to/raven-chip-guide/test/tinyml.c test/
cp /path/to/raven-chip-guide/test/mnist_demo.c test/

# Build Verilator
verilator --binary --top-module tinyml_accelerator \
    -sv src/tinyml_accelerator.v src/systolic_array_8x8.v src/pe.v \
    --build

# Run
./obj_dir/Vtinyml_accelerator
# Expected: 7/7 tests pass
```

---

## 6. Phase 4 — Sign-off Deep Dive

### 6.1 DRC

```bash
# Already done by LibreLane
cat runs/RUN_*/06_final/klayout_drc/*.rpt

# Manual run
klayout -b -r $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.lydrc \
        -rd input=runs/RUN_*/06_final/gds/picosoc_top.gds \
        -rd top_cell=picosoc_top \
        -rd report=drc_manual.rpt
```

**Expected:** 0 errors

### 6.2 LVS

```bash
# Already done
cat runs/RUN_*/06_final/lvs/*.lvs.rpt

# Manual flat
netgen -batch lvs \
    "runs/RUN_*/06_final/netlist/picosoc_top.nl.v picosoc_top" \
    "picosoc_top_extracted.spice picosoc_top" \
    $PDK_ROOT/$PDK/libs.tech/netgen/sg13g2_setup.tcl \
    lvs_manual.rpt
```

**Expected:** SUCCESS

### 6.3 Antenna

```bash
cat runs/RUN_*/06_final/klayout_drc/antenna*.rpt
# Expected: 0 violations
```

### 6.4 STA (Setup + Hold)

```bash
# Setup
cat runs/RUN_*/06_final/reports/timing_setup.rpt | head -50
# Expected: slack ≥ 0, no VIOLATED

# Hold
cat runs/RUN_*/06_final/reports/timing_hold.rpt | head -50
# Expected: slack ≥ 0, no VIOLATED
```

### 6.5 ถ้ามี Violations — Fix

**Setup violation:**
```bash
# 1. ดู critical path
openroad -gui
> read_db runs/RUN_*/04_cts/odb/picosoc_top.odb
> report_timing -delay max -max_paths 5
# 2. Fix in RTL: pipeline, หรือ upsize cell, หรือเพิ่ม CLOCK_PERIOD
```

**Hold violation:**
```yaml
# เพิ่มใน config.yaml
CTS_REPAIR_HOLD_VIOLATIONS: true
CTS_HOLD_MARGIN: 0.10

# หรือ:
GRT_REPAIR_HOLD_VIOLATIONS: true
```

**DRC violation:**
```bash
# 1. เปิด GUI
klayout -e runs/RUN_*/06_final/gds/picosoc_top.gds
# 2. ดู markers
# 3. Fix:
#    - ลด density
#    - เพิ่ม metal layer
#    - เปลี่ยน orientation
```

### 6.6 ✅ Checkpoint

✅ **Output:**
- DRC: 0 errors
- LVS: SUCCESS
- Antenna: 0 errors
- Setup slack: ≥ 0
- Hold slack: ≥ 0

⏱️ **Time:** 2-3 hours (ถ้าผ่านครั้งเดียว)

---

## 7. Phase 5 — Power Analysis

### 7.1 Enable Power Report

```yaml
# config_raven_full.yaml
RUN_IR_DROP_REPORT: true
RUN_POWER_REPORT: true
```

### 7.2 Re-run

```bash
librelane --pdk ihp-sg13g2 config_raven_full.yaml
```

### 7.3 View Reports

```bash
# Power summary
cat runs/RUN_*/06_final/power/power_summary.rpt
# Expected:
#   Switching:  ~1.5 mW
#   Internal:   ~0.8 mW
#   Leakage:    ~0.3 mW
#   Total:      ~2.6 mW

# IR drop
cat runs/RUN_*/06_final/ir_drop/summary.rpt
# Expected: max drop < 5%
```

### 7.4 ✅ Checkpoint

✅ **Output:**
- Total power: 2-3 mW
- IR drop: < 5%
- EM: pass

⏱️ **Time:** 1-2 hours

---

## 8. Phase 6 — Package + Submit-Ready

### 8.1 Generate GDS Package

```bash
mkdir -p tapeout

# Copy artifacts
cp runs/RUN_*/06_final/gds/picosoc_top.gds tapeout/
cp runs/RUN_*/06_final/lef/picosoc_top.lef tapeout/
cp runs/RUN_*/06_final/netlist/picosoc_top.nl.v tapeout/
cp runs/RUN_*/06_final/sdf/picosoc_top.sdf tapeout/
cp runs/RUN_*/06_final/spef/picosoc_top.spef tapeout/

# Copy reports
cp -r runs/RUN_*/06_final/reports tapeout/
cp -r runs/RUN_*/06_final/klayout_drc tapeout/
cp -r runs/RUN_*/06_final/lvs tapeout/

# Zip
cd tapeout
zip -r raven_sg13g2_v1.0.zip *
```

### 8.2 Generate Manifest

```bash
cat > tapeout/manifest.json << 'EOF'
{
    "project": "raven-ihp-sg13g2",
    "version": "1.0",
    "designer": "Chumnarn Punyasai",
    "email": "user@example.com",
    "pdk": "ihp-sg13g2",
    "process": "SG13G2",
    "top_cell": "picosoc_top",
    "die_area_um": [0, 0, 1500, 1500],
    "core_area_um": [50, 50, 1450, 1450],
    "core_voltage": 1.2,
    "io_voltage": 3.3,
    "clock_freq_mhz": 100,
    "estimated_power_mw": 2.6,
    "features": [
        "PicoRV32 RISC-V CPU",
        "32 KB SRAM",
        "TinyML INT8 8x8 systolic array",
        "UART, SPI, GPIO"
    ],
    "license": "Apache 2.0"
}
EOF
```

### 8.3 Final Checklist

```markdown
- [ ] DRC: 0 errors
- [ ] LVS: SUCCESS
- [ ] Antenna: 0 errors
- [ ] STA: setup slack ≥ 0
- [ ] STA: hold slack ≥ 0
- [ ] Power: < 5 mW
- [ ] IR drop: < 5%
- [ ] Manifest.json: filled
- [ ] Datasheet: drafted
- [ ] ZIP package: created
```

### 8.4 Submit to IHP Open MPW

```bash
# Email to: openpdk@ihp-microelectronics.com
# Subject: [MPW] Raven + TinyML Submission v1.0
# Attach: raven_sg13g2_v1.0.zip
```

### 8.5 ✅ Checkpoint

✅ **Output:** Tape-out package พร้อมส่ง
⏱️ **Time:** 1 hour

---

## 9. Final Summary

### 9.1 Total Deliverables

| Phase | Output | Time | Verified |
|---|---|---|---|
| 0 | Container + PDK | 1-2h | ✅ |
| 1 | blinky.gds | 30 min | ✅ |
| 2 | picosoc_top.gds | 20-40 min | ✅ |
| 3 | raven + tinyml gds | 30-60 min | ✅ |
| 4 | sign-off PASS | 2-3h | ✅ |
| 5 | power report | 1-2h | ✅ |
| 6 | tape-out package | 1h | ✅ |
| **Total** | **GDS ready** | **10-15h** | ✅ |

### 9.2 Key Files Generated

```
raven-ihp/
├── src/                          (RTL)
│   ├── picosoc_top.v
│   ├── tinyml_accelerator.v
│   ├── systolic_array_8x8.v
│   ├── pe.v
│   └── picorv32/                 (cloned)
├── config_raven_full.yaml
├── runs/RUN_*/                   (LibreLane output)
│   ├── 01_yosys_synthesis/
│   ├── 02_floorplan/
│   ├── 03_place/
│   ├── 04_cts/
│   ├── 05_route/
│   └── 06_final/
│       ├── gds/picosoc_top.gds   ★
│       ├── reports/
│       └── ...
└── tapeout/                       (ready to submit)
    ├── picosoc_top.gds
    ├── manifest.json
    └── raven_sg13g2_v1.0.zip
```

### 9.3 Metrics (Expected for Raven + TinyML)

| Metric | Value | Target |
|---|---|---|
| **Cell count** | 6,000-8,000 | — |
| **Area** | 0.5-0.7 mm² | < 1.5 × 1.5 mm |
| **Clock** | 100 MHz | ≥ 50 MHz |
| **Setup slack** | ≥ 0.3 ns | ≥ 0 |
| **Hold slack** | ≥ 0.05 ns | ≥ 0 |
| **DRC errors** | 0 | 0 |
| **LVS errors** | 0 | 0 |
| **Power** | 2-3 mW | < 10 mW |
| **IR drop** | < 5% | < 5% |

---

## 10. Troubleshooting Common Issues

### 10.1 `librelane: command not found`

```bash
# ใน container - ตรวจ path
which librelane
# ถ้าไม่เจอ:
source ~/.bashrc
# หรือ run command ตรงๆ:
python -m librelane --pdk ihp-sg13g2 config.yaml
```

### 10.2 PDK not found

```bash
# ตรวจ env
echo $PDK_ROOT
echo $PDK

# ตรวจไฟล์
ls $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/

# ถ้าไม่มี → clone ใหม่
cd $PDK_ROOT
git clone --branch dev --recurse-submodules \
    https://github.com/IHP-GmbH/IHP-Open-PDK.git
```

### 10.3 Out of Memory

```bash
# เพิ่ม Docker memory limit
# Docker Desktop → Settings → Resources → Memory → 16GB

# หรือ limit cores
librelane --pdk ihp-sg13g2 config.yaml -j 4
```

### 10.4 Synthesis Latch

```
ERROR: Found latch in module ...
```

**Fix:** แก้ RTL — ใส่ default ใน `case`:
```verilog
case (sel)
    2'b00: out = a;
    2'b01: out = b;
    2'b10: out = c;
    default: out = '0;  // ← ต้องมี
endcase
```

### 10.5 Routing Overflow

```
ERROR: Routing did not complete
```

**Fix:**
```yaml
PL_TARGET_DENSITY: 0.40    # ลดลง
GLB_RT_OVERFLOW_ITERS: 150
```

### 10.6 LVS Power Mismatch

```
Net "vdd_core" not in layout
```

**Fix:** ใช้ `.nl.v` แทน `.pnl.v` (SG13G2 ไม่มี power pins)

### 10.7 Antenna Violation

```
Metal3 ratio 612 > 400
```

**Fix:**
```yaml
GRT_REPAIR_ANTENNAS: true
GRT_ANTENNA_RATIO: 400
GRT_ANT_DIODES: [sg13g2_dio_ant]
```

### 10.8 Hold Violation

```
Hold slack: -0.05 ns
```

**Fix:**
```yaml
CTS_REPAIR_HOLD_VIOLATIONS: true
CTS_HOLD_MARGIN: 0.10
```

---

## 11. Quick Reference

```bash
# === Setup ===
docker pull hpretl/iic-osic-tools:2026.07
docker run -it --rm -v $(pwd):/work hpretl/iic-osic-tools:2026.07 bash
cd /opt/pdk && git clone --branch dev --recurse-submodules \
    https://github.com/IHP-GmbH/IHP-Open-PDK.git
cd /work

# === Run ===
librelane --pdk ihp-sg13g2 config.yaml

# === Debug ===
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD

# === Sign-off ===
cat runs/RUN_*/06_final/klayout_drc/*.rpt
cat runs/RUN_*/06_final/lvs/*.lvs.rpt
cat runs/RUN_*/06_final/reports/sta_summary.rpt

# === Package ===
cd runs/RUN_*/06_final
zip -r /work/tapeout.zip gds/ lef/ netlist/ sdf/ spef/ reports/
```

---

## 12. Next Steps หลัง Tutorial

ถ้าทำตาม tutorial จบใน 1-2 วัน:

1. **Customize RTL** — เพิ่ม peripheral ที่ตัวเองอยากได้
2. **Optimize** — ปรับ power, area, speed
3. **Submit** — ส่ง IHP Open MPW
4. **Wait 3-4 months** — รอ chip
5. **Bring-up** — test บนบอร์ด

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*เนื้อหา: ตั้งแต่ Docker setup จนถึง tape-out package*
*Time: 10-15 hours (1-2 days)*
