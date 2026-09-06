// ============================================================
// File:        test/tinyml.c
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: TinyML driver implementation
// ============================================================

#include "tinyml.h"

void tinyml_init(void) {
    TINYML_CTRL = 0;
    TINYML_STATUS = 0;  // W1C: clear all status bits
}

void tinyml_wait(void) {
    while (TINYML_STATUS & TINYML_STATUS_BUSY) {
        // Busy-wait
    }
}

void tinyml_wait_irq(void) {
    // Wait for IRQ (assumes IRQ is enabled in PicoSoC)
    // For polling-based firmware, use tinyml_wait() instead
    while (!(TINYML_STATUS & TINYML_STATUS_DONE)) {
        // Could sleep here in real RTOS
    }
}

void tinyml_matmul(
    const int8_t in[64],
    const int8_t weight[64],
    const int32_t bias[8],
    int8_t output[8],
    int relu
) {
    int i;
    int j;

    // Load input buffer (8 words = 64 bytes)
    for (i = 0; i < 8; i++) {
        uint32_t word = 0;
        for (j = 0; j < 4; j++) {
            word |= ((uint32_t)(uint8_t)in[i*8 + j*2 + 0]) << (j*16);
            word |= ((uint32_t)(uint8_t)in[i*8 + j*2 + 1]) << (j*16 + 8);
        }
        TINYML_INPUT(i) = word;
    }

    // Load weight buffer
    for (i = 0; i < 8; i++) {
        uint32_t word = 0;
        for (j = 0; j < 4; j++) {
            word |= ((uint32_t)(uint8_t)weight[i*8 + j*2 + 0]) << (j*16);
            word |= ((uint32_t)(uint8_t)weight[i*8 + j*2 + 1]) << (j*16 + 8);
        }
        TINYML_WEIGHT(i) = word;
    }

    // Load bias
    for (i = 0; i < 8; i++) {
        TINYML_BIAS(i) = (uint32_t)bias[i];
    }

    // Start with control flags
    uint32_t ctrl = TINYML_CTRL_START | TINYML_CTRL_BIAS_EN;
    if (relu) ctrl |= TINYML_CTRL_RELU;
    TINYML_CTRL = ctrl;

    // Wait for done
    tinyml_wait();

    // Read output
    for (i = 0; i < 8; i++) {
        uint32_t word = TINYML_OUTPUT(i);
        // 4 bytes per output word, but we only need byte 0 for each output
        // (See output buffer layout in tinyml_accelerator.v)
        output[i] = (int8_t)(word & 0xFF);
    }
}

void tinyml_matmul_tiled(
    const int8_t* in,
    const int8_t* weight,
    const int32_t* bias,
    int8_t* output,
    int input_size,
    int output_size,
    int relu
) {
    // Tile sizes
    const int TILE_IN = 8;
    const int TILE_OUT = 8;

    // Iterate over output tiles
    for (int ot = 0; ot < output_size; ot += TILE_OUT) {
        int8_t acc[8] = {0, 0, 0, 0, 0, 0, 0, 0};

        // Iterate over input tiles
        for (int it = 0; it < input_size; it += TILE_IN) {
            // Prepare 8x8 tile
            int8_t in_tile[64];
            int8_t w_tile[64];

            // Copy input tile
            for (int i = 0; i < 8; i++) {
                for (int j = 0; j < 8; j++) {
                    int in_idx = (it + i) * input_size + (it + j);
                    in_tile[i*8 + j] = in[in_idx];
                }
            }

            // Copy weight tile
            for (int i = 0; i < 8; i++) {
                for (int j = 0; j < 8; j++) {
                    int w_idx = (ot + i) * input_size + (it + j);
                    w_tile[i*8 + j] = weight[w_idx];
                }
            }

            // Use the bias only for the first tile
            int32_t bias_tile[8];
            if (it == 0) {
                for (int k = 0; k < 8; k++) {
                    bias_tile[k] = bias[ot + k];
                }
            } else {
                for (int k = 0; k < 8; k++) {
                    bias_tile[k] = 0;
                }
            }

            // Run 8x8 matmul
            int8_t tile_out[8];
            tinyml_matmul(in_tile, w_tile, bias_tile, tile_out, 0);

            // Accumulate (tile_out is INT8, cast to INT16 to avoid overflow)
            for (int k = 0; k < 8; k++) {
                acc[k] += tile_out[k];
            }
        }

        // Apply ReLU at the end (if enabled)
        for (int k = 0; k < 8; k++) {
            if (relu && acc[k] < 0) acc[k] = 0;
            output[ot + k] = acc[k];
        }
    }
}
