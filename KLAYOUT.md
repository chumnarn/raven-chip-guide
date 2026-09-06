# KLayout — Deep Dive
## Layout Editor, DRC, LVS, Antenna Check ใน LibreLane Flow บน IHP SG13G2

> **บริบท:** ใช้เปิดดู GDS ที่ generate จาก OpenROAD, ตรวจ DRC, LVS, Antenna
> ของ design `raven` บน IHP SG13G2 ก่อนส่งโรงงาน

---

## 1. KLayout คืออะไร

**KLayout** คือ **layout editor & verification suite** สำหรับ IC design พัฒนาโดย
**Matthias Köfferlein** (Germany) เริ่ม 2003 license **GPLv2+**

**บทบาทใน P&R flow:**

```
            ┌────────────────────────┐
            │       KLayout          │
            │  (verification)       │
            │                       │
            ├─ 1. GDS viewer        │
            ├─ 2. DRC engine        │  ← ★ SG13G2 specific
            ├─ 3. LVS (Netgen)      │  ← ★ schematic vs extracted
            ├─ 4. Antenna check     │  ← ★ wire-to-gate ratio
            ├─ 5. XOR check         │  ← ★ vs reference GDS
            ├─ 6. DFM analysis      │
            ├─ 7. Scriptable (Ruby) │
            └────────────────────────┘
                    ▲
                    │ GDS from OpenROAD
                    │ LEF from PDK
                    │ Tech from PDK
```

**จุดเด่น:**
- **Open-source** GPL
- **Production-grade** — ใช้จริงใน industrial design houses
- **Multi-PDK** — รองรับ SG13G2, Sky130, GF180, IHP
- **Ruby scripting** — flexible automation
- **3 modes** — viewer / editor / batch
- **Rich format support** — GDSII, OASIS, CIF, DXF, DEF, LEF, SPICE

---

## 2. KLayout Sub-modules (ที่ LibreLane ใช้)

| Module | หน้าที่ | KLayout CLI |
|---|---|---|
| `klayout` | GUI viewer/editor | `klayout -e` |
| `klayout_drc` | DRC engine (Ruby) | `klayout -b -r file.lydrc` |
| `klayout_lvs` | LVS (extraction + compare) | `klayout -b -r file.lvs` |
| `klayout_antenna` | Antenna rule check | `klayout -b -r antenna.lym` |
| `klayout_xor` | XOR diff vs reference | `klayout -b -r xor.lym` |
| `klayout_strm2txt` | GDS → text dump | `klayout -b -r strm2txt.lym` |

ใน LibreLane:
```yaml
RUN_KLAYOUT_DRC: true              # ← เปิด
RUN_KLAYOUT_LVS: true              # ← เปิด
RUN_KLAYOUT_ANTENNA_CHECK: true
RUN_KLAYOUT_DIODE_CHECK: true
RUN_KLAYOUT_XOR: false             # ← ปิด (no reference)
RUN_KLAYOUT_SIMPLEX: false
```

---

## 3. KLayout บน IHP SG13G2 — Setup

### 3.1 PDK Tech Files

IHP เตรียม KLayout tech files ไว้ที่:

```
$PDK_ROOT/ihp-sg13g2/libs.tech/klayout/
├── tech/
│   ├── sg13g2.lyt           ← Technology file (load ใน KLayout)
│   ├── sg13g2.lyp           ← Layer properties (สี)
│   ├── sg13g2.drc           ← DRC rules (full)
│   ├── sg13g2_minimal.lydrc ← DRC minimal
│   ├── sg13g2_antenna.lydrc ← Antenna
│   ├── sg13g2.lvs           ← LVS setup
│   ├── sg13g2_extract.lyt   ← LVS extract config
│   └── sg13g2_density.lydrc ← Density check
├── scripts/
│   └── ... (helper scripts)
├── macros/
│   └── SG13G2_PDK.lym       ← Macro สำหรับ KLayout
└── pymacros/
    └── ... (Python helpers)
```

### 3.2 ตั้ง Environment

```bash
# Linux
export PDK_ROOT=~/pdk/IHP-Open-PDK
export PDK=ihp-sg13g2
export KLAYOUT_HOME=$HOME/.klayout
export KLAYOUT_PATH="$KLAYOUT_HOME:$PDK_ROOT/$PDK/libs.tech/klayout"
```

### 3.3 ติดตั้ง KLayout

```bash
# Ubuntu
sudo apt install klayout

# macOS
brew install klayout

# Windows
choco install klayout
# หรือ download installer จาก https://www.klayout.de/build.html

# ตรวจ version
klayout -v
# 0.29.x ขึ้นไป (SG13G2 ต้องการ version ใหม่)
```

### 3.4 Load SG13G2 Tech ใน KLayout

```bash
# เปิด KLayout GUI
klayout -e
```

แล้ว:
```
Tools → Manage Technologies
  → Right click → Import Technology
  → เลือก $PDK_ROOT/ihp-sg13g2/libs.tech/klayout/tech/sg13g2.lyt
  → OK → Close
```

**ตรวจว่า tech loaded:**
```
SG13G2 PDK menu ควรปรากฏที่ top menu bar
Layer panel แสดง layer Metal1, Metal2, ..., Via1, ...
```

---

## 4. KLayout GUI — ดู GDS

### 4.1 เปิด GDS

```bash
# 1. ผ่าน LibreLane (เปิด GUI)
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout

# 2. เปิดเอง
klayout -e runs/RUN_*/06_final/gds/raven.gds
```

### 4.2 Layer Browser

- **F2** — เปิด layer panel
- ติ๊ก checkbox layer ที่ต้องการดู
- **Ctrl + scroll** = zoom
- **Space + drag** = pan

### 4.3 View Modes

| Mode | Shortcut | คำอธิบาย |
|---|---|---|
| Normal | — | เห็นทุก layer |
| Hierarchy | — | แยก instance |
| Wireframe | F3 | outline only |
| No labels | — | ซ่อน text |
| Animator | F5 | เปิด layer ทีละ layer |
| Region | — | crop area |

### 4.4 Cross-section

```
Tools → Utilities → Cross-Section
  → ลากเส้นผ่าน cell
  → ดู layer stack
```

### 4.5 Property Browser

คลิกที่ shape → ดู attributes (net name, layer, dimensions)

---

## 5. DRC (Design Rule Check)

### 5.1 ไฟล์ DRC ของ SG13G2

IHP มี **3 DRC decks**:

| File | Coverage | ใช้เมื่อ |
|---|---|---|
| `sg13g2_minimal.lydrc` | critical rules only | early-stage check |
| `sg13g2.lydrc` | full set | **default — tape-out** |
| `sg13g2_density.lydrc` | metal density | post-route |

### 5.2 Run DRC ใน GUI

```
File → Run DRC (or K → Run DRC)
  → เลือก deck: $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.lydrc
  → ตั้ง output file
  → Run
```

ผลลัพธ์จะแสดงเป็น:
- ✅ Green: pass
- ❌ Red markers: violations (คลิกดูรายละเอียด)
- Yellow: warnings

### 5.3 Run DRC แบบ Batch (Command Line)

```bash
klayout -b -r $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.lydrc \
        -rd input=raven.gds \
        -rd top_cell=raven \
        -rd output=raven_drc.lyrdb \
        -rd report=raven_drc.rpt
```

### 5.4 Run DRC ผ่าน LibreLane

LibreLane run DRC ให้อัตโนมัติ:

```yaml
# config.yaml
RUN_KLAYOUT_DRC: true
```

ดู report:
```bash
cat runs/RUN_*/06_final/klayout_drc/*.rpt
```

### 5.5 SG13G2 DRC Rules (ตัวอย่าง)

จาก IHP SG13G2 process spec:

| Layer | Rule | Min | Note |
|---|---|---|---|
| **M1** | Width | 0.20 µm | |
| | Spacing | 0.14 µm | same net exempt |
| | Area | 0.20 µm² | min area |
| | Density | 35-65% | local window |
| **Via1** | Size | 0.20 × 0.20 µm | |
| | Spacing | 0.20 µm | |
| | Enclosure (M1) | 0.005 µm | |
| **M2** | Width | 0.20 µm | |
| | Spacing | 0.14 µm | |
| **Gate** | Length | 0.13 µm | min L |
| | Width | 0.20 µm | min W |

> ดู spec จริงจาก `$PDK_ROOT/ihp-sg13g2/docs/process_spec.pdf`

### 5.6 DRC Violations ที่พบบ่อย (Raven)

| Violation | สาเหตุ | วิธีแก้ |
|---|---|---|
| **M1.SPACING < 0.14** | density สูง, routing แน่น | ลด `PL_TARGET_DENSITY`, เพิ่ม die area |
| **Via1.M1.ENC < 5nm** | via ติด pin edge | `GRT_DR_PREFER_BIGGER_VIA: true` |
| **M2.WIDTH < 0.20** | partial wire | KLayout repair manually |
| **DENSITY < 35%** | ไม่มี fill | เปิด `RUN_FILL`, เพิ่ม metal fill |
| **DENSITY > 65%** | routing แน่นเกิน | ลด density |
| **Antenna M3 ratio > 400** | long wire → gate | insert `sg13g2_dio_ant` |
| **Poly.ENDCAP < 0.24** | poly spacing ไม่พอ | ใช้ endcap cells |

---

## 6. LVS (Layout vs Schematic)

### 6.1 LVS Process

```
Gate-level netlist (synth.v)
    │
    ├──[Netgen / KLayout extract]──▶
    │                                     │
    ▼                                     ▼
Logical netlist                    Physical netlist (from GDS)
    │                                     │
    └──────────[compare]─────────────────┘
                        │
                        ▼
                ✅ matched / ❌ mismatch
```

### 6.2 LVS Steps

1. **Extract** — KLayout ดึง netlist จาก GDS (connectivity + devices)
2. **Compare** — Netgen compare กับ gate-level netlist
3. **Report** — list mismatches

### 6.3 Run LVS ใน GUI

```
Tools → Netgen → Run LVS
  → Schematic: runs/RUN_*/06_final/netlist/raven.nl.v
  → Layout:     runs/RUN_*/06_final/gds/raven.gds
  → Setup:     $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2_extract.lyt
  → Run
```

### 6.4 Run LVS แบบ Batch (Netgen)

```bash
netgen -batch lvs \
    "raven.nl.v raven" \
    "raven.gds raven" \
    $PDK_ROOT/$PDK/libs.tech/netgen/sg13g2_setup.tcl \
    raven_lvs.rpt
```

**Output:**
```
Netlist comparison: SUCCESS (or FAIL)
  - Property mismatches: 0
  - Device mismatches:   0
  - Net mismatches:      0
  - Pin mismatches:      0
```

### 6.5 LVS Mismatches ที่พบบ่อย

| Mismatch | สาเหตุ | วิธีแก้ |
|---|---|---|
| **Power net mismatch** | `VDD_NETS` ใน config ไม่ตรง GDS | ตรวจ `VDD_NETS: [vdd_core]` |
| **Ground net** | `GND_NET` ผิด | ตรวจ `GND_NET: vss` |
| **Missing net** | Synth ไม่ได้ connect power | ตรวจ tie cells |
| **Extra net** | Floating metal | ตรวจ pin order |
| **Property mismatch** | LEF vs Verilog | เปิด `LVS_IGNORE_PROPERTIES` |
| **Tristate buffer not in PDK** | ใช้ cell ที่ SG13G2 ไม่มี | เปลี่ยนเป็น internal `sg13g2_buf` |
| **Device count mismatch** | Sub-cells ไม่ extract | ใช้ `sg13g2_extract.lym` |

### 6.6 SG13G2 LVS Setup (สำคัญ!)

IHP SG13G2 ใช้ `sg13g2_extract.lyt` ที่กำหนดให้:
- ไม่ extract power pins (ใช้ `.nl.v` ไม่ใช่ `.pnl.v`)
- Map `sg13g2_*` cells
- Connect `vdd_core` เป็น supply

```tcl
# ใน sg13g2.lvs (Ruby)
connectivity(...)

# Netgen script
set lvs_netgen_path $env(PDK_ROOT)/ihp-sg13g2/libs.tech/netgen/
source $lvs_netgen_path/sg13g2_setup.tcl
```

---

## 7. Antenna Check

### 7.1 Antenna Effect คืออะไร?

ระหว่าง fabrication **plasma etching** ทำให้ metal wire สะสม charge
→ ถ้า wire ยาว ต่อกับ gate oxide (FF) → voltage สูง → **gate oxide breakdown**

**แก้:** insert **antenna diode** (`sg13g2_dio_ant`) ระหว่าง wire กับ gate

### 7.2 Antenna Ratio

```
antenna_ratio = (area of metal) / (area of gate oxide)
```

**SG13G2 rule:** ratio ≤ 400 (default)

### 7.3 Run Antenna Check

```bash
# ผ่าน LibreLane
RUN_KLAYOUT_ANTENNA_CHECK: true

# ดู report
cat runs/RUN_*/06_final/klayout_drc/antenna*.rpt
```

**ตัวอย่าง output:**
```
Antenna violations:
  Net: u_soc/u_cpu/regfile[12]/Q
  Layer: Metal3
  Ratio: 612 > 400 (THRESHOLD)
  Action: insert sg13g2_dio_ant at Metal3 → Metal2
```

### 7.4 Antenna Repair ใน OpenROAD

```yaml
# config.yaml
GRT_REPAIR_ANTENNAS: true
GRT_ANTENNA_RATIO: 400
GRT_ANT_DIODES:
    - sg13g2_dio_ant
```

### 7.5 Manual Antenna Fix (ถ้า repair ไม่สำเร็จ)

ใน KLayout:
1. ดู report → list ของ net ที่ violation
2. Open GDS
3. หา net นั้น
4. **Place sg13g2_dio_ant** ใกล้ gate pin
5. **Connect** ระหว่าง M3 (wire) กับ M2 (gate row)

---

## 8. KLayout Ruby Scripting (Advanced)

KLayout ใช้ **Ruby** เป็น macro/scripting language — ทำ automation ได้ทุกอย่าง

### 8.1 Basic Ruby Script

```ruby
# script.rb
input  = ARGV[0]   # GDS file
output = ARGV[1]   # output GDS

app = RBA::Application.instance
mw  = app.main_window

# Open file
mw.load_layout(input, 0)

# Get active cell
view = mw.current_view
cell = view.cell_view(0).cell

# Print cell info
puts "Cell: #{cell.name}"
puts "Layers: #{cell.layout.layers}"
puts "Bbox: #{cell.bbox.to_s}"
```

### 8.2 DRC Ruby (sg13g2_minimal.lydrc ตัวอย่าง)

```ruby
# sg13g2_minimal.lydrc
report(File.join($report_path, "raven_drc.rpt"))

# Minimum width
m1 = $input.layer("1/0")   # Metal1 layer (GDS: 1, datatype 0)
m1_min_width = 0.20.um
m1.width(m1_min_width).output("M1.WIDTH")

# Minimum spacing
m1.space(0.14.um).output("M1.SPACING")

# Minimum area
m1.with_area(0.20.um2, false).output("M1.AREA")
```

### 8.3 Custom DRC Rules

```ruby
# Custom rule: ทุก pin ของ raven's clk_int ต้อง have 2× drive
# (Pseudo-rule — actual implementation varies)
signal_clk = $input.layer("M2/0")
signal_clk.output("CLK.NET")
```

### 8.4 LVS Ruby Setup

```ruby
# sg13g2_extract.lyt
# Extract connectivity
connectivity(
  ...
)

# Device extraction
extract_devices(
  ...
)
```

### 8.5 เขียน Macro (.lym file)

```ruby
# SG13G2_PDK.lym
module MyMacro
  include RBA

  # Action เมื่อคลิก menu
  action = Action.new
  action.on_triggered do
    mw = Application.instance.main_window
    view = mw.current_view
    if view
      cell = view.cell_view(0).cell
      puts "Active cell: #{cell.name}"
    end
  end

  # Add menu item
  menu = Menu.instance
  menu.add_menu("SG13G2_PDK/My Action")
  menu.add_action("my_action", action)
end
```

เก็บใน:
```bash
~/.klayout/macros/SG13G2_PDK.lym
```

### 8.6 Useful Ruby APIs

```ruby
# เปิด GDS
layout = RBA::Layout.new
layout.read("raven.gds")

# เข้าถึง cell
cell = layout.cell("raven")

# iterate shapes
layer_idx = layout.layer(1, 0)   # Metal1
cell.shapes(layer_idx).each do |shape|
  if shape.is_polygon?
    polygon = shape.polygon
    puts "Polygon: #{polygon.to_s}"
  end
end

# Bounding box
bbox = cell.bbox
puts "X: #{bbox.left} .. #{bbox.right}"
puts "Y: #{bbox.bottom} .. #{bbox.top}"

# Export
layout.write("output.gds")
```

---

## 9. SG13G2 Layer Mapping (สำคัญ)

| Purpose | KLayout Layer | GDS# | Datatype |
|---|---|---|---|
| **Metal1** | Metal1 | 8 | 0 |
| **Via1** | Via1 | 19 | 0 |
| **Metal2** | Metal2 | 10 | 0 |
| **Via2** | Via2 | 29 | 0 |
| **Metal3** | Metal3 | 30 | 0 |
| **Via3** | Via3 | 49 | 0 |
| **Metal4** | Metal4 | 50 | 0 |
| **Via4** | Via4 | 66 | 0 |
| **Metal5** | Metal5 | 67 | 0 |
| **TopVia1** | TopVia1 | 125 | 0 |
| **TopMetal1** | TopMetal1 | 126 | 0 |
| **TopVia2** | TopVia2 | 133 | 0 |
| **TopMetal2** | TopMetal2 | 134 | 0 |
| **Gate** | Gate | 5 | 0 |
| **Ndiff** | Ndiff | 7 | 0 |
| **Pdiff** | Pdiff | 14 | 0 |
| **Poly** | Poly | 5 | 0 |
| **Nimplant** | NImplant | 124 | 0 |
| **Pimplant** | PImplant | 123 | 0 |
| **Cont** | Contact | 6 | 0 |

> **Layer numbering** ใน GDS ดูจาก `$PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.lyp`

---

## 10. SG13G2 LEF/DEF Files

ใช้กับ P&R ใน KLayout:

```bash
# Import LEF
klayout -e -l $PDK_ROOT/ihp-sg13g2/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
# แล้วเปิด GDS
```

---

## 11. KLayout ใน LibreLane — Integration

### 11.1 ไฟล์ที่ KLayout รับจาก OpenROAD

```
runs/RUN_<ts>/06_final/
├── gds/raven.gds              ← ★ input หลัก
├── lef/raven.lef              ← ★ สำหรับ reference
├── def/raven.def              ← DEF (optional)
├── netlist/raven.nl.v         ← gate-level (สำหรับ LVS)
└── odb/raven.odb              ← ODB (LibreLane convert เป็น GDS)
```

### 11.2 ไฟล์ที่ LibreLane generate สำหรับ KLayout

```
runs/RUN_<ts>/06_final/
├── klayout_drc/
│   ├── raven.lydrc            ← auto-generated DRC script
│   ├── *.rpt                  ← DRC report
│   ├── antenna*.rpt           ← antenna report
│   └── *.lyrdb                ← layer database (errors)
├── lvs/
│   ├── raven.lvs.py           ← LVS Python wrapper
│   ├── raven.lvs.rpt          ← LVS report
│   └── raven_netgen.tcl       ← Netgen script
└── magic/                     ← Magic artifacts (ถ้าใช้)
```

### 11.3 LVS Flow (LibreLane)

```
synth.v
    │
    ├──[Yosys write_verilog]──▶ synth.v
    │                            │
    │                            ▼
    │                       raven.nl.v (powered)
    │
    └──[KLayout extract]──────▶ 
                                  │
                                  ▼
                            [Netgen compare]
                                  │
                                  ▼
                            lvs/raven.lvs.rpt
```

---

## 12. Common Debug Scenarios (Raven)

### 12.1 DRC Errors 0 แต่ KLayout เห็น

**อาการ:** OpenROAD run DRC ไม่ error แต่เปิด KLayout เจอ error

**สาเหตุ:** OpenROAD use abridged rules ไม่ครอบคลุม

**แก้:**
```yaml
# เปิด full DRC
RUN_KLAYOUT_DRC: true
# ดู KLayout full report
cat runs/RUN_*/06_final/klayout_drc/*.rpt
```

### 12.2 LVS Pass ใน KLayout แต่ Fail ใน Efabless Validator

**สาเหตุ:** Efabless ใช้ **strict rules** เพิ่มเติม

**แก้:**
- เช็ค Efabless validator output
- Fix specific rules
- Resubmit

### 12.3 Antenna Violations แก้ไม่หาย

**อาการ:** `GRT_REPAIR_ANTENNAS: true` แต่ violation ยังมี

**แก้:**
```yaml
# เพิ่ม priority
GRT_ANTENNA_RATIO: 500      # ขยาย threshold
GRT_ANTENNA_GATE_SIZE: 1.0  # ลด size threshold
# หรือ manual fix ใน KLayout (place diode)
```

### 12.4 KLayout Out of Memory

**อาการ:** `KLayout crashed: OOM`

**แก้:**
```bash
# เพิ่ม memory
klayout -b -r deck.lydrc -rd input=... -rd top_cell=... \
        -jmp 1 \    # ใช้ 1 thread
        -log log.log
```

หรือตั้ง env:
```bash
export KLAYOUT_JVM_HEAP=4G
```

### 12.5 SG13G2 Tech Not Loaded

**อาการ:** KLayout ไม่แสดง layer สี

**แก้:**
```bash
export KLAYOUT_PATH="$HOME/.klayout:$PDK_ROOT/$PDK/libs.tech/klayout"
# แล้วรีสตาร์ท KLayout
```

---

## 13. References

| Resource | URL |
|---|---|
| KLayout home | https://www.klayout.de/ |
| KLayout docs | https://www.klayout.de/documentation.html |
| SG13G2 tech files | `$PDK_ROOT/ihp-sg13g2/libs.tech/klayout/` |
| KLayout Ruby API | https://www.klayout.de/doc-ruby-api/ |
| IHP Open PDK | https://github.com/IHP-GmbH/IHP-Open-PDK |
| Netgen | https://github.com/RTimothyEdwards/netgen |

---

## 14. Quick Reference: คำสั่ง

```bash
# 1. เปิด GDS
klayout -e runs/RUN_*/06_final/gds/raven.gds

# 2. Run DRC (GUI)
#    File → Run DRC → เลือก sg13g2.lydrc

# 3. Run DRC (batch)
klayout -b -r $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.lydrc \
        -rd input=raven.gds \
        -rd top_cell=raven \
        -rd report=drc.rpt

# 4. Run LVS (batch)
netgen -batch lvs \
    "raven.nl.v raven" \
    "raven.gds raven" \
    $PDK_ROOT/$PDK/libs.tech/netgen/sg13g2_setup.tcl \
    lvs.rpt

# 5. เช็ค antenna
cat runs/RUN_*/06_final/klayout_drc/antenna*.rpt

# 6. ดู DRC violations ใน GUI
klayout -e runs/RUN_*/06_final/klayout_drc/*.lyrdb

# 7. ผ่าน LibreLane
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout

# 8. ใช้เฉพาะ KLayout stage
librelane --pdk ihp-sg13g2 config.yaml --from-klayout-drc --to-klayout-drc
```

---

## 15. KLayout Tips & Tricks

### 15.1 Measurement Tool

```
Tools → Utilities → Measure
  → คลิก 2 จุด → ดูระยะ
  → ใช้ตรวจ spacing, width
```

### 15.2 Ruler

```
Tools → Utilities → Ruler
  → ลากเส้น → แสดงค่า ΔX, ΔY, Δ distance
```

### 15.3 Marker Browser

```
Markers → Open Marker Database
  → เลือก .lyrdb ที่ DRC generate
  → คลิกที่ error → cell zoom-in
```

### 15.4 Tech-aware Insertion

ถ้าต้องวาง diode / fill:
```
SG13G2 PDK menu → Insert → Diode → sg13g2_dio_ant
SG13G2 PDK menu → Insert → Fill → sg13g2_fill
```

### 15.5 Layer View Preset

บันทึก layer visibility:
```
View → Save Current View As → "Raven_Custom"
```

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก KLayout docs, IHP Open PDK docs, Efabless MPW docs*
