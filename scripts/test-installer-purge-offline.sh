#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

sed -n \
    '/^purge_ft105_offline() ($/,/^)/p' \
    scripts/install-ft105.sh > "$TEMP/offline.sh"

test -s "$TEMP/offline.sh"

sed -i \
    's|/run/systemd/system/fprintd.service|$ROOT/fprintd.service|g' \
    "$TEMP/offline.sh"

if grep -q '/run/systemd/system' "$TEMP/offline.sh"; then
    echo "ERROR: Production systemd path in test."
    exit 1
fi

cat > "$TEMP/scenario.sh" <<'SCENARIO'
#!/usr/bin/env bash

set -euo pipefail

ROOT="$1"
INITIAL="$2"
FAIL_AT="$3"

source "$ROOT/offline.sh"

MASK="$ROOT/fprintd.service"

printf '%s\n' "$INITIAL" > "$ROOT/active"
printf 'loaded\n' > "$ROOT/load"

if [ "$FAIL_AT" = existing-mask ]; then
    ln -s /dev/null "$MASK"
    printf 'masked\n' > "$ROOT/load"
fi

if [ "$FAIL_AT" = existing-file ]; then
    printf 'Administrator configuration\n' > "$MASK"
fi

systemctl() {
    printf '%s\n' "$*" >> "$ROOT/systemctl.log"

    case "$1" in
        show)
            case "$4" in
                LoadState)
                    cat "$ROOT/load"
                    ;;

                UnitFileState)
                    if [ "$FAIL_AT" = existing-mask ]; then
                        echo masked
                    else
                        echo static
                    fi
                    ;;

                ActiveState)
                    cat "$ROOT/active"
                    ;;

                MainPID)
                    if [ "$FAIL_AT" = remaining-process ]; then
                        echo 1234
                    else
                        echo 0
                    fi
                    ;;

                *)
                    return 1
                    ;;
            esac
            ;;

        daemon-reload)
            if [ "$FAIL_AT" = reload ] &&
               [ ! -e "$ROOT/failure-triggered" ]; then

                touch "$ROOT/failure-triggered"
                return 1
            fi

            if [ -L "$MASK" ] &&
               [ "$FAIL_AT" != mask-ineffective ]; then
                echo masked > "$ROOT/load"
            else
                echo loaded > "$ROOT/load"
            fi
            ;;

        stop)
            if [ "$FAIL_AT" = stop ]; then
                return 1
            fi

            if [ "$FAIL_AT" != still-active ]; then
                echo inactive > "$ROOT/active"
            fi
            ;;

        start)
            if [ "$FAIL_AT" = restart ]; then
                return 1
            fi

            echo active > "$ROOT/active"
            ;;

        *)
            return 1
            ;;
    esac

    return 0
}

purge_ft105_fingerprints() {
    touch "$ROOT/purge-called"

    test "$1" = --delete || return 1
    test -L "$MASK" || return 1
    test "$(readlink "$MASK")" = /dev/null || return 1
    test "$(cat "$ROOT/load")" = masked || return 1
    test "$(cat "$ROOT/active")" = inactive || return 1

    touch "$ROOT/purge-offline-validated"

    if [ "$FAIL_AT" = purge ]; then
        return 1
    fi

    touch "$ROOT/purge-completed"
}

purge_ft105_offline
SCENARIO

PASS=0
FAIL=0
TOTAL=0

test_case() {
    local NAME="$1"
    local INITIAL="$2"
    local FAILURE="$3"
    local EXPECTED="$4"
    local EXPECT_PURGE="$5"

    local ROOT
    local RC=0
    local OK=1

    TOTAL=$((TOTAL + 1))

    ROOT="$(mktemp -d "$TEMP/case.XXXXXX")"

    cp "$TEMP/offline.sh" "$ROOT/offline.sh"

    echo
    echo "=== $NAME ==="

    bash "$TEMP/scenario.sh" \
        "$ROOT" "$INITIAL" "$FAILURE" \
        > "$ROOT/result.log" 2>&1 || RC=$?

    test "$RC" -eq "$EXPECTED" || OK=0

    if [ "$EXPECT_PURGE" -eq 1 ]; then
        test -f "$ROOT/purge-called" || OK=0
        test -f "$ROOT/purge-offline-validated" || OK=0
    else
        test ! -e "$ROOT/purge-called" || OK=0
    fi

    case "$FAILURE" in
        existing-mask)
            test -L "$ROOT/fprintd.service" || OK=0

            test "$(readlink "$ROOT/fprintd.service")" \
                = /dev/null || OK=0
            ;;

        existing-file)
            grep -qx 'Administrator configuration' \
                "$ROOT/fprintd.service" || OK=0
            ;;

        *)
            test ! -e "$ROOT/fprintd.service" || OK=0
            test ! -L "$ROOT/fprintd.service" || OK=0

            grep -qx loaded "$ROOT/load" || OK=0
            ;;
    esac

    case "$FAILURE" in
        restart)
            grep -qx inactive "$ROOT/active" || OK=0

            grep -q 'FPRINTD RESTORATION INCOMPLETE' \
                "$ROOT/result.log" || OK=0
            ;;

        *)
            grep -qx "$INITIAL" "$ROOT/active" || OK=0
            ;;
    esac

    if [ "$EXPECTED" -eq 0 ]; then
        test -f "$ROOT/purge-completed" || OK=0

        grep -q 'FPRINTD SERVICE RESTORATION: PASS' \
            "$ROOT/result.log" || OK=0
    fi

    if [ "$FAILURE" = purge ]; then
        test ! -e "$ROOT/purge-completed" || OK=0
    fi

    if [ "$INITIAL" = inactive ]; then
        if grep -q '^start ' "$ROOT/systemctl.log"; then
            OK=0
        fi
    fi

    if [ "$OK" -eq 1 ]; then
        echo "RESULT: PASS (exit=$RC)"
        PASS=$((PASS + 1))
    else
        cat "$ROOT/result.log"
        echo "=== SYSTEMCTL CALLS ==="
        cat "$ROOT/systemctl.log"
        echo "RESULT: FAIL (exit=$RC expected=$EXPECTED)"
        FAIL=$((FAIL + 1))
    fi
}

test_case "01 ACTIVE SERVICE" active none 0 1
test_case "02 INACTIVE SERVICE" inactive none 0 1
test_case "03 PRESERVE EXISTING MASK" inactive existing-mask 1 0
test_case "04 PRESERVE ADMINISTRATOR FILE" inactive existing-file 1 0
test_case "05 DAEMON RELOAD FAILURE" active reload 1 0
test_case "06 INEFFECTIVE MASK" active mask-ineffective 1 0
test_case "07 SERVICE STOP FAILURE" active stop 1 0
test_case "08 SERVICE REMAINS ACTIVE" active still-active 1 0
test_case "09 PROCESS STILL RUNNING" active remaining-process 1 0
test_case "10 PURGE FAILURE ACTIVE SERVICE" active purge 1 1
test_case "11 PURGE FAILURE INACTIVE SERVICE" inactive purge 1 1
test_case "12 SERVICE RESTART FAILURE" active restart 1 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/$TOTAL"
echo "FAIL: $FAIL/$TOTAL"

test "$FAIL" -eq 0
