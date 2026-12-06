#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

sed -n \
    '/^update_ft105() ($/,/^)/p' \
    scripts/install-ft105.sh > "$TEMP/update.sh"

test -s "$TEMP/update.sh"

cat > "$TEMP/scenario.sh" <<'SCENARIO'
#!/usr/bin/env bash

set -euo pipefail
umask 077

ROOT="$1"
MODE="$2"
FAIL_AT="$3"

source "$ROOT/update.sh"

LIB="$ROOT/lib"
RELEASE="$ROOT/release"
DROPIN="$ROOT/dropin.conf"
SOCKET="ft105-worker.socket"

mkdir -p "$LIB" "$RELEASE"

printf 'old worker\n' > "$LIB/worker"
printf 'old library\n' > "$LIB/libfprint-2.so.2.0.0"
printf 'original engine\n' > "$LIB/engine.dll"
printf 'original manifest\n' > "$LIB/installation.manifest"
printf 'enrolled fingerprints\n' > "$ROOT/fingerprint-sentinel"

if [ "$MODE" = enabled ]; then
    printf 'original configuration\n' > "$DROPIN"
fi

if [ "$FAIL_AT" = same ]; then
    cp "$LIB/worker" "$RELEASE/ma_engine_worker"
    cp "$LIB/libfprint-2.so.2.0.0" "$RELEASE/"
else
    printf 'new worker\n' > "$RELEASE/ma_engine_worker"
    printf 'new library\n' > "$RELEASE/libfprint-2.so.2.0.0"
fi

(
    cd "$RELEASE"
    sha256sum ma_engine_worker \
        libfprint-2.so.2.0.0 > SHA256SUMS
)

if [ "$FAIL_AT" = release ]; then
    printf 'corrupted\n' >> "$RELEASE/ma_engine_worker"
fi

verify_manifest() {
    if [ "$FAIL_AT" = invalid-manifest ]; then
        return 1
    fi

    test -f "$LIB/installation.manifest"
}

check_compatibility() {
    return 0
}

check_conflicts() {
    test "$FAIL_AT" != conflict
}

verify_release() {
    (
        cd "${1:-$RELEASE}" || exit 1
        sha256sum --strict -c SHA256SUMS
    )
}

lsusb() {
    return 0
}

mktemp() {
    command mktemp -d "$ROOT/snapshot.XXXXXX"
}

systemctl() {
    echo "$*" >> "$ROOT/systemctl.log"

    case "$1" in
        is-active)
            test "$MODE" = enabled
            return
            ;;

        start)
            if [ "$FAIL_AT" = start ] &&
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

    return 0
}

replace_installed_binary() {
    local SOURCE="$1"
    local DEST="$2"

    if [[ "$SOURCE" == */new/* ]]; then
        case "$FAIL_AT" in
            worker)
                if [ "$DEST" = "$LIB/worker" ]; then
                    return 1
                fi
                ;;
            library)
                if [ "$DEST" = "$LIB/libfprint-2.so.2.0.0" ]; then
                    return 1
                fi
                ;;
        esac
    fi

    cp "$SOURCE" "$DEST"
}

validate_activation() {
    test "$FAIL_AT" != activation
}

write_manifest() {
    printf 'new manifest\n' > "$LIB/installation.manifest"

    case "$FAIL_AT" in
        manifest|rollback)
            return 1
            ;;
    esac

    return 0
}

validate_engine_file() {
    test "$1" = "$LIB/engine.dll" || return 1

    printf '%s\n' "$1" > "$ROOT/engine-validation.log"

    if [ "$FAIL_AT" = invalid-engine ]; then
        echo "SIMULATED ENGINE VALIDATION FAILURE"
        return 1
    fi

    echo "SIMULATED ENGINE VALIDATION: PASS"
}

update_ft105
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

    cp "$TEMP/update.sh" "$CASEDIR/"

    echo
    echo "=== $NAME ==="

    bash "$TEMP/scenario.sh" \
        "$CASEDIR" "$MODE" "$FAILURE" \
        > "$CASEDIR/result.log" 2>&1 || RC=$?

    test "$RC" -eq "$EXPECTED" || OK=0

    if [ "$FAILURE" != invalid-manifest ]; then
        grep -qx "$CASEDIR/lib/engine.dll" \
            "$CASEDIR/engine-validation.log" || OK=0
    fi

    if [ "$FAILURE" = invalid-engine ]; then
        grep -q '^SIMULATED ENGINE VALIDATION FAILURE$' \
            "$CASEDIR/result.log" || OK=0

        test ! -e "$CASEDIR/systemctl.log" || OK=0
    fi

    grep -qx 'original engine' \
        "$CASEDIR/lib/engine.dll" || OK=0

    grep -qx 'enrolled fingerprints' \
        "$CASEDIR/fingerprint-sentinel" || OK=0

    if [ "$MODE" = enabled ]; then
        grep -qx 'original configuration' \
            "$CASEDIR/dropin.conf" || OK=0
    else
        test ! -e "$CASEDIR/dropin.conf" || OK=0
    fi

    case "$FAILURE" in
        none)
            grep -q '^FT105 UPDATE: SUCCESS$' \
                "$CASEDIR/result.log" || OK=0

            grep -qx 'new worker' \
                "$CASEDIR/lib/worker" || OK=0

            grep -qx 'new library' \
                "$CASEDIR/lib/libfprint-2.so.2.0.0" || OK=0

            grep -qx 'new manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0
            ;;

        same)
            grep -q '^FT105 ALREADY UP TO DATE$' \
                "$CASEDIR/result.log" || OK=0

            grep -qx 'old worker' \
                "$CASEDIR/lib/worker" || OK=0

            grep -qx 'old library' \
                "$CASEDIR/lib/libfprint-2.so.2.0.0" || OK=0

            grep -qx 'original manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0

            test ! -e "$CASEDIR/systemctl.log" || OK=0
            ;;

        release|invalid-manifest|conflict|invalid-engine)
            grep -qx 'old worker' \
                "$CASEDIR/lib/worker" || OK=0

            grep -qx 'old library' \
                "$CASEDIR/lib/libfprint-2.so.2.0.0" || OK=0

            grep -qx 'original manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0

            test ! -e "$CASEDIR/systemctl.log" || OK=0
            ;;

        rollback)
            grep -q '^UPDATE ROLLBACK INCOMPLETE$' \
                "$CASEDIR/result.log" || OK=0

            compgen -G "$CASEDIR/snapshot.*" \
                >/dev/null || OK=0
            ;;

        *)
            grep -q '^UPDATE ROLLBACK: PASS$' \
                "$CASEDIR/result.log" || OK=0

            grep -qx 'old worker' \
                "$CASEDIR/lib/worker" || OK=0

            grep -qx 'old library' \
                "$CASEDIR/lib/libfprint-2.so.2.0.0" || OK=0

            grep -qx 'original manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0
            ;;
    esac

    if [ "$MODE" = disabled ]; then
        if [ -f "$CASEDIR/systemctl.log" ] &&
           grep -Eq '^(start|stop) ' "$CASEDIR/systemctl.log"
        then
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

test_case "01 ALREADY UP TO DATE" enabled same 0
test_case "02 UPDATE ENABLED INSTALLATION" enabled none 0
test_case "03 UPDATE DISABLED INSTALLATION" disabled none 0
test_case "04 CORRUPTED RELEASE" enabled release 1
test_case "05 INVALID MANIFEST" enabled invalid-manifest 1
test_case "06 CONFIGURATION CONFLICT" enabled conflict 1
test_case "07 WORKER REPLACEMENT FAILURE" enabled worker 1
test_case "08 LIBRARY REPLACEMENT FAILURE" enabled library 1
test_case "09 FPRINTD START FAILURE" enabled start 1
test_case "10 ACTIVATION VALIDATION FAILURE" enabled activation 1
test_case "11 MANIFEST WRITE FAILURE" enabled manifest 1
test_case "12 ROLLBACK FAILURE" enabled rollback 1
test_case "13 DISABLED UPDATE ROLLBACK" disabled library 1
test_case "14 SERVICE STOP FAILURE" enabled stop 1
test_case "15 UNSUPPORTED ENGINE" enabled invalid-engine 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/15"
echo "FAIL: $FAIL/15"

test "$PASS" -eq 15
