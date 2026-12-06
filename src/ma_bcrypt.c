/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "ma_crypto.h"

#define MS __attribute__((ms_abi))

#define STATUS_SUCCESS           0x00000000u
#define STATUS_INVALID_PARAMETER 0xC000000Du
#define STATUS_NO_MEMORY         0xC0000017u
#define STATUS_BUFFER_TOO_SMALL  0xC0000023u
#define STATUS_NOT_SUPPORTED     0xC00000BBu

typedef struct {
    char algorithm[8];
    uint32_t digest_size;
} MaAlgorithm;

static int wide_equals(const uint16_t *wide,
                       const char *ascii)
{
    if (!wide || !ascii)
        return 0;

    while (*wide && *ascii) {
        if (*wide != (unsigned char)*ascii)
            return 0;

        wide++;
        ascii++;
    }

    return *wide == 0 && *ascii == 0;
}

uint32_t MS ma_BCryptOpenAlgorithmProvider(
    void **handle,
    const uint16_t *algorithm,
    const uint16_t *implementation,
    uint32_t flags)
{
    if (!handle)
        return STATUS_INVALID_PARAMETER;

    *handle = NULL;

    if (!algorithm)
        return STATUS_INVALID_PARAMETER;

    if (flags || implementation)
        return STATUS_NOT_SUPPORTED;

    MaAlgorithm *alg = calloc(1, sizeof(*alg));

    if (!alg)
        return STATUS_NO_MEMORY;

    if (wide_equals(algorithm, "SHA1")) {
        strcpy(alg->algorithm, "SHA1");
        alg->digest_size = 20;
    } else if (wide_equals(algorithm, "SHA256")) {
        strcpy(alg->algorithm, "SHA256");
        alg->digest_size = 32;
    } else {
        free(alg);
        return STATUS_NOT_SUPPORTED;
    }

    *handle = alg;

    return STATUS_SUCCESS;
}

uint32_t MS ma_BCryptGetProperty(
    void *handle,
    const uint16_t *property,
    unsigned char *output,
    uint32_t capacity,
    uint32_t *result_size,
    uint32_t flags)
{
    if (!handle || !property || !result_size)
        return STATUS_INVALID_PARAMETER;

    *result_size = 0;

    if (flags)
        return STATUS_NOT_SUPPORTED;

    MaAlgorithm *alg = handle;
    uint32_t value;

    if (wide_equals(property, "HashDigestLength"))
        value = alg->digest_size;
    else if (wide_equals(property, "ObjectLength"))
        value = 256;
    else
        return STATUS_NOT_SUPPORTED;

    *result_size = sizeof(value);

    if (!output || capacity < sizeof(value))
        return STATUS_BUFFER_TOO_SMALL;

    memcpy(output, &value, sizeof(value));

    return STATUS_SUCCESS;
}

uint32_t MS ma_BCryptCloseAlgorithmProvider(
    void *handle,
    uint32_t flags)
{
    if (!handle || flags)
        return STATUS_INVALID_PARAMETER;

    free(handle);

    return STATUS_SUCCESS;
}

typedef struct {
    void *ctx;
    uint32_t digest_size;
    int finished;
    int failed;
} MaHash;

uint32_t MS ma_BCryptCreateHash(
    void *algorithm,
    void **handle,
    unsigned char *object,
    uint32_t object_size,
    unsigned char *secret,
    uint32_t secret_size,
    uint32_t flags)
{
    if (!handle)
        return STATUS_INVALID_PARAMETER;

    *handle = NULL;

    if (!algorithm || !object)
        return STATUS_INVALID_PARAMETER;

    if (object_size < 256)
        return STATUS_BUFFER_TOO_SMALL;

    if (secret || secret_size || flags)
        return STATUS_NOT_SUPPORTED;

    MaAlgorithm *alg = algorithm;
    MaHash *hash = calloc(1, sizeof(*hash));

    if (!hash)
        return STATUS_NO_MEMORY;

    hash->ctx = ma_hash_create(alg->algorithm);

    if (!hash->ctx) {
        free(hash);
        return STATUS_INVALID_PARAMETER;
    }

    hash->digest_size = alg->digest_size;
    *handle = hash;

    return STATUS_SUCCESS;
}

uint32_t MS ma_BCryptHashData(
    void *handle,
    unsigned char *input,
    uint32_t length,
    uint32_t flags)
{
    if (!handle || (!input && length))
        return STATUS_INVALID_PARAMETER;

    if (flags)
        return STATUS_NOT_SUPPORTED;

    MaHash *hash = handle;

    if (hash->finished || hash->failed)
        return STATUS_INVALID_PARAMETER;

    if (ma_hash_update(hash->ctx, input, length) != 0) {
        hash->failed = 1;
        return STATUS_INVALID_PARAMETER;
    }

    return STATUS_SUCCESS;
}

uint32_t MS ma_BCryptFinishHash(
    void *handle,
    unsigned char *output,
    uint32_t capacity,
    uint32_t flags)
{
    if (!handle || !output)
        return STATUS_INVALID_PARAMETER;

    if (flags)
        return STATUS_NOT_SUPPORTED;

    MaHash *hash = handle;

    if (hash->finished || hash->failed)
        return STATUS_INVALID_PARAMETER;

    if (capacity < hash->digest_size)
        return STATUS_BUFFER_TOO_SMALL;

    if (capacity != hash->digest_size)
        return STATUS_INVALID_PARAMETER;

    unsigned int length = 0;

    if (ma_hash_finish(hash->ctx, output,
                       capacity, &length) != 0 ||
        length != hash->digest_size) {
        hash->failed = 1;
        return STATUS_INVALID_PARAMETER;
    }

    hash->finished = 1;

    return STATUS_SUCCESS;
}

uint32_t MS ma_BCryptDestroyHash(void *handle)
{
    if (!handle)
        return STATUS_INVALID_PARAMETER;

    MaHash *hash = handle;

    ma_hash_destroy(hash->ctx);
    free(hash);

    return STATUS_SUCCESS;
}
