/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_SENSOR_H
#define MA_SENSOR_H

#include <stdint.h>
#include <stddef.h>

#define MA_USB_VENDOR  0x3274
#define MA_USB_PRODUCT 0x8002

#define MA_CALIBRATION_SIZE 9896
#define MA_RAW_FRAME_SIZE 12690

int ma_sensor_open(void);
void ma_sensor_close(void);

int ma_sensor_reset(void);
int ma_sensor_chip_id(uint8_t *chip);

int ma_sensor_read_calibration(
    uint8_t *output,
    size_t capacity
);

int ma_sensor_validate_calibration(
    const uint8_t *data,
    size_t size
);

int ma_sensor_configure(
    const uint8_t *calibration,
    size_t size
);

int ma_sensor_capture(
    uint8_t *output,
    size_t capacity
);

#endif
