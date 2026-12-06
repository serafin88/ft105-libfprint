#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

source scripts/install-ft105.sh

TEMP="$(mktemp -d)"
trap 'command rm -rf -- "$TEMP"' EXIT

PASS=0
FAIL=0

test_case() (
    local NAME="$1"
    local TEST_FAILURE_MODE="$2"
    local RC=0
    local OK=1
    local ROOT

    ROOT="$(mktemp -d "$TEMP/case.XXXXXX")"

    STATE="$ROOT/fprint"

    mkdir -p \
        "$STATE/alice/ft105/0" \
        "$STATE/bob/ft105/0" \
        "$STATE/alice/ft9201/0"

    printf 'Template A\n' > "$STATE/alice/ft105/0/7"
    printf 'Template B\n' > "$STATE/alice/ft105/0/8"
    printf 'Template C\n' > "$STATE/bob/ft105/0/7"
    printf 'FT9201 sentinel\n' > "$STATE/alice/ft9201/0/7"

    export LC_ALL=C

    # Simulate root ownership in isolated test storage.
    validate_owned_directory() {
        test -d "$1" && test ! -L "$1"
    }

    validate_owned_file() {
        test -f "$1" && test ! -L "$1"
    }

    rm() {
        printf '%s\n' "$*" >> "$ROOT/removal.log"

        if [ "$TEST_FAILURE_MODE" = first-file ] ||
           { [ "$TEST_FAILURE_MODE" = second-file ] &&
             [ "$2" = "$STATE/alice/ft105/0/8" ]; }; then
            return 1
        fi

        command rm "$@"
    }

    rmdir() {
        printf '%s\n' "$*" >> "$ROOT/rmdir.log"

        if [ "$TEST_FAILURE_MODE" = directory ]; then
            return 1
        fi

        command rmdir "$@"
    }

    purge_ft105_fingerprints --delete \
        > "$ROOT/result.log" 2>&1 || RC=$?

    test "$RC" -eq 1 || OK=0

    grep -qx 'FT9201 sentinel' \
        "$STATE/alice/ft9201/0/7" || OK=0

    if grep -q '^FT105 FINGERPRINT PURGE: PASS$' \
        "$ROOT/result.log"; then
        OK=0
    fi

    case "$TEST_FAILURE_MODE" in
        first-file)
            test -f "$STATE/alice/ft105/0/7" || OK=0
            test -f "$STATE/alice/ft105/0/8" || OK=0
            test -f "$STATE/bob/ft105/0/7" || OK=0

            test "$(wc -l < "$ROOT/removal.log")" -eq 1 ||
                OK=0

            test ! -e "$ROOT/rmdir.log" || OK=0
            ;;

        second-file)
            test ! -e "$STATE/alice/ft105/0/7" || OK=0
            test -f "$STATE/alice/ft105/0/8" || OK=0
            test -f "$STATE/bob/ft105/0/7" || OK=0

            test "$(wc -l < "$ROOT/removal.log")" -eq 2 ||
                OK=0

            test ! -e "$ROOT/rmdir.log" || OK=0
            ;;

        directory)
            test ! -e "$STATE/alice/ft105/0/7" || OK=0
            test ! -e "$STATE/alice/ft105/0/8" || OK=0
            test ! -e "$STATE/bob/ft105/0/7" || OK=0

            test -d "$STATE/alice/ft105/0" || OK=0
            test -d "$STATE/bob/ft105/0" || OK=0

            test "$(wc -l < "$ROOT/rmdir.log")" -eq 1 ||
                OK=0
            ;;
    esac

    echo
    echo "=== $NAME ==="

    cat "$ROOT/result.log"

    if [ "$OK" -eq 1 ]; then
        echo "RESULT: PASS (exit=$RC)"
        exit 0
    fi

    echo "RESULT: FAIL (exit=$RC)"
    exit 1
)

run_case() {
    if test_case "$@"; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
    fi
}

run_case "01 FIRST TEMPLATE REMOVAL FAILURE" first-file
run_case "02 PARTIAL TEMPLATE REMOVAL FAILURE" second-file
run_case "03 DIRECTORY CLEANUP FAILURE" directory

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/3"
echo "FAIL: $FAIL/3"

test "$FAIL" -eq 0
