#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

if [ "$EUID" -ne 0 ]; then
    echo "Root privileges required for ownership tests."
    exit 1
fi

source scripts/install-ft105.sh

TEMP="$(mktemp -d /var/tmp/ft105-purge-test.XXXXXX)"
trap 'rm -rf -- "$TEMP"' EXIT

PASS=0
FAIL=0
TOTAL=0

test_case() {
    local NAME="$1"
    local MODE="$2"
    local EXPECTED="$3"
    local RC=0
    local OK=1
    local CASEDIR

    TOTAL=$((TOTAL + 1))

    CASEDIR="$(mktemp -d "$TEMP/case.XXXXXX")"

    STATE="$CASEDIR/fprint"

    mkdir -m 0700 -p \
        "$STATE/alice/ft105/0" \
        "$STATE/bob/ft105/0" \
        "$STATE/alice/ft9201/0" \
        "$STATE/alice/other-driver/0"

    printf 'FT105 test template A\n' > "$STATE/alice/ft105/0/7"
    printf 'FT105 test template B\n' > "$STATE/bob/ft105/0/8"
    printf 'FT9201 sentinel\n' > "$STATE/alice/ft9201/0/7"
    printf 'Other driver sentinel\n' > "$STATE/alice/other-driver/0/7"

    printf 'External sentinel\n' > "$CASEDIR/external"

    echo
    echo "=== $NAME ==="

    case "$MODE" in
        missing)
            rm -rf -- "$STATE"
            ;;

        empty)
            rm -rf -- "$STATE/alice/ft105" "$STATE/bob/ft105"
            ;;

        driver-symlink)
            mv "$STATE/alice/ft105" "$CASEDIR/target"
            ln -s "$CASEDIR/target" "$STATE/alice/ft105"
            ;;

        device-symlink)
            mv "$STATE/alice/ft105/0" "$CASEDIR/target"
            ln -s "$CASEDIR/target" "$STATE/alice/ft105/0"
            ;;

        file-symlink)
            ln -s "$CASEDIR/external" "$STATE/alice/ft105/0/9"
            ;;

        hardlink)
            ln "$CASEDIR/external" "$STATE/alice/ft105/0/9"
            ;;

        unsafe-mode)
            chmod 0777 "$STATE/alice/ft105"
            ;;

        unsafe-owner)
            chown 65534:65534 "$STATE/alice/ft105/0/7"
            ;;

        all-fingers)
            for FINGER in {1..9} a; do
                printf 'FT105 test template\\n' \
                    > "$STATE/alice/ft105/0/$FINGER"
            done
            ;;

        invalid-zero)
            touch "$STATE/alice/ft105/0/0"
            ;;

        invalid-ten)
            touch "$STATE/alice/ft105/0/10"
            ;;

        invalid-hex)
            touch "$STATE/alice/ft105/0/b"
            ;;

        unexpected-file)
            touch "$STATE/alice/ft105/0/unknown"
            ;;

        unexpected-directory)
            mkdir "$STATE/alice/ft105/0/9"
            ;;

        unsafe-root)
            chmod 0777 "$STATE"
            ;;
    esac

    if [ "$MODE" = check ]; then
        purge_ft105_fingerprints --check \
            > "$CASEDIR/result.log" 2>&1 || RC=$?
    else
        purge_ft105_fingerprints --delete \
            > "$CASEDIR/result.log" 2>&1 || RC=$?
    fi

    test "$RC" -eq "$EXPECTED" || OK=0

    grep -qx 'External sentinel' \
        "$CASEDIR/external" || OK=0

    if [ "$MODE" != missing ]; then
        grep -qx 'FT9201 sentinel' \
            "$STATE/alice/ft9201/0/7" || OK=0

        grep -qx 'Other driver sentinel' \
            "$STATE/alice/other-driver/0/7" || OK=0

        test -d "$STATE/alice" || OK=0
        test -d "$STATE/bob" || OK=0
    fi

    if [ "$MODE" = delete ] ||
       [ "$MODE" = empty ] ||
       [ "$MODE" = all-fingers ]; then
        test ! -e "$STATE/alice/ft105" || OK=0
        test ! -e "$STATE/bob/ft105" || OK=0
    elif [ "$MODE" != missing ]; then
        grep -qx 'FT105 test template A' \
            "$STATE/alice/ft105/0/7" || OK=0

        grep -qx 'FT105 test template B' \
            "$STATE/bob/ft105/0/8" || OK=0
    fi

    if [ "$OK" -eq 1 ]; then
        echo "RESULT: PASS (exit=$RC)"
        PASS=$((PASS + 1))
    else
        cat "$CASEDIR/result.log"
        echo "RESULT: FAIL (exit=$RC expected=$EXPECTED)"
        FAIL=$((FAIL + 1))
    fi
}

test_case "01 PREFLIGHT WITHOUT DELETION" check 0
test_case "02 PURGE MULTIPLE USERS" delete 0
test_case "03 MISSING STORAGE" missing 0
test_case "04 NO FT105 TEMPLATES" empty 0
test_case "05 REJECT DRIVER SYMLINK" driver-symlink 1
test_case "06 REJECT DEVICE SYMLINK" device-symlink 1
test_case "07 REJECT TEMPLATE SYMLINK" file-symlink 1
test_case "08 REJECT TEMPLATE HARDLINK" hardlink 1
test_case "09 REJECT UNSAFE PERMISSIONS" unsafe-mode 1
test_case "10 REJECT UNSAFE OWNER" unsafe-owner 1
test_case "11 REJECT UNEXPECTED FILE" unexpected-file 1
test_case "12 REJECT UNEXPECTED DIRECTORY" unexpected-directory 1
test_case "13 REJECT UNSAFE STORAGE ROOT" unsafe-root 1
test_case "14 PURGE ALL TEN FINGERS" all-fingers 0
test_case "15 REJECT INVALID FINGER ZERO" invalid-zero 1
test_case "16 REJECT DECIMAL FINGER TEN" invalid-ten 1
test_case "17 REJECT INVALID HEX FINGER" invalid-hex 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/$TOTAL"
echo "FAIL: $FAIL/$TOTAL"

test "$FAIL" -eq 0
