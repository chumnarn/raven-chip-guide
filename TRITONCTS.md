# TritonCTS — Deep Dive
## Clock Tree Synthesis ใน OpenROAD (ใช้ใน LibreLane Flow บน IHP SG13G2)

> **บริบท:** ใช้สร้าง clock tree ของ design `raven` (PicoSoC + PicoRV32) หลังจากผ่าน
> Floorplan → Placement และก่อน Routing

---

## 1. TritonCTS คืออะไร

**TritonCTS** คือ **Clock Tree Synthesis (CTS)** engine ที่พัฒนาโดย
**Iowa State University** (PhD thesis ของ Dr. Kwangwoo Han) แล้ว integrate เข้า
**OpenROAD** เป็น module ตั้งแต่ปี 2019 ปัจจุบันดูแลโดย **The OpenROAD Project**

**บทบาทใน P&R flow:**

```
            ┌──────────────────────┐
            │     TritonCTS        │
            │  (in OpenROAD)       │
            │                      │
RTL → Synth ┤  1. Build sink tree │
FN → FP     │  2. Balance tree     │  ──▶ clock net
Place ─────▶│  3. Insert buffers   │      (buffered)
            │  4. Repair DRC       │
            │                      │
            └──────────────────────┘
                ↓
            04_cts/
            ├── odb/raven.odb
            ├── reports/cts_skew.rpt
            └── logs/cts.log
```

**จุดเด่น:**
- **Open-source** Apache 2.0
- **Multi-clock domain** — รองรับหลาย clock
- **Sink-aware** — ใช้ real pin location จาก ODB
- **Buffer insertion** — algorithm-aware (DME/Deferred-Merge Embedding)
- **Skew/reporting** — แสดง latency/skew report ละเอียด

---

## 2. Clock Tree Concepts (ก่อน dive ลึก)

### 2.1 ทำไมต้องมี Clock Tree?

**ปัญหา:** clock net ต่อกับ flop หลายพันตัว — ถ้าต่อตรง (single driver) จะเกิด:

```
                       ┌─ FF1 (latency 50 ps)
clk_root ──────────────┼─ FF2 (latency 80 ps)  ← skew = 30 ps
                       └─ FF3 (latency 120 ps) ← worst case
```

**clock skew** = max - min latency ระหว่าง flops
**clock latency** = delay จาก clock root ถึง flop's clock pin

**เป้าหมายของ CTS:**
- ลด **skew** (ทุก FF เห็น clock ใกล้เคียงกัน)
- ลด **max latency** (clock edge มาถึงเร็ว)
- รักษา **DRC** (ไม่มี max capacitance / fanout violation)

### 2.2 วิธี CTS แก้ปัญหา — ใส่ Buffer Tree

```
clk_root
   │
   ├──[buf_A]──┬─[buf_A1]── FF1  (latency 100 ps)
   │           ├─[buf_A2]── FF2  (latency 105 ps)
   │           └─[buf_A3]── FF3  (latency 102 ps)
   │
   ├──[buf_B]──┬─[buf_B1]── FF4  (latency 103 ps)
   │           └─[buf_B2]── FF5  (latency 101 ps)
   ...
```

**ผลลัพธ์:** skew ลดลงเหลือ 5 ps (จาก 70 ps)

### 2.3 ศัพท์ที่ต้องรู้

| คำ | ความหมาย |
|---|---|
| **Sink** | clock pin ของ FF / latch (จุดหมายปลายทาง) |
| **Driver** | cell ที่ขับ clock net (root buffer) |
| **Leaf** | buffer ตัวสุดท้ายที่ต่อกับ sink |
| **Branch** | segment ของ tree ที่แยกจาก node หนึ่งไปยังลูกๆ |
| **Topological level** | ระดับของ node ใน tree (root = 0) |
| **TritonCTS Sink** | cell + pin ที่ CTS ต้องไปถึง |

---

## 3. Algorithm — 5 ขั้นตอนหลัก

### 3.1 Stage 1: Topology Building (HTree / Clustering)

**อัลกอริทึม:** Hierarchical clustering + DME (Deferred-Merge Embedding)

```
1. รวม sinks เป็น cluster (เช่น 32 ตัว/cluster)
2. สร้าง Steiner tree ภายใน cluster
3. Merge cluster เป็น super-cluster
4. ทำซ้ำจนเหลือ root
```

**H-Tree pattern** (default สำหรับ regular layouts):

```
    ┌──────────┐
    │          │
 ┌──┴──┐    ┌──┴──┐
 │     │    │     │
┌┴┐  ┌┴┐  ┌┴┐  ┌┴┐
FF FF FF FF FF FF FF FF
```

### 3.2 Stage 2: Wire Balancing

**เป้าหมาย:** ทำให้ path length เท่ากัน

- **Upstream buffering** — ใส่ buf ระหว่าง root กับ branch
- **Downstream tapering** — เพิ่ม drive strength ตาม fanout

### 3.3 Stage 3: Buffer Insertion

**TritonCTS ใส่ buffer ตาม:**
- `max_cap` ของ driver
- `max_fanout`
- `max_wire_length`
- `max_slew`

**Cells ที่ใช้ (SG13G2):**
- `sg13g2_buf_1` (1× drive) — leaf level
- `sg13g2_buf_2` (2× drive)
- `sg13g2_buf_4` (4× drive)
- `sg13g2_buf_8` (8× drive) — root
- `sg13g2_buf_16` (16× drive) — high-fanout clock
- `sg13g2_inv_1`, `sg13g2_inv_2` — for clock polarity

### 3.4 Stage 4: Repair (Post-CTS Optimization)

- **Cap/fanout** violation → upsize buffer
- **Slew** violation → insert buffer
- **Skew degradation** → re-balance local groups

### 3.5 Stage 5: Reporting

Output reports:
- `cts_skew.rpt` — per-clock skew
- `cts_latency.rpt` — per-sink latency
- `cts_buffer_count.rpt` — buffer usage
- `cts_sink_locations.rpt` — pin locations

---

## 4. Input / Output

### Input

| ไฟล์ | คำอธิบาย |
|---|---|
| `*.odb` | ODB จาก placement (with placed cells) |
| `*.sdc` | SDC constraints (clock period, uncertainty, etc.) |
| PDK LEF + Liberty | IHP SG13G2 stdcell library + tech LEF |

### Output

| ไฟล์ | คำอธิบาย |
|---|---|
| `*.odb` | ODB with clock tree inserted |
| `*.def` | DEF with new buffers |
| `*.v` | Updated gate-level netlist (with buffers) |
| `*.sdc` | Updated SDC (propagated clocks) |
| reports | skew, latency, buffer count |
| logs | cts.log |

ใน LibreLane:
```
runs/RUN_<ts>/04_cts/
├── odb/raven.odb
├── def/raven.def
├── sdc/raven.sdc
├── reports/
│   ├── cts_skew.rpt
│   ├── cts_latency.rpt
│   └── cts_buffer_count.rpt
└── logs/
    ├── cts.log
    └── repair_setup.tcl.log
```

---

## 5. Configuration ใน LibreLane

### 5.1 Minimal

```yaml
# config.yaml
CLOCK_PORT: clk_ext
CLOCK_NET:  clk_int
CLOCK_PERIOD: 10.0

CTS_TARGET_SKEW: 0.10            # ns
```

### 5.2 Full (แนะนำสำหรับ Raven บน SG13G2)

```yaml
# === TritonCTS config ===

# Clock definition
CLOCK_PORT: clk_ext
CLOCK_NET:  clk_int
CLOCK_PERIOD: 10.0                # 100 MHz
CLOCK_LOAD:  0.05                 # pF
CLOCK_DRIVING_CELL: sg13g2_buf_8

# Targets
CTS_TARGET_SKEW: 0.10            # ns (10% of period = 1 ns)
CTS_MAX_SKEW: 0.20               # ns
CTS_SINK_CLUSTERING: true         # cluster close sinks
CTS_SINK_CLUSTERING_MAX_DIAMETER: 50   # µm

# Buffer selection
CTS_ROOT_BUFFER: sg13g2_buf_8
CTS_CLK_BUFFERS:
    - sg13g2_buf_1
    - sg13g2_buf_2
    - sg13g2_buf_4
    - sg13g2_buf_8
    - sg13g2_buf_16
CTS_MAX_CAP: 0.5                  # pF
CTS_MAX_FANOUT: 32
CTS_MAX_WIRE_LENGTH: 200          # µm
CTS_MAX_SLEW: 0.3                 # ns

# Algorithm
CTS_ALGORITHM: tree               # 'tree' or 'h-tree'
CTS_LATENCY_BALANCING: true
CTS_LEAF_COUNT_BALANCE: 1         # 1 = perfect balance, 0 = greedy
CTS_DUMMY_LOAD_DERATE: 0.0        # derate for clock uncertainty

# Post-CTS repair
CTS_REPAIR_HOLD_VIOLATIONS: true  # insert hold buffers
CTS_REPAIR_MAX_ITERATIONS: 10

# Reporting
CTS_REPORT_SKEW: true
CTS_REPORT_LATENCY: true
```

### 5.3 Multi-Clock Config (สำหรับ Raven ที่มี 2 clocks)

Raven มี 2 clock domains:
- **clk_int** = 100 MHz (main)
- **rc_osc_100k** = 100 kHz (low-power)

```yaml
# config.yaml
CLOCKS:
    - name: clk_int
      period: 10.0                # 100 MHz
      port: clk_int
      driving_cell: sg13g2_buf_8
    - name: rc_osc
      period: 10000.0             # 100 kHz
      port: rc_osc_100k
      driving_cell: sg13g2_buf_2
```

TritonCTS จะสร้าง **2 clock tree แยกกัน** โดยอัตโนมัติ

### 5.4 H-Tree vs Tree

```yaml
# H-Tree — regular, symmetric (เหมาะกับ dense clock domain)
CTS_ALGORITHM: h-tree
CTS_H_TREE_MAX_SINK_DIAMETER: 100  # µm — limit cluster size

# Tree — irregular, ตาม placement (เหมาะกับ mixed)
CTS_ALGORITHM: tree
```

**คำแนะนำ:** สำหรับ Raven (small design, single clock) → `tree` ก็เพียงพอ

---

## 6. How TritonCTS Integrates ใน LibreLane

```
LibreLane flow
    │
    ├─ 01_synthesis
    ├─ 02_floorplan
    ├─ 03_place
    │
    ├─ 04_cts                    ← ★ TritonCTS stage
    │    │
    │    ├─ check_macro/placement OK
    │    ├─ read_sdc              ← CLOCK_PORT, CLOCK_PERIOD
    │    ├─ clock_tree_synthesis  ← TritonCTS
    │    ├─ repair_timing         ← post-CTS hold fix
    │    └─ write_odb/def/sdc
    │
    ├─ 05_route
    └─ 06_final
```

**ตัวอย่าง `cts.tcl` ที่ LibreLane generate:**

```tcl
# runs/RUN_*/04_cts/scripts/cts.tcl
set_cmd_units -time ns -capacitance pF

# Define clock
create_clock -name clk_int -period 10.0 [get_ports clk_ext]

# Run TritonCTS
clock_tree_synthesis -root_buf sg13g2_buf_8 \
                     -buf_list {sg13g2_buf_1 sg13g2_buf_2 \
                                sg13g2_buf_4 sg13g2_buf_8 \
                                sg13g2_buf_16} \
                     -max_cap 0.5 \
                     -max_slew 0.3 \
                     -max_wire_length 200 \
                     -target_skew 0.10 \
                     -sink_clustering_enable \
                     -report_skew cts_skew.rpt

# Repair setup/hold
repair_timing -setup -hold \
              -setup_margin 0.05 \
              -hold_margin 0.05
```

---

## 7. Debug CTS Issues

### 7.1 ดู Skew Report

```bash
cat runs/RUN_*/04_cts/reports/cts_skew.rpt
```

ตัวอย่าง output:
```
Clock: clk_int
  Sinks: 4523
  Max latency:  1.234 ns
  Min latency:  1.098 ns
  Average:      1.165 ns
  Skew:         0.136 ns           ← ✓ < target 0.10 (slightly over)
  Buffer levels: 7
  Buffer count: 89
    - sg13g2_buf_1:  42
    - sg13g2_buf_2:  23
    - sg13g2_buf_4:  15
    - sg13g2_buf_8:  8
    - sg13g2_buf_16: 1
```

### 7.2 ดู Latency Report

```bash
cat runs/RUN_*/04_cts/reports/cts_latency.rpt
```

### 7.3 GUI Debug

```bash
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD
# → Tools → Clock → View Tree
# → แสดง clock tree เป็นเส้น + buffers
```

### 7.4 Specific Errors

| Error | สาเหตุ | วิธีแก้ |
|---|---|---|
| `[CTS-001] No sinks found` | Clock net ไม่ต่อกับ FF | ตรวจ CLOCK_NET, RTL connection |
| `[CTS-002] Fanout > 32` | Clock net โดน route โดยตรง | ใช้ buffer tree |
| `[CTS-005] Skew target not met` | Design ใหญ่, sink กระจัดกระจาย | เพิ่ม `CTS_MAX_WIRE_LENGTH`, ใช้ H-tree |
| `[CTS-008] Max cap exceeded` | buffer drive ไม่พอ | ใช้ `sg13g2_buf_16` ที่ root |
| `[CTS-010] Buffer not in Liberty` | ชื่อ cell ผิด | ตรวจ `$PDK_ROOT/libs.ref/.../*.lib` |
| `[CTS-015] DRC error after CTS` | CTS buffer ไม่รู้ LEF rule | เปิด KLayout DRC ดู |

---

## 8. Raven-specific Optimization

### 8.1 Raven Clock Tree Profile

Raven (PicoSoC + PicoRV32) มีลักษณะ:
- **CPU clock** = 100 MHz
- **FIFO/WB bridge** = 100 MHz
- **ADC clock** = derived (e.g. 50 MHz)
- **OT alarm** = 100 kHz (low-power domain)

**Sink count estimate:**
- PicoRV32: ≈ 2,500 FFs (pipeline + regfile)
- SRAM controller: ≈ 200 FFs
- UART/SPI/GPIO: ≈ 300 FFs
- ADC/DAC interface: ≈ 100 FFs
- **Total:** ≈ 3,000 - 4,000 sinks

### 8.2 คำแนะนำเฉพาะ SG13G2

```yaml
# config.yaml — Raven on IHP SG13G2
CLOCK_PORT: clk_ext
CLOCK_NET:  clk_int
CLOCK_PERIOD: 10.0

# === CTS — tuned for SG13G2 ===
CTS_TARGET_SKEW: 0.10
CTS_MAX_SKEW: 0.20
CTS_ROOT_BUFFER: sg13g2_buf_8
CTS_CLK_BUFFERS:
    - sg13g2_buf_1
    - sg13g2_buf_2
    - sg13g2_buf_4
    - sg13g2_buf_8
    - sg13g2_buf_16
CTS_MAX_CAP: 0.5                  # pF
CTS_MAX_FANOUT: 32
CTS_MAX_WIRE_LENGTH: 200          # µm
CTS_MAX_SLEW: 0.3                 # ns
CTS_SINK_CLUSTERING: true
CTS_LATENCY_BALANCING: true
CTS_REPAIR_HOLD_VIOLATIONS: true
```

**เหตุผลของแต่ละค่า:**
- `CTS_MAX_FANOUT: 32` — เหมาะกับ SG13G2 buf_8 (drive ≈ 0.5 pF)
- `CTS_MAX_WIRE_LENGTH: 200 µm` — die 1.5×1.5 mm, แต่ละ subtree เล็กกว่านี้
- `CTS_MAX_SLEW: 0.3 ns` — period = 10 ns, slew ≤ 3% of period

### 8.3 ถ้า PicoSoC มี Internal Clock Divider

```verilog
// ตัวอย่าง — divider ใน clock_gen.v
always @(posedge clk_int) begin
    if (rst_sync) begin
        div2_clk <= 0;
        div4_clk <= 0;
    end else begin
        div2_clk <= ~div2_clk;
        div4_clk <= div2_clk ? ~div4_clk : div4_clk;
    end
end
```

TritonCTS จะ **track generated clock** ผ่าน `create_generated_clock` ใน SDC

ใน LibreLane config:
```yaml
VERILOG_DEFINES:
    - CLOCK_DIV2=1
```

หรือ SDC file:
```tcl
# raven.sdc
create_generated_clock -name div2_clk \
    -source [get_ports clk_int] \
    -divide_by 2 \
    [get_pins u_clkgen/div2_reg/Q]
```

---

## 9. Common Issues & Fixes

### 9.1 Skew มากเกินไป

**อาการ:** `skew = 0.5 ns > target 0.1 ns`

**สาเหตุ:**
1. Sink กระจัดกระจายมาก
2. Placement ไม่สม่ำเสมอ
3. Buffer drive ไม่พอ

**แก้:**
```yaml
# เพิ่ม iterations
CTS_LEAF_COUNT_BALANCE: 1

# ใช้ H-tree สำหรับ regular clock
CTS_ALGORITHM: h-tree
CTS_H_TREE_MAX_SINK_DIAMETER: 80

# เพิ่ม buffer levels
CTS_CLK_BUFFERS:
    - sg13g2_buf_1
    - sg13g2_buf_2
    - sg13g2_buf_4
    - sg13g2_buf_8
    - sg13g2_buf_16
    - sg13g2_buf_32       # ← เพิ่ม
```

### 9.2 Max Cap Violation ที่ Clock Driver

**อาการ:** log เตือน `Max cap exceeded at u_clkgen/buf_inst`

**แก้:**
```yaml
# เพิ่ม drive
CTS_ROOT_BUFFER: sg13g2_buf_16   # ↑ จาก buf_8

# ลด max cap limit (TritonCTS จะใส่ buffer เร็วขึ้น)
CTS_MAX_CAP: 0.3                 # ↓ จาก 0.5
```

### 9.3 Hold Violation หลัง CTS

**อาการ:** `Hold slack = -0.05 ns`

**แก้:**
```yaml
# เปิด repair
CTS_REPAIR_HOLD_VIOLATIONS: true

# เพิ่ม margin
CTS_HOLD_MARGIN: 0.05
```

หรือใน OpenROAD:
```tcl
repair_timing -hold -hold_margin 0.05
```

### 9.4 ไม่สร้าง CTS

**อาการ:** CTS stage เสร็จเร็ว แต่ไม่มี buffer ใน netlist

**สาเหตุ:** LibreLane ไม่ detect `CLOCK_PORT` หรือ net ไม่ตรง

**แก้:**
```yaml
# ตรวจให้ตรงกับ Verilog
CLOCK_PORT: clk_ext      # ← port name (input ของ top)
CLOCK_NET:  clk_int      # ← net name ที่ fanout ไปทั่ว

# ดูว่าไฟล์รู้จัก clock
grep "clk_int" runs/RUN_*/04_cts/scripts/cts.tcl
```

### 9.5 CTS ทำให้ Congestion แย่ลง

**อาการ:** หลัง CTS → routing overflow เพิ่ม

**แก้:**
```yaml
# ลด clock buffer ที่ root
CTS_ROOT_BUFFER: sg13g2_buf_4     # ↓ จาก buf_8

# จำกัด wire length
CTS_MAX_WIRE_LENGTH: 150          # ↓ จาก 200

# กระจาย clock layer ให้ดีขึ้น
ROUTING_LAYERS:
    clock: [M3, M4, M5]
```

---

## 10. Post-CTS STA

หลัง CTS เสร็จ ควรตรวจ timing ทันที:

```bash
# ใน OpenROAD shell
openroad -gui
read_db runs/RUN_*/04_cts/odb/raven.odb
read_lib $env(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
read_sdc runs/RUN_*/04_cts/sdc/raven.sdc

# Run STA
set_propagated_clock [get_clocks clk_int]
report_clock_skew
report_timing -delay min -path_type summary  # hold
report_timing -delay max -path_type summary  # setup
```

**เป้าหมาย:**
- Setup slack ≥ 0
- Hold slack ≥ 0
- Skew < target

---

## 11. CTS vs. Manual Clock Tree

| Aspect | TritonCTS (auto) | Manual |
|---|---|---|
| Speed | เร็ว (1-2 นาที) | ช้า (หลายชม.) |
| Quality | ดี (80-90% optimal) | เยี่ยม (custom-tuned) |
| DRC | ตรวจอัตโนมัติ | ตรวจเอง |
| Flexibility | จำกัด (config เท่านั้น) | ไม่จำกัด |
| Use case | First-time silicon, tape-out | Re-spin, optimization |

**คำแนะนำ:** ใช้ TritonCTS เป็น default — manual override เฉพาะเมื่อมี specific reason
(e.g. multi-VT clock, redundant clock path, scan clock)

---

## 12. References

| Resource | URL |
|---|---|
| TritonCTS paper (ICCAD 2019) | https://www.cerc.utexas.edu/jaa/v18/JAA18-19-2-Kang.pdf |
| OpenROAD CTS docs | https://openroad.readthedocs.io/en/latest/main/src/cts/README.html |
| OpenROAD GitHub | https://github.com/The-OpenROAD-Project/OpenROAD |
| SG13G2 stdcell lib | `$PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib` |
| LibreLane CTS scripts | `librelane/scripts/openroad/cts/` |

---

## 13. Quick Reference: คำสั่ง

```bash
# 1. ดู skew report
cat runs/RUN_*/04_cts/reports/cts_skew.rpt

# 2. ดู latency
cat runs/RUN_*/04_cts/reports/cts_latency.rpt

# 3. ดู buffer count
cat runs/RUN_*/04_cts/reports/cts_buffer_count.rpt

# 4. นับ clock buffer ใน netlist
grep -c "^.*sg13g2_buf" runs/RUN_*/04_cts/odb/raven.odb || true
# (ดูใน .v แทน)
grep "sg13g2_buf" runs/RUN_*/04_cts/sdf/raven.sdf | head

# 5. เปิด GUI
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD
# → Tools → Clock → View Tree

# 6. รัน CTS แยก (advanced)
openroad -gui
# ดูตัวอย่างใน section 6 (cts.tcl)
```

---

## 14. Raven CTS Targets (ตัวอย่าง expected output)

| Metric | Target | คำอธิบาย |
|---|---|---|
| Skew | < 0.10 ns | 1% ของ period |
| Max latency | < 2.0 ns | 20% ของ period |
| Min latency | > 0.5 ns | ไม่ใกล้ root เกินไป (hold) |
| Buffer levels | 5-7 | ไม่ลึกเกิน (delay) ไม่ตื้นเกิน (skew) |
| Hold slack | ≥ 0 ns | post-CTS |
| Setup slack | ≥ 0 ns | post-CTS |
| Clock power | < 10% of total | เป้าหมาย general |

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก OpenROAD docs, TritonCTS paper, IHP Open PDK docs*
