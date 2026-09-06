// ============================================================
// File:        test/tinyml.h
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: C header for TinyML accelerator driver
//              Use with PicoRV32 firmware
// ============================================================

#ifndef __TINYML_H
#define __TINYML_H

#include <stdint.h>

// ============================================================
// Memory-mapped registers
// ============================================================
#define TINYML_BASE          0x04000000

#define TINYML_CTRL          (*(volatile uint32_t *)(TINYML_BASE + 0x00))
#define TINYML_STATUS        (*(volatile uint32_t *)(TINYML_BASE + 0x04))
#define TINYML_LAYER_CFG     (*(volatile uint32_t *)(TINYML_BASE + 0x08))
#define TINYML_SCALE         (*(volatile uint32_t *)(TINYML_BASE + 0x0C))
#define TINYML_BIAS(n)       (*(volatile uint32_t *)(TINYML_BASE + 0x10 + (n) * 4))
#define TINYML_INPUT(n)      (*(volatile uint32_t *)(TINYML_BASE + 0x40 + (n) * 4))
#define TINYML_WEIGHT(n)     (*(volatile uint32_t *)(TINYML_BASE + 0x60 + (n) * 4))
#define TINYML_OUTPUT(n)     (*(volatile uint32_t *)(TINYML_BASE + 0x80 + (n) * 4))

// CTRL bits
#define TINYML_CTRL_START    (1 << 0)
#define TINYML_CTRL_RELU     (1 << 1)
#define TINYML_CTRL_BIAS_EN  (1 << 2)
#define TINYML_CTRL_IRQ_EN   (1 << 4)

// STATUS bits
#define TINYML_STATUS_BUSY   (1 << 0)
#define TINYML_STATUS_DONE   (1 << 1)
#define TINYML_STATUS_ERROR  (1 << 2)

// ============================================================
// Public API
// ============================================================

/**
 * Initialize TinyML accelerator
 */
void tinyml_init(void);

/**
 * Wait for current operation to complete (polling)
 */
void tinyml_wait(void);

/**
 * Wait for IRQ (using PicoRV32's IRQ)
 */
void tinyml_wait_irq(void);

/**
 * Run 8x8 INT8 matrix multiplication with bias and ReLU
 * Computes: output[8] = relu(input[8x8] * weight[8x8] + bias[8])
 *
 * @param in      8x8 input matrix (row-major, 64 INT8 values)
 * @param weight  8x8 weight matrix (row-major, 64 INT8 values)
 * @param bias    8-element bias vector
 * @param output  8-element output vector
 * @param relu    1 = apply ReLU, 0 = no activation
 */
void tinyml_matmul(
    const int8_t in[64],
    const int8_t weight[64],
    const int32_t bias[8],
    int8_t output[8],
    int relu
);

/**
 * Run tiled matmul: input[input_size] x weight[input_size, output_size]
 * + bias[output_size] → output[output_size]
 *
 * This function tiles the computation into 8x8 blocks and uses the
 * accelerator multiple times.
 *
 * @param in         input vector (input_size INT8 values)
 * @param weight     weight matrix (input_size * output_size INT8 values, row-major)
 * @param bias       bias vector (output_size INT32 values)
 * @param output     output vector (output_size INT8 values, written)
 * @param input_size  must be multiple of 8
 * @param output_size must be multiple of 8
 * @param relu        1 = apply ReLU
 */
void tinyml_matmul_tiled(
    const int8_t* in,
    const int8_t* weight,
    const int32_t* bias,
    int8_t* output,
    int input_size,
    int output_size,
    int relu
);

#endif /* __TINYML_H */
