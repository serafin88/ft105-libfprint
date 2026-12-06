/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#include <stdint.h>
#include <stddef.h>

#define MS __attribute__((ms_abi))

extern void ma_set_last_error(uint32_t error);


#define ERROR_ACCESS_DENIED 5u
#define ERROR_INVALID_HANDLE 6u

uint32_t MS ma_RegOpenKeyExW(
    void *key,
    const uint16_t *subkey,
    uint32_t options,
    uint32_t access,
    void **result)
{
    (void)key;
    (void)subkey;
    (void)options;
    (void)access;

    if (result)
        *result = NULL;

    return ERROR_ACCESS_DENIED;
}

uint32_t MS ma_RegCreateKeyExW(
    void *key,
    const uint16_t *subkey,
    uint32_t reserved,
    uint16_t *class_name,
    uint32_t options,
    uint32_t access,
    void *security,
    void **result,
    uint32_t *disposition)
{
    (void)key;
    (void)subkey;
    (void)reserved;
    (void)class_name;
    (void)options;
    (void)access;
    (void)security;

    if (result)
        *result = NULL;

    if (disposition)
        *disposition = 0;

    return ERROR_ACCESS_DENIED;
}

uint32_t MS ma_RegQueryValueExW(
    void *key,
    const uint16_t *name,
    uint32_t *reserved,
    uint32_t *type,
    unsigned char *data,
    uint32_t *size)
{
    (void)key;
    (void)name;
    (void)reserved;
    (void)type;
    (void)data;
    (void)size;

    return ERROR_INVALID_HANDLE;
}

uint32_t MS ma_RegCloseKey(void *key)
{
    (void)key;

    return ERROR_INVALID_HANDLE;
}

int MS ma_CreateDirectoryW(
    const uint16_t *path, void *security)
{
    ma_set_last_error(5);
    (void)path;
    (void)security;
    return 0;
}

void *MS ma_FindFirstFileExW(
    const uint16_t *path,
    int info_level,
    void *data,
    int search_op,
    void *filter,
    uint32_t flags)
{
    ma_set_last_error(5);
    (void)path;
    (void)info_level;
    (void)data;
    (void)search_op;
    (void)filter;
    (void)flags;
    return (void *)(intptr_t)-1;
}

int MS ma_FindNextFileW(
    void *handle, void *data)
{
    ma_set_last_error(6);
    (void)handle;
    (void)data;
    return 0;
}

int MS ma_GetFileAttributesExW(
    const uint16_t *path,
    int info_level,
    void *data)
{
    ma_set_last_error(5);
    (void)path;
    (void)info_level;
    (void)data;
    return 0;
}

int MS ma_GetFileSizeEx(
    void *handle, int64_t *size)
{
    ma_set_last_error(6);
    (void)handle;
    if (size)
        *size = 0;
    return 0;
}

int MS ma_ReadFile(
    void *handle,
    void *buffer,
    uint32_t length,
    uint32_t *received,
    void *overlapped)
{
    ma_set_last_error(6);
    (void)handle;
    (void)buffer;
    (void)length;
    (void)overlapped;

    if (received)
        *received = 0;

    return 0;
}

int MS ma_SetEndOfFile(void *handle)
{
    ma_set_last_error(6);
    (void)handle;
    return 0;
}

#include <time.h>
#include <string.h>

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

_Static_assert(sizeof(MaSystemTime) == 16,
               "Invalid SYSTEMTIME size");

void MS ma_GetLocalTime(MaSystemTime *out)
{
    if (!out)
        return;

    memset(out, 0, sizeof(*out));

    struct timespec ts;
    struct tm local;

    if (clock_gettime(CLOCK_REALTIME, &ts) != 0)
        return;

    if (!localtime_r(&ts.tv_sec, &local))
        return;

    out->year = local.tm_year + 1900;
    out->month = local.tm_mon + 1;
    out->day_of_week = local.tm_wday;
    out->day = local.tm_mday;
    out->hour = local.tm_hour;
    out->minute = local.tm_min;
    out->second = local.tm_sec;
    out->milliseconds = ts.tv_nsec / 1000000;
}

uint32_t MS ma_GetTimeZoneInformation(void *out)
{
    ma_set_last_error(120);
    (void)out;
    return UINT32_MAX;
}

int MS ma_CompareStringW(
    uint32_t locale,
    uint32_t flags,
    const uint16_t *a,
    int a_length,
    const uint16_t *b,
    int b_length)
{
    ma_set_last_error(120);
    (void)locale;
    (void)flags;
    (void)a;
    (void)a_length;
    (void)b;
    (void)b_length;

    return 0;
}

int MS ma_ReadConsoleW(
    void *handle,
    void *buffer,
    uint32_t length,
    uint32_t *received,
    void *control)
{
    ma_set_last_error(6);
    (void)handle;
    (void)buffer;
    (void)length;
    (void)control;

    if (received)
        *received = 0;

    return 0;
}

int MS ma_SetEnvironmentVariableW(
    const uint16_t *name,
    const uint16_t *value)
{
    ma_set_last_error(5);
    (void)name;
    (void)value;

    return 0;
}
