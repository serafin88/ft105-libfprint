/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_ENGINE_H
#define MA_ENGINE_H

#include <stdint.h>
#include <stddef.h>

#define MA_IMAGE_WIDTH 88
#define MA_IMAGE_HEIGHT 88
#define MA_IMAGE_SIZE 7744

#define MA_ENROLL_SAMPLES 15
#define MA_TEMPLATE_SIZE 518984

typedef enum {
    MA_ERROR = -1,
    MA_OK = 0,
    MA_MORE_SAMPLES = 1
} MaResult;

typedef enum {
    MA_VERIFY_ERROR = -1,
    MA_NO_MATCH = 0,
    MA_MATCH = 1
} MaVerifyResult;

int ma_engine_open(const char *dll_path);

void ma_engine_close(void);

int ma_engine_enroll_begin(void);

int ma_engine_enroll_add(
    const uint8_t *image,
    size_t image_size
);

int ma_engine_enroll_finish(
    uint8_t *output,
    size_t output_capacity,
    size_t *output_size
);

int ma_engine_enroll_cancel(void);

int ma_engine_verify(
    const uint8_t *image,
    size_t image_size,
    const uint8_t *template_data,
    size_t template_size
);

#endif
