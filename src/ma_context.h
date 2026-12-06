/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_CONTEXT_H
#define MA_CONTEXT_H

#include <gusb.h>
#include "ma_sensor.h"
#include "ma_capture.h"
#include "ma_image.h"

typedef struct {
    GUsbDevice *usb_device;
    int interface_claimed;
    int sensor_configured;
    uint8_t capture_gain;
} MaSensorContext;

typedef struct {
    int capture_opened;
    int capture_failed;

    uint16_t reference[MA_FRAME_PIXELS];
    uint16_t current[MA_FRAME_PIXELS];
} MaCaptureContext;

int ma_sensor_ctx_bind(
    MaSensorContext *ctx,
    GUsbDevice *device);

int ma_sensor_ctx_open(
    MaSensorContext *ctx);

void ma_sensor_ctx_close(
    MaSensorContext *ctx);

int ma_sensor_ctx_get_gain(
    MaSensorContext *ctx,
    uint8_t *gain);

int ma_sensor_ctx_commit_configuration(
    MaSensorContext *ctx,
    const uint8_t *calibration,
    size_t size);

int ma_capture_ctx_commit_open(
    MaCaptureContext *ctx,
    const uint16_t *decoded_reference,
    size_t pixels);

void ma_capture_ctx_close(
    MaCaptureContext *ctx);

int ma_capture_ctx_is_ready(
    MaCaptureContext *ctx);

void ma_capture_ctx_invalidate(
    MaCaptureContext *ctx);

int ma_capture_ctx_feed_frame(
    MaCaptureContext *ctx,
    const uint8_t *frame,
    size_t size);

int ma_capture_ctx_process_current(
    MaCaptureContext *ctx,
    uint8_t *output,
    size_t capacity);

#endif
