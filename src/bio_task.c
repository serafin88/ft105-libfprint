/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include "bio_task.h"

typedef struct {
    BioTaskFunc function;
    gpointer data;
    GDestroyNotify destroy;
} BioTaskData;

static void bio_task_data_free(gpointer pointer)
{
    BioTaskData *job = pointer;

    if (job->destroy)
        job->destroy(job->data);

    g_free(job);
}

static void bio_task_thread(
    GTask *task,
    gpointer source_object,
    gpointer task_data,
    GCancellable *cancellable)
{
    (void)source_object;

    BioTaskData *job = task_data;

    if (g_task_return_error_if_cancelled(task))
        return;

    job->function(
        task,
        job->data,
        cancellable);
}

void bio_task_run(
    GObject *source,
    GCancellable *cancellable,
    BioTaskFunc function,
    gpointer data,
    GDestroyNotify destroy,
    GAsyncReadyCallback callback,
    gpointer user_data)
{
    g_return_if_fail(function != NULL);

    BioTaskData *job =
        g_new0(BioTaskData, 1);

    job->function = function;
    job->data = data;
    job->destroy = destroy;

    GTask *task = g_task_new(
        source,
        cancellable,
        callback,
        user_data);

    g_task_set_task_data(
        task,
        job,
        bio_task_data_free);

    g_task_set_return_on_cancel(
        task, FALSE);

    g_task_run_in_thread(
        task, bio_task_thread);

    g_object_unref(task);
}
