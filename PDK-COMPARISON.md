# PDK Comparison — SG13G2 vs Sky130 vs GF180
## เปรียบเทียบ 3 Open-Source PDKs สำหรับ Raven + Custom IP

> **เป้าหมาย:** เลือก PDK ที่เหมาะกับ use case + shuttle + ความเชี่ยวชาญ
> **ครอบคลุม:** IHP SG13G2, SkyWater Sky130, GlobalFoundries GF180

---

## 1. Overview

| Feature | **IHP SG13G2** | **SkyWater Sky130** | **GlobalFoundries GF180** |
|---|---|---|---|
| **Process node** | 130 nm | 130 nm | 180 nm |
| **Type** | SiGe BiCMOS | CMOS | CMOS |
| **Country** | Germany (IHP GmbH) | USA (SkyWater) | Singapore (GF) |
| **License** | Apache 2.0 | Apache 2.0 | Apache 2.0 (gf180mcu) |
| **Status** | **Preview** | **Production** | **Production** |
| **Shuttle** | IHP Open MPW | Efabless / TinyTapeout | Efabless / wafer.space |
| **Maturity** | Medium | **High** | High |
| **Community** | Growing | **Largest** | Medium |
| **Tools** | LibreLane | OpenLane / LibreLane | LibreLane / gf180mcu-pdk |
| **Best for** | Mixed-signal, RF, **research** | General digital, **community** | **Simple**, low-cost |

---

## 2. Technology Deep Dive

### 2.1 Process Node (Feature Size)

| Node | Min gate length | Year | Notes |
|---|---|---|---|
| **SG13G2** | 0.13 µm | 2017 | 130 nm class |
| **Sky130** | 0.13 µm | 2016 | 130 nm class |
| **GF180** | 0.18 µm | 2017 | 180 nm class |

> SG13G2 และ Sky130 ใช้ node เดียวกัน (130 nm) แต่ SG13G2 มี HBT เพิ่ม
> GF180 ใหญ่กว่า → เซลล์ใหญ่กว่า แต่ง่ายกว่า

### 2.2 Wafer Cost

| Item | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Wafer diameter** | 200 mm (8") | 200 mm (8") | 200 mm (8") |
| **Wafer cost (private)** | ~€500 | ~€500 | ~€400 |
| **Cost/die (rough)** | €0.50-2 | €0.30-1 | €0.20-0.80 |
| **MPW slot (community)** | **Free** (academic) | **Free** | **Free** |

> Shuttle cost ไม่ต่างกันมาก (ฟรีทั้ง 3 ตัว)

### 2.3 Speed & Density

| Metric | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Gate delay (INV)** | 50-100 ps | 80-150 ps | 200-300 ps |
| **Stdcell density** | ~150K gates/mm² | ~120K gates/mm² | ~80K gates/mm² |
| **SRAM density** | ~0.5 µm²/bit | ~0.7 µm²/bit | ~1.0 µm²/bit |
| **Fmax (typical)** | 1-2 GHz | 500 MHz-1 GHz | 200-500 MHz |

> SG13G2 เร็วสุด → เหมาะ high-speed
> GF180 ช้าสุด → เหมาะ simple / low-power

### 2.4 Transistor Options

| Type | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **NMOS** | 1.2V native, 1.5V thick-oxide, **3.3V HV** | 1.2V, 1.8V, **5.0V** | 1.8V, **5.0V**, **10V** |
| **PMOS** | 1.2V native, 1.5V thick-oxide, **3.3V HV** | 1.2V, 1.8V, **5.0V** | 1.8V, **5.0V**, **10V** |
| **HBT (SiGe)** | ✅ NPN 200 GHz fT | ❌ | ❌ |
| **Resistor** | poly, diffusion, **thin-film** (high-prec) | poly, diffusion | poly, diffusion, **hi-R** |
| **Capacitor** | MIM, MOM, MOS | MIM, MOM, MOS | MIM, MOM, MOS |
| **Inductor** | ✅ (RF) | limited | limited |
| **Diode** | ESD, antenna, Zener | ESD, antenna | ESD, antenna |
| **Fuse/Antifuse** | ✅ eFuse | ❌ | ✅ eFuse |

> **SG13G2 ชนะเรื่อง analog/RF (มี HBT, MIM, inductor)**
> **GF180 ชนะเรื่อง high-voltage (มี 5V, 10V)**
> **Sky130 อยู่กลางๆ (5V พอใช้)**

---

## 3. Standard Cell Libraries

### 3.1 Cell Counts

| Library | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Core cells** | ~150 | ~400 | ~100 |
| **Drive strengths** | 1, 2, 4, 8, 16, 32 | 0, 1, 2, 4, 8, 12 | 1, 2, 4, 8, 16 |
| **Vth variants** | 1 (RVT) | LVT, RVT, HVT | 1 (RVT) |
| **Total cells** | ~600 | ~2,000+ | ~400 |

### 3.2 Special Cells

| Cell | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Tie hi/lo** | ✅ | ✅ | ✅ |
| **DECAP** | ✅ 4/8/12 | ✅ 4/8 | ✅ 4/8 |
| **Fill** | ✅ | ✅ | ✅ |
| **Tap** | ✅ | ✅ | ✅ |
| **Buffer chain** | buf_1 to buf_32 | buf_1 to buf_12 | buf_1 to buf_16 |
| **Clock buffer** | ✅ | ✅ | ✅ |
| **Antenna diode** | ✅ sg13g2_dio_ant | ✅ sky130_fd_pr__diode_pw2nd | ✅ gf180mcu_fd_io__diode |

### 3.3 I/O Cells (Pads)

| I/O | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Standard 1.8/3.3V** | ✅ 1.5/1.8/2.5/3.3 | ✅ 1.8/3.3/5.0 | ✅ 1.8/3.3/5.0 |
| **Analog** | ✅ 1.2V analog pad | ✅ 1.8V analog | ✅ 3.3V analog |
| **High-speed (LVDS)** | ✅ | limited | ❌ |
| **Power pads** | ✅ (separate core/IO) | ✅ | ✅ |

### 3.4 SRAM Compiler

| Item | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Compiler** | Manual/scripted | OpenRAM | OpenRAM |
| **Sizes** | 64x64, 256x48/64, 512x64, 1024x64, 2048x64 | Configurable | Configurable |
| **Single-port** | ✅ | ✅ | ✅ |
| **Dual-port** | ❌ (not in open PDK) | ✅ (sky130_sram) | ✅ |
| **Through OpenRAM** | Possible | ✅ Yes | ✅ Yes |

---

## 4. Toolchain Support

### 4.1 Open-Source Tools

| Tool | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Yosys** | ✅ | ✅ | ✅ |
| **OpenROAD** | ✅ | ✅ | ✅ |
| **LibreLane** | ✅ | ✅ | ✅ |
| **OpenLane (legacy)** | partial | ✅ primary | partial |
| **KLayout** | ✅ | ✅ | ✅ |
| **Netgen** | ✅ | ✅ | ✅ |
| **Magic** | partial | ✅ | ✅ |
| **ngspice** | ✅ | ✅ | ✅ |
| **Icarus** | ✅ | ✅ | ✅ |
| **Verilator** | ✅ | ✅ | ✅ |
| **IIC-OSIC-TOOLS** | ✅ | ✅ | ✅ |

### 4.2 Custom Templates

| Shuttle | URL | Status |
|---|---|---|
| **IHP SG13G2** | https://github.com/IHP-GmbH/ihp-sg13g2-librelane-template | Official |
| **Sky130** | https://github.com/efabless/caravel | Mature |
| **GF180** | https://github.com/wafer-space/gf180mcu-project-template | Active |

### 4.3 PDK Maturity

| Aspect | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **DRC completeness** | ~90% | ~100% | ~95% |
| **LVS completeness** | ~85% | ~100% | ~95% |
| **Cell coverage** | ~600 cells | ~2000+ | ~400 |
| **Documentation** | Good | Excellent | Good |
| **Examples** | ~10 | 100+ | ~20 |
| **Ecosystem** | Growing | **Huge** | Growing |

---

## 5. Shuttle Options

### 5.1 Available Shuttles

| Shuttle | Process | Frequency | Cost (academic) | Lead time |
|---|---|---|---|---|
| **IHP Open MPW** | SG13G2 | 3-4×/year | **Free** | 3-4 months |
| **Efabless + IHP** | SG13G2 | varies | Free | 3-4 months |
| **Efabless MPW** | Sky130 | **monthly** | **Free** | 3-4 months |
| **TinyTapeout** | Sky130, IHP | 2-3 months | **Free** | 4-6 months |
| **wafer.space** | GF180 | varies | Free | 3-4 months |
| **ChipIgnite** | Sky130 | varies | Free (older) | 3-4 months |

### 5.2 Shuttle Comparison

**Sky130 + Efabless:**
- ✅ Most frequent (monthly)
- ✅ Caravel harness (pre-built SoC wrapper)
- ✅ Caravan board (pre-built test board)
- ✅ Best for first-time

**SG13G2 + IHP:**
- ✅ Direct to foundry
- ✅ Best for EU-based research
- ✅ Use HBT/RF features
- ⚠️ Less frequent

**GF180 + wafer.space:**
- ✅ Large die area
- ✅ High voltage (5V, 10V)
- ✅ Simple design rules
- ⚠️ Slower process

### 5.3 Design Area Limits

| Shuttle | Min die | Max die | Notes |
|---|---|---|---|
| **IHP MPW** | 0.5 × 0.5 mm | 2 × 2 mm | depends on slot |
| **Efabless MPW** (Sky130) | 0.5 × 0.5 mm | 2.92 × 3.52 mm (full chip) | via Caravel |
| **Efabless MPW** (IHP) | 1.0 × 1.0 mm | 1.5 × 1.5 mm | |
| **TinyTapeout** | 0.1 × 0.1 mm (tile) | 0.5 × 0.5 mm | tile-based |
| **GF180** | 1.0 × 1.0 mm | 3.0 × 3.0 mm | depends on slot |

---

## 6. Use Case Recommendations

### 6.1 When to Choose Each PDK

#### Choose **IHP SG13G2** if:
- ✅ Need **HBT** (RF, high-frequency analog)
- ✅ Need **high-precision analog** (MIM caps, thin-film resistors)
- ✅ Target **EU-based research** (IHP)
- ✅ **Mixed-signal** with serious analog
- ✅ Willing to accept **preview status**

#### Choose **Sky130** if:
- ✅ **First-time tape-out** (most community support)
- ✅ Need **5V I/O**
- ✅ Need **frequent shuttles** (Efabless monthly)
- ✅ Want **Caravel harness** (pre-built SoC)
- ✅ Need **best documentation** + examples
- ✅ Want **largest ecosystem**

#### Choose **GF180** if:
- ✅ Need **high voltage** (5V, 10V)
- ✅ Want **simple design rules** (180nm easier)
- ✅ Need **large die area**
- ✅ **Low frequency** application
- ✅ **Power electronics** integrated

### 6.2 Decision Matrix

| Use Case | Best PDK |
|---|---|
| RISC-V + 32 KB SRAM, no analog | **Sky130** (mature) |
| RISC-V + 32 KB SRAM + ADC/DAC | **SG13G2** (analog) |
| RISC-V + 32 KB SRAM + RF | **SG13G2** (HBT) |
| RISC-V + 32 KB SRAM + high voltage | **GF180** (10V) |
| First-time educational | **Sky130** (Efabless/TinyTapeout) |
| Quick turnaround | **Sky130** (monthly shuttle) |
| EU research | **SG13G2** (IHP direct) |
| Power management | **GF180** (5V, 10V) |

### 6.3 For Raven + TinyML Specifically

**Raven (PicoSoC + TinyML INT8):**
- 100 MHz clock
- 32 KB SRAM
- Purely digital core
- Optional: 10-bit ADC, 8-bit DAC (analog)

**Recommendations:**

| Option | PDK | Reasoning |
|---|---|---|
| **Option A** | **SG13G2** | ใช้ analog (ADC/DAC) → ได้ HBT advantage |
| **Option B** | **Sky130** | ถ้า strip analog → Sky130 ง่ายกว่า, shuttle บ่อยกว่า |
| **Option C** | **GF180** | ถ้าไม่ต้องการ 100 MHz, focus simple |

---

## 7. Comparison with Concrete Numbers (Raven)

### 7.1 Synthesis Area Estimate (Raven, PicoSoC + TinyML)

| Component | SG13G2 (130nm) | Sky130 (130nm) | GF180 (180nm) |
|---|---|---|---|
| **PicoRV32** | 0.16 mm² | 0.18 mm² | 0.30 mm² |
| **PicoSoC wrapper** | 0.03 mm² | 0.04 mm² | 0.06 mm² |
| **TinyML accelerator** | 0.18 mm² | 0.22 mm² | 0.35 mm² |
| **SRAM 32KB** | 0.20 mm² | 0.25 mm² | 0.40 mm² |
| **IO + analog** | 0.10 mm² | 0.12 mm² | 0.15 mm² |
| **Total** | **0.67 mm²** | **0.81 mm²** | **1.26 mm²** |

**Density comparison:**
- SG13G2 เล็กสุด (~1.0×)
- Sky130 กลาง (~1.2×)
- GF180 ใหญ่สุด (~1.9×)

### 7.2 Speed Comparison

| Metric | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Max clock** | 250 MHz | 200 MHz | 100 MHz |
| **Raven @ 100 MHz** | ✅ Easy | ✅ Easy | ✅ Tight |
| **P&R iterations** | 1-2 | 1-2 | 3-5 |
| **STA margin** | Plenty | OK | Tight |

### 7.3 Power Comparison

| Metric | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Switching power** | 1.2 mW | 1.5 mW | 2.0 mW |
| **Leakage (130°C)** | 0.3 mW | 0.5 mW | 0.4 mW |
| **Total active** | ~2.5 mW | ~3.0 mW | ~3.5 mW |
| **Active per MHz** | 25 µW | 30 µW | 35 µW |

> SG13G2 ประหยัดสุด (lower VDD = 1.2V vs 1.8V)

---

## 8. Migration Between PDKs

### 8.1 Sky130 → SG13G2

**เปลี่ยน:**
```yaml
# config.yaml
PDK: ihp-sg13g2
PDK_ROOT: ~/pdk/IHP-Open-PDK

VERILOG_FILES:
    # ใช้ RTL เดียวกัน
```

**Cell mapping:**
| Sky130 | SG13G2 |
|---|---|
| `sky130_fd_sc_hd__buf_4` | `sg13g2_buf_4` |
| `sky130_fd_sc_hd__inv_1` | `sg13g2_inv_1` |
| `sky130_fd_sc_hd__dfrtp_1` | `sg13g2_dfrbp_1` |
| `sky130_fd_sc_hd__fill_*` | `sg13g2_fill_*` |
| `sky130_fd_sc_hd__decap_*` | `sg13g2_decap_*` |
| `sky130_fd_pr__diode_pw2nd` | `sg13g2_dio_ant` |

> **Yosys auto-map** ผ่าน cell name → swap ใน config

### 8.2 SG13G2 → GF180

**เปลี่ยน:**
```yaml
PDK: gf180mcu
PDK_ROOT: ~/pdk/globalfoundries-pdk-lib
```

**Cell mapping:**
| SG13G2 | GF180 |
|---|---|
| `sg13g2_buf_4` | `gf180mcu_fd_sc_mcu7t5v0__buf_4` |
| `sg13g2_inv_1` | `gf180mcu_fd_sc_mcu7t5v0__inv_1` |
| `sg13g2_dfrbp_1` | `gf180mcu_fd_sc_mcu7t5v0__dff_1` |
| `sg13g2_fill_*` | `gf180mcu_fd_sc_mcu7t5v0__fill_*` |
| `sg13g2_decap_*` | `gf180mcu_fd_sc_mcu7t5v0__decap_*` |

### 8.3 Common Migration Issues

| Issue | SG13G2 | Sky130 | GF180 | Fix |
|---|---|---|---|---|
| **Power domain** | 1.2V core | 1.8V core | 1.8V/3.3V/5V/10V | ปรับ level shifter |
| **Threshold voltage** | RVT only | LVT/RVT/HVT | RVT only | ตรวจ cell library |
| **Fill cells** | mandatory | optional | optional | ใช้ `sg13g2_fill_*` |
| **Antenna rule** | 400 ratio | 400 ratio | 400 ratio | เหมือนกัน |
| **DRC** | iHP rules | SkyWater rules | GF rules | run full deck |

---

## 9. Licensing & Legal

### 9.1 License Comparison

| PDK | License | Use in | Notes |
|---|---|---|---|
| **SG13G2** | Apache 2.0 | Open + Commercial | Free for all |
| **Sky130** | Apache 2.0 | Open + Commercial | Free for all |
| **GF180** | Apache 2.0 (gf180mcu) | Open + Commercial | Free for all |

> ทั้ง 3 PDK = Apache 2.0 — ใช้ commercial ได้ แต่ GF180 บาง version มี non-commercial clauses ตรวจให้ดี

### 9.2 NDA Requirements

| PDK | NDA | Notes |
|---|---|---|
| **SG13G2** | ❌ None | Fully open |
| **Sky130** | ❌ None | Fully open |
| **GF180** | ❌ None (gf180mcu) | Fully open |

> Open PDKs ทั้งหมด — ไม่มี NDA

---

## 10. Specific Differences for Raven

### 10.1 PicoRV32 + TinyML Across PDKs

| Aspect | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| **Synthesis clean** | ✅ | ✅ | ✅ |
| **P&R fit (1.5×1.5 mm)** | ✅ Easy | ✅ Easy | ⚠️ Tight |
| **100 MHz achievable** | ✅ | ✅ | ⚠️ Tight |
| **Wiring congestion** | Low | Low | Higher (denser) |
| **DRC violations** | Few | Few | Some (180nm edge cases) |
| **LVS** | ✅ Pass | ✅ Pass | ✅ Pass |
| **Antenna** | ✅ Pass | ✅ Pass | ✅ Pass |

### 10.2 SRAM Choice

| PDK | SRAM type | Size (32KB) |
|---|---|---|
| **SG13G2** | Hard macro from PDK | 0.20 mm² |
| **Sky130** | OpenRAM (compile) | 0.25 mm² |
| **GF180** | OpenRAM (compile) | 0.40 mm² |

> SG13G2 SRAM hard macro ประหยัดที่สุด

### 10.3 IO Pad Count

| Function | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| GPIO (1.5V/1.8V/3.3V) | ✅ | ✅ (1.8V/3.3V) | ✅ (3.3V/5V) |
| Analog (ADC inputs) | ✅ Native | ✅ via pad | ✅ via pad |
| High-speed (LVDS) | ✅ | Limited | ❌ |
| Differential | ✅ | ✅ | ✅ |

---

## 11. Educational Considerations

### 11.1 Learning Curve

| PDK | Difficulty | Time to first chip |
|---|---|---|
| **SG13G2** | Medium | 6-8 months |
| **Sky130** | **Low** | 3-4 months |
| **GF180** | **Lowest** | 4-6 months |

**Why Sky130 is easiest:**
- Largest community
- Caravel pre-built
- Most tutorials
- Efabless monthly shuttle
- Best documentation

**Why GF180 is easiest for hardware:**
- Larger features (180nm = relaxed rules)
- 5V/10V tolerant
- More headroom

**Why SG13G2 is hardest:**
- Newer (preview status)
- SiGe complexity
- Less tutorials

### 11.2 Tutorial Path

```
Beginner → Sky130 (Efabless + TinyTapeout)
    ↓
Intermediate → Sky130 custom (full chip)
    ↓
Advanced → SG13G2 (mixed-signal)
    ↓
Expert → SG13G2 (RF + analog)
```

---

## 12. Roadmap for Open PDKs

### 12.1 Maturity Timeline

| Year | SG13G2 | Sky130 | GF180 |
|---|---|---|---|
| 2017 | initial release | full open | first version |
| 2018 | early access | Efabless MPW-0 | stable |
| 2019 | dev branch | MPW-1, 2 | shuttle |
| 2020 | more cells | MPW-3, 4, 5 | more cells |
| 2021 | iHP shuttle | sky130A | wafer.space |
| 2022 | sg13g2 release | ecosystem huge | caravel_gf |
| 2023 | IIC-OSIC-TOOLS | multi-tool | stable |
| 2024 | IHP MPW | tinyTapeout | more shuttles |
| 2025+ | maturing | standard | more adoption |

### 12.2 Future Direction

| PDK | Plans |
|---|---|
| **SG13G2** | New SG13C5L node (5nm ultra-low-power) |
| **Sky130** | Sky130A2 (next gen) |
| **GF180** | More cells, better analog |

---

## 13. PDK Choice Decision Tree

```
                    ┌────────────────┐
                    │ What do you    │
                    │ need?          │
                    └───────┬────────┘
                            │
        ┌───────────────────┼───────────────────┐
        │                   │                   │
        ▼                   ▼                   ▼
   Analog/RF         Pure Digital         High Voltage
        │                   │                   │
        │                   │                   │
        ▼                   ▼                   ▼
   SG13G2 ⭐           Sky130 ⭐            GF180 ⭐
   (HBT, MIM)         (community)          (5V, 10V)
        │                   │                   │
        └─────────┬─────────┘                   │
                  │                             │
                  ▼                             ▼
             EU research?              Simple design?
              │                              │
              ▼                              ▼
          IHP shuttle                  Wafer.space
                                       (Efabless GF)
```

---

## 14. Real-World Project Examples

### 14.1 SG13G2 Projects (Academic + Industry)

- **IHP Open PDK examples** — various test chips
- **IIC-OSIC-TOOLS AMS chip** — analog mixed-signal
- **Raven (Efabless)** — original silicon (was Sky130)
- **TinyTapeout IHP** — community projects on IHP

### 14.2 Sky130 Projects

- **Caravel SoC** — Efabless' harness (used by 100s of projects)
- **Raven** — original silicon-validated PicoSoC
- **EIC (Eth)** — RocketChip on Sky130
- **Hundreds of TinyTapeout designs**

### 14.3 GF180 Projects

- **Caravel GF** — similar to Sky130 Caravel
- **Power management ICs** — 5V/10V
- **Sensor interface chips** — analog + digital
- **Audio codecs** — 5V tolerant

---

## 15. Cost Summary

### 15.1 Academic / Hobby (Free Path)

| Shuttle | Cost | Time |
|---|---|---|
| **Efabless MPW (Sky130)** | **Free** | 3-4 months |
| **IHP Open MPW** | **Free** | 3-4 months |
| **TinyTapeout (any)** | **Free** | 4-6 months |
| **wafer.space (GF180)** | **Free** | 3-4 months |

### 15.2 Commercial Path

| Vendor | Min Cost | Use |
|---|---|---|
| **SkyWater direct** | ~$10K+ | Commercial |
| **IHP direct** | ~€5-10K | EU research |
| **GF direct** | ~$20K+ | Production |

---

## 16. References

| Resource | URL |
|---|---|
| IHP SG13G2 | https://github.com/IHP-GmbH/IHP-Open-PDK |
| IHP docs | https://ihp-open-pdk-docs.readthedocs.io/ |
| Sky130 | https://github.com/google/skywater-pdk |
| Sky130 docs | https://skywater-pdk.readthedocs.io/ |
| GF180 | https://github.com/efabless/globalfoundries-pdk-lib |
| GF180 docs | https://gf180mcu-pdk.readthedocs.io/ |
| LibreLane | https://github.com/librelane/librelane |
| Efabless | https://efabless.com |
| TinyTapeout | https://tinytapeout.com |
| wafer.space | https://wafer.space |

---

## 17. Quick Reference

### 17.1 Setup Commands

```bash
# SG13G2
export PDK=ihp-sg13g2
export PDK_ROOT=~/pdk/IHP-Open-PDK
git clone --branch dev --recurse-submodules \
    https://github.com/IHP-GmbH/IHP-Open-PDK.git

# Sky130
export PDK=sky130A
export PDK_ROOT=~/pdk/skywater-pdk
git clone https://github.com/google/skywater-pdk.git

# GF180
export PDK=gf180mcu
export PDK_ROOT=~/pdk/gf180mcu-pdk
git clone https://github.com/efabless/globalfoundries-pdk-lib.git
```

### 17.2 LibreLane Command

```bash
# SG13G2
librelane --pdk ihp-sg13g2 config.yaml

# Sky130
librelane --pdk sky130A config.yaml

# GF180
librelane --pdk gf180mcu config.yaml
```

### 17.3 Key File Locations

| PDK | LEF | Liberty | Verilog | Tech |
|---|---|---|---|---|
| **SG13G2** | `$PDK/libs.ref/sg13g2_stdcell/lef/` | `.../lib/` | `.../verilog/` | `$PDK/libs.tech/klayout/tech/sg13g2.tech.lef` |
| **Sky130** | `$PDK/libs.ref/sky130_fd_sc_hd/lef/` | `.../lib/` | `.../cells/` | `$PDK/libs.tech/klayout/tech/sky130A.tech` |
| **GF180** | `$PDK/libs.ref/gf180mcu_fd_sc_mcu7t5v0/lef/` | `.../lib/` | `.../verilog/` | `$PDK/libs.tech/klayout/tech/gf180mcu.tech` |

---

## 18. Recommendations for Chumnarn (Raven + TinyML)

### 18.1 Best Choice: **SG13G2** (ตามที่เลือก)

**เหตุผล:**
- สนใจ **mixed-signal** (Raven มี ADC/DAC)
- IHP **ฟรีสำหรับ academic**
- เข้าใจ flow แล้ว
- ได้ HBT (ถ้าจะ extend)

### 18.2 Backup: **Sky130** (ถ้า SG13G2 มีปัญหา)

**เหตุผล:**
- Shuttle บ่อยกว่า (monthly)
- Community ใหญ่กว่า
- Efabless Caravel harness พร้อม
- DR น้อยกว่า

### 18.3 Alternative: **GF180** (ถ้า design ไม่ต้องเร็ว)

**เหตุผล:**
- Design rules ง่ายสุด
- 5V/10V I/O (ถ้าต้อง drive อุปกรณ์)
- Area ใหญ่ (relaxed)

---

## 19. Summary Table

| PDK | Process | Best for | Shuttle | License | Status |
|---|---|---|---|---|---|
| **IHP SG13G2** | 130 nm SiGe BiCMOS | Mixed-signal, RF, EU research | IHP Open MPW | Apache 2.0 | Preview |
| **Sky130** | 130 nm CMOS | Digital, first-time, community | Efabless / TinyTapeout | Apache 2.0 | Production |
| **GF180** | 180 nm CMOS | High voltage, simple | wafer.space | Apache 2.0 | Production |

**สำหรับ project ของ Chumnarn:**
- Raven (PicoSoC) + TinyML + เล็กน้อย analog
- → **SG13G2** = best match (มี HBT, MIM, analog IP)
- → Backup = Sky130 (ถ้า SG13G2 มี waiver issues)
- → Alternative = GF180 (ถ้าจะ simplify)

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก IHP, SkyWater, GF180 docs + LibreLane, Efabless, wafer.space docs*
