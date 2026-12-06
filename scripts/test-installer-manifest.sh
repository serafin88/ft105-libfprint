#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

test "$EUID" -eq 0 || {
    echo "Root privileges required for ownership tests."
    exit 1
}

TEMP="$(mktemp -d /tmp/ft105-manifest-test.XXXXXX)"
trap 'rm -rf -- "$TEMP"' EXIT

LIB="$TEMP/lib/ft105"
UNITDIR="$TEMP/systemd"
SOCKET="ft105-worker.socket"
SERVICE="ft105-worker@.service"
DROPIN="$UNITDIR/fprintd.service.d/zz-ft105.conf"

PASS=0
FAIL=0

for FUNCTION in \
    validate_owned_file \
    validate_owned_directory \
    validate_installation_files \
    manifest_content \
    write_manifest \
    verify_manifest \
    backup_configuration \
    restore_configuration
do
    eval "$(sed -n \
        "/^$FUNCTION() {$/,/^}$/p" \
        scripts/install-ft105.sh)"
done

reset_fixture() {
    rm -rf -- "$LIB" "$UNITDIR"

    install -d -m 0755 \
        "$LIB" \
        "$UNITDIR/fprintd.service.d"

    printf 'Test worker\n' > "$LIB/worker"
    printf 'Test engine\n' > "$LIB/engine.dll"
    printf 'Test library\n' > "$LIB/libfprint-2.so.2.0.0"

    ln -s libfprint-2.so.2.0.0 \
        "$LIB/libfprint-2.so.2"

    printf '[Socket]\n' > "$UNITDIR/$SOCKET"
    printf '[Service]\n' > "$UNITDIR/$SERVICE"
    printf '[Service]\n' > "$DROPIN"

    write_manifest >/dev/null
}

test_case() {
    local NAME="$1"
    local EXPECTED="$2"
    local RC=0

    echo
    echo "=== $NAME ==="

    verify_manifest > "$TEMP/result.log" 2>&1 || RC=$?

    if [ "$RC" -eq "$EXPECTED" ]; then
        echo "RESULT: PASS (exit=$RC)"
        PASS=$((PASS + 1))
    else
        cat "$TEMP/result.log"
        echo "RESULT: FAIL (expected=$EXPECTED actual=$RC)"
        FAIL=$((FAIL + 1))
    fi
}

reset_fixture
test_case "01 VALID INSTALLATION" 0

reset_fixture
printf 'Modified worker\n' >> "$LIB/worker"
test_case "02 MODIFIED WORKER" 1

reset_fixture
printf 'Modified library\n' >> "$LIB/libfprint-2.so.2.0.0"
test_case "03 MODIFIED LIBRARY" 1

reset_fixture
printf 'Modified engine\n' >> "$LIB/engine.dll"
test_case "04 MODIFIED ENGINE" 1

reset_fixture
rm "$LIB/worker"
test_case "05 MISSING WORKER" 1

reset_fixture
chmod 0666 "$LIB/worker"
test_case "06 WORLD-WRITABLE FILE" 1

reset_fixture
chmod 0777 "$LIB"
test_case "07 WORLD-WRITABLE DIRECTORY" 1

reset_fixture
chown 65534:65534 "$LIB/worker"
test_case "08 FOREIGN FILE OWNERSHIP" 1

reset_fixture
chmod 4755 "$LIB/worker"
test_case "09 UNEXPECTED SUID" 1

reset_fixture
rm "$LIB/libfprint-2.so.2"
ln -s /etc/passwd "$LIB/libfprint-2.so.2"
test_case "10 FOREIGN LIBRARY SYMLINK" 1

reset_fixture
rm "$LIB/engine.dll"
ln -s /etc/passwd "$LIB/engine.dll"
test_case "11 ENGINE SYMLINK" 1

reset_fixture
printf '# Modified unit\n' >> "$UNITDIR/$SERVICE"
test_case "12 MODIFIED SERVICE UNIT" 1

reset_fixture
printf '# Modified socket\n' >> "$UNITDIR/$SOCKET"
test_case "13 MODIFIED SOCKET UNIT" 1

reset_fixture
printf '# Modified drop-in\n' >> "$DROPIN"
test_case "14 MODIFIED DROP-IN" 1

reset_fixture
rm "$DROPIN"
test_case "15 UNEXPECTED DROP-IN REMOVAL" 1

reset_fixture
rm "$DROPIN"
write_manifest >/dev/null
test_case "16 VALID DISABLED INSTALLATION" 0

reset_fixture
rm "$DROPIN"
write_manifest >/dev/null
printf '[Service]\n' > "$DROPIN"
test_case "17 UNEXPECTED DROP-IN CREATION" 1

reset_fixture
rm "$LIB/installation.manifest"
test_case "18 MISSING MANIFEST" 1

reset_fixture
printf 'Invalid manifest\n' > "$LIB/installation.manifest"
test_case "19 MODIFIED MANIFEST" 1

reset_fixture
chmod 0666 "$LIB/installation.manifest"
test_case "20 WORLD-WRITABLE MANIFEST" 1

reset_fixture
rm "$LIB/installation.manifest"
ln -s /etc/passwd "$LIB/installation.manifest"
test_case "21 MANIFEST SYMLINK" 1

reset_fixture
chown 65534:65534 "$LIB/installation.manifest"
test_case "22 FOREIGN MANIFEST OWNERSHIP" 1

echo
new_snapshot() {
    SNAPSHOT="$(mktemp -d "$TEMP/snapshot.XXXXXX")"
}

test_restore() {
    local NAME="$1"
    local EXPECTED="$2"
    local RC=0

    echo
    echo "=== $NAME ==="

    restore_configuration "$SNAPSHOT" \
        > "$TEMP/restore.log" 2>&1 || RC=$?

    if [ "$RC" -eq "$EXPECTED" ] &&
       {
           [ "$EXPECTED" -ne 0 ] ||
           verify_manifest >/dev/null
       }
    then
        echo "RESULT: PASS (exit=$RC)"
        PASS=$((PASS + 1))
    else
        cat "$TEMP/restore.log"
        echo "RESULT: FAIL (expected=$EXPECTED actual=$RC)"
        FAIL=$((FAIL + 1))
    fi
}

reset_fixture
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
rm "$DROPIN"
write_manifest >/dev/null
test_restore "23 RESTORE ENABLED CONFIGURATION" 0

reset_fixture
rm "$DROPIN"
write_manifest >/dev/null
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
printf '[Service]\n' > "$DROPIN"
write_manifest >/dev/null
test_restore "24 RESTORE DISABLED CONFIGURATION" 0

reset_fixture
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
printf '# Damaged configuration\n' >> "$DROPIN"
test_restore "25 RESTORE MODIFIED DROP-IN" 0

reset_fixture
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
printf 'Damaged manifest\n' > "$LIB/installation.manifest"
test_restore "26 RESTORE DAMAGED MANIFEST" 0

reset_fixture
new_snapshot
test_restore "27 MISSING BACKUP MANIFEST" 1

reset_fixture
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
chmod 0666 "$SNAPSHOT/installation.manifest"
test_restore "28 UNSAFE BACKUP PERMISSIONS" 1

reset_fixture
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
rm "$SNAPSHOT/dropin.conf"
ln -s /etc/passwd "$SNAPSHOT/dropin.conf"
test_restore "29 BACKUP DROP-IN SYMLINK" 1

reset_fixture
new_snapshot
backup_configuration "$SNAPSHOT" >/dev/null
chmod 0777 "$SNAPSHOT"
test_restore "30 UNSAFE BACKUP DIRECTORY" 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/30"
echo "FAIL: $FAIL/30"

test "$PASS" -eq 30
