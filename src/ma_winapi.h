/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_WINAPI_H
#define MA_WINAPI_H
#include <stdint.h>
#define MS __attribute__((ms_abi))

typedef struct {
    uint16_t year;
    uint16_t month;
    uint16_t day_of_week;
    uint16_t day;
    uint16_t hour;
    uint16_t minute;
    uint16_t second;
    uint16_t milliseconds;
} MaSystemTime;

uint32_t MS ma_RegOpenKeyExW(
    void *key,
    const uint16_t *subkey,
    uint32_t options,
    uint32_t access,
    void **result);

uint32_t MS ma_RegCreateKeyExW(
    void *key,
    const uint16_t *subkey,
    uint32_t reserved,
    uint16_t *class_name,
    uint32_t options,
    uint32_t access,
    void *security,
    void **result,
    uint32_t *disposition);

uint32_t MS ma_RegQueryValueExW(
    void *key,
    const uint16_t *name,
    uint32_t *reserved,
    uint32_t *type,
    unsigned char *data,
    uint32_t *size);

uint32_t MS ma_RegCloseKey(void *key);

int MS ma_CreateDirectoryW(
    const uint16_t *path, void *security);

void *MS ma_FindFirstFileExW(
    const uint16_t *path,
    int info_level,
    void *data,
    int search_op,
    void *filter,
    uint32_t flags);

int MS ma_FindNextFileW(
    void *handle, void *data);

int MS ma_GetFileAttributesExW(
    const uint16_t *path,
    int info_level,
    void *data);

int MS ma_GetFileSizeEx(
    void *handle, int64_t *size);

int MS ma_ReadFile(
    void *handle,
    void *buffer,
    uint32_t length,
    uint32_t *received,
    void *overlapped);

int MS ma_SetEndOfFile(void *handle);

void MS ma_GetLocalTime(MaSystemTime *out);

uint32_t MS ma_GetTimeZoneInformation(void *out);

int MS ma_CompareStringW(
    uint32_t locale,
    uint32_t flags,
    const uint16_t *a,
    int a_length,
    const uint16_t *b,
    int b_length);

int MS ma_ReadConsoleW(
    void *handle,
    void *buffer,
    uint32_t length,
    uint32_t *received,
    void *control);

int MS ma_SetEnvironmentVariableW(
    const uint16_t *name,
    const uint16_t *value);

#endif
