#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
#
# FT105 build validation regression tests.
# No hardware, proprietary engine or root access required.

set -euo pipefail
export LC_ALL=C
umask 022

cd "$(dirname "$0")/.."

PROJECT="$PWD"
PATCH="$PROJECT/patches/libfprint-1.94.10-ft105.patch"
BASE="0c97a47d8ef405cd577b87058c1e89cae9d242e7"

source "$PROJECT/scripts/lib/build-validation.sh"

test "$(id -u)" -ne 0

ft105_isolate_git "$PROJECT"

test "$(git -C "$PROJECT/libfprint" \
    rev-parse 'v1.94.10^{commit}')" = "$BASE"

mkdir -p "$PROJECT/build"

WORK="$(mktemp -d "$PROJECT/build/build-regression.XXXXXX")"

echo "===== FT105 BUILD VALIDATION REGRESSION ====="
echo "Evidence directory: $WORK"

PASSED=0
FAILED=0
TOTAL=0

run_test() {
    local expected="$1"
    local label="$2"
    local rc=0
    local log

    shift 2

    TOTAL=$((TOTAL + 1))
    log="$WORK/test-$(printf '%03d' "$TOTAL").log"

    (
        "$@"
    ) > "$log" 2>&1 || rc=$?

    if { [ "$expected" = pass ] && [ "$rc" -eq 0 ]; } ||
       { [ "$expected" = fail ] && [ "$rc" -eq 1 ]; }
    then
        PASSED=$((PASSED + 1))
        printf 'PASS %03d: %s\n' "$TOTAL" "$label"
    else
        FAILED=$((FAILED + 1))
        printf 'FAIL %03d: %s (expected %s, rc=%s)\n' \
            "$TOTAL" "$label" "$expected" "$rc"
        cat "$log"
    fi
}

export_source() {
    local destination="$1"

    mkdir -p "$destination" || return 1

    git -C "$PROJECT/libfprint" archive "$BASE" |
        tar -xf - -C "$destination"
}

echo "===== PATCH FIXTURES ====="

OUTER="$WORK/enclosing"
PLAIN="$WORK/plain"

git init -q "$OUTER"
mkdir -p "$OUTER/build" "$PLAIN/build"

export_source "$OUTER/build/source"
export_source "$PLAIN/build/source"
export_source "$PLAIN/build/unapplied"
export_source "$PLAIN/build/partial"
export_source "$OUTER/build/inherited"

# Reproduce the original Git false-success mechanism.
(
    unset GIT_CEILING_DIRECTORIES

    test "$(git -C "$OUTER/build/source" \
        rev-parse --show-toplevel)" = "$OUTER"

    git -C "$OUTER/build/source" apply \
        --check --verbose "$PATCH" \
        > "$WORK/original-false-success.log" 2>&1

    test "$(grep -ic 'skipped patch' \
        "$WORK/original-false-success.log")" -eq 8
)

echo "ORIGINAL FALSE-SUCCESS FIXTURE: CONFIRMED"

# Apply only one target to construct a partial patch fixture.
(
    ft105_isolate_git "$PLAIN/build"

    git -C "$PLAIN/build/partial" apply \
        --include=meson.build "$PATCH"
)

echo "===== GIT AND PATCH TESTS ====="

run_test pass "Patch in enclosing Git repository" \
    ft105_apply_patch \
    "$OUTER/build/source" "$PATCH" "$OUTER/build"

run_test pass "Patch outside enclosing Git repository" \
    ft105_apply_patch \
    "$PLAIN/build/source" "$PATCH" "$PLAIN/build"

run_test pass "Reverse check after complete application" \
    ft105_verify_applied_patch \
    "$OUTER/build/source" "$PATCH" "$OUTER/build"

run_test fail "Reverse check rejects unapplied patch" \
    ft105_verify_applied_patch \
    "$PLAIN/build/unapplied" "$PATCH" "$PLAIN/build"

run_test fail "Reverse check rejects partial patch" \
    ft105_verify_applied_patch \
    "$PLAIN/build/partial" "$PATCH" "$PLAIN/build"

run_test fail "Forward check rejects partial patch" \
    ft105_apply_patch \
    "$PLAIN/build/partial" "$PATCH" "$PLAIN/build"

run_test fail "Reject skipped patch report" \
    ft105_validate_patch_report \
    "$(cat "$WORK/original-false-success.log")"

run_test fail "Reject incomplete patch report" \
    ft105_validate_patch_report \
    "Checking patch meson.build..."

inherited_git_test() (
    export GIT_DIR="$WORK/nonexistent.git"
    export GIT_WORK_TREE="$WORK/nonexistent-worktree"
    export GIT_INDEX_FILE="$WORK/nonexistent-index"
    export GIT_COMMON_DIR="$WORK/nonexistent-common"
    export GIT_OBJECT_DIRECTORY="$WORK/nonexistent-objects"
    export GIT_ALTERNATE_OBJECT_DIRECTORIES="$WORK/nonexistent-alternates"
    export GIT_DISCOVERY_ACROSS_FILESYSTEM=1
    export GIT_CEILING_DIRECTORIES="$WORK"
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0=core.bare
    export GIT_CONFIG_VALUE_0=true

    ft105_apply_patch \
        "$OUTER/build/inherited" "$PATCH" "$OUTER/build"
)

run_test pass "Inherited Git environment isolation" \
    inherited_git_test

echo "===== REGISTRATION TESTS ====="

cat > "$WORK/registration-good.c" <<'C'
extern GType (fpi_device_ft105_get_type) (void);
  t = fpi_device_ft105_get_type ();
  g_array_append_val (drivers, t);
C

printf '%s\n' \
    'extern GType (fpi_device_ft105_get_type) (void);' \
    > "$WORK/registration-missing.c"

printf '%s\n' \
    't = fpi_device_ft105_get_type ();' \
    > "$WORK/registration-no-append.c"

run_test pass "Valid driver registration" \
    ft105_validate_registration "$WORK/registration-good.c"

run_test fail "Declaration without registration" \
    ft105_validate_registration "$WORK/registration-missing.c"

run_test fail "Registration without array append" \
    ft105_validate_registration "$WORK/registration-no-append.c"

echo "===== OBJECT TESTS ====="

OBJECTS="$WORK/object-build/libfprint/libfprint-drivers.a.p"

mkdir -p "$OBJECTS"

for name in \
    ft105 ma_context ma_image \
    ma_client bio_task ma_enroll_session
do
    printf 'fixture\n' > "$OBJECTS/drivers_${name}.c.o"
done

run_test pass "All six driver objects present" \
    ft105_validate_objects "$WORK/object-build"

for name in \
    ft105 ma_context ma_image \
    ma_client bio_task ma_enroll_session
do
    FILE="$OBJECTS/drivers_${name}.c.o"

    mv "$FILE" "$FILE.saved"

    run_test fail "Missing object: $name" \
        ft105_validate_objects "$WORK/object-build"

    mv "$FILE.saved" "$FILE"
done

echo "===== REAL ELF SYMBOL TESTS ====="

cat > "$WORK/defined.c" <<'C'
void fpi_device_ft105_get_type(void) {}
C

cat > "$WORK/missing.c" <<'C'
void unrelated_function(void) {}
C

cat > "$WORK/undefined.c" <<'C'
extern void fpi_device_ft105_get_type(void);

void reference_function(void)
{
    fpi_device_ft105_get_type();
}
C

for name in defined missing undefined; do
    gcc -shared -fPIC \
        "$WORK/$name.c" -o "$WORK/$name.so"
done

run_test pass "Defined ELF function" \
    ft105_validate_symbol "$WORK/defined.so"

run_test fail "Missing ELF function" \
    ft105_validate_symbol "$WORK/missing.so"

run_test fail "Undefined ELF function" \
    ft105_validate_symbol "$WORK/undefined.so"

echo "===== SUPPORTED DEVICE TESTS ====="

printf '%s\n' \
    '3274:8002 | Microarray FT105 Fingerprint Reader' \
    > "$WORK/devices-good"

printf '%s\n' \
    '1234:5678 | Other Fingerprint Reader' \
    > "$WORK/devices-missing"

printf '%s\n' \
    '3274:8002 | Unrelated Reader' \
    > "$WORK/devices-wrong"

run_test pass "Correct USB device registration" \
    ft105_validate_supported_devices "$WORK/devices-good"

run_test fail "Missing USB device registration" \
    ft105_validate_supported_devices "$WORK/devices-missing"

run_test fail "Incorrect USB device description" \
    ft105_validate_supported_devices "$WORK/devices-wrong"

echo "===== HWDB TESTS ====="

printf '%s\n' \
    'usb:v1234p5678*' \
    ' ID_AUTOSUSPEND=1' \
    > "$WORK/hwdb-good"

: > "$WORK/hwdb-empty"

printf '%s\n' 'usb:invalid' > "$WORK/hwdb-invalid"

printf '%s\n' \
    'usb:v1234p5678*' \
    ' ID_AUTOSUSPEND=1' \
    'usb:invalid' \
    > "$WORK/hwdb-mixed"

printf '%s\n' \
    'usb:v3274p8002*' \
    ' ID_AUTOSUSPEND=1' \
    > "$WORK/hwdb-forbidden"

run_test pass "Valid nonempty HWDB" \
    ft105_validate_hwdb "$WORK/hwdb-good"

run_test fail "Empty HWDB" \
    ft105_validate_hwdb "$WORK/hwdb-empty"

run_test fail "Malformed HWDB" \
    ft105_validate_hwdb "$WORK/hwdb-invalid"

run_test fail "Mixed valid and invalid USB entries" \
    ft105_validate_hwdb "$WORK/hwdb-mixed"

run_test fail "Forbidden FT105 autosuspend entry" \
    ft105_validate_hwdb "$WORK/hwdb-forbidden"

echo "===== ARTIFACT IDENTITY TESTS ====="

ARTIFACTS="$WORK/artifacts"
CANDIDATE="$WORK/candidate"

mkdir -p "$ARTIFACTS" "$CANDIDATE"

printf 'library fixture\n' \
    > "$ARTIFACTS/libfprint-2.so.2.0.0"

printf 'worker fixture\n' \
    > "$ARTIFACTS/ma_engine_worker"

cp "$ARTIFACTS/"* "$CANDIDATE/"

(
    cd "$CANDIDATE"

    sha256sum libfprint-2.so.2.0.0 ma_engine_worker \
        > SHA256SUMS
)

run_test pass "Matching candidate artifacts" \
    ft105_validate_artifacts \
    "$ARTIFACTS/libfprint-2.so.2.0.0" \
    "$ARTIFACTS/ma_engine_worker" "$CANDIDATE"

printf 'modified\n' >> "$CANDIDATE/libfprint-2.so.2.0.0"

run_test fail "Candidate library mismatch" \
    ft105_validate_artifacts \
    "$ARTIFACTS/libfprint-2.so.2.0.0" \
    "$ARTIFACTS/ma_engine_worker" "$CANDIDATE"

cp "$ARTIFACTS/libfprint-2.so.2.0.0" "$CANDIDATE/"

printf 'modified\n' >> "$CANDIDATE/ma_engine_worker"

run_test fail "Candidate worker mismatch" \
    ft105_validate_artifacts \
    "$ARTIFACTS/libfprint-2.so.2.0.0" \
    "$ARTIFACTS/ma_engine_worker" "$CANDIDATE"

cp "$ARTIFACTS/ma_engine_worker" "$CANDIDATE/"

printf 'invalid manifest\n' > "$CANDIDATE/SHA256SUMS"

run_test fail "Invalid candidate manifest" \
    ft105_validate_artifacts \
    "$ARTIFACTS/libfprint-2.so.2.0.0" \
    "$ARTIFACTS/ma_engine_worker" "$CANDIDATE"

echo "===== MOCKED DEPENDENCY INSPECTION TESTS ====="

dependency_good() (
    ldd() {
        printf '%s\n' \
            'libcrypto.so.3 => /lib/libcrypto.so.3 (0x1234)' \
            'libc.so.6 => /lib/libc.so.6 (0x5678)'
    }

    ft105_validate_dependencies fixture
)

dependency_missing() (
    ldd() {
        printf '%s\n' \
            'libcrypto.so.3 => /lib/libcrypto.so.3 (0x1234)' \
            'libmissing.so => not found'
    }

    ft105_validate_dependencies fixture
)

dependency_wrong_crypto() (
    ldd() {
        printf '%s\n' \
            'libcrypto.so.1.1 => /lib/libcrypto.so.1.1 (0x1234)'
    }

    ft105_validate_dependencies fixture
)

dependency_inspection_error() (
    ldd() {
        return 1
    }

    ft105_validate_dependencies fixture
)

run_test pass "Resolved dependencies with OpenSSL 3" \
    dependency_good

run_test fail "Unresolved runtime dependency" \
    dependency_missing

run_test fail "Incorrect OpenSSL dependency" \
    dependency_wrong_crypto

run_test fail "Dependency inspection failure" \
    dependency_inspection_error

echo "===== FINAL REGRESSION SUMMARY ====="

echo "Passed: $PASSED"
echo "Failed: $FAILED"
echo "Total: $TOTAL"
echo "Evidence: $WORK"

if [ "$TOTAL" -ne 38 ] ||
   [ "$PASSED" -ne "$TOTAL" ] ||
   [ "$FAILED" -ne 0 ]
then
    echo "BUILD VALIDATION REGRESSION: FAIL"
    exit 1
fi

echo "BUILD VALIDATION REGRESSION: 38/38 PASS"
