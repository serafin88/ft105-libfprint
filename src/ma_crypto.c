/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <openssl/evp.h>

int ma_digest(const char *algorithm,
              const void *data,
              size_t length,
              unsigned char *output,
              unsigned int *output_length)
{
    const EVP_MD *md = NULL;

    if (!algorithm || !output || !output_length)
        return -1;

    if (!data && length)
        return -1;

    *output_length = 0;

    if (strcmp(algorithm, "SHA1") == 0)
        md = EVP_sha1();
    else if (strcmp(algorithm, "SHA256") == 0)
        md = EVP_sha256();
    else
        return -1;

    EVP_MD_CTX *ctx = EVP_MD_CTX_new();

    if (!ctx)
        return -1;

    int ok =
        EVP_DigestInit_ex(ctx, md, NULL) == 1 &&
        EVP_DigestUpdate(ctx, data, length) == 1 &&
        EVP_DigestFinal_ex(ctx, output,
                           output_length) == 1;

    EVP_MD_CTX_free(ctx);

    return ok ? 0 : -1;
}

void *ma_hash_create(const char *algorithm)
{
    const EVP_MD *md = NULL;

    if (!algorithm)
        return NULL;

    if (strcmp(algorithm, "SHA1") == 0)
        md = EVP_sha1();
    else if (strcmp(algorithm, "SHA256") == 0)
        md = EVP_sha256();
    else
        return NULL;

    EVP_MD_CTX *ctx = EVP_MD_CTX_new();

    if (!ctx)
        return NULL;

    if (EVP_DigestInit_ex(ctx, md, NULL) != 1) {
        EVP_MD_CTX_free(ctx);
        return NULL;
    }

    return ctx;
}

int ma_hash_update(void *ctx,
                   const void *data,
                   size_t length)
{
    if (!ctx || (!data && length))
        return -1;

    return EVP_DigestUpdate(ctx, data, length)
           == 1 ? 0 : -1;
}

int ma_hash_finish(void *ctx,
                   unsigned char *output,
                   size_t capacity,
                   unsigned int *length)
{
    if (!ctx || !output || !length)
        return -1;

    *length = 0;

    int size = EVP_MD_CTX_get_size(ctx);

    if (size <= 0 || capacity < (size_t)size)
        return -1;

    return EVP_DigestFinal_ex(ctx, output, length)
           == 1 ? 0 : -1;
}

void ma_hash_destroy(void *ctx)
{
    EVP_MD_CTX_free(ctx);
}
