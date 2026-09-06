# คู่มือ Full Chip Implementation: Raven (PicoSoC / PicoRV32)
## บน LibreLane + IHP ihp-sg13g2 PDK

> **Repository อ้างอิง:** https://github.com/efabless/raven-picorv32
> **PDK:** IHP SG13G2 (130 nm SiGe BiCMOS) — Apache License 2.0
> **Toolchain:** LibreLane 3.x (Nix / Docker / pip)
> **ผู้เขียน:** Mavis (MiniMax Code) — สำหรับนาย Chumnarn Punyasai

---

## สารบัญ

1. [ภาพรวมโครงการ (Project Overview)](#1-ภาพรวมโครงการ)
2. [ทำความรู้จัก Raven Architecture](#2-ทำความรู้จัก-raven-architecture)
3. [เตรียมสภาพแวดล้อม (Environment Setup)](#3-เตรียมสภาพแวดล้อม)
4. [ติดตั้ง IHP SG13G2 PDK](#4-ติดตั้ง-ihp-sg13g2-pdk)
5. [ติดตั้ง LibreLane](#5-ติดตั้ง-librelane)
6. [จัดโครงสร้างโปรเจกต์](#6-จัดโครงสร้างโปรเจกต์)
7. [เตรียม RTL (Raven + PicoSoC + PicoRV32)](#7-เตรียม-rtl)
8. [เขียนไฟล์ตั้งค่า `config.yaml`](#8-เขียนไฟล์ตั้งค่า-configyaml)
9. [Pre-flight: ตรวจสอบ RTL ก่อน Harden](#9-pre-flight-ตรวจสอบ-rtl)
10. [Hardening Flow — เปิด LibreLane](#10-hardening-flow--เปิด-librelane)
11. [เจาะลึกแต่ละ Stage ของ Implementation](#11-เจาะลึกแต่ละ-stage)
12. [ตรวจสอบผลลัพธ์ (Sign-off)](#12-ตรวจสอบผลลัพธ์-sign-off)
13. [Gate-Level Simulation (Post-layout Verification)](#13-gate-level-simulation)
14. [Tape-out Preparation](#14-tape-out-preparation)
15. [Bring-up บนบอร์ดทดสอบ](#15-bring-up-บนบอร์ดทดสอบ)
16. [Troubleshooting & Best Practices](#16-troubleshooting--best-practices)
17. [ภาคผนวก: เครื่องมือเสริม & แหล่งอ้างอิง](#17-ภาคผนวก)

---

## 1. ภาพรวมโครงการ

### 1.1 Raven คืออะไร

**Raven** คือ SoC (System-on-Chip) ที่ Efabless ผลิตจริง (silicon-validated) โดยใช้:

| ส่วนประกอบ | รายละเอียด |
|---|---|
| **CPU core** | PicoRV32 (32-bit RISC-V) โดย Clifford Wolf |
| **SoC wrapper** | PicoSoC (SoC ขนาดเล็กจากโปรเจกต์ PicoRV32 เดียวกัน) |
| **หน่วยความจำ** | SRAM 32 × 1024 (≈ 32 KB) แบบ single-port |
| **ความเร็ว** | 100 MHz (เป้าหมาย) |
| **I/O** | 16-ch GPIO, 2× ADC, 1× DAC, 1× Comparator, Over-temp alarm |
| **Clock source** | 100 kHz RC oscillator (programmable) |
| **Shuttle** | Efabless MPW (เช่น SkyWater 130 nm) — เวอร์ชันต้นฉบับ |

> **หมายเหตุสำคัญ** Repo `efabless/raven-picorv32` ที่อ้างอิงนั้นเป็น **simulation environment + firmware bring-up kit** สำหรับ silicon-validated chip ที่อยู่ใน efabless IP catalog (ต้องลงทะเบียนเพื่อเข้าถึง GDS ต้นทาง) — แต่ RTL, testbench, และ memory map ของ PicoSoC/PicoRV32 เป็นโอเพนซอร์สทั้งหมด ทำให้เราสามารถ **re-implement** ใหม่บน PDK อื่น (เช่น **IHP SG13G2**) ผ่าน LibreLane ได้

### 1.2 เป้าหมายของคู่มือนี้

นำ RTL ของ **PicoSoC + PicoRV32 + peripherals ฝั่ง Raven** มา:

1. ✅ สังเคราะห์ (synthesize)
2. ✅ Floor-plan / Place / CTS / Route บน IHP SG13G2
3. ✅ ตรวจ DRC, LVS, Antenna, Density
4. ✅ สร้าง GDS-II ที่พร้อมส่งโรงงานผ่าน IHP Open MPW shuttle

### 1.3 ทำไมต้อง IHP SG13G2

- **Open-source จริง** (Apache 2.0) — ไม่มี licensing fee สำหรับ shuttle
- **130 nm SiGe BiCMOS** — มี HBT ให้ใช้ร่วมกับ digital ในกรณี mixed-signal
- **PDK มาตรฐานครบ** — Liberty, LEF, GDS, Verilog, SPICE models, DRC, LVS
- **รองรับ LibreLane โดยตรง** — มี official template
- **MPW shuttle ฟรี/ต้นทุนต่ำ** — เหมาะ academic & research

---

## 2. ทำความรู้จัก Raven Architecture

### 2.1 Block Diagram

```
                          +---------------------+
                          |  Programmable       |
   +--------+              |  Clock Source       |
   | 100kHz |<-------------+ (RC osc)            |
   | RC OSC |              |                     |
   +--------+              +---------------------+
                                  |
                                  v
+--------+    +--------+    +-----------+    +--------+
| SRAM   |<-->| PicoSoC|<-->| PicoRV32  |    | GPIO   |
| 32 KB  |    |  SoC   |    |  Core     |<-->| 16-ch  |
+--------+    +--------+    +-----------+    +--------+
                                  |
                +------------+----+----+--------+
                |            |         |        |
                v            v         v        v
              +---+       +---+    +---+    +-----+
              |ADC|       |ADC|    |DAC|    | OT  |
              | 1 |       | 2 |    |   |    |Alarm|
              +---+       +---+    +---+    +-----+
```

### 2.2 PicoRV32 — 32-bit RISC-V Core

| Feature | Spec |
|---|---|
| ISA | RV32I (base integer) + optional M/C extensions |
| Pipeline | ไม่มี (single-cycle multi-cycle FSM) |
| Area | ขนาดเล็กมาก (≈ 750-2,000 GE ขึ้นกับ option) |
| Performance | 1 CPI สำหรับ ALU, ≈ 3-4 CPI สำหรับ load/store |
| Memory | Wishbone bus (master) |
| Configurable | Barrel shifter, multiplier, divider, IRQ, … |

> แหล่งที่มา: https://github.com/cliffordwolf/picorv32

### 2.3 PicoSoC

PicoSoC คือ **SoC wrapper** ที่รวม:

1. **PicoRV32** (CPU)
2. **Simple memory-mapped peripherals** (SPI, UART, GPIO, IRQ controller)
3. **Memory map management** — แบ่ง address space ระหว่าง RAM / Flash / peripherals
4. **Reset & clock logic** — PLL/bypass, reset synchronizer
5. **Optional SRAM/DRAM controller**

### 2.4 Raven-specific Extensions

นอกเหนือจาก PicoSoC พื้นฐาน Raven ยังเพิ่ม:

- **Custom GPIO Controller** — 16-bit with programmable function & interrupt-on-edge
- **Analog Block** — 2× SAR ADC, 1× DAC, 1× analog comparator
- **On-chip temperature sensor** + over-temperature alarm
- **Programmable clock generator** — เลือกระหว่าง internal RC กับ external crystal

> ตัว `raven.v` (หรือชื่อใกล้เคียง) จะเป็น top-level ที่รวมทุกอย่าง — คุณต้องสร้างจาก `efabless IP catalog` หรือ reverse-engineer จาก doc + simulation testbench ใน repo

---

## 3. เตรียมสภาพแวดล้อม

### 3.1 System Requirements

| Resource | ขั้นต่ำ | แนะนำ |
|---|---|---|
| **OS** | Ubuntu 22.04 LTS / WSL2 / macOS 12+ | Ubuntu 24.04 LTS |
| **CPU** | 4 cores | 16+ cores (OpenROAD/CTS ใช้ CPU หนัก) |
| **RAM** | 16 GB | 64 GB (P&R ขนาดใหญ่ใช้ได้ถึง 32 GB+) |
| **Disk** | 50 GB | 200 GB SSD (PDK + runs + logs) |
| **Network** | 100 Mbps | 1 Gbps (PDK ดาวน์โหลดครั้งแรก) |

### 3.2 Base Packages (Ubuntu / Debian)

```bash
sudo apt update
sudo apt install -y \
    build-essential git curl wget make cmake \
    python3 python3-pip python3-venv \
    tcl tcl-dev tk tk-dev libcairo2-dev \
    libgomp1 m4 tcsh csh libx11-dev \
    libxrender-dev libxcb-dev libxext-dev \
    bison flex gperf libffi-dev libssl-dev \
    klayout  # optional — สำหรับดู GDS
```

### 3.3 Nix (Recommended สำหรับ LibreLane)

> **แนะนำสุด** เพราะ Nix shell จัดการ binary cache ของ FOSSi Foundation ให้อัตโนมัติ

```bash
# Determinate Nix installer (จัดการ FOSSi cache ให้)
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install

# หรือ official Nix
sh <(curl -L https://nixos.org/nix/install) --daemon

# รีสตาร์ท shell
. /nix/var/profile/nix/profile/etc/profile.d/nix-daemon.sh
```

### 3.4 Docker (ทางเลือกที่ง่ายสุด)

> ใช้ `IIC-OSIC-TOOLS` container ที่ pre-install ทุกอย่างไว้แล้ว

```bash
# Pull container
docker pull hpretl/iic-osic-tools:2026.07

# Run
docker run -it --rm \
    -v $(pwd):/work \
    -v $HOME/.ciel:/home/eda/.ciel \
    hpretl/iic-osic-tools:2026.07 bash
```

ใน container:
- `sak-pdk ihp-sg13g2`  → switch active PDK
- `librelane --help`    → ตรวจดูว่าใช้ได้

---

## 4. ติดตั้ง IHP SG13G2 PDK

### 4.1 วิธี A — ผ่าน `ciel` (LibreLane จัดการให้ — แนะนำ)

```bash
# ใน LibreLane shell (Nix/Docker/pip ก็ได้)
librelane --pdk ihp-sg13g2 <some-config>.yaml
# → LibreLane จะ download & install อัตโนมัติ
# → cache อยู่ที่ ~/.ciel/
```

ข้อดี: ไม่ต้องจัดการ version เอง ใช้ version ที่ LibreLane test แล้ว

### 4.2 วิธี B — Clone manual (เหมาะ dev / offline)

```bash
mkdir -p ~/pdk
cd ~/pdk
git clone --branch dev --recurse-submodules \
    https://github.com/IHP-GmbH/IHP-Open-PDK.git
cd IHP-Open-PDK

# ตั้ง env (ใส่ใน ~/.bashrc เพื่อ persist)
echo "export PDK_ROOT=$PWD"                  >> ~/.bashrc
echo "export PDK=ihp-sg13g2"                  >> ~/.bashrc
echo "export KLAYOUT_PATH=\"\$HOME/.klayout:\$PDK_ROOT/\$PDK/libs.tech/klayout\"" >> ~/.bashrc
echo "export KLAYOUT_HOME=\$HOME/.klayout"    >> ~/.bashrc
source ~/.bashrc

# (เฉพาะ analog) ติดตั้ง Python deps + Verilog-A models
pip install -r requirements.txt
cd $PDK_ROOT/$PDK/libs.tech/verilog-a
bash openvaf-compile-va.sh   # → libs.tech/ngspice/osdi
bash adms-compile-va.sh      # → libs.tech/xyce/plugins
```

### 4.3 โครงสร้าง PDK (สำคัญต่อการเข้าใจ flow)

```
$PDK_ROOT/ihp-sg13g2/
├── libs.tech/
│   ├── klayout/        # tech files, DRC, LVS scripts
│   ├── magic/          # Magic tech
│   ├── ngspice/        # ngspice model + OSDI
│   ├── verilog-a/      # Verilog-A sources
│   └── xyce/
├── libs.ref/
│   └── sg13g2_stdcell/ # Standard cell library
│       ├── lib/        # .lib (Liberty)
│       ├── lef/        # .lef
│       ├── gds/        # .gds
│       └── verilog/    # .v
├── primitives/         # transistor-level cells
└── docs/               # process spec, layout rules
```

### 4.4 ตรวจสอบการติดตั้ง

```bash
ls $PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/lib/
# ควรเห็น: sg13g2_stdcell.lib, sg13g2_stdcell_fast.lib, ...

# ใน LibreLane shell
librelane --smoke-test
```

---

## 5. ติดตั้ง LibreLane

### 5.1 ติดตั้งผ่าน Nix (แนะนำที่สุด)

```bash
git clone https://github.com/librelane/librelane.git
cd librelane
nix-shell               # เข้า shell ที่มีทุกอย่าง
librelane --version     # ตรวจ version
librelane --smoke-test  # รัน self-test
```

ข้อดี: ไม่กระทบ system, มี binary cache

### 5.2 ติดตั้งผ่าน pip (Windows / ระบบทั่วไป)

```bash
python3 -m venv ~/.librelane-venv
source ~/.librelane-venv/bin/activate
pip install librelane==3.0.3  # เช็ค version ล่าสุดจาก PyPI

# ตั้ง env
export PDK_ROOT=~/pdk
export PDK=ihp-sg13g2

# ตรวจ
librelane --version
```

### 5.3 ติดตั้งผ่าน Docker (IIC-OSIC-TOOLS)

```bash
docker run -it --rm \
    -v $(pwd):/work \
    -v ~/pdk:/opt/pdk \
    -e PDK_ROOT=/opt/pdk \
    -e PDK=ihp-sg13g2 \
    hpretl/iic-osic-tools:2026.07 bash

# ใน container
librelane --version
```

### 5.4 Environment Variables สำคัญ

| Variable | ค่า | คำอธิบาย |
|---|---|---|
| `PDK_ROOT` | path ไปยัง IHP-Open-PDK | root ของ PDK |
| `PDK` | `ihp-sg13g2` | ชื่อ PDK |
| `PDK_VARIANT` | (optional) | เช่น `_slow`, `_fast` ถ้ามี |
| `LIBRELANE_TAG` | `3.0.3` | version ของ LibreLane (TinyTapeout ใช้) |
| `KLAYOUT_PATH` | `$HOME/.klayout:...` | path สำหรับ KLayout tech files |

---

## 6. จัดโครงสร้างโปรเจกต์

### 6.1 ใช้ IHP Official Template (เริ่มเร็วสุด)

IHP เตรียม template ไว้ที่:
👉 https://github.com/IHP-GmbH/ihp-sg13g2-librelane-template

```bash
git clone https://github.com/IHP-GmbH/ihp-sg13g2-librelane-template.git raven-ihp
cd raven-ihp
# แก้ไข src/ และ config.yaml ให้เป็นของ Raven
```

### 6.2 จัดเอง (เข้าใจลึก)

```
raven-ihp/
├── config.yaml              # ★ LibreLane configuration
├── pin_order.cfg            # (optional) กำหนดลำดับ pin
├── src/                     # ★ RTL sources
│   ├── raven.v              # top-level
│   ├── picorv32.v           # CPU
│   ├── picosoc.v            # SoC wrapper
│   ├── spimemio.v           # SPI flash interface
│   ├── simpleuart.v         # UART
│   ├── spiflash.v           # flash model
│   ├── gpio_ctrl.v          # Raven GPIO
│   ├── adc_iface.v          # ADC wrapper
│   ├── dac_iface.v          # DAC wrapper
│   └── clock_gen.v          # programmable clock
├── test/                    # testbench (CoCoTB / iverilog)
│   ├── test_*.py
│   └── Makefile
├── constraints/             # SDC, IO constraints
│   └── raven.sdc
├── scripts/                 # helper scripts
│   └── run_drc_lvs.sh
├── runs/                    # ★ LibreLane output (สร้างอัตโนมัติ)
└── docs/
    └── block_diagram.png
```

---

## 7. เตรียม RTL

### 7.1 ดาวน์โหลด PicoRV32 / PicoSoC

```bash
mkdir -p raven-ihp/src
cd raven-ihp/src

# PicoRV32 (มี PicoSoC อยู่ในนั้นด้วย)
git clone https://github.com/cliffordwolf/picorv32.git

# ดูไฟล์ที่ต้องใช้
ls picorv32/
# picorv32.v          picorv32_wrapper.v
# picosoc.v           spimemio.v
# simpleuart.v        spiflash.v
# testbench.v
```

### 7.2 สร้าง `raven.v` (top-level)

> ในความเป็นจริงคุณต้องได้ `raven.v` จาก efabless IP catalog (login) หรือ extract จาก simulation testbench ใน repo `efabless/raven-picorv32` ตัวอย่าง pseudo-top:

```verilog
// src/raven.v
module raven #(
    parameter [0:0] ENABLE_PCPI = 1'b0,
    parameter [0:0] ENABLE_MUL  = 1'b1,
    parameter [0:0] ENABLE_DIV  = 1'b1,
    parameter [0:0] ENABLE_FAST_MUL = 1'b0,
    parameter [0:0] ENABLE_IRQ  = 1'b1,
    parameter       CLK_FREQ_HZ = 100_000_000
)(
    input  wire        clk_ext,        // external clock (bypass)
    input  wire        rst_n,
    // GPIO
    inout  wire [15:0] gpio,
    // Analog
    input  wire [1:0]  adc_in,
    output wire        dac_out,
    output wire        cmp_out,
    // Power/clock
    input  wire        vdd_core,
    input  wire        vdd_io
);

    // ---------- Internal clock ----------
    wire clk_int;
    wire pll_lock;
    clock_gen u_clkgen (
        .clk_ext   (clk_ext),
        .rc_clk    (rc_osc_100k),       // 100 kHz internal
        .sel_pll   (1'b1),
        .clk_out   (clk_int),
        .locked    (pll_lock)
    );

    wire rc_osc_100k;
    rc_osc_100k u_rcosc (.enable(1'b1), .clk(rc_osc_100k));

    // ---------- Reset ----------
    wire rst_sync;
    rst_sync u_rst (.clk(clk_int), .rst_n(rst_n & pll_lock), .o(rst_sync));

    // ---------- SoC ----------
    picosoc #(
        .ENABLE_PCPI       (ENABLE_PCPI),
        .ENABLE_MUL        (ENABLE_MUL),
        .ENABLE_DIV        (ENABLE_DIV),
        .ENABLE_FAST_MUL   (ENABLE_FAST_MUL),
        .ENABLE_IRQ        (ENABLE_IRQ)
    ) u_soc (
        .clk      (clk_int),
        .rst_n    (rst_sync),
        .gpio     (gpio),
        .uart_tx  (uart_tx),
        .uart_rx  (uart_rx),
        .flash_cs (flash_cs),
        .flash_clk(flash_clk),
        .flash_io (flash_io)
    );

    // ---------- Analog glue ----------
    // (ตัวอย่าง — ใน production ใช้ SG13G2 ADC/DAC primitives)
    sar_adc #(.N(10)) u_adc0 (.clk(clk_int), .vin(adc_in[0]), .dout(adc0_data));
    sar_adc #(.N(10)) u_adc1 (.clk(clk_int), .vin(adc_in[1]), .dout(adc1_data));
    r2r_dac  #(.N(8))  u_dac  (.d(dac_data), .vout(dac_out));
    analog_cmp u_cmp  (.a(adc_in[0]), .b(adc_in[1]), .out(cmp_out));

    // ---------- OT alarm ----------
    ot_alarm u_ot (.vdd(vdd_core), .irq(ot_irq));

endmodule
```

### 7.3 หลักการเขียน RTL ให้ Synthesis-friendly

1. **ใช้ `(* syn_keep = "true" *)`** สำหรับ register ที่ต้องการ preserve
2. **หลีกเลี่ยง `initial` block** (ยกเว้น memory init)
3. **ใช้ `generate` block** แทน manual duplication
4. **Parameterize** clock divider, FIFO depth
5. **No `X` propagation** — ใส่ reset ให้ทุก flop
6. **Use `wire`/`reg` อย่างถูกต้อง** — หลีกเลี่ยง latches

### 7.4 ตรวจ Lint (เบื้องต้น)

```bash
# Verilator
verilator --lint-only -Wall -Wno-fatal src/raven.v src/picorv32/picorv32.v

# หรือ iverilog
iverilog -g2012 -o /dev/null src/raven.v src/picorv32/*.v
```

---

## 8. เขียนไฟล์ตั้งค่า `config.yaml`

นี่คือ **หัวใจของการใช้ LibreLane** — ไฟล์เดียวบอกทุกอย่าง

### 8.1 Minimal `config.yaml`

```yaml
# ============================================================
# Raven — PicoSoC / PicoRV32 on IHP SG13G2
# ============================================================

# --- Design identification ---
DESIGN_NAME: raven
VERILOG_FILES:
    - dir::src/raven.v
    - dir::src/picorv32/picorv32.v
    - dir::src/picorv32/picosoc.v
    - dir::src/picorv32/spimemio.v
    - dir::src/picorv32/simpleuart.v
    - dir::src/picorv32/spiflash.v
    - dir::src/clock_gen.v
    - dir::src/rc_osc_100k.v
    - dir::src/rst_sync.v
    - dir::src/sar_adc.v
    - dir::src/r2r_dac.v
    - dir::src/analog_cmp.v
    - dir::src/ot_alarm.v

# --- Clock ---
CLOCK_PORT: clk_ext
CLOCK_NET:  clk_int
CLOCK_PERIOD: 10.0          # 10 ns = 100 MHz

# --- Design area ---
DIE_AREA: 0 0 1500 1500     # 1.5 mm × 1.5 mm (µm)
CORE_AREA: 50 50 1450 1450  # core area ใน die

# --- Power ---
VDD_NETS: [vdd_core, vdd_io]
GND_NET:  vss

# --- I/O constraints ---
FP_PIN_ORDER_CFG: pin_order.cfg  # ลำดับ pin

# --- Macros & blackboxes ---
EXTRA_LEFS:    []                # ถ้ามี hard macro (SRAM ฯลฯ)
EXTRA_LIBS:    []
EXTRA_GDS_FILES: []

# --- Process corners ---
STA_CORNER: typical             # nominal corner
```

### 8.2 Full `config.yaml` (แนะนำสำหรับ Raven)

```yaml
DESIGN_NAME: raven

VERILOG_FILES:
    # Top
    - dir::src/raven.v
    # PicoRV32 + PicoSoC
    - dir::src/picorv32/picorv32.v
    - dir::src/picorv32/picosoc.v
    - dir::src/picorv32/spimemio.v
    - dir::src/picorv32/simpleuart.v
    - dir::src/picorv32/spiflash.v
    # Raven peripherals
    - dir::src/clock_gen.v
    - dir::src/rc_osc_100k.v
    - dir::src/rst_sync.v
    - dir::src/gpio_ctrl.v
    - dir::src/sar_adc.v
    - dir::src/r2r_dac.v
    - dir::src/analog_cmp.v
    - dir::src/ot_alarm.v
    - dir::src/sram_32x1024.v   # behavioral memory model

# --- Synthesis ---
CLOCK_PORT: clk_ext
CLOCK_NET:  clk_int
CLOCK_PERIOD: 10.0
SYNTH_STRATEGY: AREA 0          # AREA / DELAY 0/1/2/3
SYNTH_MAX_FANOUT: 8

# --- Floorplan ---
DIE_AREA: 0 0 1500 1500
CORE_AREA: 50 50 1450 1450
FP_SIZING: absolute
PL_TARGET_DENSITY: 0.50        # เผื่อ room ให้ routing
FP_ASPECT_RATIO: 1.0
FP_PDN_VPITCH: 50
FP_PDN_HPITCH: 50

# --- Placement ---
PL_ROUTABILITY_DRIVEN: true
PL_TIME_DRIVEN: true
PL_TARGET_DENSITY: 0.55

# --- CTS ---
CTS_TARGET_SKEW: 0.1           # ns
CTS_ROOT_BUFFER: sg13g2_buf_8

# --- Routing ---
ROUTING_STRATEGY: default
GLB_RT_ADJUSTMENT: 0.5
GLB_RT_LSEFFORT: 10
GLB_RT_MACRO_EXTENSION: 2

# --- Hold/setup fix ---
GRT_REPAIR_ANTENNAS: true
GRT_ANTENNA_RATIO: 400

# --- Power ---
VDD_NETS: [vdd_core, vdd_io]
GND_NET: vss
VDD_PIN: vdd_core              # primary power pin name
POWER_PINS:
    - vdd_core
    - vdd_io

# --- PDK-specific ---
PDK: ihp-sg13g2
PDK_VARIANT: ""                # ถ้ามี _slow / _fast
LIB:
    - sg13g2_stdcell            # digital stdcell library

# --- Verification ---
RUN_KLAYOUT_DRC: true
RUN_KLAYOUT_LVS: true
RUN_KLAYOUT_XOR: true
RUN_KLAYOUT_SIMPLEX: true
RUN_KLAYOUT_SDF_MERGE: true
RUN_MAGIC_DRC: false           # Magic ยังไม่ support SG13G2 fully
RUN_KLAYOUT_ANTENNA_CHECK: true
RUN_KLAYOUT_DIODE_CHECK: true

# --- Reports ---
QUIT_ON_TIMING_VIOLATIONS: false
QUIT_ON_LVS_ERROR: true
QUIT_ON_DRC_ERROR: true

# --- Sign-off ---
RUN_SPEF_EXTRACTION: true
RUN_IR_DROP_REPORT: false      # (optional) ต้องการ power grid เพิ่ม
```

### 8.3 `pin_order.cfg` (กำหนดลำดับ pin)

```text
# pin_order.cfg  — left to right, top, right, bottom
# format: <pin_name> <layer> <position> [size_um]
# (ไวยากรณ์ขึ้นกับ LibreLane version; ดู doc ประกอบ)

# --- Top side ---
gpio[0]  inout top 0
gpio[1]  inout top 1
...
gpio[15] inout top 15

# --- Right side ---
adc_in[0] input right 0
adc_in[1] input right 1
dac_out  output right 2
cmp_out  output right 3

# --- Bottom side ---
clk_ext input bottom 0
rst_n   input bottom 1
vdd_core power bottom 2
vdd_io  power bottom 3
vss     ground bottom 4
```

---

## 9. Pre-flight: ตรวจสอบ RTL ก่อน Harden

### 9.1 RTL Lint

```bash
verilator --lint-only -Wall \
    -Wno-DECLFILENAME \
    --top-module raven \
    src/raven.v src/picorv32/*.v src/*.v
```

### 9.2 Functional Simulation (เบื้องต้น)

```bash
# ใช้ iverilog + testbench จาก efabless/raven-picorv32
cd verilog/
make                # แก้ path gcc ใน Makefile ก่อน
```

> **หมายเหตุ** testbench ต้นฉบับใช้ RISC-V firmware ที่ pre-built — ถ้า rebuild ต้องใช้ RISC-V GCC

### 9.3 ตรวจ Power Intent (UPF)

```bash
# Optional — ถ้ามี multiple power domains
librelane --pdk ihp-sg13g2 --flow CheckPowerIntent
```

### 9.4 ตรวจว่า LibreLane parse config ได้

```bash
librelane --pdk ihp-sg13g2 config.yaml --only-config-check
```

---

## 10. Hardening Flow — เปิด LibreLane

### 10.1 เริ่ม Run แรก

```bash
cd raven-ihp
librelane --pdk ihp-sg13g2 config.yaml
```

### 10.2 คำสั่งที่ใช้บ่อย

```bash
# ดู help
librelane --help

# รัน stage เฉพาะ (เช่นแค่ synthesis)
librelane --pdk ihp-sg13g2 config.yaml --from-yosys --to-yosys

# ดู stage ทั้งหมด
librelane --pdk ihp-sg13g2 config.yaml --list-stages

# Skip ไป stage หนึ่ง
librelane --pdk ihp-sg13g2 config.yaml --from-floorplan

# Save tag ให้ rerun ได้
librelane --pdk ihp-sg13g2 config.yaml --last-run --from-cts

# Interactive GUI
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout
```

### 10.3 Output Structure (`runs/`)

```
runs/RUN_2026-08-24_21-07-29/
├── config.tcl                    # ไฟล์ที่ generate
├── 01_yosys_synthesis/
│   ├── synthesis.lef
│   ├── synthesis.v               # gate-level netlist
│   └── synthesis.stat
├── 02_floorplan/
├── 03_place/
├── 04_cts/
├── 05_route/
├── 06_final/
│   ├── odb/
│   │   └── raven.odb             # OpenDB
│   ├── def/
│   │   └── raven.def
│   ├── gds/
│   │   └── raven.gds             # ★ FINAL GDS
│   ├── lef/
│   ├── spef/
│   ├── sdf/
│   ├── netlist/
│   │   ├── raven.nl.v            # ★ gate-level Verilog
│   │   └── raven.pnl.v
│   ├── reports/
│   │   ├── synthesis_area.rpt
│   │   ├── placement_area.rpt
│   │   ├── cts_skew.rpt
│   │   ├── timing_setup.rpt
│   │   ├── timing_hold.rpt
│   │   ├── congestion.rpt
│   │   └── drc.rpt
│   ├── klayout_drc/              # DRC violations
│   ├── lvs/                      # LVS results
│   └── manifests/
│       ├── synthesis.json
│       └── final.json
└── logs/
    └── *.log
```

---

## 11. เจาะลึกแต่ละ Stage

### 11.1 Stage 1 — Synthesis (Yosys)

**เครื่องมือ:** Yosys + ABC

**สิ่งที่เกิดขึ้น:**

```
Verilog RTL
    ↓ [read_verilog]
    ↓ [hierarchy -check -top raven]
    ↓ [proc; opt; fsm; opt]
    ↓ [synth -top raven]   ← แปลงเป็น gate-level netlist
    ↓ [abc -liberty sg13g2_stdcell.lib]   ← map เข้า stdcell
    ↓
synthesis.v (gate-level) + synthesis.lef (macro)
```

**ตรวจสอบ:**
```bash
# ดู area / cell count
cat runs/RUN_*/01_yosys_synthesis/synthesis.stat

# ดูว่า cell ไหนถูกใช้บ้าง
grep "sg13g2_" runs/RUN_*/01_yosys_synthesis/synthesis.v | awk '{print $1}' | sort -u
```

**ปัญหาที่เจอบ่อย:**
- `ERROR: Module ... referenced in module ... is not part of the design.` → ขาดไฟล์ใน `VERILOG_FILES`
- `LATCH inferred.` → code ไม่มี reset ใน always block

### 11.2 Stage 2 — Floorplan (OpenROAD)

**สิ่งที่เกิดขึ้น:**

1. กำหนด die/core area
2. วาง I/O pins
3. วาง power grid (PDN)
4. วาง macro (SRAM) — ถ้ามี
5. Insert tap cells & endcap

**Configuration options:**

```yaml
# Floorplan
FP_CORE_UTIL: 0.55              # core utilization
FP_ASPECT_RATIO: 1.0
FP_CORE_MARGIN: 10               # µm between core & die edge
FP_PDN_CORE_RING: true
FP_PDN_VWIDTH: 5                 # vertical power strap width
FP_PDN_HWIDTH: 5                 # horizontal
FP_PDN_VPITCH: 50
FP_PDN_HPITCH: 50
```

**Visualization:**
```bash
librelane --pdk ihp-sg13g2 config.yaml --last-run --from-floorplan --flow OpenInOpenROAD
```

### 11.3 Stage 3 — Placement

**ขั้นตอน:**

1. **Global placement** (coarse)
2. **Detailed placement** (fine-tune)

**Target:** place cells ให้ wirelength ต่ำ, congestion สม่ำเสมอ, utilization ใกล้ target

```yaml
PL_TARGET_DENSITY: 0.50          # 50% ของ core
PL_ROUTABILITY_DRIVEN: true
PL_TIME_DRIVEN: true
PL_WIRE_LENGTH_OPT: true
```

**ตรวจ:**
```bash
# Placement overflow
grep -i overflow runs/RUN_*/03_place/reports/*.rpt
```

### 11.4 Stage 4 — Clock Tree Synthesis (CTS)

**เครื่องมือ:** TritonCTS (ใน OpenROAD)

**สร้าง clock tree:**

```
clk_int
    ↓ [root buffer]
    ├─[buffer]─ FF group A
    ├─[buffer]─ FF group B
    └─[buffer]─ FF group C
```

```yaml
CTS_TARGET_SKEW: 0.1             # ns
CTS_MAX_SKEW: 0.2
CTS_ROOT_BUFFER: sg13g2_buf_8
```

**ตรวจ skew & latency:**
```bash
cat runs/RUN_*/04_cts/reports/cts_skew.rpt
```

### 11.5 Stage 5 — Global & Detailed Routing

**เครื่องมือ:** TritonRoute (in OpenROAD)

1. **Global routing** — หาเส้นทางคร่าวๆ ผ่าน GCell grid
2. **Track assignment** — กำหนด metal layer/track
3. **Detailed routing** — วาง wire จริงตาม design rules

**ตรวจ congestion:**
```bash
cat runs/RUN_*/05_route/reports/congestion.rpt
```

**ปัญหาที่พบบ่อย:**
- **DRC violations** — design rules (spacing, width) ถูกละเมิด
  → เพิ่ม `ROUTING_STRATEGY`, ลด density
- **Antenna violations** — long wire ทำลาย gate oxide
  → เปิด `GRT_REPAIR_ANTENNAS: true`, insert diode cells

### 11.6 Stage 6 — Final

**รวมขั้นตอน sign-off:**

1. Fill cell insertion
2. Tap cell insertion
3. **Post-route optimization** (size, buffer)
4. **STA** (Static Timing Analysis) — setup/hold
5. **DRC** (KLayout)
6. **LVS** (KLayout + Netgen)
7. **Antenna check**
8. **GDS generation**
9. **SPEF extraction** (parasitics)
10. **SDF generation** (delays for simulation)

---

## 12. ตรวจสอบผลลัพธ์ (Sign-off)

### 12.1 DRC (Design Rule Check)

**เครื่องมือ:** KLayout

```bash
# เปิด GUI
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout

# ดู report
cat runs/RUN_*/06_final/klayout_drc/*.rpt
```

> **เป้าหมาย:** 0 DRC errors ทุกประเภท

### 12.2 LVS (Layout vs Schematic)

**เครื่องมือ:** KLayout + Netgen (หรือ internal)

```bash
cat runs/RUN_*/06_final/lvs/*.lvs.rpt
```

> **เป้าหมาย:** clean — netlist extracted from GDS ตรงกับ gate-level Verilog

### 12.3 Antenna Check

Long wire ต่อกับ gate oxide → diode protection หรือ layer hopping

```bash
cat runs/RUN_*/06_final/klayout_drc/antenna*.rpt
```

### 12.4 Static Timing Analysis

```bash
# Setup (max-delay) check
cat runs/RUN_*/06_final/reports/timing_setup.rpt
# Hold (min-delay) check
cat runs/RUN_*/06_final/reports/timing_hold.rpt

# Critical path
grep "slack" runs/RUN_*/06_final/reports/*.rpt | sort -k2
```

**Target:** slack ≥ 0 ทุก corner

### 12.5 Power Density & IR Drop (Optional)

LibreLane มี IR drop report (ถ้าเปิดใช้):

```yaml
RUN_IR_DROP_REPORT: true
```

---

## 13. Gate-Level Simulation

### 13.1 เตรียม netlist + SDF

```bash
TOP=raven
NETLIST=runs/RUN_*/06_final/netlist/$TOP.nl.v    # หรือ .pnl.v
SDF=runs/RUN_*/06_final/sdf/$TOP.sdf
GDS=runs/RUN_*/06_final/gds/$TOP.gds
```

### 13.2 Icarus Verilog

```bash
# 1) compile gate-level + testbench + memory model
iverilog -g2012 -DPOST_LAYOUT \
    -o sim_gl.vvp \
    $NETLIST \
    test/tb_raven_top.v \
    src/picorv32/spiflash.v \
    src/picorv32/simpleuart.v

# 2) run with SDF
vvp sim_gl.vvp +sdf=$TOP:$SDF
```

### 13.3 Verilator (เร็วกว่า)

```bash
verilator --binary --top-module $TOP \
    -sv $NETLIST \
    -e "main.cpp" \
    --timing --sdf $TOP:$SDF \
    --build
./obj_dir/V$TOP
```

### 13.4 Regression Test

```bash
# ใช้ test ที่มากับ efabless/raven-picorv32
cd test/
make -B GATES=yes
```

> คาดหวัง pass rate ใกล้เคียง 100% เทียบกับ RTL simulation

---

## 14. Tape-out Preparation

### 14.1 IHP Open MPW Shuttle

IHP มี shuttle program เป็นช่วงๆ (เช่น IHP Open MPW #1, #2, ...)

**ขั้นตอน:**

1. **Apply** ผ่าน Efabless platform หรือ IHP shuttle page
2. **อัปโหลด GDS** + GDS wrapper + metadata
3. **Pass DRC/LVS check** ของ shuttle (อาจ strict กว่า baseline)
4. **Sign waiver** ยอมรับ preview status

**ไฟล์ที่ต้องส่ง:**
- `raven.gds` (or GDS wrapper ที่รวม IO pads)
- Manifest JSON (area, pinout, power, doc pointer)
- README + datasheet

### 14.2 IO Pad Ring

ถ้าใช้ IHP shuttle template:

```yaml
# ใน config.yaml
USE_IO_PADFRAME: true
IO_PADFRAME_CFG: padframe.cfg
```

หรือ manual: ใช้ `padring` generator จาก IHP-Open-PDK

### 14.3 Waiver ที่อาจต้องเซ็น

IHP SG13G2 ยังอยู่ใน **preview status** — บาง design rules อาจ:
- มี DRC waiver
- LVS ไม่สมบูรณ์
- Aging/Reliability data จำกัด

→ ต้องอ่าน shuttle call document ให้ดี

### 14.4 Final Checklist

```markdown
- [ ] 0 DRC errors (KLayout SG13G2 deck)
- [ ] 0 LVS errors (Netgen)
- [ ] 0 Antenna errors
- [ ] Setup/hold slack ≥ 0
- [ ] Power grid connected (no floating nets)
- [ ] Fill cells placed
- [ ] GDS passes Efabless/IHP validator
- [ ] Gate-level sim passes regression
- [ ] Datasheet/manifest ready
- [ ] Pinout & power intent confirmed
```

---

## 15. Bring-up บนบอร์ดทดสอบ

### 15.1 Test Board

ใช้ efabless Caravel-based board หรือ custom breakout:

```
+----------------------------------+
|   [Raven chip]                   |
|                                  |
|   <---- SPI flash  ---->         |
|   <---- UART ---->               |
|   <---- GPIO header ---->        |
+----------------------------------+
```

### 15.2 Firmware

ใช้ prebuilt firmware จาก `efabless/raven-picorv32/verilog/firmware/`:

```bash
# 1) ได้ hex
cd verilog/firmware/
make
# ได้: firmware.hex

# 2) flash ผ่าน SPI programmer หรือ on-board USB
openFPGALoader -b caravanbsp firmware.hex
```

### 15.3 Smoke Test

```python
# Pseudo — เปิด UART, ดู banner
import serial
s = serial.Serial('/dev/ttyUSB0', 115200)
print(s.read(64))
# คาดหวัง: "Raven Testbench ...\n"
```

### 15.4 Functional Test

- ทดสอบ GPIO toggle
- อ่าน ADC
- เขียน DAC
- ทดสอบ OT alarm
- ทดสอบ IRQ

---

## 16. Troubleshooting & Best Practices

### 16.1 ปัญหา Memory / Runtime

| อาการ | สาเหตุ | วิธีแก้ |
|---|---|---|
| OpenROAD killed by OOM | Density สูงไป / cell เยอะ | ลด `PL_TARGET_DENSITY`, เพิ่ม die area |
| Routing ไม่จบในเวลา | Congestion | เพิ่ม `GRT_OVERFLOW_ITERS`, ลด density |
| Synthesis ใช้เวลานาน | RTL ใหญ่/ซับซ้อน | ใช้ `SYNTH_STRATEGY: AREA 0`, ลด hierarchy |

### 16.2 ปัญหา DRC

- **Spacing violation:** เพิ่ม `M2_SPACING` หรือ move cells apart (lower density)
- **Min area / notch:** ขนาด via/stub เล็กไป → ใช้ `VIA_IN_PIN` only
- **Density DRC:** เพิ่ม metal fill

### 16.3 Best Practices

1. **เริ่มจาก minimal RTL** — เพิ่ม peripheral ทีละตัว
2. **ใช้ version control** — commit config.yaml + RTL แยกกัน
3. **เก็บ runs/** ไว้ใน `.gitignore` แต่ tag ที่ pass เก็บ backup
4. **Regression test** — เขียน cocotb test ก่อน harden
5. **Timing-driven** flow ตั้งแต่แรก — แก้ทีหลังยาก
6. **Backup GDS** — เก็บ final GDS ไว้ใน cold storage (อย่างน้อย 2 copies)

### 16.4 เมื่อ Tool Crash

```bash
# 1) เก็บ log
cp runs/RUN_*/logs/05.log .

# 2) เปิดจาก stage ก่อนหน้า
librelane --pdk ihp-sg13g2 config.yaml --from-<previous-stage> --to-<crashed-stage>

# 3) ดู design state
# runs/RUN_*/04_cts/odb/raven.odb  → เปิด OpenROAD GUI
```

---

## 17. ภาคผนวก

### 17.1 เครื่องมือเสริม

- **KLayout** — ดู/แก้ GDS, run DRC
- **Magic** — VLSI layout editor (SG13G2 ยังไม่ support เต็มที่)
- **Netgen** — LVS comparator
- **OpenROAD GUI** — interactive P&R
- **GTKWave / Surfer** — waveform viewer
- **cocotb** — Python testbench
- **iverilog / Verilator** — RTL simulation

### 17.2 แหล่งอ้างอิง

| Resource | URL |
|---|---|
| PicoRV32 | https://github.com/cliffordwolf/picorv32 |
| Raven (Efabless) | https://github.com/efabless/raven-picorv32 |
| LibreLane | https://github.com/librelane/librelane |
| LibreLane docs | https://librelane.readthedocs.io/ |
| IHP Open PDK | https://github.com/IHP-GmbH/IHP-Open-PDK |
| IHP PDK docs | https://ihp-open-pdk-docs.readthedocs.io/ |
| IHP SG13G2 LL template | https://github.com/IHP-GmbH/ihp-sg13g2-librelane-template |
| IIC-OSIC-TOOLS | https://github.com/iic-jku/iic-osic-tools |
| OpenROAD | https://github.com/The-OpenROAD-Project/OpenROAD |
| Efabless | https://efabless.com/ |

### 17.3 Glossary

| คำ | ความหมาย |
|---|---|
| **PDK** | Process Design Kit — set of files จาก foundry |
| **StdCell** | Standard cell library — logic gates สำเร็จรูป |
| **Hardening** | กระบวนการแปลง RTL → GDS |
| **DRC** | Design Rule Check — ตรวจ layout ตาม foundry rules |
| **LVS** | Layout vs Schematic — ตรวจว่า netlist ตรงกับ schematic |
| **STA** | Static Timing Analysis |
| **CTS** | Clock Tree Synthesis |
| **SPEF** | Standard Parasitic Exchange Format |
| **GDS** | GDS-II — file format ของ final layout |
| **P&R** | Place and Route |

### 17.4 Quick Reference: คำสั่ง LibreLane

```bash
# รันครบ flow
librelane --pdk ihp-sg13g2 config.yaml

# ดู stages
librelane --pdk ihp-sg13g2 config.yaml --list-stages

# Resume
librelane --pdk ihp-sg13g2 config.yaml --last-run --from-cts

# เปิด GUI
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInOpenROAD
librelane --pdk ihp-sg13g2 config.yaml --last-run --flow OpenInKLayout

# ระบุ version
librelane --manual-pdk --pdk ihp-sg13g2 --pdk-root $PDK_ROOT config.yaml

# Smoke test
librelane --smoke-test
```

### 17.5 Quick Reference: Environment

```bash
export PDK=ihp-sg13g2
export PDK_ROOT=~/pdk/IHP-Open-PDK
export KLAYOUT_PATH="$HOME/.klayout:$PDK_ROOT/$PDK/libs.tech/klayout"
export KLAYOUT_HOME=$HOME/.klayout
```

### 17.6 Quick Reference: Useful Files

```
config.yaml                # main config
pin_order.cfg              # pin placement
src/raven.v                # top-level RTL
src/picorv32/picorv32.v    # CPU
src/picorv32/picosoc.v     # SoC wrapper
runs/RUN_<ts>/06_final/gds/raven.gds
runs/RUN_<ts>/06_final/netlist/raven.nl.v
runs/RUN_<ts>/06_final/sdf/raven.sdf
runs/RUN_<ts>/06_final/reports/*.rpt
```

---

## สรุป

คู่มือนี้ครอบคลุม **full chip implementation flow** ของ **Raven (PicoSoC / PicoRV32)** บน **IHP SG13G2 (130 nm SiGe BiCMOS)** ด้วย **LibreLane 3.x** — ตั้งแต่

1. ✅ ติดตั้ง PDK + LibreLane
2. ✅ เตรียม RTL (PicoSoC + PicoRV32 + Raven peripherals)
3. ✅ เขียน `config.yaml`
4. ✅ รัน Synthesis → Floorplan → Place → CTS → Route → Sign-off
5. ✅ ตรวจ DRC, LVS, Antenna, STA
6. ✅ Gate-level simulation
7. ✅ Tape-out ผ่าน IHP MPW shuttle
8. ✅ Bring-up บนบอร์ด

ถ้าเจอจุดไหนติดขัดหรือต้องการ dive deep ใน stage ใด แจ้งได้เลยครับ — เดี๋ยวช่วยแก้เฉพาะทาง 🎯

---

*จัดทำโดย Mavis (MiniMax Code) — สำหรับนาย Chumnarn Punyasai — 24 ส.ค. 2569*
*Apache 2.0 — ใช้/แก้/แชร์ได้ตามสะดวก*
