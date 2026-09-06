# Static Timing Analysis (STA) — Deep Dive
## อ่าน Timing Report แบบละเอียด สำหรับ Raven บน IHP SG13G2

> **บริบท:** ตรวจ setup/hold slack ของ design `raven` (PicoSoC + PicoRV32 + TinyML)
> บน IHP SG13G2 @ 100 MHz — เข้าใจทุก field ใน report

---

## 1. STA คืออะไร

**Static Timing Analysis** คือการ **ตรวจ timing ของ design แบบ exhaustive** โดยไม่ต้อง simulate

```
   Setup check (max-delay)              Hold check (min-delay)
   ┌──────────────────┐                ┌──────────────────┐
   │ Data must arrive │                │ Data must NOT    │
   │ BEFORE clock edge│                │ change too soon  │
   │ + setup time     │                │ after clock edge │
   │                  │                │ - hold time      │
   │ Slack ≥ 0 ✓      │                │ Slack ≥ 0 ✓      │
   └──────────────────┘                └──────────────────┘
```

**ทำไมต้อง STA:**
- ไม่ต้องเขียน testbench
- ตรวจ **ทุก path** ใน design — exhaustive
- เร็วกว่า simulation 1,000,000×
- **Mandatory** ก่อน tape-out

**เครื่องมือที่ใช้:**
- **OpenSTA** (in OpenROAD) — primary
- **Yosys STA**
- **PrimeTime** (commercial — ไม่ใช้)
- **Tempus** (commercial — ไม่ใช้)

---

## 2. Path Types (5 ประเภท)

### 2.1 Reg-to-Reg (R2R) — Internal

```
FF_A ────────[combo logic]─────────► FF_B
  │                                    │
  └─── clocked by CLK ─────────────────┘
```

**ทั้ง launch + capture = same clock**
**Setup:** data delay + setup < clock period
**Hold:** data delay > hold time

### 2.2 In-to-Reg (I2R) — Input → FF

```
[Input pin] ──[combo logic]──► FF
   │
   └── assumed arrival time (T_arr)
```

**Setup:** T_arr + data delay < period - setup_time
**Hold:** T_arr + data delay > hold_time

### 2.3 Reg-to-Out (R2O) — FF → Output

```
FF ──[combo logic]──► [Output pin]
  │
  └── clocked
```

**Setup:** clock_to_output + delay < period - T_req
**Hold:** clock_to_output + delay > T_req - period

### 2.4 In-to-Out (I2O) — Combinational

```
[Input] ────[combo logic]────► [Output]
```

**Setup:** input_delay + delay < period - T_req
**Hold:** input_delay + delay > T_req

### 2.5 Clock-to-Clock (C2C) — Multiple Clocks

```
FF_A ───► [combo] ───► FF_B
  │                       │
  └── CLK1 ───────────────┘
                    CLK2 (different)
```

**Setup:** launch (CLK1) → capture (CLK2) with skew

---

## 3. Setup Time Analysis (Max-Delay)

### 3.1 Setup Time Definition

**Setup time** = เวลาที่ data **ต้อง stable** ก่อน clock edge

```
              Clock edge (rising)
                    │
                    ▼
   ─────┬──────┬───────────────┐
        │      │ ← setup time
        │      │  (data must be stable HERE)
   ─────┴──────┘
        │      │
        │      └──► D-pin ไม่เปลี่ยน
        │
        └──► D-pin เปลี่ยนได้
```

### 3.2 Setup Check Equation

```
T_launch + T_data_path + T_setup ≤ T_clock + T_skew
            (max delay path)        (period)
```

**Slack calculation:**
```
Setup_slack = T_clock + T_skew - T_launch - T_data_path - T_setup
            = T_clock - (T_data_path + T_setup - T_skew) - T_launch

For setup_slack ≥ 0:
  T_data_path + T_setup - T_skew ≤ T_clock - T_launch
```

### 3.3 Setup Path Components

```
Launch path (FF_A to clock root):
  T_clk_to_Q + T_comb + ... = T_launch
                               │
Capture path (FF_B to clock root):
  T_skew = T_capture_path - T_launch_path
                                    │
Data path (FF_A to FF_B):
  T_data = T_combinational_delay
                              │
Setup check:
  T_data + T_setup ≤ T_clock_period - T_skew
  Slack = T_clock_period - T_skew - T_data - T_setup
```

### 3.4 ตัวอย่าง (SG13G2 @ 100 MHz)

```
Clock period: 10 ns
T_setup (sg13g2_dfrbp_1): 0.15 ns
T_skew: 0.1 ns
T_data_path (measured): 9.5 ns

Setup_slack = 10 - 0.1 - 9.5 - 0.15 = 0.25 ns ✓
```

---

## 4. Hold Time Analysis (Min-Delay)

### 4.1 Hold Time Definition

**Hold time** = เว๓ลาที่ data **ต้อง stable** หลัง clock edge

```
              Clock edge (rising)
                    │
                    ▼
   ─────┬──────┬─────┐
        │      │     │ ← hold time
        │      │     │  (data must be stable HERE)
   ─────┘      │     │
        │      │     └──► D-pin ไม่เปลี่ยน
        │      │
        └──► D-pin เปลี่ยนได้
```

### 4.2 Hold Check Equation

```
T_launch + T_data_path_min ≥ T_clock + T_skew + T_hold
```

**Slack calculation:**
```
Hold_slack = T_launch + T_data_path_min - T_clock - T_skew - T_hold
           = T_data_path_min - T_skew - T_hold  (T_launch = T_clock)

For hold_slack ≥ 0:
  T_data_path_min ≥ T_skew + T_hold
```

### 4.3 Hold Path Components

```
Launch path: T_clk_to_Q (min)
Data path: T_data_min (combinational, fastest path)
Capture path: T_capture_path

Hold_slack = T_clk_to_Q_min + T_data_min - T_capture_path - T_hold
           = T_data_path_min - T_skew - T_hold

Note: hold check uses MIN delays
```

### 4.4 ตัวอย่าง (SG13G2)

```
T_hold (sg13g2_dfrbp_1): 0.05 ns
T_skew: 0.1 ns
T_data_path_min: 0.18 ns

Hold_slack = 0.18 - 0.1 - 0.05 = 0.03 ns ✓ (close to 0)
```

ถ้า hold_slack < 0 → **insert hold buffer**

---

## 5. Slack = T_required - T_arrival

### 5.1 Concept

```
        Required Time
        ──────────────────
        ◄──── slack ────►
        ──── Arrival Time
        ▲ clock edge
        │
       NOW
```

- **Slack ≥ 0:** path meets timing ✓
- **Slack = 0:** path exactly meets timing (tight!)
- **Slack < 0:** path **VIOLATES** timing ✗
- **Slack >> 0:** path has margin (over-designed)

### 5.2 Slacks in Report

ใน OpenSTA report:
- **Worst setup slack** = ค่า setup slack ที่ต่ำสุด (อาจติดลบ)
- **Worst hold slack** = ค่า hold slack ที่ต่ำสุด
- **Total negative slack (TNS)** = sum ของ negative slacks
- **Number of violating paths** = paths ที่ slack < 0

### 5.3 Path Group

OpenSTA จัด paths เป็น **group** ตาม clock:

```
Path Group: clk_int
  Worst setup slack: 0.234 ns
  Worst hold slack: 0.012 ns
  Number of paths: 4,521
  Violations: 0

Path Group: clk_ext (different clock)
  ...
```

---

## 6. PVT Corners

### 6.1 PVT = Process × Voltage × Temperature

```
       Slow                Fast
        │                   │
   ss_125_cold       ff_0_hot
   (worst case)      (best case)
        │                   │
        └──── STA runs ────┘
```

### 6.2 5 Standard Corners

| Corner | Process | Voltage | Temp | Use |
|---|---|---|---|---|
| **SS_125C** | Slow | Low (1.08V) | 125°C | **Setup check** (worst case) |
| **SS_-40C** | Slow | Low | -40°C | Cold timing |
| **TT_25C** | Typical | Nominal (1.2V) | 25°C | Typical |
| **FF_0C** | Fast | High (1.32V) | 0°C | **Hold check** (worst case) |
| **FF_125C** | Fast | High | 125°C | Hot-fast |

**Rule of thumb:**
- **Setup violation** มักเกิดที่ **SS corner** (slow)
- **Hold violation** มักเกิดที่ **FF corner** (fast)

### 6.3 SG13G2 Liberty Files

```
$PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/
├── sg13g2_stdcell.lib          # typical
├── sg13g2_stdcell_fast.lib     # fast corner
├── sg13g2_stdcell_slow.lib     # slow corner
└── sg13g2_stdcell_slowest.lib  # slowest
```

ใน config.yaml:
```yaml
LIB:
    - sg13g2_stdcell            # typical (default)
# STA_CORNER: typical
```

### 6.4 Multi-Corner STA

LibreLane รองรับ multi-corner (ตั้งค่าใน config):
```yaml
# Run STA at multiple corners
STA_CORNERS:
    - typical
    - slow
    - fast
```

---

## 7. Reading OpenROAD STA Report

### 7.1 Generate Report

```bash
# ใน OpenROAD GUI
report_timing -delay max -max_paths 5
report_timing -delay min -max_paths 5

# Save to file
report_timing -delay max -max_paths 100 > setup_paths.rpt
report_timing -delay min -max_paths 100 > hold_paths.rpt
```

### 7.2 Sample Setup Report

```
==========================================================================
Startpoint: u_soc.u_cpu.alu_reg[0] (rising edge-triggered flip-flop clocked by clk_int)
Endpoint: u_soc.u_cpu.u_alu.op_reg[7] (rising edge-triggered flip-flop clocked by clk_int)
Path Group: clk_int
Path Type: max

Delay    Time   Description
-------------------------------------------------------------------
0.000    0.000   clock clk_int (rise edge)
0.000    0.000   clock network delay (ideal)
0.150    0.150   u_soc.u_cpu.alu_reg[0]/CLK (sg13g2_dfrbp_1)
                          ↑ T_clk_to_Q
0.250    0.400   u_soc.u_cpu.alu_reg[0]/Q (sg13g2_dfrbp_1)
0.300    0.700   u_soc/u_cpu/u_alu/u_add/a_reg[0]
                          ↑ combinational delay
... more stages ...
8.900    9.000   u_soc/u_cpu/u_alu/u_add/sum[7]
9.000    9.000   data arrival time

0.000   10.000   clock clk_int (rise edge)
0.100   10.100   clock network delay (ideal)
         9.850   clock uncertainty
         9.000   data required time
                  ↑ T_required = T_period - T_setup - T_skew + T_uncertainty

                  0.000   data required time
                  9.000   data arrival time
                  ───────
                  1.000   slack (MET)
==========================================================================
```

### 7.3 Field-by-Field Explanation

| Field | ความหมาย | ตัวอย่าง |
|---|---|---|
| **Startpoint** | เริ่มต้นของ path (FF clock pin) | `u_soc.u_cpu.alu_reg[0]` |
| **Endpoint** | จุดสิ้นสุด (FF data pin) | `u_soc.u_cpu.u_alu.op_reg[7]` |
| **Path Group** | clock ของ path | `clk_int` |
| **Path Type** | `max` (setup) / `min` (hold) | `max` |
| **clock ... (rise edge)** | launch clock edge | `0.000` |
| **clock network delay** | delay จาก clock root ถึง FF | `0.000` (ideal) / `1.234` (propagated) |
| **T_clk_to_Q** | clock-to-Q delay ของ FF | `0.150` |
| **combinational delay** | sum ของ cell delay + wire delay | varies |
| **data arrival time** | เวลาที่ data มาถึง endpoint | `9.000` |
| **clock uncertainty** | margin (jitter, variation) | `0.100` |
| **data required time** | เวลาที่ data **ต้อง** มาถึง | `9.000` |
| **slack** | required - arrival | `1.000` ✓ |
| **MET** | meet timing | ✓ |
| **VIOLATED** | fail timing | ✗ |

### 7.4 Slack Categories

```
Slack > 0  →  MET (pass)
Slack = 0  →  MET (tight)
Slack < 0  →  VIOLATED (fail)
```

### 7.5 Hold Report (ต่างจาก Setup)

```
Path Type: min
T_data_min = T_clk_to_Q_min + T_data_path_min
T_required = T_skew + T_hold

Hold_slack = T_data_min - T_required
```

ตัวอย่าง hold report:
```
Delay    Time   Description
0.000    0.000   clock clk_int (rise edge)
0.000    0.000   clock network delay
0.100    0.100   FF_A/CLK
0.100    0.200   FF_A/Q (T_clk_to_Q_min)
0.030    0.230   wire
0.000    0.230   FF_B/D ← data arrival (min)

0.000    0.000   clock clk_int (rise edge)
0.000    0.000   clock network delay
0.020    0.020   FF_B/CLK ← capture clock
         0.030   clock uncertainty
         0.050   FF_B/D required time (T_hold)
                 0.230   data arrival time
                 0.050   data required time
                 ──────
                 0.180   slack (MET)
```

---

## 8. Common Slack Issues & Fixes

### 8.1 Setup Violation (Slack < 0)

**สาเหตุ:**
- Long combinational path
- High fanout net
- Slow cells (low drive)
- Clock skew too high

**Fixes:**

```yaml
# 1. Use faster cells (delay-driven)
SYNTH_STRATEGY: DELAY 1
SYNTH_MAX_FANOUT: 4            # ลด fanout

# 2. Up-size cells in critical path
# 3. Add buffer in critical path
# 4. Pipeline (insert register)
# 5. Reduce clock frequency
CLOCK_PERIOD: 12.0             # 83 MHz

# 6. Reduce clock uncertainty
set_clock_uncertainty 0.05
```

### 8.2 Hold Violation (Slack < 0)

**สาเหตุ:**
- Short data path
- Fast cells (high drive)
- Clock skew negative

**Fixes:**

```tcl
# 1. Insert hold buffer
repair_timing -hold

# 2. Add delay
set_max_delay -from ... -to ...
```

```yaml
# 3. Enable hold repair
CTS_REPAIR_HOLD_VIOLATIONS: true

# 4. Increase hold margin
CTS_HOLD_MARGIN: 0.05
```

### 8.3 Path Report — ใช้ดูอะไรได้บ้าง

**จาก `report_timing`:**
- Critical path (longest)
- Cell-by-cell breakdown
- Wire length ต่อ segment
- Fanout ต่อ net

**จาก `report_timing_summary`:**
- Worst slack per path group
- Total negative slack
- Violation count

**จาก `report_check_types`:**
- Max delay / min delay coverage
- Multi-mode/multi-corner coverage

---

## 9. SDC Constraints (สำหรับ Raven)

### 9.1 Basic SDC

```tcl
# raven.sdc
# === Clock ===
create_clock -name clk_int -period 10.0 [get_ports clk_ext]
# 100 MHz

# === Input delay ===
set_input_delay -min 0.5 -clock clk_int [all_inputs]
set_input_delay -max 2.0 -clock clk_int [all_inputs]

# === Output delay ===
set_output_delay -min 0.5 -clock clk_int [all_outputs]
set_output_delay -max 2.0 -clock clk_int [all_outputs]

# === Load ===
set_load 0.05 [all_outputs]   # pF

# === Driving cell ===
set_driving_cell -lib_cell sg13g2_buf_4 [all_inputs]

# === False paths (ถ้ามี) ===
set_false_path -from [get_clocks rc_osc] -to [get_clocks clk_int]
set_false_path -to reset_n
set_false_path -from reset_n

# === Multicycle paths (ถ้ามี) ===
set_multicycle_path -setup 2 -from [get_pins u_alu/divider/*]
```

### 9.2 Generated Clocks (Raven)

```tcl
# ใน clock_gen.v มี clk divider
create_generated_clock -name clk_div2 \
    -source [get_ports clk_ext] \
    -divide_by 2 \
    [get_pins u_clkgen/div2_reg/Q]
```

### 9.3 Async Paths

```tcl
# Async reset — ไม่ต้องตรวจ timing
set_false_path -from [get_ports rst_n]
set_false_path -to [get_ports rst_n]

# Test pins
set_false_path -from [get_ports {test_mode scan_enable}]
```

### 9.4 Multi-Mode Multi-Corner (MMMC)

```tcl
# Define corners
define_corner "slow"    -type slow    -lib sg13g2_stdcell_slow
define_corner "fast"    -type fast    -lib sg13g2_stdcell_fast
define_corner "typical" -type typical -lib sg13g2_stdcell

# Define modes
define_mode "func"     -sdc func.sdc
define_mode "test"     -sdc test.sdc

# Map
set_corner_mode "slow_func"    {slow func}
set_corner_mode "fast_func"    {fast func}
```

---

## 10. Multi-Corner STA (SG13G2)

### 10.1 Setup 3 Corners

ใน OpenROAD:
```tcl
# Load libraries
read_lib sg13g2_stdcell.lib          # typical
read_lib sg13g2_stdcell_slow.lib     # slow (for setup)
read_lib sg13g2_stdcell_fast.lib     # fast (for hold)

# Set corner
set_corner slow
# (STA report will use slow lib)

set_corner typical
set_corner fast
```

### 10.2 Check แต่ละ Corner

```tcl
# Setup at slow corner
set_corner slow
report_timing -delay max -max_paths 5

# Hold at fast corner
set_corner fast
report_timing -delay min -max_paths 5
```

### 10.3 Result (Raven Expected)

```
Corner    Setup slack   Hold slack
─────────────────────────────────
typical   +0.5 ns       +0.2 ns
slow      -0.1 ns ⚠️     +0.3 ns
fast      +0.8 ns       -0.05 ns ⚠️

Action: Optimize for slow (setup) + fast (hold)
```

---

## 11. STA in LibreLane

### 11.1 Where STA Runs

```
05_route (TritonRoute)
    │
    ├─ global_route
    ├─ track_assignment
    ├─ detail_route
    ├─ repair_timing     ← ★ hold fix
    └─ write_odb

06_final
    ├─ fill
    ├─ STA                ← ★ STA run
    ├─ SPEF extraction
    └─ DRC/LVS
```

### 11.2 STA Output

```
runs/RUN_*/06_final/reports/
├── timing_setup.rpt          ← setup report
├── timing_hold.rpt           ← hold report
├── sta_summary.rpt           ← summary
├── slack_histogram.rpt       ← distribution
└── corner_summary.rpt        ← per corner
```

### 11.3 STA in config.yaml

```yaml
# Enable STA
RUN_SIGN_OFF_STA: true
STA_CORNER: typical

# Multi-corner
STA_CORNERS:
    - typical
    - slow
    - fast

# Output
STA_REPORT_TIMING: true
STA_REPORT_HOLD: true
STA_REPORT_SLACK_HISTOGRAM: true
```

---

## 12. Reading STA Reports แบบละเอียด

### 12.1 เริ่มจาก Summary

```
$ cat runs/RUN_*/06_final/reports/sta_summary.rpt

Type           WNS      TNS     Vio Paths
─────────────────────────────────────────
Setup          -0.234   -0.876  3
Hold           -0.012   -0.024  1
```

- **WNS** = Worst Negative Slack = slack ต่ำสุด
- **TNS** = Total Negative Slack = รวม slack ที่ติดลบ
- **Vio Paths** = จำนวน paths ที่ violate

**Raven target:** WNS ≥ 0, TNS = 0, Vio = 0

### 12.2 เจาะลึกแต่ละ Path

ดู `timing_setup.rpt` → หา WNS path:

```
Path Group: clk_int
WNS: -0.234 ns  ← ติดลบ
```

ดูรายละเอียด:

```
Startpoint: u_soc.u_cpu.alu_reg[0] (rise edge @ 0)
Endpoint: u_soc.u_cpu.u_alu.op_reg[7] (rise edge @ 10)
T_slack: -0.234 ns  ← VIOLATION

Detailed path:
  FF: alu_reg[0] (T_clk_to_Q = 0.150)
  Net: alu_reg[0]/Q → u_alu/a (0.025)        ← wire
  Cell: u_alu/u_add/a (sg13g2_nand2_1, T_delay = 0.180)
  Net: ... (0.030)
  Cell: u_alu/u_add (sg13g2_nand3_1, T_delay = 0.250)
  ...
  FF: op_reg[7] (T_setup = 0.150)
  
Total data delay: 9.766 ns
Required: 10.000 - 0.234 = 9.766 ns
  
Slack: 0 - 0.234 = -0.234 ✗
```

### 12.3 วิเคราะห์ Critical Sections

จาก path report ดูว่า delay สะสมที่ไหน:

```
cell 1: 0.150 + 0.025 = 0.175   (5% of period)
cell 2: 0.180 + 0.030 = 0.210   (10%)
cell 3: 0.250 + 0.040 = 0.290   (15%)
...
cell 8: 0.450 + 0.080 = 0.530   (25%)  ← ★ หนัก
cell 9: 0.380 + 0.060 = 0.440
...
FF setup: 0.150
Total: 9.766 ns
```

**Cell 8 คือ hotspot** → upsize จาก `sg13g2_buf_4` เป็น `sg13g2_buf_8`

### 12.4 Slack Distribution

```bash
$ cat runs/RUN_*/06_final/reports/slack_histogram.rpt

Slack range          # paths
[-1.0, -0.5] ns      3     ← violating
[-0.5,  0.0] ns      0
[ 0.0,  0.5] ns      250   ← tight
[ 0.5,  1.0] ns      1500
[ 1.0,  2.0] ns      2000
[ 2.0,  ∞)  ns      771
─────────────────────────────────
Total                4524
```

**Target:** ไม่มี path ในช่วงลบ

---

## 13. STA Best Practices

### 13.1 เพิ่ม Margin

```yaml
# ปลอดภัย: รันที่ PVT ที่แย่กว่า nominal
STA_CORNER: slow       # แทน typical
set_clock_uncertainty 0.10  # เพิ่มจาก 0.05
```

### 13.2 Hierarchical STA

```
Top-level
├── u_soc (block)
│   ├── u_cpu
│   ├── u_sram
│   └── ...
├── u_tinyml
│   ├── u_pe_array
│   ├── u_systolic_ctrl
│   └── ...
└── u_io
```

**Hierarchical STA:**
- Run STA ที่ block-level (เร็ว)
- Blackbox block-level
- Run STA ที่ top-level (verify integration)

### 13.3 Common Patterns

| Pattern | เหตุผล |
|---|---|
| **False path** async reset | ไม่ synchronize |
| **False path** scan chain | DFT แยก timing |
| **Multi-cycle** CPU divider | latency 2+ cycles |
| **Generated clock** divider | phase-locked |
| **set_max_delay** paths between clock domains | explicit constraint |

---

## 14. STA Debugging Workflow (Raven)

### 14.1 If Setup Violation

```tcl
# 1. Get worst path
set crit [find_timing_paths -delay max -max_paths 1]

# 2. Show path
puts "Startpoint: [get_property $crit startpoint]"
puts "Endpoint:   [get_property $crit endpoint]"
puts "Slack:      [get_property $crit slack]"

# 3. Examine cells
foreach inst [$crit get_full_path] {
    set cell_type [get_property $inst type]
    set cell_loc  [get_property $inst bbox]
    puts "  $cell_type @ $cell_loc"
}

# 4. Highlight
highlight_path $crit -color red

# 5. Common fixes
# - Up-size cell: replace sg13g2_buf_4 with sg13g2_buf_8
# - Add buffer: insert_buffer
# - Pipeline: insert register (RTL change)
# - Lower clock: set period 12
```

### 14.2 If Hold Violation

```tcl
# 1. Get worst hold
set crit [find_timing_paths -delay min -max_paths 1]
puts "Hold slack: [get_property $crit slack]"

# 2. Insert hold buffer
repair_timing -hold -hold_margin 0.05

# 3. Verify
report_timing -delay min -max_paths 5
```

### 14.3 If Many Violations

```tcl
# 1. Count by path group
foreach group [get_path_groups *] {
    set_paths_group_options $group -max_paths 100
    set wns [sta::worst_slack_cmd $group -max]
    puts "$group: WNS = $wns"
}

# 2. Find patterns
# - All in same module? → bug in that module
# - Random? → noise (rerun with different seed)
# - All to same endpoint? → fanout issue
```

---

## 15. Common Slack Issues — Cheat Sheet

| Slack | ความหมาย | Action |
|---|---|---|
| **> 0.5 ns** | Lots of margin | เพิ่ม density / ลด drive (ประหยัดพลังงาน) |
| **0.1 - 0.5 ns** | OK | ผ่าน |
| **0 - 0.1 ns** | Tight | ตรวจ PVT corner |
| **0 to -0.5 ns** | Small violation | Optimize critical path |
| **-0.5 to -2.0 ns** | Moderate | Refactor RTL or upsize cells |
| **< -2.0 ns** | Major | Re-architect (pipeline, etc.) |

---

## 16. Path Filtering

### 16.1 Filter by Cell Type

```tcl
# Paths through specific cell
report_timing -through [get_cells sg13g2_buf_*]
```

### 16.2 Filter by Module

```tcl
# Paths from u_cpu
report_timing -from [get_cells u_soc/u_cpu/*]
```

### 16.3 Filter by Net

```tcl
# Paths through specific net
report_timing -through [get_nets clk_int]
```

---

## 17. References

| Resource | URL |
|---|---|
| OpenSTA | https://github.com/The-OpenROAD-Project/OpenSTA |
| OpenSTA docs | https://github.com/The-OpenROAD-Project/OpenSTA/blob/master/doc/OpenSTA.pdf |
| Timing concepts | https://www.vlsi-expert.com/2018/01/static-timing-analysis-sta.html |
| PrimeTime tutorial | https://www.synopsys.com/implementation-and-signoff/primetime.html |
| OpenROAD timing | https://openroad.readthedocs.io/en/latest/main/src/stt/README.html |

---

## 18. Quick Reference

```bash
# 1. Generate STA report
librelane --pdk ihp-sg13g2 config.yaml --last-run --from-sta --to-sta

# 2. View summary
cat runs/RUN_*/06_final/reports/sta_summary.rpt

# 3. View setup paths
cat runs/RUN_*/06_final/reports/timing_setup.rpt | head -100

# 4. View hold paths
cat runs/RUN_*/06_final/reports/timing_hold.rpt | head -100

# 5. In OpenROAD GUI
openroad -gui
> read_db runs/RUN_*/04_cts/odb/raven.odb
> report_timing -delay max -max_paths 5
> report_timing -delay min -max_paths 5
> report_clock_skew

# 6. Multi-corner
set_corner slow
report_timing -delay max -max_paths 5
set_corner fast
report_timing -delay min -max_paths 5

# 7. Find critical path
set crit [find_timing_paths -delay max -max_paths 1]
highlight_path $crit
```

---

## 19. STA Targets (Raven @ 100 MHz)

| Metric | Target | How to check |
|---|---|---|
| **Worst setup slack** | ≥ 0.3 ns | `sta_summary.rpt` |
| **Worst hold slack** | ≥ 0.05 ns | `sta_summary.rpt` |
| **TNS** | 0 | `sta_summary.rpt` |
| **Violating paths** | 0 | `sta_summary.rpt` |
| **Slack > 0** | 100% paths | `slack_histogram.rpt` |
| **Multi-corner coverage** | all 3 corners | `corner_summary.rpt` |
| **Clock skew** | < 0.1 ns | `report_clock_skew` |

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก OpenSTA docs, OpenROAD timing manual, PrimeTime tutorials, vlsi-expert.com*
