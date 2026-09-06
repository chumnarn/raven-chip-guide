# TritonRoute — Deep Dive
## Detail Router ใน OpenROAD (ใช้ใน LibreLane Flow บน IHP SG13G2)

> **บริบท:** ใช้ในการ route design `raven` (PicoSoC + PicoRV32) หลังจากผ่าน stage
> Floorplan → Placement → CTS ใน LibreLane

---

## 1. TritonRoute คืออะไร

**TritonRoute** คือ **detail router** ที่พัฒนาโดย **Iowa State University** (PhD thesis ของ
Dr. Mingyu Woo, Prof. Kia Bazargan) แล้ว integrate เข้า **OpenROAD** ตั้งแต่ปี 2019
ปัจจุบันดูแลโดย **The OpenROAD Project** (เดียวกับ OpenROAD GUI)

**บทบาทใน P&R flow:**

```
            ┌─────────────────────────┐
            │     TritonRoute        │
            │  (in OpenROAD binary)  │
            │                         │
RTL → Yosys─┤  Global Route   (Stage 1)
FN → FP     │  Track Assign   (Stage 2)
Place       │  Detail Route   (Stage 3)
CTS  ──────▶│  Repair         (Stage 4)  ────▶ DEF + GDS
            │                         │
            └─────────────────────────┘
```

**จุดเด่น:**
- **Open-source** — Apache 2.0
- **Multi-threaded** — scale ตาม CPU cores
- **Pin-access-aware** — รู้จัก pin geometry ของ cell
- **DRC-aware** — ตรวจ design rules แบบ incremental ระหว่าง route
- **Native OpenDB integration** — ไม่ต้อง convert ไปมา
- **Initial DR + Maze routing** — 2-pass algorithm

---

## 2. Input / Output

### Input

| ไฟล์ | คำอธิบาย |
|---|---|
| `*.odb` | OpenDB — DEF + LEF + netlist + library (รวมจาก CTS) |
| `*.sdc` | (optional) timing constraints |
| PDK LEF/tech | IHP SG13G2 LEF + tech LEF (`sg13g2.lef`, `sg13g2.tech.lef`) |
| PDK Liberty | timing library (สำหรับ timing-driven) |

### Output

| ไฟล์ | คำอธิบาย |
|---|---|
| `*.def` | routed DEF (wires + vias placed) |
| `*.odb` | routed ODB |
| `*.spef` | (optional) parasitic extraction สำหรับ STA |
| `route_guide` | (internal) guide ของ global route |
| logs | per-stage log |

ในบริบท LibreLane:
```
runs/RUN_<ts>/05_route/
├── logs/
│   ├── global.log
│   ├── track.log
│   ├── detail.log
│   └── repair.log
├── reports/
│   ├── congestion.rpt
│   └── antenna.rpt
├── def/raven.def
├── odb/raven.odb
└── spef/raven.spef
```

---

## 3. Algorithm — 4 ขั้นตอนหลัก

### 3.1 Stage 1: Global Route (GR)

**เป้าหมาย:** หา "เส้นทางคร่าวๆ" ผ่าน **GCell grid** (ไม่ใช่ลายละเอียดของ wire)

**อัลกอริทึม:** Multi-commodity flow + box expansion
- หาร capacity ของ GCell แต่ละช่อง (per layer/direction)
- พยายาม balance utilization ≤ 1.0

**ตัวอย่าง GCell grid:**

```
┌──┬──┬──┬──┬──┐
│A1│A2│A3│A4│A5│  ← GCell columns
├──┼──┼──┼──┼──┤
│B1│B2│B3│B4│B5│  (แต่ละ GCell = 5×5 µm โดย default)
├──┼──┼──┼──┼──┤
│C1│C2│C3│C4│C5│
└──┴──┴──┴──┴──┘
```

**Parameters ที่ควบคุม:**
- `GRT_GCELL` — GCell dimension (µm)
- `GRT_CAPACITY_ADJUSTMENT` — adjust capacity (ลด congestion penalty)
- `GRT_OVERFLOW_ITERS` — iteration สูงสุด

### 3.2 Stage 2: Track Assignment (TA)

**เป้าหมาย:** แปลง GR guides → **track assignment**
- แต่ละ layer มี **routing tracks** (เช่น M1 แนวนอน pitch 0.34 µm)
- เลือก track ที่ตรงกับ design rules

**สำหรับ SG13G2:**

| Layer | Direction | Pitch | Width | Spacing |
|---|---|---|---|---|
| M1 | Horizontal | 0.34 µm | 0.20 µm | 0.14 µm |
| M2 | Vertical | 0.34 µm | 0.20 µm | 0.14 µm |
| M3 | Horizontal | 0.50 µm | 0.30 µm | 0.20 µm |
| M4 | Vertical | 0.50 µm | 0.30 µm | 0.20 µm |
| M5 | Horizontal | 0.80 µm | 0.40 µm | 0.40 µm |
| TopMetal1 | Vertical | 4.00 µm | 2.00 µm | 2.00 µm |
| TopMetal2 | Horizontal | 4.00 µm | 2.00 µm | 2.00 µm |

*(ค่าจริงดูจาก IHP-Open-PDK `sg13g2.tech.lef`)*

### 3.3 Stage 3: Detail Route (DR)

**เป้าหมาย:** วาง wire + via จริง ตาม design rules

**อัลกอริทึม:**
1. **Initial routing** — rip-up & reroute
2. **Maze routing (A* search)** — สำหรับ unconnected nets
3. **DRC-aware** — ตรวจ spacing, width, via, enclosure ทุก step
4. **Parallel rip-up** — เมื่อเจอ violation → rip net ที่เกี่ยวข้อง → reroute

**ตัวอย่าง violation ที่ detail router ตรวจ:**
- M1.SPACING < 0.14 µm
- VIA.WIDTH < 0.20 µm
- ENCLOSURE (M2.ENC_VIA1) < 0.005 µm
- EOL.SPACING (end-of-line spacing)
- MINSTEP (min step length)

### 3.4 Stage 4: Repair (Post-route)

**ทำเมื่อ DR จบแล้ว:**
- **Antenna repair** — ใส่ diode สำหรับ long wire
- **Hold fix** — insert buffer เพื่อแก้ hold violation
- **Via patching** — switch to higher yield via
- **Wire widening** — short high-current path

---

## 4. Configuration ใน LibreLane

LibreLane pass `ROUTING_*` / `GRT_*` ไปยัง `route.tcl` ของ OpenROAD

### 4.1 Minimal (รันได้เลย)

```yaml
# config.yaml
ROUTING_STRATEGY: default        # default / low_congestion / no_dr
GLB_RT_OVERFLOW_ITERS: 50        # global route iterations
GRT_REPAIR_ANTENNAS: true        # antenna repair
```

### 4.2 Full (แนะนำสำหรับ Raven บน SG13G2)

```yaml
# === TritonRoute / OpenROAD routing config ===

# Strategy
ROUTING_STRATEGY: default

# Global route
GLB_RT_OVERFLOW_ITERS: 100       # เพิ่มเพื่อให้ converge ดี
GLB_RT_ADJUSTMENT: 0.5           # capacity adjustment (0-1)
GLB_RT_LSEFFORT: 10              # layer-specific effort
GLB_RT_MACRO_EXTENSION: 2        # halo around macros (µm)
GLB_RT_MIN_ACCESS_POINTS: 3      # min access points per pin
GLB_RT_ALLOW_CONGESTION: false   # fail on overflow > 0
GLB_RT_USE_VIA25: true           # prefer stacked vias

# GCell
GRT_GCELL: 5.0                   # µm — ใหญ่ขึ้น = เร็วขึ้น แต่ guide หยาบ

# Track assignment
GRT_TA_ITER: 20                  # TA iterations

# Detail route
GRT_DR_ITER: 30                  # DR iterations
GRT_DR_MIN_WIRE: 0.10            # min wire width
GRT_DR_MIN_VIA: 1                # 1x1 via (smallest)
GRT_DR_PREFER_BIGGER_VIA: false  # prefer smallest via
GRT_DR_REDUCE: true              # rip-up & reroute

# Antenna
GRT_REPAIR_ANTENNAS: true
GRT_ANTENNA_RATIO: 400           # threshold
GRT_ANTENNA_GATE_SIZE: 1.0       # µm²
GRT_ANT_DIODES:
    - sg13g2_dio_ant             # antenna diode cell
```

### 4.3 Per-layer Override (Advanced)

ถ้าต้องการ route layer ใด layer หนึ่งเป็นพิเศษ:

```yaml
# ใช้ M3/M4 สำหรับ long nets, M1/M2 สำหรับ local
ROUTING_LAYER_ADJUSTMENTS:
    M1:
        capacity: 1.0
        min_length: 0.5
    M2:
        capacity: 0.9
    M3:
        capacity: 1.0
        prefer: long_nets
    M4:
        capacity: 0.9
    M5:
        capacity: 1.0
        prefer: power_grid
```

### 4.4 Special: Skip DR (เพื่อ debug)

```yaml
# ข้าม detail route เพื่อดูผล GR
ROUTING_STRATEGY: no_dr
# ใช้สำหรับ debug congestion ก่อน — จะเห็น overflow map
```

---

## 5. How TritonRoute Integrates ใน LibreLane

```
LibreLane flow
    │
    ├─ 01_yosys_synthesis
    │    └─ output: gate-level .v + .lef
    │
    ├─ 02_floorplan
    │    └─ output: odb (floorplanned)
    │
    ├─ 03_place
    │    └─ output: odb (placed)
    │
    ├─ 04_cts
    │    └─ output: odb (with clock tree)
    │
    ├─ 05_route
    │    │
    │    ├─ global_route.tcl        ← TritonRoute GR
    │    ├─ track_assignment.tcl    ← TritonRoute TA
    │    ├─ detail_route.tcl        ← TritonRoute DR
    │    ├─ repair.tcl              ← antenna + hold fix
    │    └─ output: odb (routed)
    │
    └─ 06_final
         ├─ fill
         ├─ STA
         ├─ SPEF
         ├─ DRC (KLayout) ← ★ check TritonRoute output
         ├─ LVS
         └─ GDS
```

**สคริปต์ OpenROAD ที่ generate โดย LibreLane:**

```bash
# ดูไฟล์ TCL ที่ใช้
ls runs/RUN_*/05_route/scripts/
# global_route.tcl
# track_assignment.tcl
# detail_route.tcl
# repair_antennas.tcl
```

ตัวอย่าง `global_route.tcl`:
```tcl
# 05_route/scripts/global_route.tcl
set_routing_layers -signal Metal1-Metal5 -clock Metal2-Metal5
set_global_routing_layer_adjustment Metal1 0.7
set_global_routing_layer_adjustment Metal2 0.5
set_global_routing_layer_adjustment Metal3 0.5

global_route -guide_file route_guide \
             -overflow_iterations 100 \
             -congestion_report_file congestion.rpt
```

---

## 6. Debug Routing Issues บน SG13G2

### 6.1 ดู Congestion Map

```bash
# หลังรัน flow
librelane --pdk ihp-sg13g2 config.yaml --last-run \
          --flow OpenInOpenROAD

# ใน GUI:
#   Tools → Plot → Routing Congestion
#   → สีแดง = overflow (hot spot)
```

### 6.2 ดู Report

```bash
cat runs/RUN_*/05_route/reports/congestion.rpt
```

ตัวอย่าง output:
```
Congestion per layer:
  Layer     Max Overflow   Avg Overflow
  Metal1    0.05           0.01
  Metal2    0.12           0.03   ← ⚠️ เริ่มแน่น
  Metal3    0.45           0.15   ← ❌ overflow
  Metal4    0.20           0.08
  Metal5    0.02           0.01
```

### 6.3 Antenna Violations

```bash
cat runs/RUN_*/05_route/reports/antenna.rpt
```

ตัวอย่าง:
```
Net: u_soc/u_cpu/regfile[12]/Q
  Layer: Metal3
  Antenna ratio: 612 > 400 (THRESHOLD)
  Action: insert sg13g2_dio_ant at Metal3 → Metal2
```

### 6.4 Specific Errors

| Error | สาเหตุ | วิธีแก้ |
|---|---|---|
| `[GR-001] Global routing overflow` | capacity < demand | ลด density, เพิ่ม layers, ขยาย die |
| `[DR-002] No path found` | pin access ตัน | เพิ่ม `GRT_MIN_ACCESS_POINTS`, เพิ่ม pin geometry |
| `[DR-005] Spacing violation` | DRC rule ผิด | ตรวจ PDK rule file, ลด density |
| `[AR-001] Antenna ratio exceeded` | long wire ไม่มี diode | enable `GRT_REPAIR_ANTENNAS` |
| `[VIA-001] Cannot place via` | via resolution ไม่ support | เปิด `GRT_DR_PREFER_BIGGER_VIA: true` |

---

## 7. OpenROAD Direct Command (Advanced)

ถ้าต้องการรัน TritonRoute แยกจาก LibreLane (debug):

```bash
openroad -gui
```

```tcl
# ใน OpenROAD shell
read_lib $env(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
read_lef $env(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
read_lef $env(PDK_ROOT)/ihp-sg13g2/libs.tech/klayout/tech/sg13g2.tech.lef

# load ODB from previous stage
read_db runs/RUN_*/04_cts/odb/raven.odb

# Run global route
set_routing_layers -signal Metal1-Metal5 -clock Metal2-Metal5
global_route -guide_file route_guide \
             -congestion_report_file cong.rpt

# Run track assignment
track_assign

# Run detail route
detail_route -output_drc repair_drc.rpt \
             -output_maze repair_maze.log

# Save
write_db routed.odb
write_def routed.def
```

---

## 8. การ Optimize Routing สำหรับ Raven

### 8.1 Raven-specific Optimizations

**Raven เป็น design ขนาดเล็ก (≈ 1.5 × 1.5 mm)** — ปัญหาที่เจอได้:

| Issue | Solution |
|---|---|
| SRAM data bus congestion | route SRAM → PicoSoC บน M3/M4 โดยเฉพาะ |
| Clock skew บน RC osc | constraint clock แยก ใช้ dedicated layer |
| OT alarm analog signals | ห้าม cross over — ใช้ guard ring |
| GPIO drivers | wide metal เพื่อรองรับ drive current |

**config.yaml แนะนำ:**

```yaml
# === Routing for Raven on SG13G2 ===

# Layer assignment
ROUTING_LAYERS:
    signal: [M1, M2, M3, M4]
    clock:  [M4, M5]              # thick metal สำหรับ clock
    power:  [TopMetal1, TopMetal2] # power straps

# Capacity tuning
GLB_RT_ADJUSTMENT: 0.5            # conservative
GLB_RT_OVERFLOW_ITERS: 100

# Detail route
GRT_DR_ITER: 30
GRT_DR_PREFER_BIGGER_VIA: true    # SG13G2 — via คุณภาพดีกว่า
GRT_DR_REDUCE: true

# Antenna (SG13G2 rule: 400 ratio)
GRT_REPAIR_ANTENNAS: true
GRT_ANTENNA_RATIO: 400
GRT_ANT_DIODES: [sg13g2_dio_ant]

# Access points
GLB_RT_MIN_ACCESS_POINTS: 3

# Allow congestion in early iters (faster)
GLB_RT_ALLOW_CONGESTION: false   # fail fast → แก้ RTL/Floorplan
```

### 8.2 Performance Tuning

**Routing ใช้เวลานานได้ตั้งแต่ 5 นาที - 2 ชั่วโมง** ขึ้นกับ:

| Factor | เร็วขึ้น | ช้าลงแต่ดีขึ้น |
|---|---|---|
| `GLB_RT_OVERFLOW_ITERS` | 30 | 200 |
| `GLB_RT_LSEFFORT` | 5 | 20 |
| `GRT_DR_ITER` | 10 | 50 |
| Density สูง | — | ใช่ (เพิ่ม iter) |
| CPU cores | มากกว่า | น้อยกว่า |

---

## 9. Compare: TritonRoute vs. Other Open-Source Routers

| Feature | TritonRoute (OpenROAD) | Qrouter | CUGR | FastRoute |
|---|---|---|---|---|
| License | Apache 2.0 | GPL | MIT | BSD |
| DRC-aware | ✅ native | ❌ basic | ❌ | ❌ |
| Multi-threading | ✅ | ❌ | ✅ | ✅ |
| Pin access | ✅ 3D | ❌ | partial | ❌ |
| Production-proven | ✅ (OpenMPW) | ⚠️ | ⚠️ | ❌ |
| Integration | OpenROAD | standalone | standalone | standalone |

**สรุป:** TritonRoute เป็น **standard choice** สำหรับ open-source P&R — production-proven
ผ่าน Efabless MPW, TinyTapeout และตอนนี้ IHP shuttle

---

## 10. References

| Resource | URL |
|---|---|
| TritonRoute paper (ICCAD 2019) | https://people.ece.ubc.ca/~thomaswh/IEEE_TCAD_TritonRoute.pdf |
| OpenROAD docs | https://openroad.readthedocs.io/ |
| OpenROAD GitHub | https://github.com/The-OpenROAD-Project/OpenROAD |
| Routing scripts (LibreLane) | `librelane/scripts/openroad/routing/` |
| SG13G2 tech LEF | `$PDK_ROOT/ihp-sg13g2/libs.tech/klayout/tech/sg13g2.tech.lef` |

---

## 11. Quick Reference: คำสั่ง

```bash
# 1. ดู congestion report
cat runs/RUN_*/05_route/reports/congestion.rpt

# 2. ดู antenna report
cat runs/RUN_*/05_route/reports/antenna*.rpt

# 3. เปิด GUI debug
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD
# → Tools → Plot → Routing Congestion
# → Tools → Plot → Antenna

# 4. รัน TritonRoute แยก (advanced)
openroad -gui
# read_db ...  # ดูตัวอย่างใน section 7

# 5. ดู log files
ls runs/RUN_*/05_route/logs/
# global.log  track.log  detail.log  repair_antennas.log
```

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*เนื้อหาอ้างอิงจาก OpenROAD docs + IHP Open PDK docs + TritonRoute papers*
