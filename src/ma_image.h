/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_IMAGE_H
#define MA_IMAGE_H

#include <stdint.h>
#include <stddef.h>

#define MA_FRAME_WIDTH 88
#define MA_FRAME_HEIGHT 89
#define MA_FRAME_PIXELS 7832

#define MA_PROCESSED_WIDTH 88
#define MA_PROCESSED_HEIGHT 88
#define MA_PROCESSED_SIZE 7744

int ma_image_decode(
    const uint8_t *raw,
    size_t raw_size,
    uint16_t *pixels,
    size_t pixel_capacity
);

int ma_image_decode_reference(
    const uint8_t *raw,
    size_t raw_size,
    uint16_t *pixels,
    size_t pixel_capacity
);

int ma_image_detect(
    const uint16_t *current,
    const uint16_t *reference,
    size_t pixel_count,
    int *threshold,
    unsigned int *coverage
);

int ma_image_metric(
    const uint16_t *pixels,
    size_t pixel_count
);

int ma_image_process(
    const uint16_t *current,
    const uint16_t *reference,
    size_t pixel_count,
    uint8_t *output,
    size_t output_capacity
);

#endif
