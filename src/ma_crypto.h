/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_CRYPTO_H
#define MA_CRYPTO_H

#include <stddef.h>

int ma_digest(const char *algorithm,
              const void *data,
              size_t length,
              unsigned char *output,
              unsigned int *output_length);


void *ma_hash_create(const char *algorithm);

int ma_hash_update(void *ctx,
                   const void *data,
                   size_t length);

int ma_hash_finish(void *ctx,
                   unsigned char *output,
                   size_t capacity,
                   unsigned int *length);

void ma_hash_destroy(void *ctx);

#endif
