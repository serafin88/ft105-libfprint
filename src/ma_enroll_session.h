/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_ENROLL_SESSION_H
#define MA_ENROLL_SESSION_H

#include <gio/gio.h>
#include "ma_client.h"

typedef struct MaEnrollSession MaEnrollSession;

MaEnrollSession *ma_enroll_session_new(
    const char *worker,
    const char *dll);

int ma_enroll_session_begin(
    MaEnrollSession *session,
    GCancellable *cancellable);

int ma_enroll_session_add(
    MaEnrollSession *session,
    const uint8_t *image,
    size_t size);

int ma_enroll_session_finish(
    MaEnrollSession *session,
    uint8_t *blob,
    size_t capacity,
    size_t *size);

void ma_enroll_session_free(
    MaEnrollSession *session);

#endif
