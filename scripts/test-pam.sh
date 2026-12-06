#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
set -eu
set -o pipefail
umask 077

prompt() {
    printf '\033[1;33m%s\033[0m\n' "$1"
}

finger_prompt() {
    local COLOR="$1"
    local MESSAGE="$2"

    printf '\033[1;%sm%s\033[0m\n' \
        "$COLOR" "$MESSAGE"
}

enrollment_progress() {
    local LINE
    local COUNT=0
    local DUPLICATE_CHECK_DONE=0

    while IFS= read -r LINE; do
        printf '%s\n' "$LINE" >> "$STAGE/enroll.log"

        case "$LINE" in
            "Using device "*|*"Enrolling "*)
                ;;

            *"Enroll result: enroll-stage-passed"*)
                if [ "$DUPLICATE_CHECK_DONE" -eq 0 ]; then
                    DUPLICATE_CHECK_DONE=1

                    finger_prompt 32 "PLACE RIGHT INDEX FINGER"

                    continue
                fi

                COUNT=$((COUNT + 1))

                if [ "$COUNT" -gt 14 ]; then
                    echo "ERROR: Unexpected enrollment stage count."
                    return 1
                fi

                finger_prompt 33 "$COUNT/15 – Lift your finger and place it again."
                ;;

            *"Enroll result: enroll-completed"*)
                if [ "$DUPLICATE_CHECK_DONE" -ne 1 ] ||
                   [ "$COUNT" -ne 14 ]
                then
                    echo "ERROR: Unexpected enrollment completion."
                    return 1
                fi

                COUNT=15

                finger_prompt 33 "15/15 – LIFT FINGER"

                finger_prompt 32 "ENROLLMENT COMPLETED"
                ;;

            *"Enroll result: enroll-remove-and-retry"*)
                finger_prompt 33 "LIFT FINGER AND TRY AGAIN"
                ;;

            *"Enroll result: enroll-retry-scan"*|\
            *"Enroll result: enroll-swipe-too-short"*|\
            *"Enroll result: enroll-finger-not-centered"*)
                finger_prompt 33 "SCAN NOT ACCEPTED – TRY AGAIN"
                ;;

            *)
                printf '%s\n' "$LINE"
                ;;
        esac
    done
}


pam_display() {
    local SIDE="$1"
    local LINE

    while IFS= read -r LINE || [ -n "$LINE" ]; do
        printf '%s\n' "$LINE" >> "$STAGE/pam-$SIDE.log"

        case "$LINE" in
            "Place your "*)
                ;;

            "Failed to match fingerprint"*)
                ;;

            "Verification timed out"*)
                finger_prompt 31 "Verification timed out."
                ;;

            "[sudo] password for "*|\
            "sudo: no password was provided"*|\
            "sudo: a password is required"*)
                ;;

            *)
                printf '%s\n' "$LINE"
                ;;
        esac
    done
}

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: PAM test requires root."
    exit 1
fi

if [ -z "${SUDO_USER:-}" ] || [ "$SUDO_USER" = root ]; then
    echo "ERROR: Run through sudo from a normal user account."
    exit 1
fi

ACCOUNT="$SUDO_USER"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/install-ft105.sh"

case "${1:---candidate}" in
    --candidate)
        RELEASE="$PROJECT/release-candidate"
        ;;
    --release)
        RELEASE="$PROJECT/release"
        ;;
    *)
        echo "Usage: $0 [--candidate|--release]"
        exit 2
        ;;
esac

if [ "$#" -gt 1 ]; then
    echo "ERROR: Too many arguments."
    exit 2
fi

SOCKET_UNIT="ft105-pam-test.socket"
SERVICE_UNIT="ft105-pam-test@.service"
TEST_DROPIN="/run/systemd/system/fprintd.service.d/zz-ft105-test.conf"

echo "===== PREFLIGHT ====="

acquire_management_lock

echo
echo "=== CONFIGURATION CONFLICTS ==="

check_conflicts

echo
echo "=== PRODUCTION ENVIRONMENT ==="

if [ -e "$DROPIN" ] || [ -L "$DROPIN" ] ||
   systemctl is-active --quiet "$SOCKET"
then
    echo "TEST ABORTED: FT105 production environment active."
    exit 1
fi

echo
echo "=== TEMPORARY ENVIRONMENT ==="

if [ -e /run/ft105 ] || [ -L /run/ft105 ] ||
   [ -e "$TEST_DROPIN" ] || [ -L "$TEST_DROPIN" ] ||
   systemctl cat "$SOCKET_UNIT" >/dev/null 2>&1 ||
   systemctl cat "$SERVICE_UNIT" >/dev/null 2>&1
then
    echo "TEST ABORTED: Existing worker environment."
    exit 1
fi

echo
echo "=== RELEASE COMPATIBILITY ==="

echo "Selected release: $RELEASE"

verify_release "$RELEASE"
check_compatibility "$RELEASE"

echo
echo "=== USB DEVICE ==="

if ! lsusb -d 3274:8002; then
    echo "TEST ABORTED: FT105 not connected."
    exit 1
fi

echo
echo "=== FPRINTD IDLE STATE ==="

if systemctl is-active --quiet fprintd; then
    echo "Waiting for automatic fprintd shutdown..."

    for i in $(seq 1 40); do
        systemctl is-active --quiet fprintd || break
        sleep 1
    done
fi

if systemctl is-active --quiet fprintd; then
    echo "TEST ABORTED: fprintd still active."
    exit 1
fi

DROPIN="$TEST_DROPIN"

echo "PREFLIGHT: PASS"

START="$(date '+%Y-%m-%d %H:%M:%S')"
STAGE="$(mktemp -d /usr/local/lib/ft105-pam-test.XXXXXX)"

ACTIVATION_STARTED=0
RUNTIME_CREATED=0

cleanup() {
    local RC=$?
    local CLEANUP_OK=1
    local FILE

    trap - EXIT INT TERM
    set +e

    if [ "$RC" -ne 0 ] &&
       [ "$ACTIVATION_STARTED" -eq 1 ]
    then
        echo "===== FAILURE DIAGNOSTICS ====="

        journalctl -b --since "$START" \
            -u fprintd \
            -u 'ft105-pam-test@*.service' \
            --no-pager -n 60
    fi

    echo
    echo "===== TEMPORARY ENVIRONMENT CLEANUP ====="

    if [ "$ACTIVATION_STARTED" -eq 1 ]; then

        systemctl stop fprintd.service ||
            CLEANUP_OK=0

        systemctl stop "$SOCKET_UNIT" ||
            CLEANUP_OK=0

        systemctl stop 'ft105-pam-test@*.service' ||
            CLEANUP_OK=0

        if [ "$CLEANUP_OK" -eq 1 ]; then
            rm -f -- \
                "$DROPIN" \
                "/run/systemd/system/$SOCKET_UNIT" \
                "/run/systemd/system/$SERVICE_UNIT" ||
                CLEANUP_OK=0

            systemctl daemon-reload ||
                CLEANUP_OK=0
        fi

        for FILE in \
            "$DROPIN" \
            "/run/systemd/system/$SOCKET_UNIT" \
            "/run/systemd/system/$SERVICE_UNIT"
        do
            if [ -e "$FILE" ] || [ -L "$FILE" ]; then
                echo "REMAINING CONFIGURATION: $FILE"
                CLEANUP_OK=0
            fi
        done

        if systemctl is-active --quiet "$SOCKET_UNIT"; then
            echo "ERROR: Temporary socket still active."
            CLEANUP_OK=0
        fi
    fi

    if [ "$RUNTIME_CREATED" -eq 1 ] &&
       [ "$CLEANUP_OK" -eq 1 ]
    then
        if [ -e /run/ft105/worker.sock ] ||
           [ -L /run/ft105/worker.sock ]
        then
            if [ -S /run/ft105/worker.sock ] &&
               [ ! -L /run/ft105/worker.sock ]
            then
                rm -f -- /run/ft105/worker.sock ||
                    CLEANUP_OK=0
            else
                echo "ERROR: Unexpected socket path."
                CLEANUP_OK=0
            fi
        fi

        if [ -d /run/ft105 ]; then
            rmdir /run/ft105 || CLEANUP_OK=0
        fi
    fi

    if [ "$CLEANUP_OK" -eq 1 ]; then
        case "$STAGE" in
            /usr/local/lib/ft105-pam-test.*)
                if validate_owned_directory "$STAGE"; then
                    rm -rf --one-file-system -- "$STAGE" ||
                        CLEANUP_OK=0
                else
                    CLEANUP_OK=0
                fi
                ;;
            *)
                echo "ERROR: Unexpected staging directory."
                CLEANUP_OK=0
                ;;
        esac
    fi

    if [ -e "$STAGE" ] || [ -L "$STAGE" ]; then
        CLEANUP_OK=0
    fi

    if [ "$CLEANUP_OK" -eq 1 ]; then
        echo "TEMPORARY ENVIRONMENT REMOVED: PASS"
    else
        echo "TEMPORARY ENVIRONMENT CLEANUP: INCOMPLETE"
        echo "Manual recovery required."
        echo "Staging directory: $STAGE"
        exit 1
    fi

    if [ "$RC" -eq 0 ]; then
        printf '\n\033[1;32mFT105 PAM TEST: SUCCESS\033[0m\n'
    fi

    exit "$RC"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

chmod 0755 "$STAGE"

echo
echo "=== ENGINE DLL SELECTION ==="

DLL_LIST="$(find "$PROJECT/blobs" -type f \
    -iname MicroarrayFingerprintAdapter.dll -print)"

if [ -z "$DLL_LIST" ]; then
    echo "ERROR: Engine DLL not found."
    exit 1
fi

mapfile -t DLL_CANDIDATES <<< "$DLL_LIST"

if [ "${#DLL_CANDIDATES[@]}" -ne 1 ]; then
    echo "ERROR: Multiple engine DLL candidates."
    exit 1
fi

DLL="${DLL_CANDIDATES[0]}"

validate_engine_file "$DLL" || exit 1

echo "ENGINE DLL SELECTION: PASS"

echo
echo "=== VERIFIED BINARY STAGING ==="

install -d -m 0700 "$STAGE/release"

for FILE in \
    SHA256SUMS \
    ma_engine_worker \
    libfprint-2.so.2.0.0
do
    install -m 0600 \
        "$RELEASE/$FILE" \
        "$STAGE/release/$FILE"
done

verify_release "$STAGE/release"
check_compatibility "$STAGE/release"

install -m 0755 \
    "$STAGE/release/ma_engine_worker" \
    "$STAGE/worker"

install -m 0755 \
    "$STAGE/release/libfprint-2.so.2.0.0" \
    "$STAGE/libfprint-2.so.2.0.0"

install -m 0644 "$DLL" "$STAGE/engine.dll"
validate_engine_file "$STAGE/engine.dll" || exit 1

cmp "$STAGE/release/ma_engine_worker" \
    "$STAGE/worker"

cmp "$STAGE/release/libfprint-2.so.2.0.0" \
    "$STAGE/libfprint-2.so.2.0.0"

cmp "$DLL" "$STAGE/engine.dll"

echo "VERIFIED BINARY STAGING: PASS"

ln -s libfprint-2.so.2.0.0 "$STAGE/libfprint-2.so.2"

install -d -m 0700 "$STAGE/state"
mkdir -m 0700 /run/ft105
RUNTIME_CREATED=1
ACTIVATION_STARTED=1
mkdir -p "$(dirname "$DROPIN")"

cat > "/run/systemd/system/$SOCKET_UNIT" <<EOF
[Unit]
Description=Temporary FT105 PAM test socket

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

cat > "/run/systemd/system/$SERVICE_UNIT" <<EOF
[Unit]
Description=Temporary isolated FT105 worker
CollectMode=inactive-or-failed

[Service]
Type=exec
ExecStart=$STAGE/worker $STAGE/engine.dll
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

cat > "$DROPIN" <<EOF
[Service]
Environment=LD_LIBRARY_PATH=$STAGE
BindPaths=$STAGE/state:/var/lib/fprint
EOF

systemctl daemon-reload
systemctl start "$SOCKET_UNIT"
systemctl start fprintd

echo
echo "===== DEVICE DETECTION ====="

DEVICES="$(busctl --json=short call \
    net.reactivated.Fprint \
    /net/reactivated/Fprint/Manager \
    net.reactivated.Fprint.Manager GetDevices)"

DEVICE="$(python3 -c '
import json
import sys

data = json.load(sys.stdin)

if data.get("type") != "ao":
    raise SystemExit("ERROR: Unexpected D-Bus response")

devices = data["data"][0]

if len(devices) != 1:
    raise SystemExit(
        "ERROR: PAM test requires exactly one available reader"
    )

print(devices[0])
' <<< "$DEVICES")"

NAME="$(busctl get-property \
    net.reactivated.Fprint \
    "$DEVICE" net.reactivated.Fprint.Device name)"

echo "Device: $DEVICE"
echo "Name: $NAME"

if [[ "$NAME" != *"FT105"* ]]; then
    echo "ERROR: Available reader is not FT105."
    exit 1
fi

echo "SINGLE FT105 DEVICE: PASS"

PID="$(systemctl show fprintd -p MainPID --value)"

if ! [[ "$PID" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: Invalid fprintd PID."
    exit 1
fi

grep -qF "$STAGE/libfprint-2.so.2.0.0" \
    "/proc/$PID/maps"

echo "LOADED LIBRARY: PASS"

STAGE_INODE="$(stat -Lc '%d:%i' "$STAGE/state")"

PROCESS_INODE="$(stat -Lc '%d:%i' \
    "/proc/$PID/root/var/lib/fprint")"

PRODUCTION_INODE="$(stat -Lc '%d:%i' \
    /var/lib/fprint)"

if [ "$STAGE_INODE" != "$PROCESS_INODE" ] ||
   [ "$PRODUCTION_INODE" = "$PROCESS_INODE" ]
then
    echo "ERROR: Fingerprint storage isolation failed."
    exit 1
fi

echo "FT105 AND ISOLATED STORAGE: PASS"

echo
echo "===== ENROLLMENT ====="

echo
prompt "Prepare your right index finger."

prompt "Do not touch the reader yet."

prompt "Press Enter and follow the enrollment instructions."

prompt "Lift your finger between scans."

read -r </dev/tty

prompt "Starting fingerprint enrollment."

: > "$STAGE/enroll.log"

timeout --foreground 240s \
    env LC_ALL=C \
    stdbuf -oL -eL \
    fprintd-enroll -f right-index-finger "$ACCOUNT" \
    2>&1 | enrollment_progress

prompt "Remove your finger from the reader."

grep -q 'enroll-completed' "$STAGE/enroll.log"

echo "ENROLLMENT: PASS"

match_counts() {
    journalctl --sync

    journalctl -b --since "$START" \
        -u 'ft105-pam-test@*.service' \
        --no-pager -o cat |
        awk '
            /Verify:.*match=1/ { positive++ }
            /Verify:.*match=0/ { negative++ }
            END { print positive+0, negative+0 }
        '
}

echo
echo "===== PAM POSITIVE TEST ====="

COUNTS="$(match_counts)"
read -r POS_BEFORE NEG_BEFORE <<< "$COUNTS"

echo
prompt "Prepare your enrolled right index finger."

prompt "Press Enter and touch the reader when prompted."

prompt "Authentication should succeed without a password."

read -r </dev/tty

prompt "Starting verification. Get ready to touch the reader."

POS_RC=0

finger_prompt 32 "PLACE RIGHT INDEX FINGER"

timeout --foreground 40s \
    runuser -u "$ACCOUNT" -- env LC_ALL=C \
    sudo -k -S -- /usr/bin/true </dev/null \
    2>&1 | pam_display right \
    || POS_RC=$?

prompt "Remove your finger from the reader."

COUNTS="$(match_counts)"
read -r POS_AFTER NEG_AFTER <<< "$COUNTS"

echo "Sudo exit status: $POS_RC"
echo "New biometric matches: $((POS_AFTER - POS_BEFORE))"

if [ "$POS_RC" -ne 0 ] ||
   [ "$POS_AFTER" -le "$POS_BEFORE" ]
then
    echo "PAM POSITIVE TEST: FAIL"
    exit 1
fi

finger_prompt 32 "Correct fingerprint recognized."

echo "PAM POSITIVE TEST: PASS"

echo
echo "===== PAM NEGATIVE TEST ====="

COUNTS="$(match_counts)"
read -r POS_BEFORE NEG_BEFORE <<< "$COUNTS"

echo
prompt "Prepare your unenrolled left index finger."

prompt "Press Enter and touch the reader when prompted."

prompt "Fingerprint authentication should fail."

prompt "Do not enter a password."

read -r </dev/tty

prompt "Starting verification. Get ready to touch the reader."

NEG_RC=0

finger_prompt 32 "PLACE LEFT INDEX FINGER"

timeout --foreground 40s \
    runuser -u "$ACCOUNT" -- env LC_ALL=C \
    sudo -k -S -- /usr/bin/true </dev/null \
    2>&1 | pam_display left \
    || NEG_RC=$?

prompt "Remove your finger from the reader."

COUNTS="$(match_counts)"
read -r POS_AFTER NEG_AFTER <<< "$COUNTS"

echo "Sudo exit status: $NEG_RC"
echo "New biometric rejections: $((NEG_AFTER - NEG_BEFORE))"

if [ "$NEG_RC" -ne 1 ] ||
   [ "$NEG_AFTER" -le "$NEG_BEFORE" ] ||
   [ "$POS_AFTER" -ne "$POS_BEFORE" ]
then
    echo "PAM NEGATIVE TEST: FAIL"
    exit 1
fi

finger_prompt 32 "Incorrect fingerprint correctly rejected."

echo "PAM NEGATIVE TEST: PASS"

printf '\n\033[1;32mBIOMETRIC TESTS: PASS\033[0m\n'
