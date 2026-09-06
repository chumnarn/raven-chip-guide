# Tape-out Guide
## กระบวนการส่ง Raven (PicoSoC/PicoRV32) ไปผลิตจริงบน IHP SG13G2

> **Target:** Silicon wafer จาก IHP Microelectronics (Frankfurt Oder, Germany)
> **Process:** IHP SG13G2 (130 nm SiGe BiCMOS)
> **Status:** PDK อยู่ใน **preview** — ผ่านได้แต่ควรอ่าน waiver section

---

## 1. Shuttle Options — เปรียบเทียบ

มี **3 ช่องทางหลัก** สำหรับ tape-out open-source design บน IHP SG13G2:

### 1.1 ตารางเปรียบเทียบ

| Feature | **IHP Open MPW** | **Efabless MPW** | **TinyTapeout** |
|---|---|---|---|
| **ผู้ดำเนินการ** | IHP Microelectronics โดยตรง | Efabless platform | TinyTapeout community |
| **ความถี่** | 3-4 ครั้ง/ปี | รายเดือน (Sky130) + IHP ปีละ 1-2 | ทุก 2-3 เดือน |
| **PDK** | ihp-sg13g2, ihp-sg13cmos5l | sky130A, ihp-sg13g2 | ihp-sg13g2, sky130A |
| **Cost** | ฟรี (academic) / €€ (commercial) | **ฟรี** (community) | **ฟรี** (educational) |
| **Die size** | ตาม MPW block (1×1, 1.5×1.5, 2×2 mm) | ตาม slot | tile 0.5×0.5 mm |
| **Submission** | Email + GDS upload | Web platform (efabless.com) | GitHub PR |
| **Wafer back** | 3 months | 3-4 months | 4-6 months |
| **Packaging** | ไม่รวม (เป็น bare die) | Optional QFN | Optional |
| **Best for** | Research, EU/DE-based | Global, first-time | Educational, hobby |
| **Application** | openpdk@ihp-microelectronics.com | https://efabless.com | https://tinytapeout.com |

### 1.2 แนะนำ

**สำหรับ Raven (PicoSoC ขนาดเล็ก):**
- **ถ้า academic / research → IHP Open MPW** (ตรง, ฟรี, คุยกับ foundry ได้)
- **ถ้า commercial / startup → Efabless** (ecosystem ครบ, IP catalog)
- **ถ้า learning / educational → TinyTapeout** (ง่ายสุด, GitHub PR)

---

## 2. Timeline (Typical)

### 2.1 End-to-end

```
Week 0    —─── Decision: shuttle + design final
Week 1-2  —─── Hardening: LibreLane run
Week 3    —─── Sign-off: DRC/LVS/Antenna/STA pass
Week 4    —─── Waiver prep + package design
Week 5-6  —─── Submission
Week 7-10 —── Foundry: wafer fab (in parallel with other designs)
Week 11-16 — Dicing + packaging (if applicable)
Week 17    —─ Bring-up + test
```

**Realistic:** 4-6 เดือน จาก design freeze ถึง chip บนมือ

### 2.2 IHP Open MPW (ตัวอย่าง)

| Step | Timing | Action |
|---|---|---|
| Call announcement | T-4 months | Subscribe to IHP mailing list |
| Design submission | T-3 months | Upload GDS + manifests |
| ECO window | T-3 to T-2 months | Fix issues from initial review |
| Tape-out | T-2 months | Foundry start wafer fab |
| Wafer ready | T-0 | Receive bare die / packaged chip |
| Bring-up | T+1 month | Test board + software |

### 2.3 Efabless MPW

- **Caravel harness** — ใช้ Efabless' pre-built SoC harness
- **Auto wrap** — Efabless generate padring, IO, fill
- **No design size limit** (but practical: 1.5×1.5 mm for personal shuttle)
- **Bring-up board** — Efabless provide Caravan board (~$30)

---

## 3. Cost Analysis

### 3.1 Bare Die (IHP Open MPW)

| Item | Cost | Note |
|---|---|---|
| **Academic shuttle slot** | **ฟรี** | University/Research |
| Commercial shuttle | €€€ | Contact IHP |
| Wafer dicing | ฟรี (ถ้า share) | ตัดเป็น die เล็กๆ |
| Packaging (QFN64) | ~€5-15/die | ถ้าต้องการ |
| Test board | ~€50-200 | Custom PCB |
| Probe station (if bare) | ~€100/hour | University facility |
| **Total (academic)** | **~€100-300** | รวม packaging + board |

### 3.2 Efabless MPW

| Item | Cost | Note |
|---|---|---|
| **Shuttle** | **ฟรี** (community shuttle) | ใช้ Caravel |
| Caravel harness | ฟรี (open-source) | Efabless-provided |
| Caravan board (test) | $30 | Pre-built |
| Packaging | ~$5-10/die | optional |
| **Total** | **~$30-50** | minimal |

### 3.3 TinyTapeout

| Item | Cost | Note |
|---|---|---|
| **Submission** | **ฟรี** (ถ้า community MPW) | |
| Board (TT04) | $15 | Pre-built |
| **Total** | **~$15** | minimal |

**สรุป:** ถ้าเป็น educational → ใช้เงินไม่ถึง $50 เลย

---

## 4. Pre-Tape-Out Checklist

### 4.1 Technical Readiness

#### RTL & Simulation
- [ ] RTL clean (no latch, no inferred memory bugs)
- [ ] Verilator lint pass: `-Wall -Wno-fatal`
- [ ] Functional simulation pass: `make sim`
- [ ] Gate-level sim pass: `make gl-sim`
- [ ] Test coverage ≥ 80% (recommended)

#### Synthesis
- [ ] `synth.stat` ดู cell count, FF count, area สมเหตุสมผล
- [ ] No warnings: `grep WARNING synth.log`
- [ ] Tie cells present: `sg13g2_tiehi/tielo`
- [ ] Reset propagated to all FFs

#### Floorplan & Place
- [ ] Die area ไม่ใหญ่เกิน slot
- [ ] Core utilization 35-50% (leave room for routing)
- [ ] IO pins ตรงกับ shuttle spec
- [ ] Power pins: ≥ 4 ต่อ `vdd_core`, ≥ 2 ต่อ `vss`

#### CTS
- [ ] Skew < 0.10 ns (1% of period)
- [ ] Buffer chain level 5-7
- [ ] Hold slack ≥ 0
- [ ] Setup slack ≥ 0 (with target clock)

#### Routing
- [ ] No DRC violations
- [ ] No antenna violations (ratio < 400)
- [ ] No routing overflow
- [ ] Density 35-65% per layer

#### Sign-off
- [ ] **DRC PASS** (KLayout full deck)
- [ ] **LVS PASS** (hierarchical + flat)
- [ ] **Antenna PASS**
- [ ] **STA PASS** (setup + hold)
- [ ] **Gate-level sim PASS** (with SDF)
- [ ] No `X` propagation in sim

#### Documentation
- [ ] Pinout diagram
- [ ] Power/clock tree description
- [ ] Memory map (PicoSoC address space)
- [ ] Test plan
- [ ] Bring-up procedure

### 4.2 Legal/IP Readiness

- [ ] RTL เป็น open-source compatible (PicoRV32 ISC ✓, Raven Apache ✓)
- [ ] ไม่มี proprietary IP ปน
- [ ] เคลียร์ license ของ third-party blocks
- [ ] NDA กับ foundry (ถ้ามี)
- [ ] MPW agreement signed (ถ้ามี)

### 4.3 Submission Package

- [ ] GDS-II (zip)
- [ ] Manifest (JSON)
- [ ] LEF + LIB
- [ ] Gate-level Verilog
- [ ] Test vectors
- [ ] Documentation

---

## 5. Submission Process (IHP Open MPW)

### 5.1 Step-by-Step

#### Step 1: Subscribe & Follow
```bash
# Subscribe to IHP Open PDK mailing list
openpdk@ihp-microelectronics.com
# ติดตาม https://github.com/IHP-GmbH/IHP-Open-PDK
```

#### Step 2: Wait for Call
IHP ประกาศ MPW call ประมาณ T-4 เดือนก่อน tape-out
- Email announcement
- Discord / Slack channel

#### Step 3: Prepare GDS
```bash
# 1. Run final LibreLane (clean)
make harden

# 2. Verify
make signoff

# 3. Gate-level sim
make gl-sim

# 4. Package GDS
zip raven_gds.zip \
    runs/RUN_*/06_final/gds/raven.gds \
    runs/RUN_*/06_final/lef/raven.lef \
    runs/RUN_*/06_final/netlist/raven.nl.v \
    runs/RUN_*/06_final/sdf/raven.sdf \
    runs/RUN_*/06_final/spef/raven.spef \
    runs/RUN_*/06_final/reports/
```

#### Step 4: Generate Manifest
```json
{
    "project": "raven",
    "version": "1.0",
    "pdk": "ihp-sg13g2",
    "process": "SG13G2",
    "top_cell": "raven",
    "die_area_um": [0, 0, 1500, 1500],
    "core_area_um": [50, 50, 1450, 1450],
    "core_voltage": 1.2,
    "io_voltage": 3.3,
    "clock_freq_mhz": 100,
    "pin_count": {
        "input": 8,
        "output": 4,
        "inout": 16,
        "power": 4,
        "ground": 1
    },
    "estimated_power_mw": 12.5,
    "features": [
        "PicoRV32 RISC-V CPU",
        "32KB SRAM",
        "16-channel GPIO",
        "2x 10-bit ADC",
        "8-bit DAC",
        "OT alarm"
    ],
    "license": "Apache 2.0",
    "designer": "Chumnarn Punyasai",
    "email": "user@example.com"
}
```

#### Step 5: Submit
- Email GDS + manifest + docs ไป openpdk@ihp-microelectronics.com
- รอ confirmation + IHP review (1-2 weeks)
- แก้ issues (ถ้ามี)
- Final sign-off

#### Step 6: Wait
- IHP run wafer fab
- Dicing (ถ้าเลือก)
- Receive chip

---

## 6. Submission Process (Efabless)

### 6.1 Step-by-Step

#### Step 1: Register
- https://efabless.com (free)
- Verify email

#### Step 2: Create Project
```
Marketplace → Create Project
  → เลือก PDK: ihp-sg13g2
  → เลือก template: Open MPW
  → ตั้งชื่อ: raven-picorv32
```

#### Step 3: Caravel Integration
Efabless ใช้ **Caravel SoC harness** — design ของคุณจะถูก wrap ใน Caravel
```
raven (user design)
    ↓ wrapped by
raven (user_project_wrapper)
    ↓ instantiated in
caravel (top + IO + management)
```

คุณต้องเขียน **user_project_wrapper** ที่:
- รับ IO จาก Caravel
- ป้อนให้ raven
- Map GPIO / clock / reset

#### Step 4: Hardening
```bash
# ใน Efabless environment
make user_project_wrapper
# หรือผ่าน GitHub Actions
git push origin main
# → CI run LibreLane
# → GDS generate
```

#### Step 5: Validate
- Efabless run DRC/LVS auto
- ดูผลบน https://efabless.com dashboard

#### Step 6: Submit
- One-click submit
- รอ wafer fab

### 6.2 Caravel Wrapper (ตัวอย่าง)

```verilog
// user_project_wrapper.v
module user_project_wrapper (
    input  wire        wb_clk_i,
    input  wire        wb_rst_i,
    input  wire [31:0] wb_adr_i,
    input  wire [31:0] wb_dat_i,
    output wire [31:0] wb_dat_o,
    input  wire        wb_we_i,
    input  wire [3:0]  wb_sel_i,
    input  wire        wb_stb_i,
    input  wire        wb_cyc_i,
    output wire        wb_ack_o,
    input  wire [37:0] io_in,
    output wire [37:0] io_out,
    output wire [37:0] io_oeb
);
    // Map Caravel IO → Raven
    wire        clk_int;
    wire        rst_n;
    wire [15:0] gpio_bidir;
    wire [1:0]  adc_in;
    wire        dac_out;
    wire        cmp_out;
    
    // Clock from Caravel
    assign clk_int = wb_clk_i;
    assign rst_n   = wb_rst_i;
    
    // Bidirectional GPIO via Caravel IO
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : gpio_map
            assign io_in[i]      = io_out[i];  // loopback
            assign io_oeb[i]     = 1'b0;       // output
            assign gpio_bidir[i] = io_in[i];
        end
    endgenerate
    
    // Analog
    assign adc_in[0] = io_in[16];
    assign adc_in[1] = io_in[17];
    assign io_out[18] = dac_out;
    assign io_out[19] = cmp_out;
    
    // Instantiate Raven
    raven u_raven (
        .clk_ext (clk_int),
        .rst_n   (rst_n),
        .gpio    (gpio_bidir),
        .adc_in  (adc_in),
        .dac_out (dac_out),
        .cmp_out (cmp_out),
        .vdd_core(1'b1),  // tied — Caravel จัดการ power
        .vss     (1'b0)
    );
    
    // Wishbone: not used (Raven ใช้ internal SPI/UART)
    assign wb_dat_o = 32'h0;
    assign wb_ack_o = 1'b0;
    
endmodule
```

---

## 7. Submission Process (TinyTapeout)

### 7.1 Workflow (ง่ายสุด)

```bash
# 1. Clone template
git clone https://github.com/TinyTapeout/tt05-tinytapeout-template.git raven-tt
cd raven-tt

# 2. Replace src/ with your RTL
cp -r ../raven-ihp/src/* src/

# 3. Configure
# แก้ src/info.yaml
nano src/info.yaml
# title: "Raven PicoSoC"
# author: "Chumnarn Punyasai"
# description: "PicoRV32 + peripherals"

# 4. Test locally
# tt-support-tools จัดการ LibreLane

# 5. Submit
git add .
git commit -m "Raven PicoSoC implementation"
git push origin main
# → GitHub Actions run CI
# → Auto submit
```

### 7.2 TinyTapeout Limitations

- **Tile size** — ปกติ 0.5×0.5 mm (อาจไม่พอสำหรับ PicoSoC + peripherals ครบ)
- **I/O** — จำกัด ~8 pins ต่อ tile
- **Shuttle** — ต้องรอ shuttle เปิด

**สำหรับ Raven:** อาจต้อง **strip down** version (Raven-mini)

---

## 8. Wafer / Die / Packaging

### 8.1 ตัวเลือก

| Option | Description | Cost | Use case |
|---|---|---|---|
| **Bare die** | Unpackaged, ต้อง probe | ฟรี | Lab, probe station |
| **QFN package** | Standard QFN64/QFN100 | €5-15/die | General purpose |
| **Custom ceramic** | Hermetic | €50+ | Aerospace, military |
| **Bare die + breakout** | Die on PCB with bond wires | €20-30 | Quick test |

### 8.2 IHP Packaged Parts

IHP เสนอ packaging service:
- QFN package
- ~8 weeks lead time
- Contact: packaging@ihp-microelectronics.com

### 8.3 Caravan Board (Efabless)

- Pre-built PCB รองรับ Caravel
- USB-UART, USB-JTAG, current measurement
- ใช้กับ Efabless chips ได้ทันที
- ~$30

---

## 9. Bring-up & Testing

### 9.1 Test Plan

```
Day 1: Visual inspection
       - Check packaging
       - Continuity test
       - X-ray (ถ้าจำเป็น)

Day 2: Power-on
       - Apply VDD (1.2V core, 3.3V IO)
       - Check quiescent current
       - Expected: ~5-20 mA

Day 3: Clock
       - Verify oscillator
       - Measure clock frequency
       - Expected: 100 MHz (or 100 kHz for RC)

Day 4: Reset
       - Toggle reset
       - Check boot sequence

Day 5: Firmware boot
       - Load firmware via SPI
       - Verify boot signature

Day 6-7: Functional tests
       - GPIO test
       - UART loopback
       - ADC read
       - DAC write
       - OT alarm

Day 8-14: Performance
       - Throughput
       - Power consumption
       - Voltage scaling
```

### 9.2 Test Board Design

#### Bare Die Test
- PCB with ZIF socket or bonding pads
- Level shifters (1.2V ↔ 3.3V)
- Programming header (SPI flash)
- Current sense (1Ω + diff amp)

#### Packaged (QFN) Test
- Breakout board
- Connectors: USB-UART, JTAG, power
- LED indicators

### 9.3 Firmware

ใช้ pre-built จาก `efabless/raven-picorv32/verilog/firmware/`:
```c
// ตัวอย่าง main.c
#include <stdint.h>

// PicoSoC memory-mapped regs
#define GPIO_REG    (*(volatile uint32_t*)0x03000000)
#define UART_TX     (*(volatile uint32_t*)0x02000000)

void main() {
    // Init
    GPIO_REG = 0xFFFF;  // all outputs
    
    // Loop
    while (1) {
        GPIO_REG = ~GPIO_REG;
        for (volatile int i = 0; i < 100000; i++);
    }
}
```

### 9.4 Test Program (Python)

```python
# test_raven.py
import serial
import time

ser = serial.Serial('/dev/ttyUSB0', 115200, timeout=1)

def cmd(s):
    ser.write(s.encode() + b'\n')
    time.sleep(0.1)
    return ser.read(100).decode()

# 1. Power-on banner
print("Banner:", cmd(""))

# 2. GPIO test
print("GPIO 0xAA:", cmd("gpio write 0xAA"))
print("GPIO 0x55:", cmd("gpio write 0x55"))

# 3. ADC read
print("ADC0:", cmd("adc read 0"))
print("ADC1:", cmd("adc read 1"))

# 4. DAC write
print("DAC:", cmd("dac write 128"))

# 5. OT alarm
print("OT status:", cmd("ot status"))
```

---

## 10. Risk & Mitigation

### 10.1 Risk Matrix

| Risk | Probability | Impact | Mitigation |
|---|---|---|---|
| DRC fail in IHP strict check | Medium | High | Run DRC **early** + multiple iterations |
| LVS fail | Low | High | Flat LVS sanity check |
| Timing fail at silicon | Medium | Medium | Add 20% margin in synthesis |
| **PDK bug** | Low | High | Use latest `dev` branch + report issues |
| **Foundry issue** | Low | High | IHP จะ compensate (re-spin) |
| Bond wire error | Low | Medium | Visual + X-ray inspection |
| **Power consumption > spec** | Medium | Medium | Add current measurement |
| GPIO drive strength mismatch | Medium | Low | Test with real load |

### 10.2 Pre-tapeout Risk Reduction

```markdown
- [ ] Run DRC with 3 different tools (KLayout, Magic, internal)
- [ ] Run LVS hierarchical + flat
- [ ] Run STA at PVT corners (typical, slow, fast)
- [ ] Monte Carlo simulation (if needed)
- [ ] Power analysis (IR drop, EM)
- [ ] Soft-error rate (SER) check
- [ ] Read PDK errata (IHP-Open-PDK issues)
- [ ] Get 2nd pair of eyes review (Efabless Discord, etc.)
```

### 10.3 Backup Plan (ถ้า Fail)

- **Mask redo** — เสียเวลา ~2-3 months
- **Re-spin** — design fix + wait next shuttle
- **Accept partial** — IHP อาจ waive 1-2 rules
- **Pure simulation** — ถ้าไม่ผ่าน strict — ใช้สำหรับ academic publication

---

## 11. Legal & IP

### 11.1 Open-Source Status

| Component | License | Can use? |
|---|---|---|
| PicoRV32 | ISC | ✓ |
| PicoSoC | ISC | ✓ |
| Raven (efabless) | Apache 2.0 | ✓ |
| IHP-Open-PDK | Apache 2.0 | ✓ |
| LibreLane | Apache 2.0 | ✓ |
| OpenROAD | Apache 2.0 | ✓ |
| KLayout | GPL | ✓ |
| Netgen | GPL | ✓ |

### 11.2 Things ที่ต้องระวัง

- **NDA** — ถ้าใช้ commercial PDK (ไม่ใช่ IHP-Open-PDK) → มี NDA
- **ITAR** — ถ้า design เกี่ยวกับ defense
- **Export control** — ถ้า encryption (AES, etc.) อาจถูก control
- **Patent** — ตรวจว่าไม่ละเมิด patent (RISC-V base ไม่มี patent แต่ specific impl อาจมี)

### 11.3 Waiver

IHP SG13G2 อยู่ใน **preview** — คุณต้องยอมรับว่า:
- PDK ไม่รับประกัน defect-free
- IHP ไม่รับผิดชอบต่อความเสียหาย
- Yield ไม่การันตี
- **ผลิตได้ แต่ไม่ใช่ mass production**

---

## 12. Timeline แนะนำ (จาก design freeze)

| Week | Milestone |
|---|---|
| **Week 0** | Design freeze — RTL final |
| Week 1-2 | Hardening — run LibreLane + iterate |
| Week 3 | Sign-off — DRC/LVS/Antenna/STA all PASS |
| Week 3-4 | Submit to shuttle (IHP / Efabless / TT) |
| Week 4-5 | ECO window (fix any review issues) |
| Week 5 | **Tape-out** — foundry starts fab |
| Week 5-9 | Wafer fab (in parallel with other designs) |
| Week 9-10 | Dicing + packaging |
| Week 10-11 | **Ship to user** |
| Week 12+ | Bring-up + test |

**Total:** 12 weeks (~3 months) from design freeze to working chip

---

## 13. Post-Tapeout

### 13.1 Reporting

- IHP ส่ง **wafer map** + **yield report**
- Document yield vs. design
- Write paper / blog / GitHub

### 13.2 Open-Source

- Release GDS + RTL + test code
- Submit to **RISC-V foundation directory**
- Open-source hardware license (CERN-OHL, Apache, etc.)

### 13.3 Iteration

- Fix issues found
- Re-spin (T+6 months)
- Or migrate to new PDK (e.g., SG13C5L)

---

## 14. Resources

| Resource | URL |
|---|---|
| **IHP Open PDK** | https://github.com/IHP-GmbH/IHP-Open-PDK |
| **Efabless** | https://efabless.com |
| **TinyTapeout** | https://tinytapeout.com |
| **Caravel harness** | https://github.com/efabless/caravel |
| **Efabless Discord** | https://discord.gg/efabless |
| **IHP email** | openpdk@ihp-microelectronics.com |
| **RISC-V directory** | https://riscv.org/risc-v-cores |
| **Efabless MPW-1 demo** | https://www.youtube.com/watch?v=J8KLgC8qP70 |

---

## 15. Decision Tree (สำหรับคุณ)

```
                    ┌─────────────────┐
                    │ Goal?            │
                    └─────────┬───────┘
                              │
              ┌───────────────┼───────────────┐
              ▼               ▼               ▼
        Academic         Commercial      Learning
              │               │               │
              ▼               ▼               ▼
         IHP MPW         Efabless         TinyTapeout
         (free, direct)  (ecosystem)      (GitHub PR)
              │               │               │
              ▼               ▼               ▼
         Design freeze   Caravel wrap    TT template
              │               │               │
              ▼               ▼               ▼
         GDS upload      Marketplace      PR
              │               │               │
              ▼               ▼               ▼
         Wait 3-4 mo     Wait 3-4 mo     Wait 4-6 mo
              │               │               │
              ▼               ▼               ▼
         Bare die +      Caravan board   TT board
         custom test     ($30, pre-made) ($15)
```

---

*จัดทำโดย Mavis (MiniMax Code) — 6 ก.ย. 2569*
*อ้างอิงจาก IHP Open PDK docs, Efabless docs, TinyTapeout docs, RISC-V foundation*
