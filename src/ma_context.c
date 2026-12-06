/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include "ma_context.h"

#include <stdio.h>

#include <string.h>

#define USB_INTERFACE 2

int ma_sensor_ctx_bind(MaSensorContext *ctx, GUsbDevice *device)
{
    if (!device || ctx->usb_device)
        return -1;

    ctx->usb_device = g_object_ref(device);

    return 0;
}

int ma_sensor_ctx_open(MaSensorContext *ctx)
{
    if (!ctx->usb_device || ctx->interface_claimed)
        return -1;

    GError *error = NULL;

    if (!g_usb_device_claim_interface(
        ctx->usb_device,
        USB_INTERFACE,
        G_USB_DEVICE_CLAIM_INTERFACE_NONE,
        &error)) {

        fprintf(stderr,
            "[sensor-gusb] Claim failed: %s\n",
            error ? error->message : "Unknown error");

        g_clear_error(&error);

        ma_sensor_ctx_close(ctx);

        return -1;
    }

    ctx->interface_claimed = 1;

    fprintf(stderr,
        "[sensor-gusb] Open: SUCCESS\n");

    return 0;
}

void ma_sensor_ctx_close(MaSensorContext *ctx)
{
    if (ctx->usb_device && ctx->interface_claimed) {

        GError *error = NULL;

        if (!g_usb_device_release_interface(
            ctx->usb_device,
            USB_INTERFACE,
            G_USB_DEVICE_CLAIM_INTERFACE_NONE,
            &error)) {

            fprintf(stderr,
                "[sensor-gusb] Release failed: %s\n",
                error ? error->message : "Unknown error");

            g_clear_error(&error);
        }
    }

    g_clear_object(&ctx->usb_device);

    ctx->interface_claimed = 0;
    ctx->sensor_configured = 0;
    ctx->capture_gain = 0;
}

int ma_sensor_ctx_get_gain(MaSensorContext *ctx, uint8_t *gain)
{
    if (!ctx->usb_device || !ctx->interface_claimed ||
        !ctx->sensor_configured || !gain)
        return -1;

    *gain = ctx->capture_gain;

    return 0;
}

int ma_sensor_ctx_commit_configuration(MaSensorContext *ctx, const uint8_t *calibration,
    size_t size)
{
    if (!ctx->usb_device ||
        !ctx->interface_claimed ||
        ctx->sensor_configured)
        return -1;

    if (ma_sensor_validate_calibration(
        calibration, size) != 0)
        return -1;

    ctx->capture_gain = calibration[1];
    ctx->sensor_configured = 1;

    fprintf(stderr,
        "[sensor-gusb] Async configuration: SUCCESS\n");

    return 0;
}

int ma_capture_ctx_commit_open(MaCaptureContext *ctx, const uint16_t *decoded_reference,
    size_t pixels)
{
    if (ctx->capture_opened ||
        !decoded_reference ||
        pixels != MA_FRAME_PIXELS)
        return MA_CAPTURE_ERROR;

    for (size_t i = 0; i < pixels; i++) {
        if (decoded_reference[i] > 1023)
            return MA_CAPTURE_ERROR;
    }

    memcpy(ctx->reference,
           decoded_reference,
           sizeof ctx->reference);

    memset(ctx->current, 0, sizeof ctx->current);

    ctx->capture_failed = 0;
    ctx->capture_opened = 1;

    fprintf(stderr,
        "[capture] Async open: SUCCESS\n");

    return MA_CAPTURE_OK;
}

int ma_capture_ctx_is_ready(MaCaptureContext *ctx)
{
    return ctx->capture_opened && !ctx->capture_failed;
}

void ma_capture_ctx_invalidate(MaCaptureContext *ctx)
{
    ctx->capture_failed = 1;

    memset(ctx->current, 0, sizeof ctx->current);
}

int ma_capture_ctx_feed_frame(MaCaptureContext *ctx, const uint8_t *frame,
    size_t size)
{
    if (!ctx->capture_opened || ctx->capture_failed ||
        !frame || size != MA_RAW_FRAME_SIZE)
        return MA_CAPTURE_ERROR;

    if (ma_image_decode(
        frame, size,
        ctx->current, MA_FRAME_PIXELS) != 0)
        return MA_CAPTURE_ERROR;

    return ma_image_detect(
        ctx->current, ctx->reference,
        MA_FRAME_PIXELS, NULL, NULL);
}

int ma_capture_ctx_process_current(MaCaptureContext *ctx, uint8_t *output,
    size_t capacity)
{
    if (!ctx->capture_opened || ctx->capture_failed ||
        !output || capacity < MA_PROCESSED_SIZE)
        return MA_CAPTURE_ERROR;

    memset(output, 0, MA_PROCESSED_SIZE);

    if (ma_image_process(
        ctx->current, ctx->reference,
        MA_FRAME_PIXELS,
        output, capacity) != 0) {

        memset(output, 0, MA_PROCESSED_SIZE);
        return MA_CAPTURE_ERROR;
    }

    uint8_t lo = 255;
    uint8_t hi = 0;

    for (size_t i = 0;
         i < MA_PROCESSED_SIZE; i++) {

        if (output[i] < lo)
            lo = output[i];

        if (output[i] > hi)
            hi = output[i];
    }

    if (hi <= lo) {
        memset(output, 0, MA_PROCESSED_SIZE);
        return MA_CAPTURE_BAD_IMAGE;
    }

    fprintf(stderr,
        "[capture] Image ready: %d bytes, "
        "range %u-%u\n",
        MA_PROCESSED_SIZE,
        (unsigned int)lo,
        (unsigned int)hi);

    return MA_CAPTURE_OK;
}

void ma_capture_ctx_close(
    MaCaptureContext *ctx)
{
    memset(ctx, 0, sizeof *ctx);
}

int ma_sensor_validate_calibration(
    const uint8_t *data,
    size_t size)
{
    if (!data ||
        size != MA_CALIBRATION_SIZE ||
        data[0] != 0x58)
        return -1;

    uint8_t crc = 0;

    for (size_t i = 0; i < size - 4; i++) {

        crc ^= data[i];

        for (int bit = 0; bit < 8; bit++) {

            if (crc & 1)
                crc = (crc >> 1) ^ 0x8c;
            else
                crc >>= 1;
        }
    }

    uint32_t stored =
        (uint32_t)data[size - 4] |
        ((uint32_t)data[size - 3] << 8) |
        ((uint32_t)data[size - 2] << 16) |
        ((uint32_t)data[size - 1] << 24);

    fprintf(stderr,
        "[sensor] Calibration CRC: "
        "calculated=0x%02x stored=0x%08x\n",
        (unsigned int)crc, stored);

    return crc == stored ? 0 : -1;
}
