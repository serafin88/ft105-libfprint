/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include "ma_image.h"
#include "ma_sensor.h"

int ma_image_decode(
    const uint8_t *raw,
    size_t raw_size,
    uint16_t *pixels,
    size_t pixel_capacity)
{
    if (!raw || !pixels ||
        raw_size != MA_RAW_FRAME_SIZE ||
        pixel_capacity < MA_FRAME_PIXELS)
        return -1;

    size_t index = 0;

    for (size_t y = 0; y < 89; y++) {

        size_t start = 147 + y * 141;

        for (size_t x = 0; x < 44; x++) {

            size_t pos = start + x * 3;

            uint8_t a = raw[pos];
            uint8_t b = raw[pos + 1];
            uint8_t c = raw[pos + 2];

            pixels[index++] =
                ((uint16_t)a << 4) | (c >> 4);

            pixels[index++] =
                ((uint16_t)b << 4) | (c & 15);
        }
    }

    return index == MA_FRAME_PIXELS ? 0 : -1;
}

int ma_image_decode_reference(
    const uint8_t *raw,
    size_t raw_size,
    uint16_t *pixels,
    size_t pixel_capacity)
{
    if (!raw || !pixels ||
        raw_size != MA_CALIBRATION_SIZE ||
        pixel_capacity < MA_FRAME_PIXELS ||
        raw[0] != 0x58)
        return -1;

    size_t index = 0;

    for (size_t i = 100; i < 9890; i += 5) {

        uint8_t a = raw[i];
        uint8_t b = raw[i + 1];
        uint8_t c = raw[i + 2];
        uint8_t d = raw[i + 3];
        uint8_t e = raw[i + 4];

        pixels[index++] =
            a | ((uint16_t)(e & 3) << 8);

        pixels[index++] =
            b | ((uint16_t)(e & 12) << 6);

        pixels[index++] =
            c | ((uint16_t)(e & 48) << 4);

        pixels[index++] =
            d | ((uint16_t)(e & 192) << 2);
    }

    return index == MA_FRAME_PIXELS ? 0 : -1;
}

int ma_image_detect(
    const uint16_t *current,
    const uint16_t *reference,
    size_t pixel_count,
    int *threshold,
    unsigned int *coverage)
{
    if (!current || !reference ||
        pixel_count != MA_FRAME_PIXELS)
        return -1;

    for (size_t i = 0; i < pixel_count; i++) {
        if (current[i] > 4095 ||
            reference[i] > 4095)
            return -1;
    }

    int total = 0;

    for (size_t i = 0; i < 88; i++) {
        total += (int)current[i] -
                 (int)reference[i];
    }

    int limit = total / 88 + 64;

    unsigned int count = 0;

    for (size_t i = 88;
         i < MA_FRAME_PIXELS; i++) {

        int difference =
            (int)current[i] -
            (int)reference[i];

        if (difference > limit)
            count++;
    }

    if (threshold)
        *threshold = limit;

    if (coverage)
        *coverage = count;

    return count * 100 >= 201344 ? 1 : 0;
}

int ma_image_metric(
    const uint16_t *pixels,
    size_t pixel_count)
{
    if (!pixels ||
        pixel_count != MA_FRAME_PIXELS)
        return -1;

    for (size_t i = 0; i < pixel_count; i++) {
        if (pixels[i] > 4095)
            return -1;
    }

    int total = 0;

    for (size_t y = 5; y < 85; y++) {

        int row_sum = 0;

        for (size_t x = 4; x < 84; x++) {

            int p = pixels[y * 88 + x];

            row_sum += 16777216 / (16383 - p);
        }

        total += row_sum / 80;
    }

    return total;
}

#include <string.h>
#include <limits.h>
#include <stdlib.h>

static int32_t wrap32(uint32_t value)
{
    if (value <= INT32_MAX)
        return (int32_t)value;

    return (int32_t)(
        (int64_t)value - INT64_C(4294967296));
}

static int16_t wrap16(int32_t value)
{
    uint16_t v = (uint16_t)value;

    if (v <= INT16_MAX)
        return (int16_t)v;

    return (int16_t)((int32_t)v - 65536);
}

/* Equivalent to Python's signed right shift. */
static int32_t floor_div(int32_t a, int32_t b)
{
    int32_t q = a / b;

    if (a < 0 && a % b != 0)
        q--;

    return q;
}

static void nonlinear(
    const uint16_t *current,
    const uint16_t *reference,
    int16_t *image)
{
    for (size_t i = 0;
         i < MA_PROCESSED_SIZE; i++) {

        int32_t a = 1024 - current[i];
        int32_t b = 1024 - reference[i];

        if (a <= 0 || b <= 0) {
            image[i] = 0;
            continue;
        }

        int32_t numerator = wrap32(
            (uint32_t)(b - a) *
            UINT32_C(2097152));

        int32_t value = numerator / (a * b);

        if (value > 32767)
            value = 32767;

        image[i] = wrap16(value);
    }
}

static void remove_stripes(int16_t *image)
{
    int32_t sums[88] = {0};
    int32_t smooth[88];
    int32_t temp[88];

    for (int y = 0; y < 88; y++) {
        for (int x = 0; x < 88; x++)
            sums[x] += image[y * 88 + x];
    }

    memcpy(smooth, sums, sizeof sums);

    for (int iteration = 0;
         iteration < 3; iteration++) {

        temp[0] = floor_div(
            smooth[0] + smooth[1], 2);

        for (int x = 1; x < 87; x++) {

            temp[x] = floor_div(
                smooth[x - 1] +
                2 * smooth[x] +
                smooth[x + 1], 4);
        }

        temp[87] = floor_div(
            smooth[86] + smooth[87], 2);

        memcpy(smooth, temp, sizeof smooth);
    }

    for (int y = 0; y < 88; y++) {
        for (int x = 0; x < 88; x++) {

            int32_t correction =
                (sums[x] - smooth[x]) / 88;

            int32_t value =
                image[y * 88 + x] - correction;

            if (value > 32767)
                value = 32767;

            image[y * 88 + x] = wrap16(value);
        }
    }
}

int ma_image_process(
    const uint16_t *current,
    const uint16_t *reference,
    size_t pixel_count,
    uint8_t *output,
    size_t output_capacity)
{
    if (!current || !reference || !output ||
        pixel_count != MA_FRAME_PIXELS ||
        output_capacity < MA_PROCESSED_SIZE)
        return -1;

    for (size_t i = 0; i < pixel_count; i++) {

        if (current[i] > 4095 ||
            reference[i] > 4095)
            return -1;
    }

    int32_t total = 0;

    for (int i = 0; i < 88; i++)
        total += (int32_t)current[i] -
                 (int32_t)reference[i];

    int32_t threshold = total / 88 + 64;

    int16_t image[MA_PROCESSED_SIZE];

    /* Skip the first row. */
    nonlinear(current + 88,
              reference + 88, image);

    remove_stripes(image);

    int32_t means[121];
    int32_t deviations[121];
    uint8_t mask[121];

    for (int by = 0; by < 11; by++) {
        for (int bx = 0; bx < 11; bx++) {

            int block = by * 11 + bx;

            int32_t sum = 0;
            int32_t difference = 0;

            for (int y = by * 8;
                 y < by * 8 + 8; y++) {

                for (int x = bx * 8;
                     x < bx * 8 + 8; x++) {

                    int index = y * 88 + x;

                    sum += image[index];

                    difference +=
                        (int32_t)current[index] -
                        (int32_t)reference[index];
                }
            }

            int32_t mean = floor_div(sum, 64);
            int32_t deviation = 0;

            for (int y = by * 8;
                 y < by * 8 + 8; y++) {

                for (int x = bx * 8;
                     x < bx * 8 + 8; x++) {

                    deviation += abs(
                        image[y * 88 + x] - mean);
                }
            }

            means[block] = mean;

            deviations[block] =
                floor_div(deviation, 32);

            mask[block] =
                difference <= threshold * 64;
        }
    }

    int32_t lo = INT32_MAX;
    int32_t hi = -INT32_MAX;

    for (int by = 1; by < 8; by++) {
        for (int bx = 1; bx < 8; bx++) {

            int valid = 1;

            for (int dy = -1; dy <= 1; dy++) {
                for (int dx = -1; dx <= 1; dx++) {

                    int index =
                        (by + dy) * 11 + bx + dx;

                    if (mask[index])
                        valid = 0;
                }
            }

            if (!valid)
                continue;

            int index = by * 11 + bx;

            int32_t low =
                means[index] - deviations[index];

            int32_t high =
                means[index] + deviations[index];

            if (low < lo)
                lo = low;

            if (high > hi)
                hi = high;
        }
    }

    if (hi <= lo) {
        memset(output, 0, MA_PROCESSED_SIZE);
        return 0;
    }

    for (size_t i = 0;
         i < MA_PROCESSED_SIZE; i++) {

        int32_t numerator = wrap32(
            (uint32_t)(image[i] - lo) *
            UINT32_C(65536));

        int32_t value = floor_div(
            numerator / (hi - lo), 256);

        if (value < 0)
            value = 0;

        if (value > 255)
            value = 255;

        output[i] = (uint8_t)value;
    }

    return 0;
}
