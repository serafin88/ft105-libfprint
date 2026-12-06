#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

sed -n \
    '/^configuration_transaction() ($/,/^)/p' \
    scripts/install-ft105.sh > "$TEMP/transaction.sh"

test -s "$TEMP/transaction.sh"

cat > "$TEMP/scenario.sh" <<'SCENARIO'
#!/usr/bin/env bash

set -euo pipefail

source "$1/transaction.sh"

ROOT="$1"
ACTION="$2"
FAIL_AT="$3"

LIB="$ROOT/lib"
DROPIN="$ROOT/dropin.conf"
SOCKET="ft105-worker.socket"

mkdir -p "$LIB"

echo "original manifest" > "$LIB/installation.manifest"

if [ "$ACTION" = disable ]; then
    echo "original configuration" > "$DROPIN"
fi

printf '%s\n' "$ACTION" > "$ROOT/initial-action"

systemctl() {
    echo "$*" >> "$ROOT/systemctl.log"

    case "$1" in
        is-active)
            if [ "$ACTION" = disable ]; then
                return 0
            fi
            return 1
            ;;

        start)
            if [ "$FAIL_AT" = start ] &&
               [ ! -e "$ROOT/failure-triggered" ]
            then
                touch "$ROOT/failure-triggered"
                return 1
            fi
            ;;

        daemon-reload)
            if [ "$FAIL_AT" = reload ] &&
               [ ! -e "$ROOT/failure-triggered" ]
            then
                touch "$ROOT/failure-triggered"
                return 1
            fi
            ;;

        stop)
            if [ "$FAIL_AT" = stop ] &&
               [ ! -e "$ROOT/failure-triggered" ]
            then
                touch "$ROOT/failure-triggered"
                return 1
            fi
            ;;
    esac

    return 0
}

mktemp() {
    command mktemp -d "$ROOT/snapshot.XXXXXX"
}

verify_manifest() {
    test -f "$LIB/installation.manifest"
}

backup_configuration() {
    cp "$LIB/installation.manifest" \
        "$1/installation.manifest"

    if [ -f "$DROPIN" ]; then
        cp "$DROPIN" "$1/dropin.conf"
    fi

    return 0
}

restore_configuration() {
    if [ "$FAIL_AT" = rollback ]; then
        return 1
    fi

    cp "$1/installation.manifest" \
        "$LIB/installation.manifest"

    if [ -f "$1/dropin.conf" ]; then
        cp "$1/dropin.conf" "$DROPIN"
    else
        rm -f "$DROPIN"
    fi

    echo "RESTORE EXECUTED"
}

write_ft105_dropin() {
    echo "new configuration" > "$DROPIN"
}

write_manifest() {
    echo "new manifest" > "$LIB/installation.manifest"

    if [ "$FAIL_AT" = manifest ] ||
       [ "$FAIL_AT" = rollback ]
    then
        return 1
    fi

    return 0
}

validate_activation() {
    case "$FAIL_AT" in
        detection|library|storage)
            echo "SIMULATED VALIDATION FAILURE: $FAIL_AT"
            return 1
            ;;
    esac

    echo "SIMULATED ACTIVATION VALIDATION: PASS"
}

cleanup_empty_worker_runtime() {
    test "$1" = /run/ft105 || return 1

    test "$(tail -n 1 "$ROOT/systemctl.log")" = \
        'stop ft105-worker@*.service' || return 1

    printf '%s\n' "$1" > "$ROOT/runtime-cleanup.log"

    echo "SIMULATED RUNTIME CLEANUP: PASS"
}

configuration_transaction "$ACTION"
SCENARIO

PASS=0
FAIL=0

test_case() {
    local NAME="$1"
    local MODE="$2"
    local FAILURE="$3"
    local EXPECTED="$4"
    local RC=0
    local OK=1
    local CASEDIR

    CASEDIR="$(mktemp -d "$TEMP/case.XXXXXX")"

    cp "$TEMP/transaction.sh" "$CASEDIR/"

    echo
    echo "=== $NAME ==="

    bash "$TEMP/scenario.sh" \
        "$CASEDIR" "$MODE" "$FAILURE" \
        > "$CASEDIR/result.log" 2>&1 || RC=$?

    if [ "$RC" -ne "$EXPECTED" ]; then
        OK=0
    fi

    case "$FAILURE" in
        none)
            if [ "$MODE" = disable ]; then
                grep -qx '/run/ft105' \
                    "$CASEDIR/runtime-cleanup.log" || OK=0
            else
                test ! -e "$CASEDIR/runtime-cleanup.log" ||
                    OK=0
            fi

            grep -q '^CONFIGURATION TRANSACTION: PASS$' \
                "$CASEDIR/result.log" || OK=0

            if [ "$MODE" = enable ]; then
                grep -qx 'new configuration'                     "$CASEDIR/dropin.conf" || OK=0
            else
                test ! -e "$CASEDIR/dropin.conf" || OK=0
            fi

            grep -qx 'new manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0
            ;;

        rollback)
            grep -q '^ROLLBACK INCOMPLETE$' \
                "$CASEDIR/result.log" || OK=0

            compgen -G "$CASEDIR/snapshot.*" \
                >/dev/null || OK=0
            ;;

        *)
            grep -q '^CONFIGURATION ROLLBACK: PASS$' \
                "$CASEDIR/result.log" || OK=0

            if [ "$MODE" = disable ]; then
                grep -qx 'original configuration'                     "$CASEDIR/dropin.conf" || OK=0
            else
                test ! -e "$CASEDIR/dropin.conf" || OK=0
            fi

            grep -qx 'original manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0
            ;;
    esac

    if [ "$FAILURE" != rollback ]; then
        if compgen -G "$CASEDIR/snapshot.*" >/dev/null; then
            OK=0
        fi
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

test_case "01 SUCCESSFUL DISABLE" disable none 0
test_case "02 SERVICE STOP FAILURE" disable stop 1
test_case "03 DAEMON RELOAD FAILURE" disable reload 1
test_case "04 MANIFEST WRITE FAILURE" disable manifest 1
test_case "05 ROLLBACK FAILURE PRESERVES BACKUP" disable rollback 1

echo
test_case "06 SUCCESSFUL ENABLE" enable none 0
test_case "07 FPRINTD START FAILURE" enable start 1
test_case "08 DEVICE DETECTION FAILURE" enable detection 1
test_case "09 LIBRARY VALIDATION FAILURE" enable library 1
test_case "10 STORAGE VALIDATION FAILURE" enable storage 1
test_case "11 ACTIVATION MANIFEST FAILURE" enable manifest 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/11"
echo "FAIL: $FAIL/11"

test "$PASS" -eq 11
