# OpenROAD GUI — Deep Dive
## Interactive Layout Debug สำหรับ LibreLane + IHP SG13G2

> **บริบท:** ใช้ debug layout ของ `raven` (PicoSoC + PicoRV32 + TinyML) ที่ run
> ผ่าน OpenROAD แล้ว — เปิดดู critical path, congestion, clock tree, hotspots

---

## 1. OpenROAD GUI คืออะไร

**OpenROAD GUI** คือ **interactive layout editor/debugger** ใน **OpenROAD binary**
พัฒนาโดย **The OpenROAD Project** (UCSD + Galois + various)
license **BSD-3 / Apache 2.0**

**บทบาทใน P&R flow:**

```
            ┌────────────────────────┐
            │     OpenROAD GUI       │
            │  (interactive)         │
            │                        │
            ├─ 1. Layout viewer     │  ← ดู GDS-like render
            ├─ 2. Critical path     │  ← trace setup/hold
            ├─ 3. Congestion map    │  ← ดู hot spots
            ├─ 4. Power analysis    │  ← density, IR drop
            ├─ 5. Clock tree        │  ← visualizer
            ├─ 6. DRC browser       │
            ├─ 7. Cross-section     │
            └────────────────────────┘
                    ▲
                    │ ODB / DEF / LEF
                    │ from LibreLane
```

**จุดเด่น:**
- **Real-time interactive** — zoom, pan, select, query
- **Multi-stage** — โหลด ODB จาก floorplan, place, CTS, route
- **Scripting** — run TCL commands live
- **Built into openroad binary** — no separate install

---

## 2. Launch OpenROAD GUI

### 2.1 ผ่าน LibreLane

```bash
# เปิด GUI กับ design ที่ผ่าน run ล่าสุด
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD
```

### 2.2 เปิด OpenROAD GUI ตรงๆ

```bash
# เปิด binary ใน GUI mode
openroad -gui

# เปิดพร้อม load ODB
openroad -gui
> read_db runs/RUN_*/04_cts/odb/raven.odb
> fit
```

### 2.3 เปิดพร้อม Script

```bash
# สร้างไฟล์ load.tcl
cat > load.tcl << 'EOF'
read_lib $env(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
read_lef $env(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
read_lef $env(PDK_ROOT)/ihp-sg13g2/libs.tech/klayout/tech/sg13g2.tech.lef
read_db runs/RUN_*/04_cts/odb/raven.odb
fit
EOF

openroad -gui -no_init load.tcl
```

---

## 3. GUI Layout — Main Window

```
┌──────────────────────────────────────────────────────────┐
│  Menu Bar:  File  Edit  View  Tools  Windows  Help       │
├──────────────────────────────────────────────────────────┤
│  Toolbar:  📁 💾 🔍 ✋  |  Pan  Zoom  Fit  Select        │
├──────┬────────────────────────────────────────┬──────────┤
│      │                                        │          │
│  L   │                                        │ Property │
│  a   │          Layout View                   │ Browser  │
│  y   │          (render area)                 │          │
│  e   │                                        │          │
│  r   │                                        │          │
│  s   │                                        │          │
│      │                                        │          │
├──────┴────────────────────────────────────────┴──────────┤
│  TCL Console:                                           │
│  > _                                                     │
└──────────────────────────────────────────────────────────┘
```

### 3.1 เมนูหลัก

| Menu | Functions |
|---|---|
| **File** | Open, Save, Export, Screenshot |
| **Edit** | Undo, Redo, Select |
| **View** | Zoom, Pan, Fit, Color scheme |
| **Tools** | DRC, LVS, STA, Power, Antenna, Clock |
| **Windows** | Switch panels |

### 3.2 Toolbar

| Icon | Function |
|---|---|
| 🔍 | Zoom in/out |
| ✋ | Pan |
| 📦 | Fit to view |
| ☑️ | Selection mode |
| ❌ | Clear selection |
| 📏 | Measure |
| 🔦 | Highlight |
| 🎨 | Color scheme |

### 3.3 Mouse Controls

| Action | Shortcut |
|---|---|
| **Pan** | Middle click + drag |
| **Zoom in** | Scroll up / `+` |
| **Zoom out** | Scroll down / `-` |
| **Fit to view** | `F` |
| **Zoom area** | Shift + drag |
| **Select** | Left click |
| **Multi-select** | Ctrl + click |
| **Clear selection** | Escape |
| **Query** | Hover (delay 1 sec) |

---

## 4. Loading Design

### 4.1 ไฟล์ที่ Load ได้

| File | ใช้ทำอะไร |
|---|---|
| **.odb** | OpenDB — รวม DEF + LEF + netlist + timing |
| **.def** | Design Exchange Format (text) |
| **.lef** | Library Exchange Format (cells) |
| **.lib** | Liberty (timing/power) |
| **.v / .v.gz** | Verilog netlist |
| **.sdc** | SDC constraints |
| **.spef** | Parasitics |
| **.gds** | (อ่านผ่าน KLayout) |

### 4.2 Load Order (สำคัญ!)

```tcl
# 1. Library FIRST (ก่อนอื่นหมด)
read_lib $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib

# 2. LEF (cell geometry)
read_lef $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
read_lef $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.tech.lef

# 3. ODB (design) — มีทุกอย่าง
read_db runs/RUN_*/04_cts/odb/raven.odb

# 4. หรือ DEF + Verilog
read_def runs/RUN_*/04_cts/def/raven.def
read_verilog runs/RUN_*/04_cts/netlist/raven.nl.v

# 5. Constraints
read_sdc runs/RUN_*/04_cts/sdc/raven.sdc

# 6. Parasitics (ถ้ามี)
read_spef runs/RUN_*/04_cts/spef/raven.spef

# 7. Fit view
fit
```

### 4.3 ENV Variable Setup

```bash
# ตั้ง PDK_ROOT
export PDK_ROOT=~/pdk/IHP-Open-PDK
export PDK=ihp-sg13g2

# ตรวจ
echo $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/
# ควรเห็น: sg13g2_stdcell.lib
```

---

## 5. Visualization Modes

### 5.1 Render Modes

```
Menu: View → Rendering Mode
```

| Mode | คำอธิบาย | ใช้เมื่อ |
|---|---|---|
| **Standard** | default colors | ดูทั่วไป |
| **Heat map** | สีแดง/น้ำเงิน = critical | STA analysis |
| **Density** | ความหนาแน่น | routing analysis |
| **Congestion** | overflow | routing debug |
| **Antenna** | ratio | antenna fix |
| **Power** | power density | IR drop |

### 5.2 Color Scheme

```
Menu: View → Color Scheme
```

| Scheme | ใช้ |
|---|---|
| **By layer** | default — แต่ละ layer สีต่างกัน |
| **By net** | แต่ละ net สีต่างกัน (ตาม net ID) |
| **By instance** | แต่ละ cell สีต่างกัน |
| **Heat map** | ค่า timing/congestion แสดงเป็น heat |
| **Mono** | ขาว-ดำ (สำหรับ publication) |

### 5.3 Layer Visibility

```
Menu: View → Layers
```

- ติ๊ก layer ที่ต้องการดู
- ตั้ง transparency (alpha)
- ซ่อน layer ที่ไม่สนใจ

**Common useful layer sets:**

| Set | Layers | ใช้ |
|---|---|---|
| **All metal** | M1-M5, TopMetal1-2 | routing overview |
| **Power** | Power straps, vias | PDN check |
| **Clock** | Clock nets | CTS analysis |
| **Cells only** | Hide metal, show instances | cell placement |

---

## 6. Specific Debug Tools

### 6.1 Critical Path Explorer

```
Menu: Tools → Timing → Path Inspector
```

**ใช้ดู:**
- Critical path ในรูปแบบ schematic + layout
- Path delay แต่ละ stage
- Cell type แต่ละ node
- Slack per stage

**TCL commands:**
```tcl
# Find critical path
set crit_path [find_timing_paths -delay max -max_paths 1]
puts "Slack: [get_property $crit_path slack]"
puts "Path: [get_property $crit_path path_delay]"

# Trace path
foreach inst [$crit_path get_full_path] {
    puts "  $inst"
}

# Highlight
highlight_path $crit_path
```

### 6.2 Congestion Map

```
Menu: Tools → Plot → Routing Congestion
```

**แสดง:**
- Overflow (สีแดง) = routing แน่นเกิน
- Utilization (สีน้ำเงิน) = ยังเหลือ
- Per GCell, per layer

**TCL:**
```tcl
# Show congestion
report_congestion -overflow_threshold 0.5

# Save image
gui::save_image "congestion.png"
```

### 6.3 Clock Tree Viewer

```
Menu: Tools → Clock → View Tree
```

**แสดง:**
- Clock buffers (เป็น node)
- Clock nets (เป็นเส้น)
- Leaf sinks (ปลายทาง)
- Buffer hierarchy

**TCL:**
```tcl
# Get clock tree
set clk [get_clocks clk_int]
report_clock_skew $clk

# Visualize specific branch
foreach buf [get_cells -hierarchical *clock*] {
    puts "  $buf"
}
```

### 6.4 Power Analysis

```
Menu: Tools → Power → IR Drop Map
```

**แสดง:**
- Power grid voltage drop
- Hot spots (สีแดง)
- Power density

**TCL:**
```tcl
# Power analysis
report_power

# Per-instance
set cells [get_cells *]
foreach c $cells {
    set p [get_property $c power]
    puts "$c: $p"
}
```

### 6.5 Antenna Check

```
Menu: Tools → Antenna → Show Violations
```

**แสดง:**
- Net ที่มี antenna violation
- Ratio ต่อ net
- Layer ที่ violation

**TCL:**
```tcl
# Find antenna violations
set violations [get_antenna_violations]
foreach v $violations {
    puts "Net: [get_property $v net_name]"
    puts "Ratio: [get_property $v ratio]"
    puts "Layer: [get_property $v layer]"
}
```

### 6.6 Density Analysis

```
Menu: Tools → Plot → Density
```

**แสดง:**
- Metal density per window (35-65% target)
- Color-coded: < 35% (blue) > 65% (red)

### 6.7 DRC Browser

```
Menu: Tools → DRC → Show Violations
```

**แสดง:**
- DRC markers (ถ้ามี)
- Click → highlight location
- Rule + layer info

### 6.8 Cross-Section

```
Menu: Tools → Cross Section
```

- ลากเส้น → ดู layer stack
- Width / spacing แต่ละ layer

### 6.9 Net Tracer

```
Menu: Tools → Net Tracer
```

- Click net → highlight all connections
- ดู routing path
- Trace driver → load

---

## 7. TCL Console — Essential Commands

### 7.1 Navigation

```tcl
# Zoom / fit
fit                                          # fit to view
zoom_in                                       # zoom in
zoom_out                                      # zoom out
zoom_to 100 100 500 500                       # zoom to area
center                                        # center view
```

### 7.2 Selection

```tcl
# Select all
select *

# Select by name
select clk_int
select u_soc/u_cpu

# Select by type
select -type inst sg13g2_buf_8
select -type net clk_int

# Deselect
deselect_all
```

### 7.3 Query

```tcl
# Get info about selection
get_property [get_selection] name
get_property [get_selection] bbox
get_property [get_selection] type

# Get timing
report_timing -delay max -path_type summary
report_timing -delay min -path_type summary
```

### 7.4 Highlight

```tcl
# Highlight
highlight [get_cells clk_int]
highlight -color red [get_nets clk_int]
highlight -color blue [get_cells -hier *cpu*]

# Clear
clear_highlights
```

### 7.5 Screenshot

```tcl
# Save current view
gui::save_image "layout.png"

# Save with specific size
gui::save_image -width 1920 -height 1080 "hd_layout.png"
```

### 7.6 Scripting

```tcl
# Run TCL script
source script.tcl

# Interactive loop
while {1} {
    puts "Enter command:"
    gets stdin cmd
    if {$cmd == "exit"} break
    eval $cmd
}
```

---

## 8. Common Debug Workflows (Raven)

### 8.1 Setup Slack Violation

**อาการ:** `setup slack = -0.5 ns`

**Debug ใน GUI:**

```
1. Tools → Timing → Path Inspector
2. หา critical path
3. Highlight path
4. ดู:
   - Cell types ใน path
   - Wire lengths
   - Fanout
5. เลือก stage ที่ delay สูง
6. เช็ค:
   - เป็น high-fanout net?
   - เป็น long wire?
   - เป็น cell drive ต่ำ?
```

**TCL:**
```tcl
# Find top 5 critical paths
foreach path [find_timing_paths -delay max -max_paths 5] {
    puts "Slack: [get_property $path slack]"
    puts "Startpoint: [get_property $path startpoint]"
    puts "Endpoint: [get_property $path endpoint]"
    puts "Path delay: [get_property $path path_delay]"
    puts "---"
}
```

**Common fixes:**
- Up-size slow cell
- Insert buffer
- Reduce fanout
- Re-route critical net

### 8.2 Routing Congestion

**อาการ:** `congestion.rpt` แสดง overflow > 0

**Debug:**

```
1. Tools → Plot → Routing Congestion
2. ดู hot spots (สีแดง)
3. Zoom into hot region
4. ดู:
   - Pin density สูงไหม?
   - Macro blocking?
   - Cell density สูง?
5. Solutions:
   - ลด density (PL_TARGET_DENSITY)
   - Spread cells (PL_TIME_DRIVEN)
   - Add channels
```

**TCL:**
```tcl
# Find worst overflow GCell
set worst 0
set worst_gcell ""
set gcells [get_route_grid_cells]
foreach g $gcells {
    set overflow [get_property $g overflow]
    if {$overflow > $worst} {
        set worst $overflow
        set worst_gcell $g
    }
}
puts "Worst GCell: $worst_gcell (overflow: $worst)"
```

### 8.3 Hold Violation Post-CTS

**อาการ:** `hold slack < 0`

**Debug:**

```
1. Tools → Timing → Path Inspector (hold mode)
2. ดู path สั้นๆ (data เร็ว, clock ช้า)
3. Highlight
4. ดู:
   - Hold buffer มีไหม?
   - Cell types ใน path
5. Solutions:
   - Insert hold buffer (OpenROAD auto)
   - Increase hold margin
```

**TCL:**
```tcl
# Find worst hold paths
set hold_paths [find_timing_paths -delay min -max_paths 5]
foreach p $hold_paths {
    puts "Slack: [get_property $p slack]"
    puts "Path: [get_property $p path_delay]"
}
```

### 8.4 Clock Skew Issue

**อาการ:** `skew = 0.3 ns > target 0.1 ns`

**Debug:**

```
1. Tools → Clock → View Tree
2. ดู:
   - Buffer chain ยาวเกินไหม?
   - ใช้ drive strength น้อยไป?
3. Click branch → check latency
```

**TCL:**
```tcl
# Report clock skew
report_clock_skew

# Find longest path
set clk [get_clocks clk_int]
set latency_max 0
foreach pin [get_pins -hier -of_objects $clk] {
    set lat [get_property $pin clock_latency]
    if {$lat > $latency_max} {
        set latency_max $lat
        set worst_pin $pin
    }
}
puts "Worst pin: $worst_pin (latency: $latency_max)"
```

### 8.5 Power Grid Issue

**อาการ:** IR drop > 5%

**Debug:**

```
1. Tools → Power → IR Drop Map
2. ดู:
   - Power straps (สีน้ำเงิน = OK, แดง = drop)
   - Core area
3. ดูจุดที่ drop สูง
4. เช็ค:
   - Strap width พอไหม?
   - Strap pitch พอไหม?
5. Solutions:
   - เพิ่ม strap width
   - ลด pitch
   - เพิ่ม power pins
```

### 8.6 Antenna After Routing

**อาการ:** KLayout antenna check แสดง violations

**Debug:**

```
1. Tools → Antenna → Show Violations
2. Highlight net ที่ violation
3. ดูว่า repair diode ใส่แล้วหรือยัง
4. ถ้ายัง → repair manually
```

---

## 9. SG13G2-Specific Tips

### 9.1 Layer Names ใน OpenROAD

OpenROAD ใช้ **LEF layer names** (ไม่ใช่ KLayout):

| LEF Name | GDS Layer | สี default |
|---|---|---|
| `Metal1` | 8/0 | น้ำเงิน |
| `Metal2` | 10/0 | แดง |
| `Metal3` | 30/0 | เขียว |
| `Metal4` | 50/0 | ม่วง |
| `Metal5` | 67/0 | ฟ้า |
| `TopMetal1` | 126/0 | ส้ม |
| `TopMetal2` | 134/0 | ชมพู |
| `Via1` | 19/0 | เทา |
| `Via2` | 29/0 | เทา |
| `Gate` | 5/0 | เหลือง |

### 9.2 Stdcell Visualization

SG13G2 stdcells — เห็น pin geometry:
- **Power rails** = M1 horizontal (top + bottom)
- **Signal pins** = M1 (gate input) + M2 (output)
- **N-well** = rectangle บน
- **P-well** = rectangle ล่าง

### 9.3 Tech-Specific Commands

```tcl
# Show all layers
get_layers

# Show stdcell count per type
set cell_types [get_property -types {cell} [get_cells *] type]
foreach type $cell_types {
    set count [llength [get_cells $type]]
    puts "$type: $count"
}

# Total cells
puts "Total cells: [llength [get_cells *]]"
```

### 9.4 SG13G2 Power Grid

Default PDN (from LibreLane):
- M1 horizontal power straps (every 50 µm)
- M2 vertical power straps (every 50 µm)
- M3/M4/M5 horizontal/vertical/horizontal
- TopMetal1 + TopMetal2 สำหรับ main power

ใน GUI ควรเห็น:
- Horizontal stripes (M1)
- Vertical stripes (M2)
- Ring around core
- Pads ที่ขอบ

---

## 10. Tips for Faster Debug

### 10.1 Useful Keybindings

| Key | Action |
|---|---|
| `F` | Fit to view |
| `+` / `-` | Zoom in/out |
| `Esc` | Clear selection |
| `Ctrl+S` | Screenshot |
| `Ctrl+F` | Find cell/net |
| `Tab` | Cycle through selected |
| `Space` | Pause animation (in routing) |

### 10.2 Color Coding (Custom)

```tcl
# Color by net
set nets [get_nets -hier *]
set colors {red blue green yellow magenta cyan orange purple}
for {set i 0} {$i < [llength $nets]} {incr i} {
    set net [lindex $nets $i]
    set color [lindex $colors [expr $i % [llength $colors]]]
    highlight -color $color $net
}
```

### 10.3 Scripted Debug

สร้าง `debug.tcl`:

```tcl
# debug.tcl — auto-run after loading
fit
highlight [get_clocks clk_int] -color red
highlight [get_nets u_soc.cpu.clk] -color blue
report_timing -delay max -max_paths 5
report_congestion
report_clock_skew
```

รันด้วย:
```bash
openroad -gui -no_init load.tcl source debug.tcl
```

### 10.4 Save Layout as Image (สำหรับ paper/blog)

```tcl
# 1. Fit to view
fit

# 2. Save
gui::save_image -width 2000 -height 2000 "raven_layout.png"

# 3. High-res for publication
gui::save_image -width 4000 -height 4000 "raven_layout_hd.png"
```

### 10.5 Export View to KLayout

```tcl
# Export selected region
gui::save_image -format png -area [get_selection] "region.png"
```

---

## 11. Common Issues & Fixes

### 11.1 GUI ไม่ขึ้น

**อาการ:** `openroad -gui` ไม่เปิดหน้าต่าง

**แก้:**
```bash
# ตรวจ display
echo $DISPLAY

# Linux: ติดตั้ง X server
sudo apt install xorg openbox

# WSL: ใช้ WSLg (Windows 11)
# หรือ X11 forwarding

# macOS: ติดตั้ง XQuartz
brew install xquartz

# Docker: ต้อง forward X
docker run -e DISPLAY=$DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix ...
```

### 11.2 Load ODB ช้า

**อาการ:** `read_db` ใช้เวลา 5+ นาที

**แก้:**
- ใช้ DEF + Verilog แทน (เร็วกว่า)
```tcl
read_def runs/RUN_*/04_cts/def/raven.def
read_verilog runs/RUN_*/04_cts/netlist/raven.nl.v
```

### 11.3 Cell ไม่ขึ้น

**อาการ:** Layout เป็นช่องว่าง

**สาเหตุ:** ไม่ได้ load LEF

**แก้:**
```tcl
read_lef $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
read_lef $PDK_ROOT/$PDK/libs.tech/klayout/tech/sg13g2.tech.lef
# แล้ว read_def / read_db
```

### 11.4 Routing ไม่แสดง

**อาการ:** เห็นแต่ cell ไม่เห็น wire

**สาเหตุ:** Load แค่ ODB ก่อน routing

**แก้:**
```tcl
# ใช้ ODB หลัง routing
read_db runs/RUN_*/05_route/odb/raven.odb

# หรือ load DEF
read_def runs/RUN_*/05_route/def/raven.def
```

### 11.5 TCL Error

**อาการ:** Error ใน console

**Debug:**
```tcl
# Enable verbose
set verbose 1

# Echo commands
set echo_commands 1

# Capture error
catch {bad_command} result
puts "Error: $result"
```

---

## 12. Advanced Features

### 12.1 Wire Length Report

```tcl
# Per net
set wires [get_nets -hier *]
set total_length 0
foreach w $wires {
    set len [get_property $w wire_length]
    set total_length [expr $total_length + $len]
}
puts "Total wire length: $total_length µm"

# Top 10 longest
set sorted [lsort -decreasing -index 1 [list]]
```

### 12.2 Cell Utilization

```tcl
# Compute utilization
set bbox [get_property [get_core_area] bbox]
set area [expr { ([lindex $bbox 2] - [lindex $bbox 0]) * ([lindex $bbox 3] - [lindex $bbox 1]) }]
set cells [llength [get_cells *]]
puts "Core area: $area µm²"
puts "Cell count: $cells"
```

### 12.3 Compare Runs

เปิด 2 instances ของ OpenROAD เปรียบเทียบ:
- Run A: baseline
- Run B: optimized

### 12.4 Animation (Routing)

```
Tools → Animator
```

- แสดง routing step-by-step
- ดู overflow เกิดที่ไหน

### 12.5 Custom Hotkeys

แก้ไข `~/.openroad/gui.rpt` (ถ้ามี):
```tcl
# ตั้ง custom key
gui::bind_key "Ctrl+Shift+F" "fit"
```

---

## 13. Real-World Example: Debugging a Raven Issue

### 13.1 Scenario: Hold Violation หลัง CTS

```
อาการ: Hold slack = -50 ps
Cells: u_soc.u_cpu.u_alu.u_adder
Path: u_alu.a_reg[0] → u_alu.b_reg[0] → u_alu.sum[0]
```

**Steps in OpenROAD GUI:**

```tcl
# 1. Load design
read_lib $env(PDK_ROOT)/$env(PDK)/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
read_lef $env(PDK_ROOT)/$env(PDK)/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
read_db runs/RUN_*/04_cts/odb/raven.odb
read_sdc runs/RUN_*/04_cts/sdc/raven.sdc
fit

# 2. Find hold violation
set hold_paths [find_timing_paths -delay min -max_paths 5]
set worst_hold [lindex $hold_paths 0]
puts "Worst hold: [get_property $worst_hold slack] ps"

# 3. Highlight
highlight_path $worst_hold -color red

# 4. Trace through cells
foreach inst [$worst_hold get_full_path] {
    puts "  Cell: $inst"
    highlight $inst -color blue
}

# 5. Look at adjacent cells
set neighbors [get_cells -of_objects [$worst_hold endpoint]]
foreach n $neighbors {
    puts "  Adjacent: $n"
}
```

**Manual fix:**
```tcl
# Insert hold buffer
insert_buffer $worst_hold

# Re-run CTS
clock_tree_synthesis ...

# Verify
report_timing -delay min
```

### 13.2 Scenario: Routing Overflow

```tcl
# 1. Report
report_congestion

# 2. Find worst GCells
set overflow_cells [get_route_grid_cells *]
set worst_overflow 0
foreach c $overflow_cells {
    set o [get_property $c overflow]
    if {$o > $worst_overflow} {
        set worst_overflow $o
        set worst_cell $c
    }
}
puts "Worst: $worst_cell (overflow: $worst_overflow)"

# 3. Highlight region
set bbox [get_property $worst_cell bbox]
zoom_to [lindex $bbox 0] [lindex $bbox 1] [lindex $bbox 2] [lindex $bbox 3]

# 4. Identify dense area
# - Look for pin clusters
# - Look for high-fanout nets
# - Look for macro blockage
```

---

## 14. Integration with LibreLane

### 14.1 Auto-open GUI

ใน config.yaml:
```yaml
# หลัง run เสร็จ
RUN_KLAYOUT_DRC: true
RUN_KLAYOUT_LVS: true
```

หรือใช้ command:
```bash
# Auto-open GUI หลัง harden เสร็จ
librelane --pdk ihp-sg13g2 config.yaml \
    --last-run --flow OpenInOpenROAD
```

### 14.2 Custom Debug Script

LibreLane สามารถ generate script สำหรับ debug:

```bash
# Generate debug script
librelane --pdk ihp-sg13g2 config.yaml \
    --last-run --save-views-to views.tcl
```

จากนั้น:
```bash
openroad -gui -no_init
> source views.tcl
```

---

## 15. References

| Resource | URL |
|---|---|
| OpenROAD docs | https://openroad.readthedocs.io/ |
| OpenROAD GUI | https://openroad.readthedocs.io/en/latest/main/src/gui/README.html |
| OpenROAD GitHub | https://github.com/The-OpenROAD-Project/OpenROAD |
| Tutorial videos | https://theopenroadproject.org |
| TCL manual | https://www.tcl.tk/man/ |
| LibreLane GUI | `librelane/scripts/openroad/common/gui.tcl` |

---

## 16. Quick Reference: คำสั่ง

```bash
# 1. เปิด GUI (ผ่าน LibreLane)
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD

# 2. เปิด GUI (ตรง)
openroad -gui

# 3. Load design
read_lib $env(PDK_ROOT)/$env(PDK)/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell.lib
read_lef $env(PDK_ROOT)/$env(PDK)/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef
read_db runs/RUN_*/04_cts/odb/raven.odb
fit

# 4. Timing report
report_timing -delay max -max_paths 5
report_timing -delay min -max_paths 5
report_clock_skew

# 5. Congestion
report_congestion

# 6. Power
report_power

# 7. Screenshot
gui::save_image "layout.png"
```

---

## 17. Debug Cheat Sheet

| ปัญหา | Tools → | Action |
|---|---|---|
| Setup violation | Timing → Path Inspector | Trace critical path |
| Hold violation | Timing → Path Inspector (min) | Insert buffer |
| Routing congestion | Plot → Routing Congestion | ลด density / เพิ่ม layers |
| Clock skew | Clock → View Tree | Up-size root buffer |
| Power drop | Power → IR Drop | เพิ่ม straps |
| Antenna | Antenna → Show Violations | Insert diode |
| DRC errors | DRC → Show Violations | Fix ตาม rule |
| Density | Plot → Density | เพิ่ม/lane fill |

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก OpenROAD docs, LibreLane scripts, Efabless tutorials*
