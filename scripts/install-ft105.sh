#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
FT105_SOURCE_MODE=0

if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
    FT105_SOURCE_MODE=1
else
    set -euo pipefail
    umask 077
fi

PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASE="$PROJECT/release"

LIB="/usr/local/lib/ft105"
STATE="/var/lib/fprint"
SOCKET="ft105-worker.socket"
SERVICE="ft105-worker@.service"
UNITDIR="/etc/systemd/system"
DROPIN="$UNITDIR/fprintd.service.d/zz-ft105.conf"

usage() {
    echo "FT105 Driver Management"
    echo
    echo "Usage: $0 [OPTION] [--purge]"
    echo
    echo "  --install    Install FT105"
    echo "  --enable     Enable installed FT105"
    echo "  --disable    Disable FT105"
    echo "  --update     Update installed FT105 binaries"
    echo "  --uninstall  Remove FT105, preserve fingerprints"
    echo "  --uninstall --purge  Remove FT105 and its enrolled fingerprints"
    echo "  --status     Show installation status"
    echo "  --check      Check system compatibility"
    echo "  --check-conflicts  Check configuration conflicts"
    echo "  --help       Show this help"
    echo
    echo "Without arguments: install"
}

if [ "$FT105_SOURCE_MODE" -eq 0 ]; then

PURGE_REQUESTED=0

if [ "$#" -eq 2 ] &&
   [ "$1" = "--uninstall" ] &&
   [ "$2" = "--purge" ]; then

    PURGE_REQUESTED=1

elif [ "$#" -gt 1 ]; then
    echo "ERROR: Invalid argument combination" >&2
    exit 2
fi

case "${1:---install}" in
    --help|-h)
        usage
        exit 0
        ;;
    --install|--enable|--disable|--update|--uninstall|--status|--check|--check-conflicts)
        ;;
    *)
        echo "ERROR: Unknown option: $1" >&2
        usage
        exit 2
        ;;
esac

if [ "${1:-}" = "--status" ]; then
    echo "===== FT105 INSTALLATION STATUS ====="

    echo
    echo "=== USB DEVICES ==="
    lsusb -d 3274:8002 || true

    echo
    echo "=== INSTALLED FILES ==="

    for path in \
        "$LIB/worker" \
        "$LIB/engine.dll" \
        "$LIB/libfprint-2.so.2.0.0" \
        "$UNITDIR/$SOCKET" \
        "$UNITDIR/$SERVICE"
    do
        if [ -e "$path" ]; then
            echo "PRESENT: $path"
        else
            echo "MISSING: $path"
        fi
    done

    echo
    echo "=== FT105 CONFIGURATION ==="

    if [ -f "$DROPIN" ]; then
        echo "FT105: ENABLED"
    else
        echo "FT105: DISABLED"
    fi

    echo
    echo "=== SERVICE STATES ==="

    for unit in "$SOCKET" fprintd.service; do
        printf '%s: ' "$unit"
        systemctl is-active "$unit" || true
    done

    echo
    echo "=== BINARY INTEGRITY ==="

    for pair in \
        "ma_engine_worker:worker" \
        "libfprint-2.so.2.0.0:libfprint-2.so.2.0.0"
    do
        source="${pair%%:*}"
        target="${pair#*:}"

        if cmp -s "$RELEASE/$source" "$LIB/$target"; then
            echo "$target: MATCH"
        else
            echo "$target: DIFFERENT OR MISSING"
        fi
    done

    echo
    echo "===== END ====="
    exit 0
fi

fi # FT105_SOURCE_MODE

verify_release() (
    local DIRECTORY="${1:-$RELEASE}"
    local FILE

    cd "$DIRECTORY" || exit 1

    for FILE in \
        SHA256SUMS \
        ma_engine_worker \
        libfprint-2.so.2.0.0
    do
        if [ ! -f "$FILE" ] || [ -L "$FILE" ]; then
            echo "INVALID RELEASE FILE: $FILE" >&2
            exit 1
        fi
    done

    python3 -c '
from pathlib import Path
import re

expected = {
    "ma_engine_worker",
    "libfprint-2.so.2.0.0"
}

found = set()

for line in Path("SHA256SUMS").read_text().splitlines():
    match = re.fullmatch(
        r"[0-9a-fA-F]{64} [ *](.+)", line
    )

    if not match:
        raise SystemExit("Invalid checksum entry")

    name = match.group(1)

    if name not in expected or name in found:
        raise SystemExit("Unexpected checksum entry")

    found.add(name)

if found != expected:
    raise SystemExit("Incomplete release manifest")
' || exit 1

    sha256sum --strict -c SHA256SUMS
)

check_compatibility() (
    set -euo pipefail

    local RELEASE="${1:-$RELEASE}"

    echo "===== FT105 SYSTEM COMPATIBILITY ====="

    export LC_ALL=C

    echo
    echo "=== PLATFORM ==="

    test "$(uname -s)" = Linux || {
        echo "ERROR: Linux required"
        exit 1
    }

    test "$(uname -m)" = x86_64 || {
        echo "ERROR: x86-64 required"
        exit 1
    }

    uname -sm
    echo "PLATFORM: PASS"

    echo
    echo "=== REQUIRED TOOLS ==="

    for tool in \
        systemctl busctl lsusb sha256sum \
        readelf ldd nm stat install cmp \
        awk grep sort comm find getconf python3 ldconfig
    do
        if ! command -v "$tool" >/dev/null; then
            echo "MISSING TOOL: $tool"
            exit 1
        fi

        echo "$tool: OK"
    done

    echo
    echo "=== SYSTEMD AND FPRINTD ==="

    test -d /run/systemd/system || {
        echo "ERROR: systemd is not running"
        exit 1
    }

    systemctl cat fprintd.service >/dev/null || exit 1

    echo "SYSTEMD AND FPRINTD: PASS"

    echo
    echo "=== RELEASE INTEGRITY ==="

    verify_release "$RELEASE" || exit 1

    echo
    echo "=== GLIBC VERSION ==="

    getconf GNU_LIBC_VERSION || exit 1

    echo
    echo "=== DYNAMIC DEPENDENCIES ==="

    for binary in \
        "$RELEASE/libfprint-2.so.2.0.0" \
        "$RELEASE/ma_engine_worker"
    do
        echo
        echo "--- $(basename "$binary") ---"

        if ! DEPS="$(ldd "$binary" 2>&1)"; then
            echo "$DEPS"
            echo "DEPENDENCY CHECK: FAIL"
            exit 1
        fi

        echo "$DEPS"

        if grep -qi 'not found' <<< "$DEPS"; then
            echo "DEPENDENCY CHECK: FAIL"
            exit 1
        fi
    done

    echo "DEPENDENCIES: PASS"

    echo
    echo "=== DISTRIBUTION LIBFPRINT ABI ==="

    SYSTEM_LIB="$(ldconfig -p |
        awk '$1 == "libfprint-2.so.2" &&
             /x86-64/ && !found {
                 print $NF
                 found=1
             }')" || exit 1

    if [ -z "$SYSTEM_LIB" ]; then
        echo "ERROR: Distribution libfprint not found"
        exit 1
    fi

    echo "Distribution library: $SYSTEM_LIB"

    RELEASE_LIB="$RELEASE/libfprint-2.so.2.0.0"

    SONAME="$(readelf -d "$RELEASE_LIB" |
        grep SONAME)" || exit 1

    echo "$SONAME"

    if ! grep -qF '[libfprint-2.so.2]' <<< "$SONAME"; then
        echo "ERROR: Unexpected library SONAME"
        exit 1
    fi

    SYSTEM_SYMBOLS="$(nm -D --defined-only "$SYSTEM_LIB" |
        awk 'NF >= 3 {print $NF}' | sort -u)" || exit 1

    RELEASE_SYMBOLS="$(nm -D --defined-only "$RELEASE_LIB" |
        awk 'NF >= 3 {print $NF}' | sort -u)" || exit 1

    if [ -z "$SYSTEM_SYMBOLS" ] ||
       [ -z "$RELEASE_SYMBOLS" ]; then
        echo "ERROR: Empty ABI symbol list"
        exit 1
    fi

    MISSING="$(comm -23 \
        <(printf '%s\n' "$SYSTEM_SYMBOLS") \
        <(printf '%s\n' "$RELEASE_SYMBOLS"))" || exit 1

    if [ -n "$MISSING" ]; then
        echo "MISSING DISTRIBUTION SYMBOLS:"
        echo "$MISSING"
        exit 1
    fi

    echo "ABI SYMBOL CHECK: PASS"

    echo
    echo "=== FT105 USB DEVICE ==="

    if lsusb -d 3274:8002; then
        echo "FT105: CONNECTED"
    else
        echo "FT105: NOT CONNECTED"
    fi

    echo
    echo "SYSTEM COMPATIBILITY: PASS"
    echo "===== END ====="
)

if [ "$FT105_SOURCE_MODE" -eq 0 ] && [ "${1:-}" = "--check" ]; then
    check_compatibility
    exit $?
fi

check_conflicts() {
    local FILE PATHS CONTENT VALUE PROPERTY
    local CONFLICTS=0

    echo "===== FPRINTD CONFIGURATION CONFLICTS ====="

    PATHS="$(systemctl show fprintd.service \
        -p DropInPaths --value)" || return 1

    for FILE in $PATHS; do

        if [ "$FILE" = "$DROPIN" ]; then
            echo "OWN CONFIGURATION: $FILE"
            continue
        fi

        echo "REVIEW: $FILE"

        if [ ! -r "$FILE" ]; then
            echo "CONFLICT: Configuration cannot be inspected"
            CONFLICTS=$((CONFLICTS + 1))
            continue
        fi

        CONTENT="$(grep -vE '^[[:space:]]*[#;]' "$FILE")" || true

        if grep -Eq \
            '^[[:space:]]*(Environment|UnsetEnvironment|PassEnvironment)[[:space:]]*=.*(LD_LIBRARY_PATH|LD_PRELOAD|LD_AUDIT)' \
            <<< "$CONTENT"
        then
            echo "CONFLICT: Custom library environment"
            CONFLICTS=$((CONFLICTS + 1))
        fi

        if grep -Eq \
            '^[[:space:]]*(EnvironmentFile|ExecStart|BindPaths|BindReadOnlyPaths|RootDirectory|RootImage|StateDirectory|User|Group|DynamicUser)[[:space:]]*=' \
            <<< "$CONTENT"
        then
            echo "CONFLICT: Custom service or storage configuration"
            CONFLICTS=$((CONFLICTS + 1))
        fi

    done

    echo
    echo "=== MAIN SERVICE UNIT ==="

    VALUE="$(systemctl show fprintd.service \
        -p FragmentPath --value)" || return 1

    echo "FragmentPath: $VALUE"

    case "$VALUE" in
        /usr/lib/systemd/system/fprintd.service|\
        /lib/systemd/system/fprintd.service)
            echo "DISTRIBUTION UNIT LOCATION: PASS"
            ;;
        *)
            echo "CONFLICT: Nonstandard main service unit"
            CONFLICTS=$((CONFLICTS + 1))
            ;;
    esac

    echo
    echo "=== EFFECTIVE SERVICE PROPERTIES ==="

    for PROPERTY in EnvironmentFiles PassEnvironment User Group; do

        VALUE="$(systemctl show fprintd.service \
            -p "$PROPERTY" --value)" || return 1

        if [ -n "$VALUE" ]; then
            echo "CONFLICT: Nonstandard $PROPERTY"
            CONFLICTS=$((CONFLICTS + 1))
        fi

    done

    VALUE="$(systemctl show fprintd.service \
        -p Environment --value)" || return 1

    if grep -Eq '(^|[[:space:]"])(LD_PRELOAD|LD_AUDIT)=' \
        <<< "$VALUE"
    then
        echo "CONFLICT: Effective library injection environment"
        CONFLICTS=$((CONFLICTS + 1))
    fi

    if grep -Eq '(^|[[:space:]"])LD_LIBRARY_PATH=' \
        <<< "$VALUE"
    then
        if [ -f "$DROPIN" ] &&
           python3 -c '
import shlex
import sys

try:
    entries = shlex.split(sys.argv[1])
except ValueError:
    raise SystemExit(1)

paths = [
    entry for entry in entries
    if entry.startswith("LD_LIBRARY_PATH=")
]

raise SystemExit(
    0 if paths == ["LD_LIBRARY_PATH=" + sys.argv[2]] else 1
)
' "$VALUE" "$LIB"
        then
            echo "OWN LIBRARY ENVIRONMENT: PRESENT"
        else
            echo "CONFLICT: Foreign library search path"
            CONFLICTS=$((CONFLICTS + 1))
        fi
    fi

    for PROPERTY in \
        BindPaths BindReadOnlyPaths RootDirectory RootImage
    do
        VALUE="$(systemctl show fprintd.service \
            -p "$PROPERTY" --value)" || return 1

        if [ -n "$VALUE" ]; then
            echo "CONFLICT: Effective $PROPERTY is not empty"
            CONFLICTS=$((CONFLICTS + 1))
        fi
    done

    VALUE="$(systemctl show fprintd.service \
        -p StateDirectory --value)" || return 1

    if [ "$VALUE" != "fprint" ]; then
        echo "CONFLICT: Nonstandard state directory"
        CONFLICTS=$((CONFLICTS + 1))
    fi

    if [ -e /etc/ld.so.preload ]; then
        if [ ! -r /etc/ld.so.preload ]; then
            echo "CONFLICT: Global preload cannot be inspected"
            CONFLICTS=$((CONFLICTS + 1))
        elif grep -qE '^[[:space:]]*[^#[:space:]]' \
            /etc/ld.so.preload
        then
            echo "CONFLICT: Global library preload"
            CONFLICTS=$((CONFLICTS + 1))
        fi
    fi

    echo "TOTAL CONFLICTS: $CONFLICTS"

    if [ "$CONFLICTS" -ne 0 ]; then
        echo "CONFIGURATION CONFLICT CHECK: FAIL"
        echo "Existing configuration must be reviewed manually."
        return 1
    fi

    echo "CONFIGURATION CONFLICT CHECK: PASS"
}

if [ "$FT105_SOURCE_MODE" -eq 0 ] && [ "${1:-}" = "--check-conflicts" ]; then
    check_conflicts
    exit $?
fi

if [ "$FT105_SOURCE_MODE" -eq 0 ] && [ "$EUID" -ne 0 ]; then
    echo "Root privileges required."
    exit 1
fi

acquire_management_lock() {
    local LOCKDIR="/run/ft105-installer"
    local LOCKFILE="$LOCKDIR/management.lock"

    validate_owned_directory /run || return 1

    if [ ! -e "$LOCKDIR" ] && [ ! -L "$LOCKDIR" ]; then
        mkdir -m 0700 -- "$LOCKDIR" || return 1
    fi

    validate_owned_directory "$LOCKDIR" || return 1

    if [ "$(stat -c '%a' "$LOCKDIR")" != "700" ]; then
        echo "ERROR: Unsafe management directory permissions"
        return 1
    fi


    if ! command -v flock >/dev/null; then
        echo "ERROR: flock is required" >&2
        return 1
    fi

    if [ -L "$LOCKFILE" ]; then
        echo "ERROR: Unsafe lock file" >&2
        return 1
    fi

    if [ -e "$LOCKFILE" ]; then
        validate_owned_file "$LOCKFILE" || return 1
    fi

    exec 9>>"$LOCKFILE" || return 1

    if ! validate_owned_file "$LOCKFILE" ||
       [ "$(stat -c '%a' "$LOCKFILE")" != "600" ]
    then
        echo "ERROR: Unsafe management lock permissions"
        exec 9>&-
        return 1
    fi

    if ! flock -n 9; then
        echo "ERROR: Another FT105 management operation is running." >&2
        exec 9>&-
        return 1
    fi

    echo "MANAGEMENT LOCK: ACQUIRED"
}

find_ft105_device() {
    local DEVICES DEVICE NAME
    local FOUND=0

    DEVICES="$(busctl --json=short call \
        net.reactivated.Fprint \
        /net/reactivated/Fprint/Manager \
        net.reactivated.Fprint.Manager GetDevices)" || return 1

    DEVICES="$(python3 -c '
import json
import sys

data = json.load(sys.stdin)

if data.get("type") != "ao":
    raise SystemExit("Unexpected D-Bus response")

for path in data["data"][0]:
    print(path)
' <<< "$DEVICES")" || return 1

    while IFS= read -r DEVICE; do
        [ -n "$DEVICE" ] || continue

        NAME="$(busctl get-property \
            net.reactivated.Fprint \
            "$DEVICE" \
            net.reactivated.Fprint.Device name)" || return 1

        echo "Device: $DEVICE"
        echo "Name: $NAME"

        if [[ "$NAME" == *"FT105"* ]]; then
            FOUND=$((FOUND + 1))
        fi
    done <<< "$DEVICES"

    echo "FT105 devices found: $FOUND"

    if [ "$FOUND" -eq 0 ]; then
        echo "FT105 DETECTION: FAIL"
        return 1
    fi

    echo "FT105 DETECTION: PASS"
}

validate_owned_file() {
    local FILE="$1"
    local MODE

    if [ ! -f "$FILE" ] || [ -L "$FILE" ]; then
        echo "INVALID FILE: $FILE" >&2
        return 1
    fi

    if [ "$(stat -c '%u:%g' "$FILE")" != "0:0" ]; then
        echo "INVALID OWNERSHIP: $FILE" >&2
        return 1
    fi

    MODE="$(stat -c '%a' "$FILE")" || return 1

    if (( (8#$MODE & 8#7022) != 0 )); then
        echo "UNSAFE PERMISSIONS: $FILE" >&2
        return 1
    fi
}

validate_owned_directory() {
    local DIR="$1"
    local MODE

    if [ ! -d "$DIR" ] || [ -L "$DIR" ]; then
        echo "INVALID DIRECTORY: $DIR" >&2
        return 1
    fi

    if [ "$(stat -c '%u:%g' "$DIR")" != "0:0" ]; then
        echo "INVALID DIRECTORY OWNERSHIP: $DIR" >&2
        return 1
    fi

    MODE="$(stat -c '%a' "$DIR")" || return 1

    if (( (8#$MODE & 8#0022) != 0 )); then
        echo "UNSAFE DIRECTORY PERMISSIONS: $DIR" >&2
        return 1
    fi
}

validate_installation_files() {
    local FILE

    validate_owned_directory "$LIB" || return 1
    validate_owned_directory "$(dirname "$LIB")" || return 1
    validate_owned_directory "$UNITDIR" || return 1

    for FILE in \
        "$LIB/worker" \
        "$LIB/engine.dll" \
        "$LIB/libfprint-2.so.2.0.0" \
        "$UNITDIR/$SOCKET" \
        "$UNITDIR/$SERVICE"
    do
        validate_owned_file "$FILE" || return 1
    done

    if [ ! -L "$LIB/libfprint-2.so.2" ] ||
       [ "$(readlink "$LIB/libfprint-2.so.2")" != \
           "libfprint-2.so.2.0.0" ] ||
       [ "$(stat -c '%u:%g' "$LIB/libfprint-2.so.2")" != "0:0" ]
    then
        echo "INVALID LIBRARY SYMLINK" >&2
        return 1
    fi

    if [ -e "$DROPIN" ] || [ -L "$DROPIN" ]; then
        validate_owned_directory "$(dirname "$DROPIN")" || return 1
        validate_owned_file "$DROPIN" || return 1
    fi

    echo "INSTALLATION FILE OWNERSHIP: PASS"
}

manifest_content() {
    local FILE

    for FILE in \
        "$LIB/worker" \
        "$LIB/engine.dll" \
        "$LIB/libfprint-2.so.2.0.0" \
        "$UNITDIR/$SOCKET" \
        "$UNITDIR/$SERVICE"
    do
        sha256sum "$FILE" || return 1
    done

    if [ -f "$DROPIN" ]; then
        sha256sum "$DROPIN" || return 1
    fi

    return 0
}

write_manifest() {
    local TEMP
    local MANIFEST="$LIB/installation.manifest"

    validate_installation_files || return 1

    if [ -e "$MANIFEST" ] || [ -L "$MANIFEST" ]; then
        validate_owned_file "$MANIFEST" || return 1
    fi

    TEMP="$(mktemp "$LIB/.manifest.XXXXXX")" || return 1

    if ! manifest_content > "$TEMP" ||
       ! chmod 0644 "$TEMP" ||
       ! mv -T "$TEMP" "$MANIFEST"
    then
        rm -f -- "$TEMP"
        return 1
    fi

    echo "INSTALLATION MANIFEST: WRITTEN"
}

verify_manifest() {
    local EXPECTED ACTUAL
    local MANIFEST="$LIB/installation.manifest"

    validate_installation_files || return 1
    validate_owned_file "$MANIFEST" || return 1

    EXPECTED="$(cat "$MANIFEST")" || return 1
    ACTUAL="$(manifest_content)" || return 1

    if [ "$EXPECTED" != "$ACTUAL" ]; then
        echo "INSTALLATION MANIFEST: MISMATCH" >&2
        return 1
    fi

    echo "INSTALLATION MANIFEST: PASS"
}

backup_configuration() {
    local DEST="$1"

    verify_manifest || return 1
    validate_owned_directory "$DEST" || return 1

    cp -a -- "$LIB/installation.manifest" \
        "$DEST/installation.manifest" || return 1

    if [ -f "$DROPIN" ]; then
        cp -a -- "$DROPIN" "$DEST/dropin.conf" || return 1
    fi

    echo "CONFIGURATION BACKUP: PASS"
}

restore_configuration() {
    local SOURCE="$1"
    local TEMP

    validate_owned_directory "$SOURCE" || return 1

    validate_owned_file \
        "$SOURCE/installation.manifest" || return 1

    if [ -e "$SOURCE/dropin.conf" ] ||
       [ -L "$SOURCE/dropin.conf" ]; then

        validate_owned_file \
            "$SOURCE/dropin.conf" || return 1

        validate_owned_directory \
            "$(dirname "$DROPIN")" || return 1

        TEMP="$(mktemp "$(dirname "$DROPIN")/.ft105.XXXXXX")" ||
            return 1

        if ! cp -a -- "$SOURCE/dropin.conf" "$TEMP" ||
           ! mv -T -- "$TEMP" "$DROPIN"
        then
            rm -f -- "$TEMP"
            return 1
        fi

    else
        rm -f -- "$DROPIN" || return 1
    fi

    TEMP="$(mktemp "$LIB/.manifest-restore.XXXXXX")" ||
        return 1

    if ! cp -a -- "$SOURCE/installation.manifest" "$TEMP" ||
       ! mv -T -- "$TEMP" "$LIB/installation.manifest"
    then
        rm -f -- "$TEMP"
        return 1
    fi

    verify_manifest || return 1

    echo "CONFIGURATION RESTORE: PASS"
}

write_ft105_dropin() {
    install -d -m 0755 "$(dirname "$DROPIN")"

    cat > "$DROPIN" <<EOF
[Unit]
Requires=$SOCKET
After=$SOCKET

[Service]
Environment=LD_LIBRARY_PATH=$LIB
EOF

    chmod 0644 "$DROPIN"
}

validate_activation() {
    local PID
    local HOST_STATE
    local SERVICE_STATE

    systemctl is-active --quiet "$SOCKET" || return 1
    systemctl is-active --quiet fprintd.service || return 1

    find_ft105_device || return 1

    PID="$(systemctl show fprintd.service \
        -p MainPID --value)" || return 1

    if ! [[ "$PID" =~ ^[1-9][0-9]*$ ]]; then
        echo "ERROR: Invalid fprintd PID"
        return 1
    fi

    grep -qF "$LIB/libfprint-2.so.2.0.0" \
        "/proc/$PID/maps" || return 1

    HOST_STATE="$(stat -Lc '%d:%i' "$STATE")" ||
        return 1

    SERVICE_STATE="$(stat -Lc '%d:%i' \
        "/proc/$PID/root/var/lib/fprint")" ||
        return 1

    test "$HOST_STATE" = "$SERVICE_STATE" ||
        return 1

    echo "ACTIVATION VALIDATION: PASS"
}

cleanup_empty_worker_runtime() {
    local DIRECTORY="$1"

    if [ ! -e "$DIRECTORY" ] && [ ! -L "$DIRECTORY" ]; then
        return 0
    fi

    if [ -L "$DIRECTORY" ] || [ ! -d "$DIRECTORY" ]; then
        echo "WARNING: Unexpected runtime path retained."
        return 0
    fi

    if [ "$(stat -c '%u:%g:%a' -- "$DIRECTORY")" != "0:0:700" ]; then
        echo "WARNING: Unexpected runtime ownership or permissions."
        return 0
    fi

    if rmdir -- "$DIRECTORY" 2>/dev/null; then
        echo "RUNTIME DIRECTORY CLEANUP: PASS"
    else
        echo "WARNING: Runtime directory retained."
    fi

    return 0
}

configuration_transaction() (
    set -euo pipefail

    local ACTION="$1"
    local SNAPSHOT
    local WAS_FPRINTD=0
    local WAS_SOCKET=0
    local PID

    verify_manifest

    if systemctl is-active --quiet fprintd.service; then
        WAS_FPRINTD=1
    fi

    if systemctl is-active --quiet "$SOCKET"; then
        WAS_SOCKET=1
    fi

    SNAPSHOT="$(mktemp -d /var/tmp/ft105-config.XXXXXX)"

    if ! backup_configuration "$SNAPSHOT"; then
        rm -f -- "$SNAPSHOT/installation.manifest" \
            "$SNAPSHOT/dropin.conf"
        rmdir "$SNAPSHOT"
        exit 1
    fi

    transaction_cleanup() {
        local RC=$?
        local RESTORE_OK=1

        trap - EXIT INT TERM
        set +e

        if [ "$RC" -ne 0 ]; then
            echo "CONFIGURATION TRANSACTION FAILED"
            echo "RESTORING PREVIOUS CONFIGURATION"

            systemctl stop fprintd.service || RESTORE_OK=0
            systemctl stop "$SOCKET" || RESTORE_OK=0
            systemctl stop 'ft105-worker@*.service' ||
                RESTORE_OK=0

            restore_configuration "$SNAPSHOT" ||
                RESTORE_OK=0

            systemctl daemon-reload || RESTORE_OK=0

            if [ "$WAS_SOCKET" -eq 1 ]; then
                systemctl start "$SOCKET" || RESTORE_OK=0
            fi

            if [ "$WAS_FPRINTD" -eq 1 ]; then
                systemctl start fprintd.service ||
                    RESTORE_OK=0
            fi

            if [ "$RESTORE_OK" -ne 1 ]; then
                echo "ROLLBACK INCOMPLETE"
                echo "RECOVERY BACKUP: $SNAPSHOT"
                exit 1
            fi

            echo "CONFIGURATION ROLLBACK: PASS"
        fi

        rm -f -- "$SNAPSHOT/installation.manifest" \
            "$SNAPSHOT/dropin.conf"

        rmdir "$SNAPSHOT"

        exit "$RC"
    }

    trap transaction_cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    systemctl stop fprintd.service

    case "$ACTION" in
        enable)
            write_ft105_dropin

            systemctl daemon-reload
            systemctl start fprintd.service

            validate_activation
            ;;

        disable)
            rm -f -- "$DROPIN"

            systemctl daemon-reload
            systemctl stop "$SOCKET"
            systemctl stop 'ft105-worker@*.service'

            cleanup_empty_worker_runtime /run/ft105

            if [ "$WAS_FPRINTD" -eq 1 ]; then
                systemctl start fprintd.service
            fi
            ;;

        *)
            echo "INVALID TRANSACTION ACTION"
            exit 2
            ;;
    esac

    write_manifest
    verify_manifest

    echo "CONFIGURATION TRANSACTION: PASS"
)

enable_ft105() (
    set -euo pipefail

    echo "===== FT105 ACTIVATION ====="

    verify_manifest
    validate_engine_file "$LIB/engine.dll"
    check_conflicts

    if [ -f "$DROPIN" ]; then
        echo "FT105 already enabled."
        exit 0
    fi

    if ! lsusb -d 3274:8002 >/dev/null; then
        echo "ERROR: FT105 not connected."
        exit 1
    fi

    configuration_transaction enable

    echo "FT105 ACTIVATION: PASS"
)

disable_ft105() (
    set -euo pipefail

    echo "===== FT105 DEACTIVATION ====="

    verify_manifest

    if [ ! -e "$DROPIN" ]; then
        echo "FT105 already disabled."
        exit 0
    fi

    configuration_transaction disable

    echo "FT105 DEACTIVATION: PASS"
    echo "Installed files and enrolled fingerprints preserved."
)

validate_engine_file() {
    local FILE="$1"
    local SIZE DIGEST VERSION

    if [ -L "$FILE" ] || [ ! -f "$FILE" ]; then
        echo "ERROR: Invalid engine file: $FILE"
        return 1
    fi

    SIZE="$(stat -c '%s' -- "$FILE")" || return 1

    case "$SIZE" in
        194200|236160)
            ;;
        *)
            echo "ERROR: Unsupported engine size: $SIZE"
            return 1
            ;;
    esac

    DIGEST="$(sha256sum < "$FILE")" || return 1
    DIGEST="${DIGEST%% *}"

    case "$SIZE:$DIGEST" in
        194200:11b2223a75bf206b3500ba5764e9a4fbf5e58422549fa6a6d3f5598f3fa77728)
            VERSION="17.26.33.81"
            ;;
        236160:309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb)
            VERSION="16.4.29.7"
            ;;
        *)
            echo "ERROR: Unsupported or modified engine."
            echo "WARNING: Unknown engines are untested."
            echo "Use fetch-engine.sh --list for supported versions."
            return 1
            ;;
    esac

    echo "ENGINE VERSION: $VERSION"
    echo "ENGINE SHA256: $DIGEST"
    echo "ENGINE VALIDATION: PASS"
}

replace_installed_binary() {
    local SOURCE="$1"
    local DEST="$2"
    local TEMP

    TEMP="$(mktemp "$LIB/.binary-update.XXXXXX")" ||
        return 1

    if ! install -o root -g root -m 0755 "$SOURCE" "$TEMP" ||
       ! mv -T -- "$TEMP" "$DEST"
    then
        rm -f -- "$TEMP"
        return 1
    fi
}

update_ft105() (
    set -euo pipefail

    local SNAPSHOT
    local ENABLED=0
    local WAS_FPRINTD=0
    local WAS_SOCKET=0
    local BINARIES_CHANGED=0

    echo "===== FT105 UPDATE ====="

    verify_manifest
    validate_engine_file "$LIB/engine.dll"
    check_conflicts
    verify_release

    if cmp -s "$RELEASE/ma_engine_worker" "$LIB/worker" &&
       cmp -s "$RELEASE/libfprint-2.so.2.0.0" \
           "$LIB/libfprint-2.so.2.0.0"
    then
        echo "FT105 ALREADY UP TO DATE"
        exit 0
    fi

    if [ -f "$DROPIN" ]; then
        ENABLED=1

        if ! lsusb -d 3274:8002 >/dev/null; then
            echo "ERROR: FT105 not connected."
            exit 1
        fi
    fi

    if systemctl is-active --quiet fprintd.service; then
        WAS_FPRINTD=1
    fi

    if systemctl is-active --quiet "$SOCKET"; then
        WAS_SOCKET=1
    fi

    if [ "$ENABLED" -eq 0 ] && [ "$WAS_SOCKET" -eq 1 ]; then
        echo "ERROR: Unexpected active worker socket."
        exit 1
    fi

    SNAPSHOT="$(mktemp -d /var/tmp/ft105-update.XXXXXX)"

    prepare_update() {
        backup_configuration "$SNAPSHOT" || return 1

        cp -a -- "$LIB/worker" \
            "$SNAPSHOT/worker" || return 1

        cp -a -- "$LIB/libfprint-2.so.2.0.0" \
            "$SNAPSHOT/libfprint-2.so.2.0.0" || return 1

        mkdir -m 0700 "$SNAPSHOT/new" || return 1

        for FILE in \
            ma_engine_worker \
            libfprint-2.so.2.0.0 \
            SHA256SUMS
        do
            cp -- "$RELEASE/$FILE" \
                "$SNAPSHOT/new/$FILE" || return 1
        done

        verify_release "$SNAPSHOT/new" || return 1
        check_compatibility "$SNAPSHOT/new" || return 1

        echo "UPDATE BACKUP AND STAGING: PASS"
    }

    if ! prepare_update; then
        echo "UPDATE PREPARATION FAILED"
        echo "BACKUP DIRECTORY: $SNAPSHOT"
        exit 1
    fi

    update_cleanup() {
        local RC=$?
        local RESTORE_OK=1

        trap - EXIT INT TERM
        set +e

        if [ "$RC" -ne 0 ]; then
            echo "UPDATE FAILED - STARTING ROLLBACK"

            if [ "$ENABLED" -eq 1 ]; then
                systemctl stop fprintd.service || RESTORE_OK=0
                systemctl stop "$SOCKET" || RESTORE_OK=0
                systemctl stop 'ft105-worker@*.service' ||
                    RESTORE_OK=0
            fi

            if [ "$BINARIES_CHANGED" -eq 1 ] &&
               [ "$RESTORE_OK" -eq 1 ]
            then
                replace_installed_binary \
                    "$SNAPSHOT/worker" "$LIB/worker" ||
                    RESTORE_OK=0

                replace_installed_binary \
                    "$SNAPSHOT/libfprint-2.so.2.0.0" \
                    "$LIB/libfprint-2.so.2.0.0" ||
                    RESTORE_OK=0

                restore_configuration "$SNAPSHOT" ||
                    RESTORE_OK=0
            fi

            if [ "$RESTORE_OK" -eq 1 ]; then
                verify_manifest || RESTORE_OK=0
            fi

            if [ "$RESTORE_OK" -eq 1 ] &&
               [ "$ENABLED" -eq 1 ]
            then
                if [ "$WAS_SOCKET" -eq 1 ]; then
                    systemctl start "$SOCKET" ||
                        RESTORE_OK=0
                fi

                if [ "$WAS_FPRINTD" -eq 1 ]; then
                    systemctl start fprintd.service ||
                        RESTORE_OK=0
                fi
            fi

            if [ "$RESTORE_OK" -ne 1 ]; then
                echo "UPDATE ROLLBACK INCOMPLETE"
                echo "RECOVERY BACKUP: $SNAPSHOT"
                exit 1
            fi

            echo "UPDATE ROLLBACK: PASS"
        fi

        echo "PREVIOUS VERSION BACKUP: $SNAPSHOT"
        exit "$RC"
    }

    trap update_cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if [ "$ENABLED" -eq 1 ]; then
        systemctl stop fprintd.service
        systemctl stop "$SOCKET"
        systemctl stop 'ft105-worker@*.service'
    fi

    BINARIES_CHANGED=1

    replace_installed_binary \
        "$SNAPSHOT/new/ma_engine_worker" \
        "$LIB/worker"

    replace_installed_binary \
        "$SNAPSHOT/new/libfprint-2.so.2.0.0" \
        "$LIB/libfprint-2.so.2.0.0"

    cmp -s "$SNAPSHOT/new/ma_engine_worker" \
        "$LIB/worker"

    cmp -s "$SNAPSHOT/new/libfprint-2.so.2.0.0" \
        "$LIB/libfprint-2.so.2.0.0"

    if [ "$ENABLED" -eq 1 ]; then
        systemctl start fprintd.service

        validate_activation
    fi

    write_manifest
    verify_manifest

    echo "FT105 UPDATE: SUCCESS"
    echo "Engine DLL and enrolled fingerprints preserved."
)


confirm_ft105_purge() {
    local ANSWER

    echo
    echo "WARNING: All enrolled FT105 fingerprints will be removed."
    echo "This affects all users of this computer."
    echo "Fingerprints belonging to other drivers will be preserved."
    echo "Deleted fingerprints cannot be restored by this installer."
    echo

    if [ ! -t 0 ]; then
        echo "ERROR: Interactive confirmation required." >&2
        return 1
    fi

    printf 'Type PURGE to confirm: '

    if ! IFS= read -r ANSWER; then
        echo "PURGE CANCELLED"
        return 1
    fi

    if [ "$ANSWER" != "PURGE" ]; then
        echo "PURGE CANCELLED"
        return 1
    fi

    echo "PURGE CONFIRMED"
}

validate_purge_mounts() {
    python3 - "$STATE" <<'PY'
import os
import re
import sys

storage = os.path.normpath(sys.argv[1])

def decode_mount_path(value):
    return re.sub(
        r"\\([0-7]{3})",
        lambda match: chr(int(match.group(1), 8)),
        value
    )

try:
    with open("/proc/self/mountinfo") as stream:
        for line in stream:
            fields = line.split()

            if len(fields) < 10 or " - " not in line:
                raise ValueError("Invalid mount information")

            mountpoint = decode_mount_path(fields[4])

            if (
                mountpoint == storage
                or mountpoint.startswith(storage + "/")
            ):
                print(
                    "ERROR: Mount inside fingerprint storage.",
                    file=sys.stderr
                )
                sys.exit(1)

except (OSError, ValueError) as error:
    print(f"ERROR: Cannot validate storage mounts: {error}",
          file=sys.stderr)
    sys.exit(1)

print("FINGERPRINT STORAGE MOUNTS: PASS")
PY
}

purge_ft105_fingerprints() (
    set -euo pipefail
    shopt -s nullglob dotglob

    local MODE="${1:-}"
    local USERDIR
    local DRIVERDIR
    local DEVICEDIR
    local TEMPLATE
    local COUNT=0

    local -a DIRECTORIES=()
    local -a TEMPLATES=()

    case "$MODE" in
        --check|--delete)
            ;;
        *)
            echo "ERROR: Invalid purge operation." >&2
            exit 2
            ;;
    esac

    if [ ! -e "$STATE" ] && [ ! -L "$STATE" ]; then
        echo "FT105 fingerprint templates: 0"
        exit 0
    fi

    validate_owned_directory "$STATE" || exit 1
    validate_purge_mounts || exit 1

    for USERDIR in "$STATE"/*; do
        if [ -L "$USERDIR" ]; then
            echo "ERROR: Unexpected storage symlink." >&2
            exit 1
        fi

        [ -d "$USERDIR" ] || continue

        DRIVERDIR="$USERDIR/ft105"

        if [ ! -e "$DRIVERDIR" ] &&
           [ ! -L "$DRIVERDIR" ]; then
            continue
        fi

        validate_owned_directory "$USERDIR" || exit 1
        validate_owned_directory "$DRIVERDIR" || exit 1

        DIRECTORIES+=("$DRIVERDIR")

        for DEVICEDIR in "$DRIVERDIR"/*; do
            validate_owned_directory "$DEVICEDIR" || exit 1

            DIRECTORIES+=("$DEVICEDIR")

            for TEMPLATE in "$DEVICEDIR"/*; do
                validate_owned_file "$TEMPLATE" || exit 1

                if [[ ! "${TEMPLATE##*/}" =~ ^[1-9a]$ ]]; then
                    echo "ERROR: Unexpected FT105 storage entry." >&2
                    exit 1
                fi

                if [ "$(stat -c '%h' "$TEMPLATE")" != 1 ]; then
                    echo "ERROR: Unexpected template hard link." >&2
                    exit 1
                fi

                TEMPLATES+=("$TEMPLATE")
                COUNT=$((COUNT + 1))
            done
        done
    done

    echo "FT105 fingerprint templates: $COUNT"

    if [ "$MODE" = "--check" ]; then
        echo "FT105 PURGE PREFLIGHT: PASS"
        exit 0
    fi

    for TEMPLATE in "${TEMPLATES[@]}"; do
        rm -- "$TEMPLATE" || {
            echo "ERROR: Fingerprint purge incomplete." >&2
            exit 1
        }
    done

    local INDEX

    for ((INDEX=${#DIRECTORIES[@]}-1; INDEX>=0; INDEX--)); do
        rmdir -- "${DIRECTORIES[$INDEX]}" || {
            echo "ERROR: Fingerprint directory cleanup incomplete." >&2
            exit 1
        }
    done

    echo "FT105 FINGERPRINT PURGE: PASS"
)

validate_purge_storage() (
    local PROPERTY
    local VALUE

    check_conflicts || exit 1

    if [ "$STATE" != "/var/lib/fprint" ]; then
        echo "ERROR: Nonstandard fingerprint storage path." >&2
        exit 1
    fi

    VALUE="$(systemctl show fprintd.service \
        -p StateDirectory --value)" || exit 1

    if [ "$VALUE" != fprint ]; then
        echo "ERROR: Nonstandard fprintd state directory." >&2
        exit 1
    fi

    for PROPERTY in \
        BindPaths \
        BindReadOnlyPaths \
        RootDirectory \
        RootImage \
        TemporaryFileSystem \
        EnvironmentFiles \
        PassEnvironment
    do
        VALUE="$(systemctl show fprintd.service \
            -p "$PROPERTY" --value)" || exit 1

        if [ -n "$VALUE" ]; then
            echo "ERROR: Nonstandard fprintd property: $PROPERTY" >&2
            exit 1
        fi
    done

    VALUE="$(systemctl show fprintd.service \
        -p Environment --value)" || exit 1

    if [ -n "$VALUE" ] &&
       [ "$VALUE" != "LD_LIBRARY_PATH=$LIB" ]; then

        echo "ERROR: Nonstandard fprintd environment." >&2
        exit 1
    fi

    if [ "$(realpath -e /var/lib)" != /var/lib ]; then
        echo "ERROR: Nonstandard storage parent path." >&2
        exit 1
    fi

    if [ -e "$STATE" ] || [ -L "$STATE" ]; then
        validate_owned_directory "$STATE" || exit 1

        if [ "$(realpath -e "$STATE")" != "$STATE" ]; then
            echo "ERROR: Redirected fingerprint storage." >&2
            exit 1
        fi
    fi

    echo "STANDARD PURGE STORAGE: PASS"
)

purge_ft105_offline() (
    set -euo pipefail

    local MASK="/run/systemd/system/fprintd.service"
    local MASK_CREATED=0
    local WAS_ACTIVE=0
    local LOAD_STATE
    local UNIT_STATE
    local ACTIVE_STATE

    LOAD_STATE="$(systemctl show fprintd.service \
        -p LoadState --value)" || exit 1

    UNIT_STATE="$(systemctl show fprintd.service \
        -p UnitFileState --value)" || exit 1

    ACTIVE_STATE="$(systemctl show fprintd.service \
        -p ActiveState --value)" || exit 1

    if [ "$LOAD_STATE" != loaded ] ||
       [[ "$UNIT_STATE" == masked* ]] ||
       [ -e "$MASK" ] || [ -L "$MASK" ]; then

        echo "ERROR: Existing fprintd mask or unexpected service state." >&2
        exit 1
    fi

    case "$ACTIVE_STATE" in
        active)
            WAS_ACTIVE=1
            ;;

        inactive)
            ;;

        *)
            echo "ERROR: Unexpected fprintd activity state." >&2
            exit 1
            ;;
    esac

    restore_fprintd() {
        local RC="$?"
        local RESTORE_FAILED=0

        trap - EXIT
        trap '' INT TERM HUP

        if [ "$MASK_CREATED" -eq 1 ]; then
            if [ -L "$MASK" ] &&
               [ "$(readlink "$MASK")" = /dev/null ]; then

                rm -- "$MASK" || RESTORE_FAILED=1
            else
                echo "ERROR: Runtime mask changed unexpectedly." >&2
                RESTORE_FAILED=1
            fi

            systemctl daemon-reload || RESTORE_FAILED=1

            if [ "$WAS_ACTIVE" -eq 1 ] &&
               [ "$RESTORE_FAILED" -eq 0 ]; then
                systemctl start fprintd.service ||
                    RESTORE_FAILED=1
            fi
        fi

        if [ "$RESTORE_FAILED" -ne 0 ]; then
            echo "ERROR: FPRINTD RESTORATION INCOMPLETE" >&2
            exit 1
        fi

        echo "FPRINTD SERVICE RESTORATION: PASS"
        exit "$RC"
    }

    trap restore_fprintd EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    ln -s -- /dev/null "$MASK" || exit 1

    MASK_CREATED=1

    systemctl daemon-reload || exit 1

    if [ "$(systemctl show fprintd.service \
        -p LoadState --value)" != masked ]; then

        echo "ERROR: fprintd masking failed." >&2
        exit 1
    fi

    systemctl stop fprintd.service || exit 1

    if [ "$(systemctl show fprintd.service \
        -p ActiveState --value)" != inactive ]; then

        echo "ERROR: fprintd is not inactive." >&2
        exit 1
    fi

    if [ "$(systemctl show fprintd.service \
        -p MainPID --value)" != 0 ]; then

        echo "ERROR: fprintd process still exists." >&2
        exit 1
    fi

    echo "FPRINTD OFFLINE VALIDATION: PASS"

    purge_ft105_fingerprints --delete || exit 1
)

uninstall_ft105() (
    set -euo pipefail

    local SNAPSHOT
    local FILE
    local ENABLED=0
    local WAS_FPRINTD=0
    local WAS_SOCKET=0

    echo "===== FT105 UNINSTALL ====="

    verify_manifest

    if [ -f "$DROPIN" ]; then
        ENABLED=1
    fi

    if systemctl is-active --quiet fprintd.service; then
        WAS_FPRINTD=1
    fi

    if systemctl is-active --quiet "$SOCKET"; then
        WAS_SOCKET=1
    fi

    if [ "$ENABLED" -eq 0 ] && [ "$WAS_SOCKET" -eq 1 ]; then
        echo "ERROR: Unexpected active worker socket."
        exit 1
    fi

    SNAPSHOT="$(mktemp -d /var/tmp/ft105-uninstall.XXXXXX)"

    prepare_uninstall() {
        backup_configuration "$SNAPSHOT" || return 1

        for FILE in \
            worker \
            engine.dll \
            libfprint-2.so.2.0.0 \
            libfprint-2.so.2
        do
            cp -a -- "$LIB/$FILE" \
                "$SNAPSHOT/$FILE" || return 1
        done

        cp -a -- "$UNITDIR/$SOCKET" \
            "$SNAPSHOT/$SOCKET" || return 1

        cp -a -- "$UNITDIR/$SERVICE" \
            "$SNAPSHOT/$SERVICE" || return 1

        echo "UNINSTALL BACKUP: PASS"
    }

    if ! prepare_uninstall; then
        echo "UNINSTALL PREPARATION FAILED"
        echo "BACKUP DIRECTORY: $SNAPSHOT"
        exit 1
    fi

    uninstall_cleanup() {
        local RC=$?
        local RESTORE_OK=1

        trap - EXIT INT TERM
        set +e

        if [ "$RC" -ne 0 ]; then
            echo "UNINSTALL FAILED - STARTING ROLLBACK"

            if [ "$ENABLED" -eq 1 ]; then
                systemctl stop fprintd.service ||
                    RESTORE_OK=0
                systemctl stop "$SOCKET" ||
                    RESTORE_OK=0
                systemctl stop 'ft105-worker@*.service' ||
                    RESTORE_OK=0
            fi

            if [ "$RESTORE_OK" -eq 1 ]; then
                install -d -o root -g root -m 0755 "$LIB" ||
                    RESTORE_OK=0

                for FILE in \
                    worker \
                    engine.dll \
                    libfprint-2.so.2.0.0 \
                    libfprint-2.so.2
                do
                    cp -a --remove-destination \
                        "$SNAPSHOT/$FILE" "$LIB/$FILE" ||
                        RESTORE_OK=0
                done

                for FILE in "$SOCKET" "$SERVICE"; do
                    cp -a --remove-destination \
                        "$SNAPSHOT/$FILE" "$UNITDIR/$FILE" ||
                        RESTORE_OK=0
                done

                restore_configuration "$SNAPSHOT" ||
                    RESTORE_OK=0

                systemctl daemon-reload ||
                    RESTORE_OK=0
            fi

            if [ "$RESTORE_OK" -eq 1 ]; then
                verify_manifest || RESTORE_OK=0
            fi

            if [ "$RESTORE_OK" -eq 1 ] &&
               [ "$ENABLED" -eq 1 ]
            then
                if [ "$WAS_SOCKET" -eq 1 ]; then
                    systemctl start "$SOCKET" ||
                        RESTORE_OK=0
                fi

                if [ "$WAS_FPRINTD" -eq 1 ]; then
                    systemctl start fprintd.service ||
                        RESTORE_OK=0
                fi
            fi

            if [ "$RESTORE_OK" -ne 1 ]; then
                echo "UNINSTALL ROLLBACK INCOMPLETE"
                echo "RECOVERY BACKUP: $SNAPSHOT"
                exit 1
            fi

            echo "UNINSTALL ROLLBACK: PASS"
        fi

        echo "INSTALLATION BACKUP: $SNAPSHOT"
        exit "$RC"
    }

    trap uninstall_cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if [ "$ENABLED" -eq 1 ]; then
        systemctl stop fprintd.service
        systemctl stop "$SOCKET"
        systemctl stop 'ft105-worker@*.service'
    fi

    if [ -e /run/ft105 ] || [ -L /run/ft105 ]; then
        if [ -L /run/ft105 ] ||
           [ ! -d /run/ft105 ] ||
           [ "$(stat -c '%u:%g:%a' /run/ft105)" != "0:0:700" ]
        then
            echo "ERROR: Unsafe FT105 runtime directory."
            exit 1
        fi

        if ! rmdir -- /run/ft105; then
            echo "ERROR: FT105 runtime directory is not empty or cannot be removed."
            exit 1
        fi
    fi

    echo "RUNTIME DIRECTORY CLEANUP: PASS"

    rm -f -- "$DROPIN"

    rm -f -- \
        "$UNITDIR/$SOCKET" \
        "$UNITDIR/$SERVICE"

    systemctl daemon-reload

    rm -f -- \
        "$LIB/worker" \
        "$LIB/engine.dll" \
        "$LIB/libfprint-2.so.2" \
        "$LIB/libfprint-2.so.2.0.0" \
        "$LIB/installation.manifest"

    if ! rmdir -- "$LIB"; then
        echo "NOTICE: Installation directory retained."
        echo "Unmanaged files were not removed."
    fi

    if [ "$ENABLED" -eq 1 ] &&
       [ "$WAS_FPRINTD" -eq 1 ]
    then
        systemctl start fprintd.service
    fi

    for FILE in \
        "$DROPIN" \
        "$UNITDIR/$SOCKET" \
        "$UNITDIR/$SERVICE" \
        "$LIB/worker" \
        "$LIB/engine.dll" \
        "$LIB/libfprint-2.so.2" \
        "$LIB/libfprint-2.so.2.0.0" \
        "$LIB/installation.manifest"
    do
        if [ -e "$FILE" ] || [ -L "$FILE" ]; then
            echo "ERROR: Managed file remains: $FILE"
            exit 1
        fi
    done

    echo "FT105 UNINSTALL: SUCCESS"
    echo "Enrolled fingerprints preserved."
)


uninstall_ft105_with_purge() (
    set -euo pipefail

    echo "===== FT105 UNINSTALL WITH PURGE ====="

    verify_manifest || exit 1

    validate_purge_storage || exit 1

    purge_ft105_fingerprints --check || exit 1

    confirm_ft105_purge || exit 1

    echo
    echo "=== DRIVER UNINSTALLATION ==="

    uninstall_ft105

    echo
    echo "=== FINGERPRINT STORAGE REVALIDATION ==="

    if ! validate_purge_storage; then
        echo "ERROR: Driver removed, fingerprint purge not performed." >&2
        exit 1
    fi

    echo
    echo "=== FINGERPRINT PURGE ==="

    if ! purge_ft105_offline; then
        echo "ERROR: Driver removed, purge or service restoration incomplete." >&2
        exit 1
    fi

    echo
    echo "FT105 UNINSTALL WITH PURGE: SUCCESS"
)

if [ "$FT105_SOURCE_MODE" -eq 1 ]; then
    return 0
fi

acquire_management_lock

if [ "${1:-}" = "--uninstall" ]; then
    if [ "$PURGE_REQUESTED" -eq 1 ]; then
        uninstall_ft105_with_purge
        exit $?
    fi

    uninstall_ft105
    exit $?
fi

if [ "${1:-}" = "--update" ]; then
    update_ft105
    exit $?
fi

if [ "${1:-}" = "--enable" ]; then
    enable_ft105
    exit $?
fi

if [ "${1:-}" = "--disable" ]; then
    disable_ft105
    exit $?
fi

echo "===== INSTALLATION PREFLIGHT ====="

check_conflicts

if ! lsusb -d 3274:8002 >/dev/null; then
    echo "FT105 NOT CONNECTED"
    exit 1
fi

for path in \
    "$LIB" "$DROPIN" \
    "$UNITDIR/$SOCKET" "$UNITDIR/$SERVICE" \
    /run/ft105
do
    if [ -e "$path" ] || [ -L "$path" ]; then
        echo "INSTALLATION ABORTED: $path already exists"
        exit 1
    fi
done

if systemctl cat "$SOCKET" >/dev/null 2>&1 ||
   systemctl cat "$SERVICE" >/dev/null 2>&1
then
    echo "INSTALLATION ABORTED: existing systemd unit"
    exit 1
fi

DLL_LIST="$(find "$PROJECT/blobs" -type f \
    -iname MicroarrayFingerprintAdapter.dll -print)" ||
    exit 1

if [ -z "$DLL_LIST" ]; then
    echo "ERROR: Engine DLL not found"
    exit 1
fi

mapfile -t DLL_CANDIDATES <<< "$DLL_LIST"

if [ "${#DLL_CANDIDATES[@]}" -ne 1 ]; then
    echo "ERROR: Multiple engine DLL candidates"
    printf '%s\n' "${DLL_CANDIDATES[@]}"
    exit 1
fi

DLL="${DLL_CANDIDATES[0]}"

validate_engine_file "$DLL"
test -f "$RELEASE/ma_engine_worker"
test -f "$RELEASE/libfprint-2.so.2.0.0"
verify_release

echo "===== PREPARING INSTALLATION STAGE ====="

INSTALL_STAGE="$(mktemp -d /var/tmp/ft105-install.XXXXXX)"

cleanup_install_stage() {
    rm -f -- \
        "$INSTALL_STAGE/ma_engine_worker" \
        "$INSTALL_STAGE/libfprint-2.so.2.0.0" \
        "$INSTALL_STAGE/SHA256SUMS" \
        "$INSTALL_STAGE/engine.dll" || return 1

    rmdir -- "$INSTALL_STAGE"
}

trap cleanup_install_stage EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

for FILE in \
    ma_engine_worker \
    libfprint-2.so.2.0.0 \
    SHA256SUMS
do
    install -m 0600 \
        "$RELEASE/$FILE" \
        "$INSTALL_STAGE/$FILE"
done

install -m 0600 "$DLL" "$INSTALL_STAGE/engine.dll"
validate_engine_file "$INSTALL_STAGE/engine.dll"

verify_release "$INSTALL_STAGE"

check_compatibility "$INSTALL_STAGE"

RELEASE="$INSTALL_STAGE"
DLL="$INSTALL_STAGE/engine.dll"

echo "INSTALLATION STAGING: PASS"
echo "PREFLIGHT: PASS"


WAS_FPRINTD=0

if systemctl is-active --quiet fprintd.service; then
    WAS_FPRINTD=1
fi

rollback() {
    local RC=$?
    local RESTORE_OK=1
    local FILE

    trap - EXIT INT TERM

    if [ "$RC" -eq 0 ]; then
        return 0
    fi

    set +e

    echo "===== INSTALLATION FAILED ====="

    journalctl -b -u fprintd \
        -u 'ft105-worker@*.service' \
        -n 40 --no-pager

    systemctl stop fprintd.service || RESTORE_OK=0

    if systemctl cat "$SOCKET" >/dev/null 2>&1; then
        systemctl stop "$SOCKET" || RESTORE_OK=0
        systemctl stop 'ft105-worker@*.service' ||
            RESTORE_OK=0
    fi

    if [ "$RESTORE_OK" -eq 1 ]; then
        rm -f -- \
            "$DROPIN" \
            "$UNITDIR/$SOCKET" \
            "$UNITDIR/$SERVICE" ||
            RESTORE_OK=0

        systemctl daemon-reload || RESTORE_OK=0

        rm -f -- \
            "$LIB/installation.manifest" \
            "$LIB/worker" \
            "$LIB/engine.dll" \
            "$LIB/libfprint-2.so.2" \
            "$LIB/libfprint-2.so.2.0.0" ||
            RESTORE_OK=0

        for DIRECTORY in "$LIB" /run/ft105; do
            if [ -d "$DIRECTORY" ]; then
                rmdir -- "$DIRECTORY" ||
                    RESTORE_OK=0
            fi
        done
    fi

    for FILE in \
        "$DROPIN" \
        "$UNITDIR/$SOCKET" \
        "$UNITDIR/$SERVICE" \
        "$LIB/installation.manifest" \
        "$LIB/worker" \
        "$LIB/engine.dll" \
        "$LIB/libfprint-2.so.2" \
        "$LIB/libfprint-2.so.2.0.0"
    do
        if [ -e "$FILE" ] || [ -L "$FILE" ]; then
            echo "ROLLBACK: Remaining file: $FILE"
            RESTORE_OK=0
        fi
    done

    if [ "$RESTORE_OK" -eq 1 ] &&
       [ "$WAS_FPRINTD" -eq 1 ]
    then
        systemctl start fprintd.service ||
            RESTORE_OK=0
    fi

    cleanup_install_stage || RESTORE_OK=0

    if [ "$RESTORE_OK" -eq 1 ]; then
        echo "INSTALLATION ROLLBACK: PASS"
    else
        echo "INSTALLATION ROLLBACK INCOMPLETE"
        echo "Manual recovery required."
        exit 1
    fi

    exit "$RC"
}

trap rollback EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo
echo "===== INSTALLING VERIFIED BINARIES ====="

systemctl stop fprintd

install -d -m 0755 "$LIB"

install -m 0755 "$RELEASE/ma_engine_worker" "$LIB/worker"
install -m 0644 "$DLL" "$LIB/engine.dll"

install -m 0755 \
    "$RELEASE/libfprint-2.so.2.0.0" \
    "$LIB/libfprint-2.so.2.0.0"

ln -s libfprint-2.so.2.0.0 "$LIB/libfprint-2.so.2"

cmp -s "$RELEASE/ma_engine_worker" "$LIB/worker"
cmp -s "$RELEASE/libfprint-2.so.2.0.0" \
    "$LIB/libfprint-2.so.2.0.0"
cmp -s "$DLL" "$LIB/engine.dll"

echo "BINARIES INSTALLED: PASS"

echo
echo "===== INSTALLING WORKER SOCKET ====="

cat > "$UNITDIR/$SOCKET" <<EOF
[Unit]
Description=FT105 biometric worker socket

[Socket]
ListenStream=/run/ft105/worker.sock
Accept=yes
SocketUser=root
SocketGroup=root
SocketMode=0600
DirectoryMode=0700
RemoveOnStop=yes
MaxConnections=4
EOF

cat > "$UNITDIR/$SERVICE" <<EOF
[Unit]
Description=Isolated FT105 biometric worker
CollectMode=inactive-or-failed

[Service]
Type=exec
ExecStart=$LIB/worker $LIB/engine.dll
StandardInput=socket
StandardOutput=socket
StandardError=journal
DynamicUser=yes
NoNewPrivileges=yes
PrivateDevices=yes
PrivateNetwork=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=strict
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_UNIX
RestrictSUIDSGID=yes
LockPersonality=yes
MemoryDenyWriteExecute=yes
CapabilityBoundingSet=
UMask=0077
RuntimeMaxSec=300s
LimitCORE=0
RestrictNamespaces=yes
SystemCallArchitectures=native
ProtectClock=yes
ProtectKernelLogs=yes
ProtectHostname=yes
RestrictRealtime=yes
SystemCallFilter=~socket socketpair io_uring_setup
SystemCallErrorNumber=EPERM
InaccessiblePaths=-/var/lib/fprint -/var/lib/ft105-fprint -/run/user
TimeoutStopSec=3s
EOF

chmod 0644 "$UNITDIR/$SOCKET" "$UNITDIR/$SERVICE"

echo
echo "===== FPRINTD INTEGRATION ====="

write_ft105_dropin

systemctl daemon-reload
systemctl start fprintd

echo
echo "===== INSTALLATION VALIDATION ====="

systemctl is-active "$SOCKET"
systemctl is-active fprintd

stat -c '%A %U:%G %n' \
    /run/ft105 /run/ft105/worker.sock

test "$(stat -c '%u:%a' /run/ft105)" = "0:700"
test "$(stat -c '%u:%a' /run/ft105/worker.sock)" = "0:600"

validate_activation

echo "LIBRARY VALIDATION: PASS"
echo "STANDARD FINGERPRINT STORAGE: PASS"

echo
echo "===== RECORDING INSTALLATION MANIFEST ====="

write_manifest
verify_manifest

cleanup_install_stage

trap - EXIT INT TERM

echo "FT105 PERMANENT INSTALLATION: SUCCESS"
