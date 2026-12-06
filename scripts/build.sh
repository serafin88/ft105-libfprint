#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 022

cd "$(dirname "$0")/.."

PROJECT="$PWD"
BASE="0c97a47d8ef405cd577b87058c1e89cae9d242e7"
PATCH="$PROJECT/patches/libfprint-1.94.10-ft105.patch"

UPSTREAM="$PROJECT/libfprint"
CANDIDATE="$PROJECT/release-candidate"

if [ "$EUID" -eq 0 ]; then
    echo "ERROR: Build must not run as root."
    exit 1
fi

export LC_ALL=C

echo "===== FT105 PORTABLE BUILD ====="

echo
echo "=== PLATFORM ==="

test "$(uname -s)" = Linux
test "$(uname -m)" = x86_64

echo "PLATFORM: PASS"

echo
echo "=== REQUIRED BUILD TOOLS ==="

for TOOL in \
    gcc git meson ninja pkg-config \
    python3 tar readelf ldd sha256sum appstreamcli
do
    command -v "$TOOL" >/dev/null || {
        echo "MISSING TOOL: $TOOL"
        exit 1
    }

    echo "$TOOL: OK"
done

echo
echo "=== UPSTREAM VALIDATION ==="

test "$(git -C "$UPSTREAM" \
    rev-parse 'v1.94.10^{commit}')" = "$BASE"

test -s "$PATCH"

echo "UPSTREAM BASE: PASS"

echo
echo "=== PREPARE CLEAN BUILD ENVIRONMENT ==="

if [ -e "$CANDIDATE" ] || [ -L "$CANDIDATE" ]; then
    echo "ERROR: release-candidate already exists."
    exit 1
fi

mkdir -p "$PROJECT/build"

WORK="$(mktemp -d "$PROJECT/build/portable.XXXXXX")"

SOURCE="$WORK/libfprint"
BUILD="$WORK/libfprint-build"
HEADERS="$WORK/system-include"

echo "BUILD DIRECTORY: $WORK"

mkdir -p "$SOURCE" "$HEADERS/openssl"

git -C "$UPSTREAM" archive "$BASE" |
    tar -xf - -C "$SOURCE"

(
    cd "$SOURCE"
    git apply --check "$PATCH"
    git apply "$PATCH"
)

echo "UPSTREAM PATCH: PASS"

echo
echo "=== COPY DRIVER SOURCES ==="

for FILE in \
    ft105.c \
    ma_sensor.h \
    ma_capture.h \
    ma_context.c ma_context.h \
    ma_image.c ma_image.h \
    ma_client.c ma_client.h \
    ma_engine.h \
    bio_task.c bio_task.h \
    ma_enroll_session.c ma_enroll_session.h
do
    cp "$PROJECT/src/$FILE" \
        "$SOURCE/libfprint/drivers/$FILE"

    echo "COPIED: $FILE"
done

echo
echo "=== SYSTEM OPENSSL DISCOVERY ==="

MULTIARCH="$(gcc -print-multiarch)"

export PKG_CONFIG_PATH=
export PKG_CONFIG_LIBDIR="/usr/lib/$MULTIARCH/pkgconfig:/usr/lib64/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig"

unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
unset LIBRARY_PATH LD_LIBRARY_PATH
unset CFLAGS CPPFLAGS LDFLAGS

pkg-config --atleast-version=3.0 openssl

OPENSSL_VERSION="$(pkg-config --modversion openssl)"
OPENSSL_INCLUDE="$(pkg-config --variable=includedir openssl)"
OPENSSL_LIB="$(pkg-config --variable=libdir openssl)"

echo "OpenSSL: $OPENSSL_VERSION"
echo "Headers: $OPENSSL_INCLUDE"
echo "Libraries: $OPENSSL_LIB"

test -f "$OPENSSL_LIB/libcrypto.so.3"

echo
echo "=== PREPARE OPENSSL HEADER OVERLAY ==="

for DIRECTORY in \
    "$OPENSSL_INCLUDE/openssl" \
    "$OPENSSL_INCLUDE/$MULTIARCH/openssl"
do
    if [ -d "$DIRECTORY" ]; then
        for HEADER in "$DIRECTORY"/*.h; do
            [ -f "$HEADER" ] || continue

            ln -sfn "$HEADER" \
                "$HEADERS/openssl/$(basename "$HEADER")"
        done
    fi
done

test -f "$HEADERS/openssl/evp.h"
test -f "$HEADERS/openssl/opensslv.h"

echo
echo "=== VERIFY OPENSSL HEADER AND RUNTIME ==="

cat > "$WORK/openssl-check.c" <<'C'
#include <stdio.h>
#include <openssl/opensslv.h>
#include <openssl/crypto.h>

#if OPENSSL_VERSION_MAJOR != 3
#error OpenSSL 3 headers required
#endif

int main(void)
{
    printf("Header version: %s\n", OPENSSL_VERSION_TEXT);
    printf("Runtime version: %s\n",
           OpenSSL_version(OPENSSL_VERSION));

    return OpenSSL_version_num() == OPENSSL_VERSION_NUMBER
        ? 0 : 1;
}
C

gcc \
    -I"$HEADERS" \
    "$WORK/openssl-check.c" \
    "$OPENSSL_LIB/libcrypto.so.3" \
    -o "$WORK/openssl-check"

"$WORK/openssl-check"

echo "OPENSSL VALIDATION: PASS"

echo
echo "=== BUILD WORKER ==="

gcc -O0 -g -Wall -Werror \
    -Isrc \
    -c src/ma_loader.c \
    -o "$WORK/ma_loader.o"

gcc -O0 -g -Wall -Wextra -Werror \
    -Isrc \
    -I"$HEADERS" \
    src/ma_engine_worker.c \
    src/ma_engine.c \
    "$WORK/ma_loader.o" \
    src/ma_winapi.c \
    src/ma_bcrypt.c \
    src/ma_crypto.c \
    "$OPENSSL_LIB/libcrypto.so.3" \
    -o "$WORK/ma_engine_worker"

echo "WORKER BUILD: PASS"

echo
echo "=== CONFIGURE LIBFPRINT RELEASE ==="

meson setup "$BUILD" "$SOURCE" \
    --buildtype=release \
    -Ddrivers=default \
    -Dgtk-examples=false \
    -Ddoc=false \
    -Dintrospection=true \
    -Dinstalled-tests=false \
    "-Dc_args=-I$HEADERS" \
    "-Dc_link_args=-L$OPENSSL_LIB"

echo
echo "=== BUILD LIBFPRINT RELEASE ==="

ninja -C "$BUILD"

echo "LIBFPRINT BUILD: PASS"

echo
echo "=== LIBFPRINT REGRESSION TESTS ==="

mkdir -p "$BUILD/validation-logs"

meson test -C "$BUILD" \
    --print-errorlogs \
    --suite drivers \
    --suite unit-tests

cp "$BUILD/meson-logs/testlog.txt" \
    "$BUILD/validation-logs/regression.txt"

cp "$BUILD/meson-logs/testlog.json" \
    "$BUILD/validation-logs/regression.json"

python3 - "$BUILD/validation-logs/regression.json" <<'PYTEST'
import json
import sys
from pathlib import Path

tests = [
    json.loads(line)
    for line in Path(sys.argv[1]).read_text().splitlines()
    if line.strip()
]

passed = sum(t.get("result") == "OK" for t in tests)

print(f"REGRESSION TESTS: {passed}/{len(tests)}")

if len(tests) != 29 or passed != 29:
    raise SystemExit("ERROR: Incomplete regression coverage")
PYTEST

echo
echo "=== AUTOSUSPEND HWDB TEST ==="

meson test -C "$BUILD" \
    --print-errorlogs udev-hwdb

cp "$BUILD/meson-logs/testlog.txt" \
    "$BUILD/validation-logs/hwdb.txt"

cp "$BUILD/meson-logs/testlog.json" \
    "$BUILD/validation-logs/hwdb.json"

"$BUILD/libfprint/fprint-list-udev-hwdb" \
    > "$BUILD/validation-logs/generated.hwdb"

if grep -qi 'v3274p8002' \
    "$BUILD/validation-logs/generated.hwdb"
then
    echo "ERROR: Unexpected FT105 autosuspend entry"
    exit 1
fi

echo "FT105 AUTOSUSPEND EXCLUSION: PASS"

echo
echo "=== OFFLINE APPSTREAM VALIDATION ==="

appstreamcli validate --no-net \
    "$BUILD/libfprint/org.freedesktop.libfprint.metainfo.xml" \
    2>&1 | tee "$BUILD/validation-logs/appstream.txt"

echo "APPSTREAM VALIDATION: PASS"

echo
echo "=== CREATE RELEASE CANDIDATE ==="

mkdir "$CANDIDATE"

install -m 0755 \
    "$WORK/ma_engine_worker" \
    "$CANDIDATE/ma_engine_worker"

install -m 0755 \
    "$BUILD/libfprint/libfprint-2.so.2.0.0" \
    "$CANDIDATE/libfprint-2.so.2.0.0"

(
    cd "$CANDIDATE"

    sha256sum \
        libfprint-2.so.2.0.0 \
        ma_engine_worker \
        > SHA256SUMS

    sha256sum --strict -c SHA256SUMS
)

echo
echo "=== CANDIDATE DEPENDENCIES ==="

for FILE in \
    "$CANDIDATE/libfprint-2.so.2.0.0" \
    "$CANDIDATE/ma_engine_worker"
do
    echo
    echo "--- $(basename "$FILE") ---"

    DEPS="$(ldd "$FILE")"

    echo "$DEPS"

    if grep -qi 'not found' <<< "$DEPS"; then
        echo "ERROR: Missing dependency"
        exit 1
    fi

    grep -q 'libcrypto.so.3' <<< "$DEPS"
done

echo
echo "=== RELEASE CANDIDATE SUMMARY ==="

ls -lh "$CANDIDATE"
cat "$CANDIDATE/SHA256SUMS"

echo
echo "FT105 PORTABLE BUILD: SUCCESS"
echo "Candidate directory: $CANDIDATE"
echo "Build directory: $WORK"
echo "Existing release and system installation unchanged."
