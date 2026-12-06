/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef BIO_TASK_H
#define BIO_TASK_H

#include <gio/gio.h>

typedef void (*BioTaskFunc)(
    GTask *task,
    gpointer data,
    GCancellable *cancellable
);

void bio_task_run(
    GObject *source,
    GCancellable *cancellable,
    BioTaskFunc function,
    gpointer data,
    GDestroyNotify destroy,
    GAsyncReadyCallback callback,
    gpointer user_data
);

#endif
