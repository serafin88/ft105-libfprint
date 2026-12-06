/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

#include "ma_engine.h"

static uint8_t image[MA_IMAGE_SIZE];
static uint8_t template_data[MA_TEMPLATE_SIZE];

static FILE *protocol;

static int send_result(int result)
{
    uint32_t v = (uint32_t)result;

    uint8_t reply[4] = {
        v & 255,
        (v >> 8) & 255,
        (v >> 16) & 255,
        (v >> 24) & 255
    };

    return fwrite(reply, 1, sizeof reply, protocol)
        == sizeof reply ? 0 : -1;
}

static int read_exact(void *buffer, size_t size)
{
    return fread(buffer, 1, size, stdin)
        == size ? 0 : -1;
}

int main(int argc, char **argv)
{
    if (argc != 2 || geteuid() == 0) {
        fprintf(stderr,
            "Usage as non-root: %s DLL\n", argv[0]);
        return 1;
    }

    /*
     * Keep protocol output separate from
     * all diagnostic messages and DLL logs.
     */
    int protocol_fd = dup(STDOUT_FILENO);

    if (protocol_fd < 0)
        return 2;

    protocol = fdopen(protocol_fd, "wb");

    if (!protocol) {
        close(protocol_fd);
        return 2;
    }

    if (dup2(STDERR_FILENO, STDOUT_FILENO) < 0) {
        fclose(protocol);
        return 2;
    }

    if (ma_engine_open(argv[1]) != MA_OK) {
        fclose(protocol);
        return 3;
    }

    int exit_code = 0;

    for (;;) {

        int cmd = fgetc(stdin);

        if (cmd == EOF)
            break;

        int rc = MA_ERROR;
        size_t size = 0;

        switch (cmd) {

        case 'H':
            rc = MA_OK;
            break;

        case 'B':
            rc = ma_engine_enroll_begin();
            break;

        case 'A':
            if (read_exact(image, sizeof image) != 0)
                goto protocol_error;

            rc = ma_engine_enroll_add(
                image, sizeof image);
            break;

        case 'F':
            rc = ma_engine_enroll_finish(
                template_data,
                sizeof template_data,
                &size);

            if (rc == MA_OK &&
                size != MA_TEMPLATE_SIZE)
                goto protocol_error;

            break;

        case 'C':
            rc = ma_engine_enroll_cancel();
            break;

        case 'V':
            if (read_exact(image, sizeof image) != 0 ||
                read_exact(template_data,
                           sizeof template_data) != 0)
                goto protocol_error;

            rc = ma_engine_verify(
                image, sizeof image,
                template_data, sizeof template_data);
            break;

        case 'Q':
            if (send_result(MA_OK) != 0 ||
                fflush(protocol) != 0)
                goto protocol_error;

            goto cleanup;

        default:
            goto protocol_error;
        }

        if (send_result(rc) != 0)
            goto protocol_error;

        if (cmd == 'F' && rc == MA_OK) {
            if (fwrite(template_data, 1, size, protocol)
                != size)
                goto protocol_error;
        }

        if (fflush(protocol) != 0)
            goto protocol_error;

        memset(image, 0, sizeof image);
        memset(template_data, 0, sizeof template_data);
    }

    if (ferror(stdin))
        goto protocol_error;

    goto cleanup;

protocol_error:
    fprintf(stderr, "[worker] Protocol error\n");
    exit_code = 4;

cleanup:
    ma_engine_close();

    memset(image, 0, sizeof image);
    memset(template_data, 0, sizeof template_data);

    fclose(protocol);

    return exit_code;
}
