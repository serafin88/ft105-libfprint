/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_BCRYPT_H
#define MA_BCRYPT_H

#include <stdint.h>

#define MS __attribute__((ms_abi))

uint32_t MS ma_BCryptOpenAlgorithmProvider(
    void **, const uint16_t *,
    const uint16_t *, uint32_t);

uint32_t MS ma_BCryptGetProperty(
    void *, const uint16_t *,
    unsigned char *, uint32_t,
    uint32_t *, uint32_t);

uint32_t MS ma_BCryptCloseAlgorithmProvider(
    void *, uint32_t);

uint32_t MS ma_BCryptCreateHash(
    void *, void **, unsigned char *,
    uint32_t, unsigned char *,
    uint32_t, uint32_t);

uint32_t MS ma_BCryptHashData(
    void *, unsigned char *,
    uint32_t, uint32_t);

uint32_t MS ma_BCryptFinishHash(
    void *, unsigned char *,
    uint32_t, uint32_t);

uint32_t MS ma_BCryptDestroyHash(void *);

#endif
