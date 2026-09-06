# ไฟล์ทั้งหมดในโปรเจกต์นี้

> สรุปไฟล์ที่อยู่ใน `raven-chip-guide/` พร้อมคำอธิบายสั้นๆ

## โครงสร้าง

```
raven-chip-guide/
├── README.md                  ★ คู่มือหลัก (อ่านไฟล์นี้ก่อน)
├── TROUBLESHOOTING.md         ★ แก้ปัญหาที่เจอบ่อย
├── FILES.md                   ← ไฟล์นี้
│
├── config.yaml                ★ LibreLane configuration
├── pin_order.cfg              ★ I/O pin placement
├── Makefile                   ★ Automation (make help)
│
└── src/                       ★ RTL sources (template)
    └── raven.v                  Top-level wrapper
```

---

## สรุปแต่ละไฟล์

### 📘 Documentation

| File | คำอธิบาย |
|---|---|
| `README.md` | คู่มือฉบับเต็ม — 17 sections ครอบคลุม environment setup, RTL prep, flow, sign-off, tape-out |
| `TROUBLESHOOTING.md` | 12 หมวดหมู่ปัญหา + วิธีแก้ (environment, RTL, P&R, STA, DRC/LVS, GS) |
| `FILES.md` | ไฟล์นี้ — สรุปโครงสร้างโปรเจกต์ |

### ⚙️ Configuration

| File | คำอธิบาย |
|---|---|
| `config.yaml` | LibreLane config — design, clock, floorplan, placement, CTS, routing, sign-off |
| `pin_order.cfg` | I/O pin placement (top/right/bottom/left) |

### 🛠️ Build

| File | คำอธิบาย |
|---|---|
| `Makefile` | Automation — `make help` แสดงคำสั่งทั้งหมด |

### 💻 RTL Template

| File | คำอธิบาย |
|---|---|
| `src/raven.v` | Top-level wrapper — clock gen, reset sync, PicoSoC, GPIO, ADC, DAC, OT alarm |

---

## วิธีใช้งาน Quick-start

```bash
# 1. ติดตั้ง toolchain (Nix + LibreLane + PDK)
make setup

# 2. Clone PicoRV32 RTL ต้นฉบับ
make picorv32

# 3. Lint
make lint

# 4. RTL simulation (optional, ต้องมี testbench)
make sim

# 5. Run full LibreLane flow
make harden

# 6. ดู GUI
make gui-openroad    # หรือ
make gui-klayout

# 7. Sign-off (DRC/LVS)
make signoff

# 8. Gate-level sim
make gl-sim
```

---

## ไฟล์ที่ผู้ใช้ต้องเตรียมเพิ่ม

คู่มือนี้ให้ template เท่านั้น คุณต้องเติมเอง:

1. **`src/raven.v`** — ตัว RTL จริง (จาก efabless IP catalog)
2. **`src/clock_gen.v`, `src/rc_osc_100k.v`, `src/rst_sync.v`** — clock infrastructure
3. **`src/gpio_ctrl.v`** — programmable GPIO controller
4. **`src/sar_adc.v`, `src/r2r_dac.v`, `src/analog_cmp.v`** — analog wrappers
5. **`src/ot_alarm.v`** — over-temperature sensor
6. **`src/sram_32x1024.v`** — behavioral memory (lib + LEF + GDS ถ้าใช้ hard macro)
7. **`test/tb_raven_top.v`** — testbench
8. **constraints/raven.sdc** — SDC constraints (ถ้ามี special paths)

---

## Licenses

- **คู่มือนี้:** Apache 2.0 (Mavis/MiniMax Code)
- **Raven (Efabless):** Apache 2.0
- **PicoRV32 / PicoSoC:** ISC
- **IHP Open PDK:** Apache 2.0
- **LibreLane:** Apache 2.0
- **OpenROAD / Yosys / KLayout:** Apache 2.0

---

## แหล่งอ้างอิง

- https://github.com/efabless/raven-picorv32
- https://github.com/cliffordwolf/picorv32
- https://github.com/librelane/librelane
- https://github.com/IHP-GmbH/IHP-Open-PDK
- https://github.com/IHP-GmbH/ihp-sg13g2-librelane-template
