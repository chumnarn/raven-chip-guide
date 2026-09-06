// ============================================================
// File:        test/mnist_demo.c
// Project:     Raven + TinyML INT8 accelerator
// PDK:         IHP SG13G2
// Description: MNIST digit classification demo
//              Uses 2-layer FC network: 784 → 64 → 10
//              (Trained model exported from Python with INT8 quantization)
//
// Build (for RISC-V cross-compile):
//   riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 \
//       -static -Os -o mnist_demo.elf \
//       mnist_demo.c tinyml.c startup.S
//
// Build (for native test, with simulation):
//   gcc -DTEST_HOST -o mnist_demo_host \
//       mnist_demo.c tinyml.c
// ============================================================

#include "tinyml.h"
#include <stdint.h>
#include <stdio.h>

// ============================================================
// Pretrained MNIST model (placeholder — replace with actual trained weights)
// In real project, use TFLite Micro or your own training pipeline
// ============================================================

// Layer 1: 784 → 64 (8x98 tiles = 8 tiles per output, 98 tiles per input)
// Stored row-major: weight[i*784 + j] = weight from input j to output i
// For demo, we use small subset (just first 64 inputs and outputs)
static const int8_t fc1_weight[64 * 64] = {
    // ... (real weights from training)
    // For demo, just zeros
    #include "fc1_weight.h"
};

static const int32_t fc1_bias[64] = {
    #include "fc1_bias.h"
};

// Layer 2: 64 → 10
static const int8_t fc2_weight[64 * 16] = {
    #include "fc2_weight.h"
};

static const int32_t fc2_bias[16] = {
    #include "fc2_bias.h"
};

// ============================================================
// Test image (28x28 = 784 pixels, 0-255)
// ============================================================
static const uint8_t test_image[784] = {
    #include "test_image.h"
};

// ============================================================
// MNIST inference
// ============================================================
int mnist_inference(const uint8_t image[784]) {
    int8_t input_quant[784];
    int8_t hidden[64];
    int8_t output[16];
    int i, max_idx = 0;
    int8_t max_val = -128;

    tinyml_init();

    // ============================================================
    // Step 1: Quantize input (uint8 → int8, scale to [-1, 1])
    // ============================================================
    for (i = 0; i < 784; i++) {
        // uint8 [0, 255] → int8 [-128, 127] with bias -128
        input_quant[i] = (int8_t)((int)image[i] - 128);
    }

    // ============================================================
    // Step 2: FC layer 1: 784 → 64
    // ============================================================
    tinyml_matmul_tiled(
        input_quant,         // input
        fc1_weight,          // weight
        fc1_bias,            // bias
        hidden,              // output
        784,                 // input_size
        64,                  // output_size
        1                    // ReLU
    );

    // ============================================================
    // Step 3: FC layer 2: 64 → 10
    // ============================================================
    tinyml_matmul_tiled(
        hidden,              // input
        fc2_weight,          // weight
        fc2_bias,            // bias
        output,              // output
        64,                  // input_size
        16,                  // output_size (padded to 16)
        0                    // no ReLU (output layer)
    );

    // ============================================================
    // Step 4: Argmax over 10 classes
    // ============================================================
    for (i = 0; i < 10; i++) {
        if (output[i] > max_val) {
            max_val = output[i];
            max_idx = i;
        }
    }

    return max_idx;
}

// ============================================================
// Main
// ============================================================
int main(void) {
    int result;

    printf("=== MNIST Inference Demo ===\n");
    printf("Image: 28x28 = 784 pixels\n");
    printf("Model: 784 → 64 → 10\n\n");

    result = mnist_inference(test_image);

    printf("Predicted digit: %d\n", result);
    printf("Expected: 7\n");  // for the test image

    return (result == 7) ? 0 : 1;
}
