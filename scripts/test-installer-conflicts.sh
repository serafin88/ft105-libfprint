#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail

cd "$(dirname "$0")/.."

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

LIB="/usr/local/lib/ft105"
DROPIN="$TEMP/zz-ft105.conf"
FOREIGN="$TEMP/custom.conf"

PASS=0
FAIL=0

eval "$(sed -n \
    '/^check_conflicts() {$/,/^}$/p' \
    scripts/install-ft105.sh)"

systemctl() {
    case "$4" in
        DropInPaths) printf '%s\n' "$MOCK_DROPINS" ;;
        FragmentPath) printf '%s\n' "$MOCK_FRAGMENT" ;;
        Environment) printf '%s\n' "$MOCK_ENV" ;;
        EnvironmentFiles) printf '%s\n' "$MOCK_ENVFILES" ;;
        PassEnvironment) printf '%s\n' "$MOCK_PASSENV" ;;
        User) printf '%s\n' "$MOCK_USER" ;;
        Group) printf '%s\n' "$MOCK_GROUP" ;;
        BindPaths) printf '%s\n' "$MOCK_BIND" ;;
        BindReadOnlyPaths) printf '%s\n' "$MOCK_BIND_RO" ;;
        RootDirectory) printf '%s\n' "$MOCK_ROOT" ;;
        RootImage) printf '%s\n' "$MOCK_IMAGE" ;;
        StateDirectory) printf '%s\n' "$MOCK_STATE" ;;
        *)
            echo "Unexpected property: $4" >&2
            return 99
            ;;
    esac
}

reset_mock() {
    rm -f "$DROPIN" "$FOREIGN"

    MOCK_DROPINS=""
    MOCK_FRAGMENT="/usr/lib/systemd/system/fprintd.service"
    MOCK_ENV=""
    MOCK_ENVFILES=""
    MOCK_PASSENV=""
    MOCK_USER=""
    MOCK_GROUP=""
    MOCK_BIND=""
    MOCK_BIND_RO=""
    MOCK_ROOT=""
    MOCK_IMAGE=""
    MOCK_STATE="fprint"
}

test_case() {
    local NAME="$1"
    local EXPECTED="$2"
    local RC=0

    echo
    echo "=== $NAME ==="

    check_conflicts > "$TEMP/result.log" 2>&1 || RC=$?

    if [ "$RC" -eq "$EXPECTED" ] &&
       {
           if [ "$EXPECTED" -eq 0 ]; then
               grep -q '^CONFIGURATION CONFLICT CHECK: PASS$' \
                   "$TEMP/result.log"
           else
               grep -q '^CONFIGURATION CONFLICT CHECK: FAIL$' \
                   "$TEMP/result.log"
           fi
       }
    then
        echo "RESULT: PASS (exit=$RC)"
        PASS=$((PASS + 1))
    else
        cat "$TEMP/result.log"
        echo "RESULT: FAIL (expected=$EXPECTED actual=$RC)"
        FAIL=$((FAIL + 1))
    fi
}

reset_mock
test_case "01 CLEAN DISTRIBUTION" 0

reset_mock
printf '[Service]\nTimeoutStopSec=10s\n' > "$FOREIGN"
MOCK_DROPINS="$FOREIGN"
test_case "02 HARMLESS DROP-IN" 0

reset_mock
printf '[Service]\nEnvironment=LD_LIBRARY_PATH=%s\n' \
    "$LIB" > "$DROPIN"
MOCK_DROPINS="$DROPIN"
MOCK_ENV="LD_LIBRARY_PATH=$LIB"
test_case "03 OWN FT105 CONFIGURATION" 0

reset_mock
printf '[Service]\nEnvironment=LD_LIBRARY_PATH=/opt/custom\n' \
    > "$FOREIGN"
MOCK_DROPINS="$FOREIGN"
test_case "04 FOREIGN LIBRARY DROP-IN" 1

reset_mock
MOCK_ENV="LD_LIBRARY_PATH=/opt/custom"
test_case "05 FOREIGN EFFECTIVE LIBRARY PATH" 1

reset_mock
MOCK_ENV="LD_PRELOAD=/opt/custom/library.so"
test_case "06 LD_PRELOAD" 1

reset_mock
MOCK_ENV="LD_AUDIT=/opt/custom/audit.so"
test_case "07 LD_AUDIT" 1

reset_mock
MOCK_BIND="/opt/custom/state:/var/lib/fprint"
test_case "08 STORAGE REDIRECTION" 1

reset_mock
MOCK_BIND_RO="/opt/custom/state:/var/lib/fprint"
test_case "09 READ-ONLY STORAGE REDIRECTION" 1

reset_mock
MOCK_FRAGMENT="/etc/systemd/system/fprintd.service"
test_case "10 REPLACED MAIN UNIT" 1

reset_mock
MOCK_STATE="custom-fprint"
test_case "11 NONSTANDARD STATE DIRECTORY" 1

reset_mock
MOCK_ENVFILES="/etc/custom/environment"
test_case "12 EXTERNAL ENVIRONMENT FILE" 1

reset_mock
MOCK_PASSENV="LD_LIBRARY_PATH"
test_case "13 PASSED ENVIRONMENT" 1

reset_mock
MOCK_ROOT="/opt/custom/root"
test_case "14 CUSTOM ROOT DIRECTORY" 1

reset_mock
MOCK_IMAGE="/opt/custom/root.img"
test_case "15 CUSTOM ROOT IMAGE" 1

reset_mock
MOCK_USER="custom"
test_case "16 CUSTOM SERVICE USER" 1

reset_mock
MOCK_GROUP="custom"
test_case "17 CUSTOM SERVICE GROUP" 1

reset_mock
MOCK_DROPINS="$TEMP/missing.conf"
test_case "18 UNREADABLE CONFIGURATION" 1

reset_mock
printf '[Service]\nExecStart=/opt/custom/fprintd\n' \
    > "$FOREIGN"
MOCK_DROPINS="$FOREIGN"
test_case "19 CUSTOM EXECSTART" 1

reset_mock
printf '[Service]\nEnvironment=LD_LIBRARY_PATH=/opt/custom\n' \
    > "$FOREIGN"
printf '[Service]\nEnvironment=LD_LIBRARY_PATH=%s\n' \
    "$LIB" > "$DROPIN"
MOCK_DROPINS="$FOREIGN $DROPIN"
MOCK_ENV="LD_LIBRARY_PATH=$LIB"
test_case "20 MASKED FOREIGN CONFIGURATION" 1

echo
reset_mock
printf '[Service]\nEnvironment=LD_LIBRARY_PATH=%s\n' \
    "$LIB" > "$DROPIN"
MOCK_DROPINS="$DROPIN"
MOCK_ENV="LD_LIBRARY_PATH=${LIB}-custom"
test_case "21 LIBRARY PATH PREFIX COLLISION" 1

reset_mock
touch "$DROPIN"
MOCK_DROPINS="$DROPIN"
MOCK_ENV="LD_LIBRARY_PATH=$LIB:/opt/custom"
test_case "22 APPENDED FOREIGN LIBRARY PATH" 1

reset_mock
touch "$DROPIN"
MOCK_DROPINS="$DROPIN"
MOCK_ENV="LD_LIBRARY_PATH=/opt/custom:$LIB"
test_case "23 PREPENDED FOREIGN LIBRARY PATH" 1

reset_mock
touch "$DROPIN"
MOCK_DROPINS="$DROPIN"
MOCK_ENV="OTHER_VARIABLE=value LD_LIBRARY_PATH=$LIB"
test_case "24 EXACT PATH WITH OTHER ENVIRONMENT" 0

reset_mock
touch "$DROPIN"
MOCK_DROPINS="$DROPIN"
MOCK_ENV="LD_LIBRARY_PATH=$LIB LD_LIBRARY_PATH=/opt/custom"
test_case "25 DUPLICATE LIBRARY PATH" 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/25"
echo "FAIL: $FAIL/25"

test "$PASS" -eq 25
