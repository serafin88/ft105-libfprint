/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_CLIENT_H
#define MA_CLIENT_H

#include <stdint.h>
#include <stddef.h>
#include <gio/gio.h>

#include "ma_engine.h"

typedef struct MaClient MaClient;

MaClient *ma_client_open(
    const char *worker_path,
    const char *dll_path
);

MaClient *ma_client_open_cancellable(
    const char *worker_path,
    const char *dll_path,
    GCancellable *cancellable
);

/* Connect to an absolute filesystem socket path as an unprivileged user.
 * Connect and handshake share a deadline. Call off the main loop.
 * The caller is responsible for trusting the endpoint. */
MaClient *ma_client_connect_cancellable(
    const char *socket_path,
    GCancellable *cancellable
);

/* Select the transport for the current privilege level. */
gboolean ma_client_driver_config_valid(
    const char *worker_path,
    const char *dll_path);

MaClient *ma_client_open_for_driver(
    const char *worker_path,
    const char *dll_path,
    GCancellable *cancellable);

void ma_client_close(MaClient *client);

void ma_client_set_cancellable(
    MaClient *client,
    GCancellable *cancellable
);


int ma_client_enroll_begin(MaClient *client);

int ma_client_enroll_add(
    MaClient *client,
    const uint8_t *image,
    size_t size
);

int ma_client_enroll_finish(
    MaClient *client,
    uint8_t *output,
    size_t capacity,
    size_t *output_size
);

int ma_client_enroll_cancel(MaClient *client);

int ma_client_verify(
    MaClient *client,
    const uint8_t *image,
    size_t image_size,
    const uint8_t *template_data,
    size_t template_size
);

#endif
