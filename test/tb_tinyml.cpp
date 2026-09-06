// ============================================================
// File:        test/tb_tinyml.cpp
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: Verilator testbench for tinyml_accelerator
//              Compares DUT output vs reference C implementation
//
// Build:
//   verilator --binary --top-module tinyml_accelerator \
//     -sv src/tinyml_accelerator.v src/systolic_array_8x8.v src/pe.v \
//     --build
//   ./obj_dir/Vtinyml_accelerator
// ============================================================

#include "Vtinyml_accelerator.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>

static Vtinyml_accelerator* dut;
static uint64_t sim_time = 0;
static int test_errors = 0;
static int test_count = 0;

// Wishbone CSR offsets
#define REG_CTRL        0x00
#define REG_STATUS      0x04
#define REG_LAYER_CFG   0x08
#define REG_SCALE       0x0C
#define REG_BIAS_BASE   0x10
#define REG_INPUT_BASE  0x40
#define REG_WEIGHT_BASE 0x60
#define REG_OUTPUT_BASE 0x80

// CTRL bits
#define CTRL_START      (1 << 0)
#define CTRL_RELU       (1 << 1)
#define CTRL_BIAS_EN    (1 << 2)
#define CTRL_IRQ_EN     (1 << 4)

// STATUS bits
#define STATUS_BUSY     (1 << 0)
#define STATUS_DONE     (1 << 1)

// ============================================================
// Simulation helpers
// ============================================================
static void tick() {
    dut->clk = 0; dut->eval(); sim_time++;
    dut->clk = 1; dut->eval(); sim_time++;
}

static void reset() {
    dut->rst_n = 0;
    dut->wb_adr_i = 0; dut->wb_dat_i = 0;
    dut->wb_we_i = 0; dut->wb_sel_i = 0;
    dut->wb_stb_i = 0; dut->wb_cyc_i = 0;
    tick(); tick(); tick();
    dut->rst_n = 1;
    tick();
}

static void wb_write(uint32_t adr, uint32_t data) {
    dut->wb_adr_i = adr;
    dut->wb_dat_i = data;
    dut->wb_we_i  = 1;
    dut->wb_sel_i = 0xF;
    dut->wb_stb_i = 1;
    dut->wb_cyc_i = 1;
    tick();
    dut->wb_stb_i = 0;
    dut->wb_cyc_i = 0;
    dut->wb_we_i  = 0;
    tick();
}

static uint32_t wb_read(uint32_t adr) {
    dut->wb_adr_i = adr;
    dut->wb_we_i  = 0;
    dut->wb_sel_i = 0xF;
    dut->wb_stb_i = 1;
    dut->wb_cyc_i = 1;
    tick();
    uint32_t data = dut->wb_dat_o;
    dut->wb_stb_i = 0;
    dut->wb_cyc_i = 0;
    tick();
    return data;
}

static void wb_write_block(uint32_t adr_base, const uint8_t* data, int len) {
    for (int i = 0; i < len; i += 4) {
        uint32_t word = ((uint32_t)data[i+0]) |
                       (((uint32_t)data[i+1]) << 8) |
                       (((uint32_t)data[i+2]) << 16) |
                       (((uint32_t)data[i+3]) << 24);
        wb_write(adr_base + i, word);
    }
}

static void wb_read_block(uint32_t adr_base, uint8_t* data, int len) {
    for (int i = 0; i < len; i += 4) {
        uint32_t word = wb_read(adr_base + i);
        data[i+0] = word & 0xFF;
        data[i+1] = (word >> 8) & 0xFF;
        data[i+2] = (word >> 16) & 0xFF;
        data[i+3] = (word >> 24) & 0xFF;
    }
}

// ============================================================
// Reference matmul (INT8 with INT32 accumulator + ReLU)
// ============================================================
static void reference_matmul(
    const int8_t in[64],
    const int8_t w[64],
    const int32_t bias[8],
    int8_t out[8]
) {
    for (int i = 0; i < 8; i++) {
        int32_t acc = bias[i];
        for (int j = 0; j < 8; j++) {
            acc += (int32_t)in[i*8 + j] * (int32_t)w[i*8 + j];
        }
        // Saturate
        if (acc > 127) acc = 127;
        if (acc < -128) acc = -128;
        // ReLU
        if (acc < 0) acc = 0;
        out[i] = (int8_t)acc;
    }
}

// ============================================================
// Run one test
// ============================================================
static int run_test(int seed, int relu_en) {
    int8_t in[64], w[64], out_dut[8], out_ref[8];
    int32_t bias[8];

    // Generate random data
    srand(seed);
    for (int i = 0; i < 64; i++) {
        in[i] = (int8_t)((rand() % 256) - 128);
        w[i]  = (int8_t)((rand() % 256) - 128);
    }
    for (int i = 0; i < 8; i++) {
        bias[i] = (int32_t)((rand() % 2000) - 1000);
    }

    // Compute reference
    reference_matmul(in, w, bias, out_ref);

    // Reset
    reset();

    // Write inputs
    wb_write_block(REG_INPUT_BASE, (const uint8_t*)in, 64);
    wb_write_block(REG_WEIGHT_BASE, (const uint8_t*)w, 64);

    // Write bias
    for (int i = 0; i < 8; i++) {
        wb_write(REG_BIAS_BASE + i*4, (uint32_t)bias[i]);
    }

    // Start
    uint32_t ctrl = CTRL_START | CTRL_BIAS_EN | (relu_en ? CTRL_RELU : 0);
    wb_write(REG_CTRL, ctrl);

    // Wait for done (poll)
    int max_wait = 1000;
    uint32_t status;
    do {
        status = wb_read(REG_STATUS);
        max_wait--;
    } while (max_wait > 0 && !(status & STATUS_DONE));

    if (max_wait == 0) {
        printf("FAIL: Timeout waiting for done (status=0x%08x)\n", status);
        return 1;
    }

    // Read output
    wb_read_block(REG_OUTPUT_BASE, (uint8_t*)out_dut, 8);

    // Compare
    int errors = 0;
    for (int i = 0; i < 8; i++) {
        int diff = (int)out_dut[i] - (int)out_ref[i];
        if (diff != 0) {
            printf("FAIL: seed=%d relu=%d output[%d] = %d (ref %d, diff %d)\n",
                   seed, relu_en, i, out_dut[i], out_ref[i], diff);
            errors++;
        }
    }

    if (errors == 0) {
        printf("PASS: seed=%d relu=%d ✓\n", seed, relu_en);
    }

    return errors;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    dut = new Vtinyml_accelerator;

    // Run several tests with different seeds
    int seeds[] = {1, 42, 100, 255, 1024, 32768, 65535};
    int num_seeds = sizeof(seeds) / sizeof(seeds[0]);

    for (int i = 0; i < num_seeds; i++) {
        // With ReLU
        test_errors += run_test(seeds[i], 1);
        test_count++;
    }

    printf("\n=== Test Summary ===\n");
    printf("Total tests:  %d\n", test_count);
    printf("Total errors: %d\n", test_errors);

    delete dut;
    return test_errors;
}
