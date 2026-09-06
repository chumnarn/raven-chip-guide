# Troubleshooting — Raven on IHP SG13G2

> คู่มือแก้ปัญหาที่เจอบ่อยในระหว่าง full chip implementation

---

## A. Environment / Installation

### A.1 `librelane: command not found`

**สาเหตุ:** ยังไม่ได้ activate Nix shell หรือ venv

**แก้:**
```bash
# Nix
cd librelane && nix-shell

# pip
source ~/.librelane-venv/bin/activate

# Docker
docker run -it --rm -v $(pwd):/work hpretl/iic-osic-tools:2026.07
```

### A.2 `PDK not found: ihp-sg13g2`

**สาเหตุ:** `PDK_ROOT` ผิด หรือ PDK ยังไม่ได้ clone

**แก้:**
```bash
# ตรวจ
echo $PDK_ROOT
ls $PDK_ROOT/ihp-sg13g2/libs.ref/

# ถ้าไม่มี → clone
mkdir -p ~/pdk && cd ~/pdk
git clone --branch dev --recurse-submodules https://github.com/IHP-GmbH/IHP-Open-PDK.git
export PDK_ROOT=$PWD/IHP-Open-PDK
export PDK=ihp-sg13g2
```

### A.3 Submodule ของ IHP-Open-PDK ไม่ครบ

**อาการ:** `KLayout SG13G2 tech not found`

**แก้:**
```bash
cd $PDK_ROOT
git submodule update --init --recursive
```

---

## B. RTL / Synthesis (Yosys)

### B.1 `ERROR: Module picosoc not found`

**สาเหตุ:** ไม่ได้ระบุไฟล์ PicoSoC ใน `VERILOG_FILES`

**แก้:**
```yaml
VERILOG_FILES:
    - dir::src/raven.v
    - dir::src/picorv32/picorv32.v    # ★
    - dir::src/picorv32/picosoc.v      # ★
    - dir::src/picorv32/spimemio.v     # ★
    - dir::src/picorv32/simpleuart.v   # ★
    - dir::src/picorv32/spiflash.v     # ★
    - dir::src/gpio_ctrl.v
    # ... peripherals
```

### B.2 `WARNING: Latch inferred for signal ...`

**สาเหตุ:** ใน always block ไม่ได้ระบุทุก branch → synthesis สร้าง latch

**แก้:**
```verilog
// ❌ BAD
always @(*) begin
    if (sel)
        out = a;
    // else: ไม่กำหนด → latch!
end

// ✅ GOOD
always @(*) begin
    if (sel)
        out = a;
    else
        out = b;     // ครบทุก branch
end
```

### B.3 `Module ... referenced but not part of the design`

**สาเหตุ:** Top module ไม่ตรงกับ `DESIGN_NAME` หรือมีหลาย top

**แก้:**
```yaml
DESIGN_NAME: raven         # ต้องตรงกับชื่อ module ใน .v
```

ตรวจในไฟล์:
```bash
grep -E "^module " src/raven.v
# ต้องเห็น: module raven (...
```

### B.4 `No cell found for ...` ใน synthesis

**สาเหตุ:** ใช้ stdcell ที่ไม่มีใน SG13G2 PDK

**แก้:**
```bash
# ดูว่ามี stdcell อะไรบ้าง
ls $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/
# sg13g2_stdcell.lib
# sg13g2_stdcell_fast.lib
# sg13g2_stdcell_slow.lib
# sg13g2_stdcell_slowest.lib

grep -E "cell " $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib | head -20
# sg13g2_inv_1, sg13g2_nand2_1, sg13g2_buf_8, ...
```

---

## C. Floorplan / Place

### C.1 `DIE_AREA too small for utilization`

**สาเหตุ:** area ที่ต้องการ > die area

**แก้:**
```yaml
# เพิ่ม die
DIE_AREA: 0 0 2000 2000
# หรือลด target density
PL_TARGET_DENSITY: 0.40
```

### C.2 `Macro placement failed: SRAM_32K not found`

**สาเหตุ:** ไม่ได้ declare SRAM เป็น macro

**แก้:**
```yaml
# ถ้าใช้ behavioral memory → ไม่ต้องประกาศ macro
# ถ้าใช้ hard macro เพิ่ม
EXTRA_LEFS:
    - $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.lef
EXTRA_GDS_FILES:
    - $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.gds
MACROS:
    - name: sram_32x1024
      lef: $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.lef
      gds: $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.gds
      verilog: $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_sram/sg13g2_sram.v
```

### C.3 `Pin not placed: clk_ext`

**สาเหตุ:** `pin_order.cfg` ขาด pin หรือ format ผิด

**แก้:** ตรวจ `pin_order.cfg`:
```text
clk_ext  met4  bottom  0
#       ^layer
#             ^side (top/right/bottom/left)
#                       ^position (0-based)
```

---

## D. Clock Tree

### D.1 `CTS target skew not met: 0.45 ns > 0.1 ns`

**สาเหตุ:** die ใหญ่ หรือมี FF กระจายตัวมาก

**แก้:**
```yaml
# ขยาย tolerance
CTS_TARGET_SKEW: 0.20
CTS_MAX_SKEW: 0.30

# ใช้ buffer แรงขึ้น
CTS_CLK_BUFFERS:
    - sg13g2_buf_16
    - sg13g2_buf_32
```

### D.2 `Clock buffer not found: sg13g2_buf_8`

**แก้:** ตรวจชื่อ cell ใน PDK:
```bash
grep -E "sg13g2_buf" $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib | head
# ชื่ออาจต่างจากที่คาด เช่น sg13g2_buf_4, sg13g2_buf_8, sg13g2_buf_16
```

---

## E. Routing

### E.1 `Detailed routing did not complete`

**สาเหตุ:** Congestion, density สูง, antenna violations

**แก้:**
```yaml
# ลด density
PL_TARGET_DENSITY: 0.40

# เพิ่ม routing iterations
GLB_RT_OVERFLOW_ITERS: 100
GLB_RT_LSEFFORT: 20

# Antenna repair
GRT_REPAIR_ANTENNAS: true
```

### E.2 `Antenna violation: ratio 1000 > 400`

**แก้:**
```yaml
GRT_REPAIR_ANTENNAS: true
GRT_ANTENNA_RATIO: 1000
GRT_ANT_DIODES:
    - sg13g2_dio_ant
```

### E.3 `DRC violation: M1.SPACING < 0.05`

**แก้:**
- เปิด KLayout ดู violation layer-by-layer
- ลด density → เพิ่ม `FP_CORE_UTIL` margin
- เพิ่ม `MINTURN` หรือ `MINWIDTH` ใน layer config

---

## F. Timing (STA)

### F.1 Setup violation: `slack = -0.32 ns`

**สาเหตุ:** Critical path ยาวเกิน clock period

**แก้:**
```yaml
# ลด clock period (ต้องทำงานที่ความถี่ต่ำลง)
CLOCK_PERIOD: 12.0  # 83 MHz แทน 100 MHz

# หรือ timing-driven หนักขึ้น
SYNTH_STRATEGY: DELAY 3
PL_TIME_DRIVEN: true

# หรือแก้ RTL:
# - pipeline ตัด critical path
# - เพิ่ม register ในจุดที่ path ยาว
```

### F.2 Hold violation: `slack = -0.15 ns`

**สาเหตุ:** data path เร็วเกินไป เทียบกับ clock

**แก้:**
- OpenROAD จัดการให้อัตโนมัติ (insert hold buffer)
- ถ้ายังไม่ผ่าน:
  ```yaml
  GRT_REPAIR_HOLD: true
  GRT_HOLD_SLACK_MARGIN: 0.05
  ```

---

## G. DRC / LVS (Sign-off)

### G.1 `KLayout DRC failed with N errors`

**ขั้นตอน debug:**

```bash
# 1. เปิด GUI
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout

# 2. Run DRC ใน KLayout:
#    Tools → DRC → Run
#    เลือก deck: $PDK_ROOT/ihp-sg13g2/libs.tech/klayout/drc/sg13g2.lydrc
#
# 3. คลิกที่ error → highlight → ดู layer

# 4. แก้ตาม rule:
#    - spacing → ขยับ wire/cell
#    - min area → ขยาย via/stub
#    - notch → ปรับ routing pattern
```

### G.2 `LVS failed: nets mismatch`

**สาเหตุ:** GDS extracted netlist ไม่ตรงกับ gate-level Verilog

**Debug:**
```bash
# ดู LVS report
cat runs/RUN_*/06_final/lvs/*.lvs.rpt

# จะเห็นบรรทัดแบบ:
# Net "adc_data[0]" missing in extracted netlist
# Net "vss" mismatched
# Cell "sg13g2_buf_8" not found
```

**สาเหตุที่พบบ่อย:**
1. Power/ground net ไม่ตรงกัน → ตรวจ `VDD_NETS`, `GND_NET`
2. มี cell ใน Verilog ที่ไม่มีใน PDK
3. Tristate buffers / bidirectional ไม่ได้ model ถูกต้อง

### G.3 `Magic DRC: unsupported technology SG13G2`

**แก้:** ปิด Magic ใน config.yaml:
```yaml
RUN_MAGIC_DRC: false
RUN_MAGIC_SPICE_EXTRACT: false
RUN_MAGIC_LVS: false
```

---

## H. Gate-Level Simulation

### H.1 `Module not found: $random`

**สาเหตุ:** Verilog-2001 `$random` ใน netlist ไม่ support ใน testbench

**แก้:** ใช้ `VERILOG_DEFINES` เพื่อ disable ตัว random
```yaml
VERILOG_DEFINES:
    - NO_RANDOM_INIT
```

### H.2 SDF annotation warning: `port mismatch`

**สาเหตุ:** SDF มี port ที่ netlist ไม่มี (เช่น scan chain)

**แก้:** ดูว่าใช้ `.pnl.v` (powered) หรือ `.nl.v` (unpowered):
- IHP SG13G2 models ไม่มี power pins → ใช้ `.nl.v`
- Sky130 models มี → ใช้ `.pnl.v`

---

## I. Performance / Memory

### I.1 OpenROAD killed (OOM)

**แก้:**
```bash
# 1. ลด parallel jobs
NUM_CORES=4 librelane --pdk ihp-sg13g2 config.yaml

# 2. เพิ่ม swap
sudo fallocate -l 32G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile

# 3. ลด density / die area ถ้า die ใหญ่ไป
```

### I.2 Synthesis takes > 1 hour

**แก้:**
```yaml
SYNTH_STRATEGY: AREA 0       # เร็วที่สุด
SYNTH_NO_FLAT: true          # ไม่ flatten hierarchy
```

---

## J. IHP SG13G2 Specific

### J.1 `sg13g2_stdcell not found`

**สาเหตุ:** variant ผิด

**แก้:**
```bash
ls $PDK_ROOT/$PDK/libs.ref/
# ดูว่ามีอะไรบ้าง:
# sg13g2_stdcell/  (digital stdcell)
# sg13g2_sram/      (SRAM compiler output)
# sg13g2_io/        (I/O cells)
```

### J.2 Power intent: SG13G2 supports 1.2 V core

**ตรวจ:**
```yaml
VDD_NETS: [vdd_core]
GND_NET:  vss
# vdd_core nominal = 1.2 V
# I/O pads: 1.5 / 1.8 / 2.5 / 3.3 V (configurable ผ่าน pad)
```

### J.3 `IHP shuttle call closed`

IHP shuttle เปิดรับแบบเป็นรอบๆ ติดตามที่:
- https://www.ihp-microelectronics.com/services/research-and-prototyping-service/fast-design-enablement/open-source-pdk
- Mailing list: openpdk@ihp-microelectronics.com

---

## K. เครื่องมือ Debug เพิ่มเติม

```bash
# 1. ดู OpenDB (database ของ OpenROAD)
openroad -gui
# read_lib $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
# read_def runs/RUN_*/06_final/def/raven.def
# read_verilog runs/RUN_*/06_final/netlist/raven.nl.v
# fit
# draw_pnr  ← ดู layout

# 2. ดู Gate-level netlist เป็น schematic
netlistsvg runs/RUN_*/06_final/netlist/raven.nl.v -o raven_schematic.svg

# 3. นับ cells
grep -c "^\s*sg13g2" runs/RUN_*/01_yosys_synthesis/synthesis.v
# → ใช้บอก area estimation

# 4. Debug congestion
cat runs/RUN_*/05_route/reports/congestion.rpt
# overflow > 0 → ปัญหา routing

# 5. Netgen LVS direct
netgen -batch lvs \
    "runs/RUN_*/06_final/netlist/raven.nl.v raven" \
    "runs/RUN_*/06_final/gds/raven.gds raven" \
    $PDK_ROOT/$PDK/libs.tech/netgen/sg13g2_setup.tcl \
    /dev/null
```

---

## L. Checklist ก่อนถามในชุมชน

เมื่อจะถามใน Discord / GitHub issue ให้แนบ:

- [ ] LibreLane version (`librelane --version`)
- [ ] PDK version (`cd $PDK_ROOT && git rev-parse HEAD`)
- [ ] Full config.yaml
- [ ] Synthesis report
- [ ] ขั้นตอนที่ crash + log file
- [ ] `runs/RUN_*/config.tcl` (auto-generated)
- [ ] คำสั่งที่ใช้ run

**ช่องทางถาม:**
- Efabless: https://efabless.com/discord
- LibreLane: https://github.com/librelane/librelane/discussions
- IHP Open PDK: https://github.com/IHP-GmbH/IHP-Open-PDK/issues
