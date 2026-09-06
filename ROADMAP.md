# Exploration Roadmap — Raven + Custom Peripheral
## สำหรับ IHP Open MPW (IHP SG13G2)

> **Shuttle:** IHP Open MPW (direct submission)
> **Timeline:** Flexible — explore phase
> **Design:** PicoSoC + PicoRV32 + **custom peripheral เพิ่ม**
> **PDK:** IHP SG13G2 (130 nm SiGe BiCMOS, Apache 2.0, preview status)

---

## 1. Phase Plan (6 phases)

```
Phase 0  ──── Foundation         (Month 0-1)
Phase 1  ──── Exploration        (Month 1-3)
Phase 2  ──── Custom IP Design   (Month 3-6)
Phase 3  ──── Integration        (Month 6-8)
Phase 4  ──── Hardening          (Month 8-10)
Phase 5  ──── Submission         (Month 10-12)
```

---

## 2. Phase 0 — Foundation (Month 0-1)

### 2.1 Goal: รัน Raven-on-SG13G2 ให้ผ่าน end-to-end โดยไม่ต้องเพิ่มอะไร

### 2.2 Tasks

```markdown
- [ ] Setup LibreLane + IHP SG13G2 PDK
- [ ] ดึง RTL ของ Raven (efabless IP catalog) หรือใช้ PicoSoC
- [ ] Run synthesis (Yosys) → 0 errors
- [ ] Run floorplan + place + CTS + route → GDS
- [ ] Run sign-off: DRC + LVS + Antenna + STA → ALL PASS
- [ ] Run gate-level simulation → firmware boots
- [ ] เก็บ run/ ไว้เป็น baseline
```

### 2.3 Success Criteria

| Metric | Target |
|---|---|
| DRC errors | 0 |
| LVS errors | 0 |
| Antenna errors | 0 |
| Setup slack | ≥ 1 ns |
| Hold slack | ≥ 0 |
| Gate-level sim | Pass |
| Cell count | 5,000-8,000 |
| Area | 0.30-0.50 mm² |
| Critical path | < 6 ns |

### 2.4 Key Files ใน `raven-chip-guide/`

```
README.md              ← main guide
TROUBLESHOOTING.md     ← debug reference
config.yaml            ← run this first
Makefile               ← make help
```

### 2.5 Resources

- IHP Open PDK: https://github.com/IHP-GmbH/IHP-Open-PDK
- LibreLane: https://librelane.readthedocs.io
- Efabless IP catalog: https://efabless.com (register free)

---

## 3. Phase 1 — Exploration (Month 1-3)

### 3.1 Goal: สำรวจ options + ตัดสิน custom peripheral

### 3.2 Tasks

#### 3.2.1 Process Survey
- [ ] อ่าน IHP SG13G2 process spec (`$PDK_ROOT/$PDK/docs/process_spec.pdf`)
- [ ] ดู SG13G2 stdcell library: cells, drive strength
- [ ] ดู SG13G2 SRAM options
- [ ] ดู SG13G2 I/O cells
- [ ] ดู SG13G2 primitive devices (nmos, pmos, HBT, etc.)

#### 3.2.2 PicoSoC Bus Analysis
- [ ] อ่าน `picosoc.v` (Wishbone master)
- [ ] ดู memory map layout
- [ ] เข้าใจ memory-mapped I/O
- [ ] เข้าใจ CSR (Control/Status Register) pattern
- [ ] เข้าใจ IRQ routing

#### 3.2.3 Custom Peripheral Brainstorm
- [ ] Review options ด้านล่าง
- [ ] เลือก 1 peripheral ที่สนใจ
- [ ] ศึกษา IP ต้นแบบ (open-source)

#### 3.2.4 Open-Source IP Survey
- [ ] OpenCores: https://opencores.org
- [ ] efabless IP catalog: https://efabless.com/marketplace
- [ ] Librecores: https://librecores.org
- [ ] FOSSi Foundation projects

### 3.3 Custom Peripheral Options (10 ตัวเลือก)

| Option | Complexity | Area | Best for | SG13G2 fit |
|---|---|---|---|---|
| **AES-128** (crypto) | Low | ~2K gates | Crypto | ⭐⭐⭐ |
| **SHA-256** (hash) | Low | ~1.5K gates | Crypto | ⭐⭐⭐ |
| **ML accelerator** (INT8) | High | ~10K gates | AI/ML | ⭐⭐ |
| **PLL / DDS** | Medium | analog-heavy | Mixed-signal | ⭐⭐⭐⭐⭐ |
| **Multi-channel SAR ADC** | Medium | analog-heavy | Sensor | ⭐⭐⭐⭐ |
| **BLE-like RF transceiver** | High | RF + analog | RF | ⭐⭐⭐⭐⭐ |
| **FFT (256-point)** | Medium | ~5K gates | DSP | ⭐⭐ |
| **VGA/LCD controller** | Low | ~1K gates | Display | ⭐⭐ |
| **USB device** | High | ~3K gates + PHY | Connectivity | ⭐ |
| **Crypto + post-quantum** | High | ~5K gates | Research | ⭐⭐⭐ |

### 3.4 Decision Criteria

```
What to choose?
├── Purely digital (FPGA-style) → ใช้ SG13G2 ก็ได้ แต่ wasted potential
├── Mixed-signal (analog + digital) → ⭐ ใช้ประโยชน์ SiGe BiCMOS
├── RF / wireless → ⭐⭐⭐ ใช้ HBT ได้เต็มที่
└── ML/AI → trendy paper, แต่ competitive สูง
```

**คำแนะนำของผม (Mavis):**

ถ้า goal เป็น **paper/publication**:
→ **Crypto** (AES/SHA) — proven, มี benchmark ชัด

ถ้า goal เป็น **use SG13G2 อย่างเต็มที่**:
→ **Mixed-signal/RF** (PLL, ADC, transceiver) — ใช้ HBT, BiCMOS advantage

ถ้า goal เป็น **trendy academic**:
→ **TinyML accelerator** (INT8 CNN) — paper เยอะ, popular

ถ้า goal เป็น **demo/educational**:
→ **Crypto + post-quantum** (Kyber/Dilithium) — cutting edge

### 3.5 Success Criteria

- 1-page proposal ของ custom peripheral:
  - Functionality
  - Bus interface (Wishbone)
  - Memory map
  - Performance target (throughput, latency)
  - Area estimate
  - Power estimate
  - Test plan

---

## 4. Phase 2 — Custom IP Design (Month 3-6)

### 4.1 Goal: Design + verify custom peripheral (RTL level)

### 4.2 Tasks

#### 4.2.1 RTL Design
- [ ] เขียน Verilog (synthesizable)
- [ ] ใช้ Wishbone B4 standard
- [ ] 32-bit data bus (match PicoSoC)
- [ ] 8/16/32-bit CSR registers
- [ ] Optional IRQ output
- [ ] Reset และ clock interface

#### 4.2.2 Self-Check Testbench
- [ ] เขียน testbench (SystemVerilog / Verilator)
- [ ] Functional verification
- [ ] Directed tests
- [ ] Random tests
- [ ] Coverage metrics

#### 4.2.3 Integration Test
- [ ] เขียน wrapper เชื่อมกับ PicoSoC
- [ ] Verify CSR access
- [ ] Verify IRQ (ถ้ามี)
- [ ] Verify DMA (ถิ่งไม่ใช้ แต่ check Wishbone)

#### 4.2.4 Firmware
- [ ] เขียน C driver
- [ ] เขียน test program
- [ ] Verify บน FPGA (ถ้ามี)
- [ ] Verify ผ่าน simulation

### 4.3 Workflow

```
Week 1-2  ── RTL skeleton
Week 3-4  ── Core algorithm
Week 5-6  ── Wishbone interface
Week 7-8  ── Testbench + self-check
Week 9-10 ── Integration test
Week 11   ── Firmware
Week 12   ── Documentation
```

### 4.4 Success Criteria

- [ ] RTL compiles (Verilator `-Wall -Wno-fatal`)
- [ ] Testbench passes 100% cases
- [ ] Code coverage > 80% (line + branch)
- [ ] Synthesis estimate area (Yosys)
- [ ] Synthesis estimate timing (openSTA / iVerilog)
- [ ] Wishbone protocol conforms (Wishbone B4)

---

## 5. Phase 3 — Integration (Month 6-8)

### 5.1 Goal: รวม custom peripheral เข้ากับ PicoSoC

### 5.2 Tasks

#### 5.2.1 Memory Map Planning
```
PicoSoC default:
  0x00000000 - 0x00007FFF  SRAM (32 KB)
  0x01000000 - 0x01FFFFFF  SPI Flash (XIP)
  0x02000000 - 0x02000004  UART (2 regs)
  0x03000000 - 0x03000040  GPIO (16 + ctrl)
  0x04000000 - 0x07FFFFFF  Custom peripherals (16 MB)
```

**ตัวอย่าง custom mapping:**
```
0x04000000 - 0x04000010  Custom peripheral 1 (AES)
0x04000020 - 0x04000030  Custom peripheral 2 (SHA)
0x04000100 - 0x04000120  Custom peripheral 3 (ML)
...
```

#### 5.2.2 Modify `picosoc.v`
- เพิ่ม Wishbone slave interface
- Add new CSR module
- Update address decoder
- Update IRQ router (ถ้าจำเป็น)

#### 5.2.3 Address Decoder

```verilog
// picosoc.v (modify)
always @(*) begin
    casez (sadr)
        32'b0000_????_????_????: ram_sel = 1'b1;          // SRAM
        32'b0010_????_????_????: uart_sel = 1'b1;          // UART
        32'b0011_????_????_????: gpio_sel = 1'b1;          // GPIO
        32'b0100_000?_????_????: custom_sel = 1'b1;        // Custom @ 0x04000000
        32'b0001_????_????_????: flash_sel = 1'b1;         // Flash
        default:                  none_sel = 1'b1;
    endcase
end
```

#### 5.2.4 Build + Test
- [ ] Compile new RTL
- [ ] Run simulation
- [ ] Verify firmware sees new peripheral
- [ ] Verify CSR read/write

### 5.3 Success Criteria

- [ ] Firmware เขียนถึง custom peripheral สำเร็จ
- [ ] ทดสอบ custom peripheral ทำงาน
- [ ] IRQ (ถ้ามี) trigger ถูกต้อง
- [ ] ไม่กระทบ peripheral อื่น (regression test)

---

## 6. Phase 4 — Hardening (Month 8-10)

### 6.1 Goal: ASIC implementation เต็มรูปแบบ

### 6.2 Tasks

#### 6.2.1 Synthesis
- [ ] Update `config.yaml` (add new Verilog files)
- [ ] Update `VERILOG_DEFINES` (if needed)
- [ ] Run Yosys + ABC
- [ ] Check synth.stat

#### 6.2.2 Floorplan
- [ ] Re-evaluate die area (อาจต้องเพิ่มขนาด)
- [ ] Add SRAM placement (if needed)
- [ ] Re-spec IO pin

#### 6.2.3 P&R
- [ ] Run LibreLane full flow
- [ ] Check CTS skew
- [ ] Check routing congestion
- [ ] Iterate ถ้า fail

#### 6.2.4 Sign-off
- [ ] DRC pass (KLayout)
- [ ] LVS pass (KLayout + Netgen)
- [ ] Antenna pass
- [ ] STA pass (setup + hold)
- [ ] Gate-level sim pass

### 6.3 Pitfalls to Watch

| Pitfall | Mitigation |
|---|---|
| Area overflow (new peripheral ใหญ่) | เพิ่ม die area หรือลด peripheral |
| Routing congestion | ลด density, optimize RTL |
| Hold violation post-CTS | เพิ่ม hold margin |
| Power grid ไม่พอ | เพิ่ม straps |
| New cell ไม่อยู่ใน PDK | ใช้ existing cells หรือ request |

### 6.4 Success Criteria

- [ ] All sign-off PASS
- [ ] GDS generate สำเร็จ
- [ ] GDS size ≤ shuttle slot
- [ ] Test firmware boots on gate-level sim

---

## 7. Phase 5 — Submission (Month 10-12)

### 7.1 Goal: Submit to IHP Open MPW

### 7.2 Tasks

#### 7.2.1 Pre-submission
- [ ] Final DRC + LVS (last check)
- [ ] Generate complete package
- [ ] Write datasheet (1-page)
- [ ] Write README (GitHub)

#### 7.2.2 Package
- [ ] `raven.gds`
- [ ] `raven.lef`
- [ ] `raven.nl.v`
- [ ] `raven.sdf`
- [ ] `raven.spef`
- [ ] Datasheet PDF
- [ ] Manifest JSON

#### 7.2.3 Submit
- [ ] Email: openpdk@ihp-microelectronics.com
- [ ] Subject: [MPW] Raven + Custom Peripheral Submission
- [ ] Attach GDS + manifest + datasheet
- [ ] CC: relevant IHP engineer

#### 7.2.4 Review Window
- [ ] IHP review (1-2 weeks)
- [ ] Fix any DRC violations
- [ ] Final sign-off

### 7.3 Success Criteria

- [ ] IHP accepts GDS
- [ ] Confirmed submission date
- [ ] Receive confirmation email

---

## 8. Critical Decisions to Make (Phase 1)

### 8.1 Type of Custom Peripheral

ตัวเลือกที่ผมแนะนำ — แต่ละแบบมี trade-off ต่างกัน

| Option | Why | Risk | Time |
|---|---|---|---|
| **AES-128** | simple, well-known | low (IP exists) | 4 weeks |
| **PLL (integer-N)** | ใช้ SG13G2 HBT | medium (analog) | 8 weeks |
| **TinyML accelerator** | trendy | medium (RAM) | 12 weeks |
| **Multi-channel SAR ADC** | ใช้ analog | medium (analog) | 8 weeks |
| **BLE-like RF** | show off SiGe | high (RF) | 16 weeks |
| **Post-quantum crypto** | cutting edge | medium | 8 weeks |

### 8.2 Realistic vs. Ambitious

**Realistic (1 custom peripheral):** 4-6 months total
**Ambitious (1 peripheral + analog IP):** 8-12 months total
**Stretch (multiple peripherals + RF):** 12-18 months total

---

## 9. Resource Mapping

### 9.1 Open-Source IPs (Reference)

| IP | License | Source | Use |
|---|---|---|---|
| **AES-128** | BSD | OpenCores | Crypto |
| **SHA-256** | MIT | various | Hash |
| **Tiny AES** | Unlicense | github.com/kokke | Crypto |
| **OpenPULP** | Apache | github.com/pulp-platform | ML/DSP |
| **Opencores SoC** | LGPL | opencores.org | Various |

### 9.2 Firmware Libraries

- **PicoSoC SDK** — bare-metal C
- **newlib** — C standard library
- **FreeRTOS** — RTOS (small footprint)

### 9.3 SG13G2 Primitives

```
$PDK_ROOT/$PDK/primitives/
├── npn13g2/     ← SiGe HBT (NPN)
├── pnp13g2/     ← Vertical PNP
├── nmos13g2/    ← NMOS
├── pmos13g2/    ← PMOS
├── res_*.spice  ← Resistors
├── cap_*.spice  ← Capacitors
└── ind_*.spice  ← Inductors (RF)
```

### 9.4 SG13G2 Standard Cells

```
$PDK_ROOT/$PDK/libs.ref/sg13g2_stdcell/
├── lib/   ← Liberty (.lib)
├── lef/   ← LEF (.lef)
├── gds/   ← GDS-II (.gds)
└── verilog/  ← Verilog (.v)
```

---

## 10. Skill Tree ที่ต้องพัฒนา

```
                        ┌─ Analog/Mixed-signal ─┐
                        │  - Op-amp design       │
                        │  - ADC / DAC           │
                        │  - PLL                 │
                        │  - LNA / Mixer (RF)    │
                        └────────────────────────┘
                                    │
                                    │ เลือก peripheral
                                    ▼
┌─────────────────┐         ┌─────────────────┐
│ Wishbone B4     │ ◀──────▶│ Bus Protocol    │
│ Custom          │         │ AXI4            │
│                 │         │ TileLink        │
└─────────────────┘         └─────────────────┘
                                    │
                                    │ เรียนรู้
                                    ▼
                        ┌────────────────────────┐
                        │ Custom IP Design        │
                        │  - FSM                  │
                        │  - Pipeline             │
                        │  - Memory map           │
                        │  - CSR                  │
                        └────────────────────────┘
```

---

## 11. Risk & Contingency

### 11.1 Risk Matrix

| Risk | Impact | Mitigation |
|---|---|---|
| **Custom peripheral ใหญ่เกิน** | ไม่ fit ใน shuttle | เพิ่ม die area หรือลด feature |
| **Analog block fail** | Functional bug | ใช้ existing SG13G2 macros |
| **DRC fail เพราะ new geometry** | Submission delay | Manual fix + re-run |
| **PDK เปลี่ยน version** | Re-target needed | ใช้ `ciel` (LibreLane auto) |
| **Schedule slip** | miss shuttle | Trim scope |

### 11.2 Backup Plan

- **Plan A:** Raven + AES-128
- **Plan B:** Raven + SHA-256 (smaller)
- **Plan C:** Just Raven (no custom)
- **Plan D:** Pre-designed IP from efabless marketplace

---

## 12. Communication & Documentation

### 12.1 GitHub Repo (แนะนำ)

```
raven-ihp-sg13g2/
├── README.md              ← project description
├── LICENSE                ← Apache 2.0
├── docs/
│   ├── datasheet.pdf
│   ├── memory_map.md
│   └── test_plan.md
├── rtl/                   ← custom peripheral
├── sim/                   ← testbench
├── fw/                    ← firmware
├── synth/                 ← synthesis scripts
├── runs/                  ← LibreLane outputs
└── tapeout/               ← GDS + manifest
```

### 12.2 Wiki / Blog Posts

- Document journey (learning log)
- Show key decisions
- Share lessons learned
- Write-up for RISC-V Foundation

---

## 13. Deliverables (Target end of Phase 5)

- [ ] GDS submitted to IHP
- [ ] GitHub repo with full design
- [ ] Datasheet (1-page PDF)
- [ ] Test plan
- [ ] Firmware examples
- [ ] Blog post / paper
- [ ] RISC-V directory entry

---

## 14. Next Step

Phase 1 → Phase 2 transition ต้องเลือก custom peripheral ก่อน

**ขั้นตอนต่อไป:**

1. **สำรวจ 1-2 IP ตัวเลือก** (อ่าน spec, ดู open-source ref)
2. **ประเมิน area + complexity** (Yosys synthesis บน standalone)
3. **ตัดสิน** (1 peripheral)
4. **เริ่ม Phase 2**

ผมจะถามคำถามต่อเพื่อ narrow down:
- What type? (Crypto, Analog, ML, RF)
- What complexity? (Small / Medium / Large)
- What goal? (Paper, Demo, Learning)

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*เนื้อหาสำหรับ IHP Open MPW + Raven + Custom Peripheral*
