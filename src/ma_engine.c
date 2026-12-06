/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include "ma_engine.h"
#include "ma_loader.h"

#include <stdio.h>
#include <string.h>

#define MS __attribute__((ms_abi))

static uint64_t pipeline[128];
static void *engine_iface;
static int engine_opened;
static int engine_failed;
static int enroll_active;
static unsigned int enroll_count;

typedef uint32_t (MS *QueryFn)(void **);
typedef uint32_t (MS *AttachFn)(void *);
typedef uint32_t (MS *DetachFn)(void *);

int ma_engine_open(const char *dll_path)
{
    if (engine_opened || engine_failed)
        return MA_ERROR;

    if (ma_loader_open(dll_path) != 0)
        return MA_ERROR;

    QueryFn Query =
        ma_loader_export("WbioQueryEngineInterface");

    if (!Query)
        return MA_ERROR;

    engine_iface = NULL;

    if (ma_loader_enter() != 0)
        return MA_ERROR;

    uint32_t hr = Query(&engine_iface);

    if (ma_loader_leave() != 0) {
        engine_failed = 1;
        return MA_ERROR;
    }

    if (hr != 0 || !engine_iface)
        return MA_ERROR;

    AttachFn Attach =
        *(AttachFn *)((uint8_t *)engine_iface + 0x20);

    if (!Attach)
        return MA_ERROR;

    memset(pipeline, 0, sizeof pipeline);

    pipeline[1] = UINT64_MAX;

    if (ma_loader_enter() != 0)
        return MA_ERROR;

    hr = Attach(pipeline);

    if (ma_loader_leave() != 0) {
        engine_failed = 1;
        return MA_ERROR;
    }

    if (hr != 0 || !pipeline[7]) {
        engine_failed = 1;
        return MA_ERROR;
    }

    engine_opened = 1;

    fprintf(stderr, "[ma_engine] Open: SUCCESS\n");

    return MA_OK;
}

void ma_engine_close(void)
{
    if (!engine_opened || engine_failed)
        return;

    if (enroll_active &&
        ma_engine_enroll_cancel() != MA_OK) {
        engine_failed = 1;
        return;
    }

    DetachFn Detach =
        *(DetachFn *)((uint8_t *)engine_iface + 0x28);

    if (!Detach || ma_loader_enter() != 0) {
        engine_failed = 1;
        return;
    }

    uint32_t hr = Detach(pipeline);

    if (ma_loader_leave() != 0 ||
        hr != 0 || pipeline[7]) {

        engine_failed = 1;

        fprintf(stderr,
            "[ma_engine] Close: ERROR\n");

        return;
    }

    memset(pipeline, 0, sizeof pipeline);

    engine_iface = NULL;
    engine_opened = 0;

    fprintf(stderr, "[ma_engine] Close: SUCCESS\n");
}

typedef uint32_t (MS *EnrollFn)(void *);

typedef uint32_t (MS *EnrollStatusFn)(
    void *, uint32_t *
);

typedef uint32_t (MS *AcceptFn)(
    void *, void *, uint64_t,
    uint8_t, uint32_t *
);

int ma_engine_enroll_begin(void)
{
    if (!engine_opened || engine_failed ||
        enroll_active)
        return MA_ERROR;

    EnrollFn Create =
        *(EnrollFn *)((uint8_t *)engine_iface + 0x80);

    if (!Create || ma_loader_enter() != 0)
        return MA_ERROR;

    uint32_t hr = Create(pipeline);

    if (ma_loader_leave() != 0) {
        engine_failed = 1;
        return MA_ERROR;
    }

    if (hr != 0)
        return MA_ERROR;

    enroll_active = 1;
    enroll_count = 0;

    return MA_OK;
}

int ma_engine_enroll_add(
    const uint8_t *image,
    size_t image_size)
{
    if (!engine_opened || engine_failed ||
        !enroll_active || !image ||
        image_size != MA_IMAGE_SIZE ||
        enroll_count >= MA_ENROLL_SAMPLES)
        return MA_ERROR;

    AcceptFn Accept =
        *(AcceptFn *)((uint8_t *)engine_iface + 0x60);

    EnrollStatusFn Update =
        *(EnrollStatusFn *)(
            (uint8_t *)engine_iface + 0x88);

    EnrollStatusFn Status =
        *(EnrollStatusFn *)(
            (uint8_t *)engine_iface + 0x90);

    if (!Accept || !Update || !Status)
        return MA_ERROR;

    uint8_t sample[0x40 + 12 + MA_IMAGE_SIZE] = {0};

    uint32_t offset = 0x40;
    uint32_t header[3] = {88, 88, 1};

    memcpy(sample + 0x14, &offset, 4);
    memcpy(sample + offset, header, 12);
    memcpy(sample + offset + 12,
           image, MA_IMAGE_SIZE);

    if (ma_loader_enter() != 0)
        return MA_ERROR;

    uint32_t reject = UINT32_MAX;
    uint32_t hr = Accept(
        pipeline, sample, sizeof sample, 4, &reject);

    uint32_t update = UINT32_MAX;
    uint32_t status = UINT32_MAX;
    uint32_t count = 0;

    if (hr == 0) {
        update = Update(pipeline, &reject);
        status = Status(pipeline, &reject);

        memcpy(&count,
            (uint8_t *)(uintptr_t)pipeline[7] + 0x47c,
            sizeof count);
    }

    if (ma_loader_leave() != 0) {
        engine_failed = 1;
        return MA_ERROR;
    }

    if (hr != 0)
        return MA_ERROR;

    uint32_t expected =
        count == MA_ENROLL_SAMPLES ? 0 : 0x00090001;

    if (count != enroll_count + 1 ||
        update != expected ||
        status != expected) {
        engine_failed = 1;
        return MA_ERROR;
    }

    enroll_count = count;

    fprintf(stderr,
        "[ma_engine] Enrollment: %u/%d\n",
        enroll_count, MA_ENROLL_SAMPLES);

    return enroll_count == MA_ENROLL_SAMPLES
        ? MA_OK : MA_MORE_SAMPLES;
}

int ma_engine_enroll_cancel(void)
{
    if (!engine_opened || engine_failed ||
        !enroll_active)
        return MA_ERROR;

    EnrollFn Discard =
        *(EnrollFn *)(
            (uint8_t *)engine_iface + 0xb0);

    if (!Discard || ma_loader_enter() != 0)
        return MA_ERROR;

    uint32_t hr = Discard(pipeline);

    if (ma_loader_leave() != 0 || hr != 0) {
        engine_failed = 1;
        return MA_ERROR;
    }

    enroll_active = 0;
    enroll_count = 0;

    return MA_OK;
}

typedef struct {
    void *identity;
    uint8_t subfactor;
    uint8_t padding[7];
    uint32_t *index_vector;
    uint64_t index_count;
    uint8_t *template_blob;
    uint64_t template_size;
    void *payload;
    uint64_t payload_size;
} MaStorageRecord;

_Static_assert(sizeof(MaStorageRecord) == 64,
               "Invalid storage record size");

_Static_assert(
    offsetof(MaStorageRecord, template_blob) == 0x20,
    "Invalid template offset"
);

static uint32_t ma_identity[19] = {
    2, 0x12345678, 0x11223344,
    0x55667788, 0x99aabbcc
};

static uint64_t storage_vtable[32];

static uint8_t commit_template[MA_TEMPLATE_SIZE];

static int commit_active;
static int commit_received;

static uint32_t MS ma_storage_add(
    void *pipe,
    MaStorageRecord *record)
{
    if (pipe != pipeline ||
        !commit_active || commit_received)
        return 0x80070057u;

    if (!record || !record->identity ||
        !record->template_blob)
        return 0x80004003u;

    if (record->template_size != MA_TEMPLATE_SIZE ||
        record->subfactor != 2 ||
        record->payload != NULL ||
        record->payload_size != 0)
        return 0x80070057u;

    if (memcmp(record->identity, ma_identity,
               sizeof ma_identity) != 0)
        return 0x80070057u;

    uint32_t count;

    memcpy(&count, record->template_blob,
           sizeof count);

    if (count != MA_ENROLL_SAMPLES)
        return 0x80070057u;

    memcpy(commit_template,
           record->template_blob,
           MA_TEMPLATE_SIZE);

    commit_received = 1;

    return 0;
}

typedef uint32_t (MS *CommitFn)(
    void *, void *, uint8_t, void *, uint64_t
);

int ma_engine_enroll_finish(
    uint8_t *output,
    size_t output_capacity,
    size_t *output_size)
{
    if (!output_size)
        return MA_ERROR;

    *output_size = 0;

    if (!engine_opened || engine_failed ||
        !enroll_active ||
        enroll_count != MA_ENROLL_SAMPLES ||
        !output ||
        output_capacity < MA_TEMPLATE_SIZE)
        return MA_ERROR;

    CommitFn Commit =
        *(CommitFn *)(
            (uint8_t *)engine_iface + 0xa8);

    if (!Commit)
        return MA_ERROR;

    memset(storage_vtable, 0,
           sizeof storage_vtable);

    storage_vtable[0x68 / 8] =
        (uint64_t)(uintptr_t)ma_storage_add;

    pipeline[5] =
        (uint64_t)(uintptr_t)storage_vtable;

    memset(commit_template, 0,
           sizeof commit_template);

    commit_received = 0;

    if (ma_loader_enter() != 0)
        return MA_ERROR;

    commit_active = 1;

    uint32_t hr = Commit(
        pipeline, ma_identity, 2, NULL, 0);

    commit_active = 0;

    int leave_result = ma_loader_leave();

    enroll_active = 0;
    enroll_count = 0;

    if (leave_result != 0 ||
        hr != 0 || !commit_received) {

        engine_failed = 1;

        memset(commit_template, 0,
               sizeof commit_template);

        commit_received = 0;

        fprintf(stderr,
            "[ma_engine] Commit failed: 0x%08x\n",
            hr);

        return MA_ERROR;
    }

    memcpy(output, commit_template,
           MA_TEMPLATE_SIZE);

    *output_size = MA_TEMPLATE_SIZE;

    memset(commit_template, 0,
           sizeof commit_template);

    commit_received = 0;

    fprintf(stderr,
        "[ma_engine] Template exported: %zu bytes\n",
        *output_size);

    return MA_OK;
}

static uint8_t verify_template[MA_TEMPLATE_SIZE];

static int verify_active;
static int verify_selected;
static int verify_positioned;
static int verify_record_read;

static uint32_t MS ma_storage_query(
    void *pipe,
    void *identity,
    uint8_t subfactor)
{
    verify_selected = 0;
    verify_positioned = 0;

    if (pipe != pipeline || !verify_active)
        return 0x80070057u;

    if (!identity)
        return 0x80004003u;

    if (subfactor != 2 ||
        memcmp(identity, ma_identity,
               sizeof ma_identity) != 0)
        return 0x8009801fu;

    verify_selected = 1;

    return 0;
}

static uint32_t MS ma_storage_first(void *pipe)
{
    verify_positioned = 0;

    if (pipe != pipeline ||
        !verify_active || !verify_selected)
        return 0x8009801fu;

    verify_positioned = 1;

    return 0;
}

static uint32_t MS ma_storage_current(
    void *pipe,
    MaStorageRecord *record)
{
    if (!record)
        return 0x80004003u;

    memset(record, 0, sizeof *record);

    if (pipe != pipeline ||
        !verify_active ||
        !verify_selected ||
        !verify_positioned)
        return 0x8009801fu;

    uint32_t count;

    memcpy(&count, verify_template, sizeof count);

    if (count != MA_ENROLL_SAMPLES)
        return 0x80070057u;

    record->identity = ma_identity;
    record->subfactor = 2;
    record->template_blob = verify_template;
    record->template_size = MA_TEMPLATE_SIZE;

    verify_record_read = 1;

    return 0;
}

typedef uint32_t (MS *VerifyFn)(
    void *, void *, uint8_t, uint8_t *,
    uint64_t *, void **,
    uint64_t *, void **,
    uint32_t *
);

int ma_engine_verify(
    const uint8_t *image,
    size_t image_size,
    const uint8_t *template_data,
    size_t template_size)
{
    if (!engine_opened || engine_failed ||
        enroll_active || verify_active ||
        !image || !template_data ||
        image_size != MA_IMAGE_SIZE ||
        template_size != MA_TEMPLATE_SIZE)
        return MA_VERIFY_ERROR;

    uint32_t count;

    memcpy(&count, template_data, sizeof count);

    if (count != MA_ENROLL_SAMPLES)
        return MA_VERIFY_ERROR;

    AcceptFn Accept =
        *(AcceptFn *)(
            (uint8_t *)engine_iface + 0x60);

    VerifyFn Verify =
        *(VerifyFn *)(
            (uint8_t *)engine_iface + 0x70);

    if (!Accept || !Verify)
        return MA_VERIFY_ERROR;

    uint8_t sample[0x40 + 12 + MA_IMAGE_SIZE] = {0};

    uint32_t offset = 0x40;
    uint32_t header[3] = {88, 88, 1};

    memcpy(sample + 0x14, &offset, 4);
    memcpy(sample + offset, header, 12);
    memcpy(sample + offset + 12,
           image, MA_IMAGE_SIZE);

    if (ma_loader_enter() != 0)
        return MA_VERIFY_ERROR;

    memcpy(verify_template,
           template_data, MA_TEMPLATE_SIZE);

    memset(storage_vtable, 0,
           sizeof storage_vtable);

    storage_vtable[0x78 / 8] =
        (uint64_t)(uintptr_t)ma_storage_query;

    storage_vtable[0x90 / 8] =
        (uint64_t)(uintptr_t)ma_storage_first;

    storage_vtable[0xa0 / 8] =
        (uint64_t)(uintptr_t)ma_storage_current;

    pipeline[5] =
        (uint64_t)(uintptr_t)storage_vtable;

    verify_active = 1;
    verify_selected = 0;
    verify_positioned = 0;
    verify_record_read = 0;

    uint8_t match = 0;
    uint32_t reject = UINT32_MAX;

    uint64_t payload_size = 0;
    uint64_t hash_size = 0;

    void *payload = NULL;
    void *hash = NULL;

    uint32_t hr = Accept(
        pipeline, sample, sizeof sample, 1, &reject);

    int accepted = hr == 0;

    if (accepted) {
        reject = UINT32_MAX;

        hr = Verify(
            pipeline, ma_identity, 2, &match,
            &payload_size, &payload,
            &hash_size, &hash, &reject);
    }

    int record_read = verify_record_read;

    verify_active = 0;
    verify_selected = 0;
    verify_positioned = 0;
    verify_record_read = 0;

    int leave_result = ma_loader_leave();

    pipeline[5] = 0;

    memset(verify_template, 0,
           sizeof verify_template);

    if (leave_result != 0) {
        engine_failed = 1;
        return MA_VERIFY_ERROR;
    }

    fprintf(stderr,
        "[ma_engine] Verify: hr=0x%08x "
        "match=%u reject=%u\n",
        hr, match, reject);

    if (!accepted || !record_read)
        return MA_VERIFY_ERROR;

    if (hr == 0 && match == 1)
        return MA_MATCH;

    if (hr == 0x80098005u && match == 0)
        return MA_NO_MATCH;

    return MA_VERIFY_ERROR;
}
