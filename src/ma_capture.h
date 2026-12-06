/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_CAPTURE_H
#define MA_CAPTURE_H

#include <stdint.h>
#include <stddef.h>

typedef enum {
    MA_CAPTURE_ERROR = -1,
    MA_CAPTURE_OK = 0,
    MA_CAPTURE_TIMEOUT = 1,
    MA_CAPTURE_BAD_IMAGE = 2
} MaCaptureResult;

int ma_capture_open(void);

void ma_capture_close(void);

int ma_capture_wait_finger(
    int present,
    unsigned int timeout_ms
);

int ma_capture_get_image(
    uint8_t *output,
    size_t capacity,
    unsigned int timeout_ms
);


int ma_capture_feed_frame(
    const uint8_t *frame,
    size_t size
);

int ma_capture_process_current(
    uint8_t *output,
    size_t capacity
);

int ma_capture_is_ready(void);

void ma_capture_invalidate(void);

int ma_capture_commit_open(
    const uint16_t *decoded_reference,
    size_t pixels
);

#endif
