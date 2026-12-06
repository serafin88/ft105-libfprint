#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

sed -n \
    '/^uninstall_ft105() ($/,/^)/p' \
    scripts/install-ft105.sh > "$TEMP/uninstall.sh"

test -s "$TEMP/uninstall.sh"

sed -i 's|/run/ft105|$ROOT/runtime|g' \
    "$TEMP/uninstall.sh"

if grep -q '/run/ft105' "$TEMP/uninstall.sh"; then
    echo "ERROR: Production runtime path in test."
    exit 1
fi

cat > "$TEMP/scenario.sh" <<'SCENARIO'
#!/usr/bin/env bash

set -euo pipefail
umask 077

ROOT="$1"
MODE="$2"
FAIL_AT="$3"

source "$ROOT/uninstall.sh"

LIB="$ROOT/lib"
UNITDIR="$ROOT/systemd"
SOCKET="ft105-worker.socket"
SERVICE="ft105-worker@.service"
DROPIN="$UNITDIR/fprintd.service.d/zz-ft105.conf"

mkdir -p "$LIB" "$UNITDIR/fprintd.service.d"

printf 'original worker\n' > "$LIB/worker"
printf 'original library\n' > "$LIB/libfprint-2.so.2.0.0"
printf 'original engine\n' > "$LIB/engine.dll"
printf 'original manifest\n' > "$LIB/installation.manifest"

ln -s libfprint-2.so.2.0.0 \
    "$LIB/libfprint-2.so.2"

printf 'original socket\n' > "$UNITDIR/$SOCKET"
printf 'original service\n' > "$UNITDIR/$SERVICE"

printf 'foreign configuration\n' \
    > "$UNITDIR/fprintd.service.d/foreign.conf"

printf 'enrolled fingerprints\n' \
    > "$ROOT/fingerprint-sentinel"

printf 'distribution library\n' \
    > "$ROOT/distribution-library"

if [ "$MODE" = enabled ]; then
    printf 'original configuration\n' > "$DROPIN"
fi

if [ "$FAIL_AT" = unmanaged ]; then
    printf 'unmanaged file\n' > "$LIB/unmanaged.txt"
fi

case "$FAIL_AT" in
    runtime-empty|runtime-disabled|runtime-nonempty|\
    runtime-mode|runtime-owner)
        mkdir -m 0700 "$ROOT/runtime"
        ;;

    runtime-symlink)
        mkdir "$ROOT/runtime-target"
        ln -s "$ROOT/runtime-target" "$ROOT/runtime"
        ;;

    runtime-file)
        printf 'unmanaged runtime file\n' > "$ROOT/runtime"
        ;;
esac

case "$FAIL_AT" in
    runtime-nonempty)
        printf 'unmanaged runtime content\n' \
            > "$ROOT/runtime/sentinel"
        ;;

    runtime-mode)
        chmod 0755 "$ROOT/runtime"
        ;;
esac

# Simulate ownership only; retain real permission checks.
stat() {
    if [ "$*" = "-c %u:%g:%a $ROOT/runtime" ]; then
        local PERMISSIONS
        PERMISSIONS="$(command stat -c '%a' "$ROOT/runtime")"

        if [ "$FAIL_AT" = runtime-owner ]; then
            printf '1000:1000:%s\n' "$PERMISSIONS"
        else
            printf '0:0:%s\n' "$PERMISSIONS"
        fi
        return 0
    fi

    command stat "$@"
}

verify_manifest() {
    test "$FAIL_AT" != invalid-manifest &&
    test -f "$LIB/installation.manifest"
}

mktemp() {
    command mktemp -d "$ROOT/snapshot.XXXXXX"
}

systemctl() {
    echo "$*" >> "$ROOT/systemctl.log"

    case "$1" in
        is-active)
            if [ "$MODE" = enabled ]; then
                return 0
            fi
            return 1
            ;;

        stop)
            if [ "$FAIL_AT" = stop ] &&
               [ ! -e "$ROOT/failure-triggered" ]
            then
                touch "$ROOT/failure-triggered"
                return 1
            fi
            ;;

        daemon-reload)
            if [[ "$FAIL_AT" = reload ||
                  "$FAIL_AT" = rollback ]] &&
               [ ! -e "$ROOT/failure-triggered" ]
            then
                touch "$ROOT/failure-triggered"
                return 1
            fi
            ;;

        start)
            if [ "$FAIL_AT" = start ] &&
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
    if [ "$FAIL_AT" = backup ]; then
        return 1
    fi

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
        command rm -f -- "$DROPIN"
    fi
}

install() {
    # Test bez root opravneni.
    # Produkcni funkce pouziva vlastnictvi root:root.
    mkdir -p "$LIB"
}

rm() {
    local ARG

    if [ "$FAIL_AT" = removal ] &&
       [ ! -e "$ROOT/failure-triggered" ]
    then
        for ARG in "$@"; do
            if [ "$ARG" = "$LIB/engine.dll" ]; then
                touch "$ROOT/failure-triggered"

                # Simulace castecne dokonceneho mazani.
                command rm -f -- "$LIB/worker"

                return 1
            fi
        done
    fi

    command rm "$@"
}

uninstall_ft105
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
    local FILE

    CASEDIR="$(mktemp -d "$TEMP/case.XXXXXX")"

    cp "$TEMP/uninstall.sh" "$CASEDIR/"

    echo
    echo "=== $NAME ==="

    bash "$TEMP/scenario.sh" \
        "$CASEDIR" "$MODE" "$FAILURE" \
        > "$CASEDIR/result.log" 2>&1 || RC=$?

    test "$RC" -eq "$EXPECTED" || OK=0

    grep -qx 'enrolled fingerprints' \
        "$CASEDIR/fingerprint-sentinel" || OK=0

    grep -qx 'distribution library' \
        "$CASEDIR/distribution-library" || OK=0

    grep -qx 'foreign configuration' \
        "$CASEDIR/systemd/fprintd.service.d/foreign.conf" ||
        OK=0

    case "$FAILURE" in
        none|unmanaged|runtime-empty|runtime-disabled)
            grep -q '^FT105 UNINSTALL: SUCCESS$' \
                "$CASEDIR/result.log" || OK=0

            for FILE in \
                lib/worker \
                lib/engine.dll \
                lib/libfprint-2.so.2 \
                lib/libfprint-2.so.2.0.0 \
                lib/installation.manifest \
                systemd/ft105-worker.socket \
                systemd/ft105-worker@.service \
                systemd/fprintd.service.d/zz-ft105.conf
            do
                if [ -e "$CASEDIR/$FILE" ] ||
                   [ -L "$CASEDIR/$FILE" ]; then
                    OK=0
                fi
            done

            if [ "$FAILURE" = unmanaged ]; then
                grep -qx 'unmanaged file' \
                    "$CASEDIR/lib/unmanaged.txt" || OK=0
            else
                test ! -e "$CASEDIR/lib" || OK=0
            fi

            compgen -G "$CASEDIR/snapshot.*" \
                >/dev/null || OK=0
            ;;

        rollback)
            grep -q '^UNINSTALL ROLLBACK INCOMPLETE$' \
                "$CASEDIR/result.log" || OK=0

            compgen -G "$CASEDIR/snapshot.*" \
                >/dev/null || OK=0
            ;;

        *)
            grep -qx 'original worker' \
                "$CASEDIR/lib/worker" || OK=0

            grep -qx 'original engine' \
                "$CASEDIR/lib/engine.dll" || OK=0

            grep -qx 'original library' \
                "$CASEDIR/lib/libfprint-2.so.2.0.0" || OK=0

            grep -qx 'original manifest' \
                "$CASEDIR/lib/installation.manifest" || OK=0

            test "$(readlink \
                "$CASEDIR/lib/libfprint-2.so.2")" = \
                "libfprint-2.so.2.0.0" || OK=0

            grep -qx 'original socket' \
                "$CASEDIR/systemd/ft105-worker.socket" ||
                OK=0

            grep -qx 'original service' \
                "$CASEDIR/systemd/ft105-worker@.service" ||
                OK=0

            if [ "$MODE" = enabled ]; then
                grep -qx 'original configuration' \
                    "$CASEDIR/systemd/fprintd.service.d/zz-ft105.conf" ||
                    OK=0
            else
                test ! -e \
                    "$CASEDIR/systemd/fprintd.service.d/zz-ft105.conf" ||
                    OK=0
            fi

            case "$FAILURE" in
                invalid-manifest|backup)
                    if [ -f "$CASEDIR/systemctl.log" ] &&
                       grep -Eq '^(start|stop|daemon-reload)' \
                           "$CASEDIR/systemctl.log"
                    then
                        OK=0
                    fi
                    ;;

                *)
                    grep -q '^UNINSTALL ROLLBACK: PASS$' \
                        "$CASEDIR/result.log" || OK=0
                    ;;
            esac
            ;;
    esac

    case "$FAILURE" in
        runtime-empty|runtime-disabled)
            test ! -e "$CASEDIR/runtime" || OK=0
            test ! -L "$CASEDIR/runtime" || OK=0

            grep -q '^RUNTIME DIRECTORY CLEANUP: PASS$' \
                "$CASEDIR/result.log" || OK=0
            ;;

        runtime-nonempty)
            grep -qx 'unmanaged runtime content' \
                "$CASEDIR/runtime/sentinel" || OK=0
            ;;

        runtime-symlink)
            test -L "$CASEDIR/runtime" || OK=0
            test -d "$CASEDIR/runtime-target" || OK=0
            ;;

        runtime-mode)
            test "$(stat -c '%a' "$CASEDIR/runtime")" = 755 ||
                OK=0
            ;;

        runtime-owner)
            test -d "$CASEDIR/runtime" || OK=0
            ;;

        runtime-file)
            grep -qx 'unmanaged runtime file' \
                "$CASEDIR/runtime" || OK=0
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

test_case "01 UNINSTALL ENABLED INSTALLATION" enabled none 0
test_case "02 UNINSTALL DISABLED INSTALLATION" disabled none 0
test_case "03 PRESERVE UNMANAGED FILES" enabled unmanaged 0
test_case "04 INVALID MANIFEST" enabled invalid-manifest 1
test_case "05 BACKUP FAILURE" enabled backup 1
test_case "06 SERVICE STOP FAILURE" enabled stop 1
test_case "07 DAEMON RELOAD FAILURE" enabled reload 1
test_case "08 PARTIAL FILE REMOVAL FAILURE" enabled removal 1
test_case "09 FPRINTD RESTART FAILURE" enabled start 1
test_case "10 ROLLBACK FAILURE" enabled rollback 1
test_case "11 DISABLED UNINSTALL ROLLBACK" disabled removal 1

test_case "12 REMOVE EMPTY RUNTIME DIRECTORY" enabled runtime-empty 0
test_case "13 REMOVE DISABLED RUNTIME DIRECTORY" disabled runtime-disabled 0
test_case "14 PRESERVE NONEMPTY RUNTIME DIRECTORY" enabled runtime-nonempty 1
test_case "15 REJECT RUNTIME SYMLINK" enabled runtime-symlink 1
test_case "16 REJECT UNSAFE RUNTIME PERMISSIONS" enabled runtime-mode 1
test_case "17 REJECT UNSAFE RUNTIME OWNER" enabled runtime-owner 1
test_case "18 REJECT RUNTIME REGULAR FILE" enabled runtime-file 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/18"
echo "FAIL: $FAIL/18"

test "$PASS" -eq 18
