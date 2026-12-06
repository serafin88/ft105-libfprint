/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef MA_LOADER_H
#define MA_LOADER_H

int ma_loader_open(const char *dll_path);

void *ma_loader_export(const char *name);

int ma_loader_enter(void);

int ma_loader_leave(void);

#endif
