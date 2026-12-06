/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#define _DEFAULT_SOURCE
#include <string.h>
#include "ma_enroll_session.h"

struct MaEnrollSession {
    gchar *worker;
    gchar *dll;

    MaClient *client;
    GCancellable *cancellable;

    unsigned int completed;

    gboolean started;
    gboolean active;
    gboolean failed;
};

MaEnrollSession *ma_enroll_session_new(
    const char *worker,
    const char *dll)
{
    if (!ma_client_driver_config_valid(worker, dll))
        return NULL;

    MaEnrollSession *session =
        g_new0(MaEnrollSession, 1);

    session->worker = g_strdup(worker);
    session->dll = g_strdup(dll);

    return session;
}

static gboolean is_cancelled(
    MaEnrollSession *session)
{
    return session->cancellable &&
        g_cancellable_is_cancelled(
            session->cancellable);
}

int ma_enroll_session_begin(
    MaEnrollSession *session,
    GCancellable *cancellable)
{
    if (!session ||
        session->started ||
        session->client ||
        session->failed)
        return MA_ERROR;

    session->started = TRUE;

    g_set_object(
        &session->cancellable,
        cancellable);

    if (is_cancelled(session))
        goto failed;

    session->client =
        ma_client_open_for_driver(
            session->worker,
            session->dll,
            cancellable);

    if (!session->client)
        goto failed;

    if (ma_client_enroll_begin(
            session->client) != MA_OK)
        goto failed;

    session->active = TRUE;

    if (is_cancelled(session))
        goto failed;

    return MA_OK;

failed:
    session->failed = TRUE;

    return MA_ERROR;
}

int ma_enroll_session_add(
    MaEnrollSession *session,
    const uint8_t *image,
    size_t size)
{
    if (!session ||
        !session->active ||
        session->failed ||
        !image ||
        size != MA_IMAGE_SIZE ||
        session->completed >= MA_ENROLL_SAMPLES)
        return MA_ERROR;

    if (is_cancelled(session))
        goto failed;

    int expected =
        session->completed + 1 == MA_ENROLL_SAMPLES
            ? MA_OK : MA_MORE_SAMPLES;

    int rc = ma_client_enroll_add(
        session->client,
        image, size);

    if (rc != expected ||
        is_cancelled(session))
        goto failed;

    session->completed++;

    return rc;

failed:
    session->failed = TRUE;

    return MA_ERROR;
}

int ma_enroll_session_finish(
    MaEnrollSession *session,
    uint8_t *blob,
    size_t capacity,
    size_t *size)
{
    if (!size)
        return MA_ERROR;

    *size = 0;

    if (!session ||
        !session->active ||
        session->failed ||
        !blob ||
        capacity < MA_TEMPLATE_SIZE ||
        session->completed != MA_ENROLL_SAMPLES)
        return MA_ERROR;

    if (is_cancelled(session))
        goto failed;

    int rc = ma_client_enroll_finish(
        session->client,
        blob, capacity, size);

    if (rc != MA_OK ||
        *size != MA_TEMPLATE_SIZE)
        goto failed;

    session->active = FALSE;

    if (is_cancelled(session))
        goto failed;

    return MA_OK;

failed:
    session->failed = TRUE;

    explicit_bzero(blob, MA_TEMPLATE_SIZE);

    *size = 0;

    return MA_ERROR;
}

void ma_enroll_session_free(
    MaEnrollSession *session)
{
    if (!session)
        return;

    if (session->client) {

        if (session->active &&
            !is_cancelled(session))
            ma_client_enroll_cancel(
                session->client);

        ma_client_close(session->client);
    }

    g_clear_object(&session->cancellable);

    g_free(session->worker);
    g_free(session->dll);
    g_free(session);
}
