#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

sed -n \
    '/^uninstall_ft105_with_purge() ($/,/^)/p' \
    scripts/install-ft105.sh > "$TEMP/integration.sh"

test -s "$TEMP/integration.sh"

cat > "$TEMP/scenario.sh" <<'SCENARIO'
#!/usr/bin/env bash

set -euo pipefail

ROOT="$1"
FAIL_AT="$2"

source "$ROOT/integration.sh"

verify_manifest() {
    echo manifest >> "$ROOT/calls"

    test "$FAIL_AT" != manifest || return 1
}

validate_purge_storage() {
    echo storage >> "$ROOT/calls"

    if [ "$FAIL_AT" = storage ]; then
        return 1
    fi

    if [ "$FAIL_AT" = revalidation ] &&
       [ -e "$ROOT/uninstalled" ]; then
        return 1
    fi

    return 0
}

purge_ft105_fingerprints() {
    test "$1" = --check || return 1

    echo preflight >> "$ROOT/calls"

    test "$FAIL_AT" != preflight || return 1
}

confirm_ft105_purge() {
    echo confirmation >> "$ROOT/calls"

    test "$FAIL_AT" != cancelled || return 1
}

uninstall_ft105() (
    set -euo pipefail

    echo uninstall >> "$ROOT/calls"

    # Deliberately rely on errexit here.
    test "$FAIL_AT" != uninstall

    touch "$ROOT/uninstalled"
)

purge_ft105_offline() {
    echo purge >> "$ROOT/calls"

    test -e "$ROOT/uninstalled" || return 1

    test "$FAIL_AT" != purge || return 1

    touch "$ROOT/purged"

    test "$FAIL_AT" != restoration || return 1
}

uninstall_ft105_with_purge
SCENARIO

PASS=0
FAIL=0
TOTAL=0

test_case() {
    local NAME="$1"
    local FAILURE="$2"
    local EXPECTED="$3"
    local EXPECT_UNINSTALL="$4"
    local EXPECT_PURGE="$5"
    local EXPECT_CALLS="$6"

    local ROOT
    local RC=0
    local OK=1

    TOTAL=$((TOTAL + 1))

    ROOT="$(mktemp -d "$TEMP/case.XXXXXX")"

    cp "$TEMP/integration.sh" "$ROOT/integration.sh"

    echo
    echo "=== $NAME ==="

    bash "$TEMP/scenario.sh" "$ROOT" "$FAILURE" \
        > "$ROOT/result.log" 2>&1 || RC=$?

    test "$RC" -eq "$EXPECTED" || OK=0

    if [ "$EXPECT_UNINSTALL" -eq 1 ]; then
        test -f "$ROOT/uninstalled" || OK=0
    else
        test ! -e "$ROOT/uninstalled" || OK=0
    fi

    if [ "$EXPECT_PURGE" -eq 1 ]; then
        test -f "$ROOT/purged" || OK=0
    else
        test ! -e "$ROOT/purged" || OK=0
    fi

    test "$(paste -sd ',' "$ROOT/calls")" \
        = "$EXPECT_CALLS" || OK=0

    if [ "$EXPECTED" -eq 0 ]; then
        grep -qx 'FT105 UNINSTALL WITH PURGE: SUCCESS' \
            "$ROOT/result.log" || OK=0
    else
        if grep -qx 'FT105 UNINSTALL WITH PURGE: SUCCESS' \
            "$ROOT/result.log"; then
            OK=0
        fi
    fi

    if [ "$OK" -eq 1 ]; then
        echo "RESULT: PASS (exit=$RC)"
        PASS=$((PASS + 1))
    else
        cat "$ROOT/result.log"

        echo "=== EXECUTION ORDER ==="
        cat "$ROOT/calls"

        echo "RESULT: FAIL (exit=$RC expected=$EXPECTED)"
        FAIL=$((FAIL + 1))
    fi
}

test_case "01 COMPLETE PURGE" \
    none 0 1 1 \
    manifest,storage,preflight,confirmation,uninstall,storage,purge

test_case "02 INVALID MANIFEST" \
    manifest 1 0 0 \
    manifest

test_case "03 INVALID STORAGE" \
    storage 1 0 0 \
    manifest,storage

test_case "04 UNSAFE FINGERPRINT STORAGE" \
    preflight 1 0 0 \
    manifest,storage,preflight

test_case "05 CONFIRMATION CANCELLED" \
    cancelled 1 0 0 \
    manifest,storage,preflight,confirmation

test_case "06 UNINSTALL FAILURE" \
    uninstall 1 0 0 \
    manifest,storage,preflight,confirmation,uninstall

test_case "07 STORAGE REVALIDATION FAILURE" \
    revalidation 1 1 0 \
    manifest,storage,preflight,confirmation,uninstall,storage

test_case "08 PURGE FAILURE" \
    purge 1 1 0 \
    manifest,storage,preflight,confirmation,uninstall,storage,purge

test_case "09 SERVICE RESTORATION FAILURE" \
    restoration 1 1 1 \
    manifest,storage,preflight,confirmation,uninstall,storage,purge

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/$TOTAL"
echo "FAIL: $FAIL/$TOTAL"

test "$FAIL" -eq 0
