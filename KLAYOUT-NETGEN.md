# KLayout + Netgen — Deep Dive
## LVS (Layout vs Schematic) Flow สำหรับ Raven บน IHP SG13G2

> **บริบท:** หลังจากได้ GDS จาก OpenROAD → **KLayout extract** → **Netgen compare**
> กับ gate-level Verilog → ตรวจว่า layout ตรงกับ schematic

---

## 1. ทำไมต้อง KLayout + Netgen?

**LVS** = ตรวจว่า **GDS ที่วางเสร็จ** มี **netlist ตรงกับ schematic** ที่ synthesize มา

```
       Schematic (Verilog)            Layout (GDS)
            synth.v                       │
              │                           │
              │   synthesis               │  place & route
              │   (Yosys)                 │  (OpenROAD)
              │                           │
              ▼                           ▼
       Gate-level netlist              GDS file
       raven.nl.v                       raven.gds
              │                           │
              │                           │  extract
              │                           │  (KLayout)
              │                           │
              │                           ▼
              │                   Extracted netlist
              │                   (from GDS)
              │                           │
              └───────── compare ─────────┘
                            (Netgen)
                              │
                              ▼
                        ✅ LVS PASS
                        (or ❌ FAIL)
```

**KLayout** ทำ **extraction** (GDS → netlist)
**Netgen** ทำ **comparison** (2 netlists → match/mismatch)

ถ้า **PASS** → แปลว่า layout ที่วางจริง = schematic ที่ design ไว้
ถ้า **FAIL** → มี error ใน P&R, RTL, หรือ cell library

---

## 2. Netgen คืออะไร

**Netgen** คือ **LVS comparator** พัฒนาโดย **Tim Edwards** (Efabless co-founder)
license **GPLv2+**

**จุดเด่น:**
- **Hierarchical LVS** — รองรับ sub-circuits, macros
- **Property comparison** — ตรวจ attributes (size, value, model)
- **Subcircuit handling** — match by name + parameters
- **Tolerance** — รองรับ numerical matching
- **Setup files** per PDK — SG13G2 มี `sg13g2_setup.tcl`

**ประวัติ:** พัฒนาต่อจาก **netgen 1.x** ของ qucs project → เวอร์ชันใหม่ของ Tim Edwards
→ ปัจจุบันใช้ใน Efabless flow + IHP flow

### Netgen Links

- Repo: https://github.com/RTimothyEdwards/netgen
- IHP fork: https://github.com/IHP-GmbH/netgen (ถ้ามี)
- Setup: `$PDK_ROOT/ihp-sg13g2/libs.tech/netgen/`

---

## 3. LVS Flow ใน LibreLane

### 3.1 ลำดับ

```
Step 1: Extract GDS → netlist
        KLayout (sg13g2_extract.lyt)
        → ได้ raven_extracted.spice
        → ได้ raven_extracted.netlist (สำหรับ Netgen)

Step 2: Compare
        Netgen
        → vs raven.nl.v (or raven.pnl.v)
        → generate report

Step 3: Report
        lvs/raven.lvs.rpt
        → matched / mismatched counts
```

### 3.2 ไฟล์ที่เกี่ยวข้อง

```
runs/RUN_<ts>/06_final/
├── gds/raven.gds                ← ★ input (layout)
├── netlist/
│   ├── raven.nl.v               ← ★ input (schematic, no power)
│   └── raven.pnl.v              ← alternative (with power)
├── lvs/
│   ├── raven.lvs.py             ← LibreLane's Python wrapper
│   ├── raven.lvs.rpt            ← ★ output (LVS report)
│   ├── raven.lvs.log            ← log
│   ├── raven_netgen.tcl         ← Netgen script
│   ├── raven.extracted.spice    ← KLayout output
│   └── raven.lvsdb.json         ← JSON format
```

### 3.3 LVS Stage ใน LibreLane

```yaml
# config.yaml
RUN_KLAYOUT_LVS: true
LVS_NETGEN: true                  # ← ใช้ Netgen (default)
```

เมื่อเปิด `RUN_KLAYOUT_LVS: true`:
1. LibreLane generate `lvs.py` script
2. เรียก KLayout extract GDS → SPICE
3. เรียก Netgen compare SPICE (extracted) vs Verilog (schematic)
4. Parse report → exit 0 (PASS) หรือ 1 (FAIL)

---

## 4. KLayout Extraction

### 4.1 ไฟล์ Extract

IHP SG13G2 ให้ extract config:

```
$PDK_ROOT/ihp-sg13g2/libs.tech/klayout/tech/
├── sg13g2_extract.lyt            ← ★ extract config
└── sg13g2_extract_proc.lyt       ← process-only (for testing)
```

### 4.2 รัน KLayout Extract แบบ GUI

```
KLayout → Tools → Netgen → Extract
  → Input:   raven.gds
  → Output:  raven_extracted.spice
  → Tech:    $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2_extract.lyt
  → Run
```

### 4.3 รัน KLayout Extract แบบ Batch

```bash
klayout -b -r $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2_extract.lym \
        -rd input=raven.gds \
        -rd top_cell=raven \
        -rd output=raven_extracted.spice
```

### 4.4 KLayout Extract ใน SG13G2

Extract ทำอะไรบ้าง:

1. **Device recognition** — nmos/pmos/resistor/cap/diode
2. **Connectivity** — ตาม layer mapping
3. **Subcircuit generation** — สร้าง subckt ต่อ stdcell
4. **Net naming** — ใช้ label ใน GDS (ถ้ามี)
5. **SPICE output** — flat หรือ hierarchical

ตัวอย่าง output:
```spice
* Extracted from raven.gds
* Date: 2026-09-06
.SUBCKT sg13g2_buf_8 A VDD VSS X
M0 X A VSS VSS nmos W=0.42U L=0.13U
M1 X A VDD VDD pmos W=0.84U L=0.13U
.ENDS

.SUBCKT raven
X1 A clk_int sg13g2_buf_8
X2 ...
.ENDS raven
```

### 4.5 SG13G2-specific Notes

- **Power nets** — SG13G2 ไม่มี `vdd!` แบบ Sky130 → ใช้ `.nl.v` (no power)
- **Substrate** — handle ใน extract file
- **Fill cells** — extract เป็น `sg13g2_fill` subcircuits
- **Tap cells** — extract เป็น `sg13g2_tap`

---

## 5. Netgen LVS

### 5.1 คำสั่งพื้นฐาน

```bash
netgen -batch lvs \
    <source> <source_top> \
    <layout>  <layout_top> \
    <setup_tcl> \
    <report_file>
```

**ตัวอย่าง (SG13G2):**

```bash
netgen -batch lvs \
    "raven.nl.v raven" \
    "raven_extracted.spice raven" \
    $PDK_ROOT/ihp-sg13g2/libs.tech/netgen/sg13g2_setup.tcl \
    raven_lvs.rpt
```

### 5.2 Netgen Setup File (sg13g2_setup.tcl)

IHP เตรียม TCL file ไว้:

```tcl
# $PDK_ROOT/ihp-sg13g2/libs.tech/netgen/sg13g2_setup.tcl

# --- Setup library paths ---
set PDK_PATH $env(PDK_ROOT)
set PDK_NAME $env(PDK)

# --- Source SPICE models (optional) ---
source $PDK_PATH/$PDK_NAME/libs.tech/verilog-a/sg13g2_stdcell.va

# --- Define power nets ---
set VDD_NETS  { vdd_core vdd_io }
set GND_NETS  { vss }

# --- LVS rules ---
set lvs_rules {
    # Power/ground equivalence
    {
        "vdd_core" "vdd!"
    }
    {
        "vss" "vss"
    }
}

# --- Ignore certain property mismatches ---
set lvs_ignore {
    property::W property::L property::AS
    property::AD property::PS property::PD
}

# --- Run LVS ---
lvs
```

### 5.3 Netgen TCL Commands (Manual Run)

```tcl
# ใน Netgen shell
netgen>

# โหลด source
source "raven.nl.v" raven

# โหลด layout
source "raven_extracted.spice" raven

# Run LVS
lvs

# ดู report
status
```

### 5.4 Output Report Format

```
Netgen LVS Report
=================

Source: raven.nl.v (top: raven)
Layout: raven_extracted.spice (top: raven)
Setup:  sg13g2_setup.tcl

Property mismatches:  0
Cell mismatches:      0
Net mismatches:       0
Pin mismatches:       0
Device mismatches:    0

Result: LVS SUCCESSFUL
```

ถ้า **fail** → เห็น details:
```
Property mismatches:  0
Cell mismatches:      0
Net mismatches:       2
Pin mismatches:       0
Device mismatches:    1

Result: LVS FAILED

Mismatch details:
  Net "u_soc.cpu.pc[5]" not in layout
  Net "u_soc.cpu.pc[6]" not in layout
  Device "sg13g2_dfrbp_1" mismatch: W=0.42 vs W=0.84
```

---

## 6. SG13G2 LVS Config (สำคัญมาก)

### 6.1 ไฟล์สำคัญ

| File | ใช้ทำอะไร |
|---|---|
| `sg13g2_setup.tcl` | Netgen setup — power/ground, ignore rules |
| `sg13g2_extract.lyt` | KLayout extract config — device recognition |
| `sg13g2.lvs` | Combined LVS config |
| `sg13g2_models.lib` | (optional) Liberty for subckt matching |

### 6.2 Power Net Mapping

SG13G2 ใช้:
- `vdd_core` (1.2 V internal)
- `vdd_io` (1.5/1.8/2.5/3.3 V I/O)
- `vss` (ground)

ใน Netgen setup:
```tcl
# Equate power nets
equate classes { vdd_core vdd_io vss }
```

### 6.3 Hierarchical vs Flat LVS

**Hierarchical (default):** เร็ว, ใช้ sub-circuits
**Flat:** ช้า, แต่แม่นยำกว่า

```tcl
# Force flat
flatten
lvs
```

---

## 7. Common LVS Errors (Raven)

### 7.1 Power Net Mismatch

**อาการ:**
```
Net "vdd_core" not in layout
Net "vss" not in layout
```

**สาเหตุ:**
- KLayout ไม่ extract power rails (เพราะ SG13G2 ไม่มี power pin ใน stdcell)
- config.yaml ตั้ง `VDD_NETS: [vdd_core]` ไม่ตรงกับ Netgen

**แก้:**

1. ใช้ `.nl.v` (no power) แทน `.pnl.v`:
   ```yaml
   # ใน lvs wrapper
   NETLIST_TYPE: nl
   ```

2. หรือเพิ่ม power pin ใน extract:
   ```tcl
   # sg13g2_extract.lyt
   # Recognize vdd_core layer (M1 special layer)
   connect(vdd_core, ...)
   ```

3. หรือใช้ Netgen `equate`:
   ```tcl
   equate classes { vdd_core vdd_io }
   ```

### 7.2 Cell Property Mismatch

**อาการ:**
```
Property "sg13g2_buf_8/W" mismatch: 0.42 vs 0.84
```

**สาเหตุ:** ABC ใช้ cell ขนาดต่างจาก LEF

**แก้:**
```tcl
# ใน setup file
property::W property::L property::AS
property::AD property::PS property::PD
property::NF property::M
ignore
```

### 7.3 Tristate Buffer Missing

**อาการ:**
```
Cell "sg13g2_buf_x4" not found in layout
```

**สาเหตุ:** ใช้ cell ที่ KLayout ไม่ extract

**แก้:**
- ดูว่า cell มีอยู่ใน `$PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2_extract.lyt` หรือไม่
- ถ้าไม่มี → bug ใน extract → report กลับ IHP

### 7.4 Net Mismatch (Signal)

**อาการ:**
```
Net "u_soc.u_cpu.regfile[5]" not in layout
```

**สาเหตุ:**
- DFF clock pin short → register ไม่ได้ drive
- Power net missing → DFF not extracted
- OpenROAD optimize net ออก

**Debug:**
```bash
# 1. ดู schematic
grep "regfile" runs/RUN_*/06_final/netlist/raven.nl.v | head

# 2. ดู extracted
grep "regfile" raven_extracted.spice | head

# 3. ดูว่า cell ใช้ power pin ไหน
grep -A 2 "sg13g2_dff" raven_extracted.spice
```

### 7.5 Fill Cell Issue

**อาการ:** `Cell "sg13g2_fill" mismatch`

**สาเหตุ:** Fill cells ไม่มี functional purpose แต่ LVS ตรวจ

**แก้:** เพิ่ม `sg13g2_fill` ใน setup เป็น "ignore" cell:
```tcl
ignore class sg13g2_fill
```

### 7.6 Tap Cell Mismatch

**อาการ:** `Cell "sg13g2_tap" mismatch`

**แก้:** ignore:
```tcl
ignore class sg13g2_tap
```

### 7.7 Diode Mismatch

**อาการ:** `Cell "sg13g2_dio_ant" mismatch`

**สาเหตุ:** Antenna repair insert diode เพิ่ม — extracted มี, schematic ไม่มี

**แก้:**
```tcl
# Option A: ignore (LVS ไม่ตรวจ diode)
ignore class sg13g2_dio_ant

# Option B: เพิ่ม diode ใน schematic (ไม่แนะนำ)
```

---

## 8. Debug LVS Failures

### 8.1 ดู LVS Report

```bash
cat runs/RUN_*/06_final/lvs/raven.lvs.rpt
```

### 8.2 ดู Extracted Netlist

```bash
# นับ subckt
grep "^\.SUBCKT" raven_extracted.spice | wc -l

# ดู subckt top
grep "^\.SUBCKT raven" raven_extracted.spice

# ดู sample (10 lines)
head -50 raven_extracted.spice
```

### 8.3 ดู Schematic

```bash
# นับ module
grep "^module " raven.nl.v

# ดู ports
grep -A 30 "^module raven" raven.nl.v | head
```

### 8.4 Run Netgen แยก (Debug)

```bash
# แบบ interactive
netgen
> source "raven.nl.v" raven
> source "raven_extracted.spice" raven
> lvs
> status

# แบบ batch
netgen -batch -source netgen_debug.tcl
```

**netgen_debug.tcl:**
```tcl
# Set verbose
set debug 1

# Source
source "raven.nl.v" raven
source "raven_extracted.spice" raven

# แต่ละ step
print nets
print instances
print gates

# Run
lvs

# Exit
exit
```

### 8.5 GUI Debug — KLayout Marker Browser

```bash
klayout -e runs/RUN_*/06_final/lvs/raven.lvsdb.json
```

### 8.6 Flatten แล้วเทียบ (ยุคสุดท้าย)

ถ้า hierarchical fail แต่ไม่รู้ที่ไหน:

```bash
# Flatten source
yosys -p "
    read_verilog raven.nl.v
    hierarchy -flatten -top raven
    write_verilog raven_flat.v
"

# Flatten layout
# ใช้ KLayout:
klayout -b -r $PDK_ROOT/$PDK/libs.tech/klayout/tech/flatten.lym \
        -rd input=raven.gds -rd output=raven_flat.gds

# Compare flat
netgen -batch lvs "raven_flat.v raven" "raven_flat_extracted.spice raven" \
    setup.tcl flat_lvs.rpt
```

---

## 9. SG13G2 LVS Tips

### 9.1 Use `.nl.v` Not `.pnl.v`

SG13G2 stdcell **ไม่มี power pins** (เป็น open-cell structure) → ใช้ `.nl.v` (unpowered)

```bash
# Verify ไฟล์ที่ใช้
ls runs/RUN_*/06_final/netlist/
# raven.nl.v  ← ★ ใช้ไฟล์นี้
# raven.pnl.v ← มี แต่ไม่ match
```

### 9.2 Equate Power Nets

```tcl
# Setup
equate nets { vdd_core vdd_io }
# หรือ
equate classes { vdd_core vdd_io }
```

### 9.3 Skip Tap/Fill Cells

```tcl
ignore class sg13g2_tap
ignore class sg13g2_fill
```

### 9.4 Skip Antenna Diodes (LVS-wise)

```tcl
# Antenna diodes เป็น "extra" cell จาก repair
# ไม่กระทบ functional → skip
ignore class sg13g2_dio_ant
```

### 9.5 Set Property Tolerance

```tcl
# ยอมรับ W/L ต่างเล็กน้อย (1 nm)
property tolerance 1e-3
```

---

## 10. LVS Best Practices

### 10.1 Golden Rules

1. **LVS = mandatory** ก่อน tape-out
2. **Run 2 ครั้ง**: hierarchical → flat (sanity check)
3. **ตรวจ power/ground nets ก่อน** → สาเหตุ fail #1
4. **Ignore noise**: fill, tap, antenna (เพิ่มใน setup ไม่ใช่ schematic)
5. **เก็บ reports** — แนบใน tape-out package

### 10.2 Pre-tapeout Checklist

```markdown
- [ ] LVS hierarchical: PASS
- [ ] LVS flat: PASS (sanity check)
- [ ] Power/ground nets equated
- [ ] 0 cell mismatches
- [ ] 0 device mismatches (ที่ไม่ใช่ noise)
- [ ] 0 net mismatches (ที่ไม่ใช่ noise)
- [ ] Setup file เก็บไว้ใน repo
- [ ] LVS report เก็บไว้ใน repo
- [ ] Counter-example (ถ้ามี waiver) แนบ
```

### 10.3 Common Mismatch Categories

| Category | Example | Resolution |
|---|---|---|
| **Power/ground** | `vdd_core` not in layout | Equate in setup |
| **Substrate** | `vss` vs `gnd` | Equate in setup |
| **Fill cell** | `sg13g2_fill` mismatch | `ignore class` |
| **Tap cell** | `sg13g2_tap` mismatch | `ignore class` |
| **Antenna diode** | `sg13g2_dio_ant` | `ignore class` |
| **W/L property** | 0.42 vs 0.84 | `property tolerance` |
| **Tristate** | missing enable | ตรวจ Verilog |
| **Bus mismatch** | `data[3:0]` vs `data0,data1,...` | Hierarchical expand |

---

## 11. SG13G2 LVS Limitations

⚠️ **Preview Status (ข้อควรระวัง):**

1. **SRAM macro** — LVS อาจไม่ extract ถูก → ใช้ `.nl.v` ที่ไม่มี SRAM
2. **Analog blocks** (ADC/DAC) — LVS ไม่ support transistor-level
3. **Some special cells** — อาจขาดใน extract config
4. **GDS2 vs OASIS** — KLayout support ทั้งคู่ แต่ extract ต่างกันเล็กน้อย

**ถ้าเจอ limitations:**
- รายงาน IHP ที่ https://github.com/IHP-GmbH/IHP-Open-PDK/issues
- ใช้ flat LVS เป็น fallback
- Accept waiver (ถ้า shuttle ยอมรับ)

---

## 12. References

| Resource | URL |
|---|---|
| Netgen GitHub | https://github.com/RTimothyEdwards/netgen |
| Netgen manual | https://www.rtimothyedwards.com/netgen/ |
| KLayout LVS docs | https://www.klayout.de/documentation.html |
| IHP Open PDK | https://github.com/IHP-GmbH/IHP-Open-PDK |
| IHP Open PDK docs | https://ihp-open-pdk-docs.readthedocs.io/ |
| SG13G2 netgen setup | `$PDK_ROOT/ihp-sg13g2/libs.tech/netgen/sg13g2_setup.tcl` |

---

## 13. Quick Reference

```bash
# 1. Run LVS (ผ่าน LibreLane)
make signoff

# 2. LVS report
cat runs/RUN_*/06_final/lvs/raven.lvs.rpt

# 3. KLayout extract (manual)
klayout -b -r $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2_extract.lym \
        -rd input=raven.gds \
        -rd top_cell=raven \
        -rd output=raven_extracted.spice

# 4. Netgen compare (manual)
netgen -batch lvs \
    "raven.nl.v raven" \
    "raven_extracted.spice raven" \
    $PDK_ROOT/ihp-sg13g2/libs.tech/netgen/sg13g2_setup.tcl \
    raven_lvs.rpt

# 5. Netgen interactive (debug)
netgen
> source "raven.nl.v" raven
> source "raven_extracted.spice" raven
> lvs
> status
> exit

# 6. Force flat LVS (debug)
# 1) flatten source
yosys -p "
    read_verilog raven.nl.v
    hierarchy -flatten -top raven
    write_verilog raven_flat.v
"
# 2) flatten layout
klayout -b -r flatten.lym -rd input=raven.gds -rd output=raven_flat.gds
# 3) compare
netgen -batch lvs "raven_flat.v raven" "raven_flat_extracted.spice raven" \
    setup.tcl flat_lvs.rpt
```

---

## 14. SG13G2 LVS Target

| Metric | Target |
|---|---|
| LVS hierarchical | **PASS** (mandatory) |
| LVS flat | **PASS** (sanity check) |
| Net mismatches (signal) | 0 |
| Net mismatches (power) | 0 (after equate) |
| Cell mismatches (signal) | 0 |
| Cell mismatches (noise) | 0 (after ignore) |
| Device mismatches | 0 |
| Property mismatches | 0 (after tolerance) |
| Sub-circuits matched | 100% |

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก Netgen docs, KLayout docs, IHP Open PDK docs, Efabless MPW docs*
