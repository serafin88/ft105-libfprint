#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
#
# FT105 portable build validation helpers.
# All validation failures must return a nonzero status.

ft105_fail() {
    printf 'ERROR: %s\n' "$*" >&2
    return 1
}

ft105_isolate_git() {
    local ceiling="$1"

    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
    unset GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
    unset GIT_ALTERNATE_OBJECT_DIRECTORIES
    unset GIT_DISCOVERY_ACROSS_FILESYSTEM
    unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS

    export GIT_CEILING_DIRECTORIES="$ceiling"
    export LC_ALL=C
}

ft105_validate_git_isolation() {
    local source="$1"

    if git -C "$source" rev-parse --show-toplevel \
        >/dev/null 2>&1
    then
        ft105_fail "Unexpected Git repository discovery"
        return 1
    fi

    echo "GIT ISOLATION: PASS"
}

ft105_validate_patch_report() {
    local report="$1"
    local expected actual

    expected="$(printf '%s\n' \
        'libfprint/fp-device-private.h' \
        'libfprint/fp-device.c' \
        'libfprint/fpi-device.c' \
        'libfprint/fpi-device.h' \
        'libfprint/fprint-list-udev-hwdb.c' \
        'libfprint/meson.build' \
        'meson.build' \
        'tests/test-fpi-device.c' \
        | LC_ALL=C sort)" || return 1

    if grep -qi 'skipped patch' <<< "$report"; then
        ft105_fail "Skipped patch target detected"
        return 1
    fi

    actual="$(sed -n \
        's/^Checking patch \(.*\)\.\.\.$/\1/p' \
        <<< "$report" | LC_ALL=C sort)" || return 1

    if [ "$actual" != "$expected" ]; then
        ft105_fail "Unexpected or incomplete patch target set"
        return 1
    fi

    echo "PATCH TARGETS: 8/8 PASS"
}

ft105_verify_applied_patch() (
    local source="$1"
    local patch="$2"
    local ceiling="$3"
    local report

    ft105_isolate_git "$ceiling" || return 1
    ft105_validate_git_isolation "$source" || return 1

    if ! report="$(git -C "$source" apply \
        --reverse --check --verbose "$patch" 2>&1)"
    then
        printf '%s\n' "$report" >&2
        ft105_fail "Reverse patch verification failed"
        return 1
    fi

    printf '%s\n' "$report"

    ft105_validate_patch_report "$report" || return 1

    echo "REVERSE PATCH VERIFICATION: PASS"
)

ft105_apply_patch() (
    local source="$1"
    local patch="$2"
    local ceiling="$3"
    local report

    ft105_isolate_git "$ceiling" || return 1
    ft105_validate_git_isolation "$source" || return 1

    if ! report="$(git -C "$source" apply \
        --check --verbose "$patch" 2>&1)"
    then
        printf '%s\n' "$report" >&2
        ft105_fail "Forward patch check failed"
        return 1
    fi

    printf '%s\n' "$report"

    ft105_validate_patch_report "$report" || return 1

    if ! report="$(git -C "$source" apply \
        --verbose "$patch" 2>&1)"
    then
        printf '%s\n' "$report" >&2
        ft105_fail "Patch application failed"
        return 1
    fi

    printf '%s\n' "$report"

    ft105_validate_patch_report "$report" || return 1

    ft105_verify_applied_patch \
        "$source" "$patch" "$ceiling" || return 1

    echo "UPSTREAM PATCH: PASS"
)

ft105_validate_registration() {
    local file="$1"

    if ! test -s "$file"; then
        ft105_fail "Missing generated driver registration file"
        return 1
    fi

    if ! awk '
        /^[[:space:]]*t[[:space:]]*=[[:space:]]*fpi_device_ft105_get_type[[:space:]]*\([[:space:]]*\)[[:space:]]*;/ {
            if (getline > 0 &&
                $0 ~ /^[[:space:]]*g_array_append_val[[:space:]]*\([[:space:]]*drivers[[:space:]]*,[[:space:]]*t[[:space:]]*\)[[:space:]]*;/)
                found++
        }
        END { exit (found != 1) }
    ' "$file"
    then
        ft105_fail "FT105 driver registration missing or invalid"
        return 1
    fi

    echo "DRIVER REGISTRATION: PASS"
}

ft105_validate_objects() {
    local build="$1"
    local name object

    for name in \
        ft105 ma_context ma_image \
        ma_client bio_task ma_enroll_session
    do
        object="$build/libfprint/libfprint-drivers.a.p/drivers_${name}.c.o"

        if ! test -s "$object"; then
            ft105_fail "Missing driver object: $name"
            return 1
        fi

        echo "PASS: $(basename "$object")"
    done

    echo "DRIVER OBJECTS: 6/6 PASS"
}

ft105_validate_symbol() {
    local library="$1"
    local symbols

    if ! test -s "$library"; then
        ft105_fail "Missing built library"
        return 1
    fi

    if ! symbols="$(readelf -Ws "$library")"; then
        ft105_fail "ELF symbol inspection failed"
        return 1
    fi

    if ! awk '
        $4 == "FUNC" &&
        $7 ~ /^[0-9]+$/ &&
        $8 == "fpi_device_ft105_get_type" {
            print
            found = 1
        }
        END { exit !found }
    ' <<< "$symbols"
    then
        ft105_fail "Defined FT105 function symbol missing"
        return 1
    fi

    echo "DEFINED FT105 SYMBOL: PASS"
}

ft105_validate_supported_devices() {
    local file="$1"

    if ! test -s "$file"; then
        ft105_fail "Empty supported-device listing"
        return 1
    fi

    if ! grep -Ei \
        '^[[:space:]]*3274:8002[[:space:]]*\|[[:space:]]*Microarray FT105([[:space:]]|$)' \
        "$file"
    then
        ft105_fail "FT105 USB device registration missing"
        return 1
    fi

    echo "SUPPORTED DEVICE: PASS"
}

ft105_validate_hwdb() {
    local file="$1"
    local count

    if ! test -s "$file"; then
        ft105_fail "Empty hardware database"
        return 1
    fi

    if ! count="$(awk '
        /^[[:space:]]*usb:/ {
            if ($0 ~ /^[[:space:]]*usb:v[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]p[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]\*[[:space:]]*$/)
                valid++
            else
                invalid++
        }
        END {
            print valid + 0
            exit (valid == 0 || invalid > 0)
        }
    ' "$file")"
    then
        ft105_fail "Missing or invalid USB HWDB entries"
        return 1
    fi

    if grep -qi 'v3274p8002' "$file"; then
        ft105_fail "Unexpected FT105 autosuspend entry"
        return 1
    fi

    echo "USB entries: $count"
    echo "HWDB VALIDATION: PASS"
}

ft105_validate_artifacts() {
    local library="$1"
    local worker="$2"
    local candidate="$3"

    if ! cmp "$library" \
        "$candidate/libfprint-2.so.2.0.0"
    then
        ft105_fail "Candidate library mismatch"
        return 1
    fi

    if ! cmp "$worker" "$candidate/ma_engine_worker"; then
        ft105_fail "Candidate worker mismatch"
        return 1
    fi

    if ! (
        cd "$candidate" &&
        sha256sum --strict -c SHA256SUMS
    )
    then
        ft105_fail "Candidate manifest validation failed"
        return 1
    fi

    echo "CANDIDATE ARTIFACT IDENTITY: PASS"
}

ft105_validate_dependencies() {
    local file="$1"
    local deps

    if ! deps="$(ldd "$file" 2>&1)"; then
        printf '%s\n' "$deps" >&2
        ft105_fail "Dependency inspection failed"
        return 1
    fi

    printf '%s\n' "$deps"

    if grep -qi 'not found' <<< "$deps"; then
        ft105_fail "Missing runtime dependency"
        return 1
    fi

    if ! grep -Eq \
        '^[[:space:]]*libcrypto\.so\.3[[:space:]]+=>[[:space:]]+/' \
        <<< "$deps"
    then
        ft105_fail "Required OpenSSL 3 dependency missing"
        return 1
    fi

    echo "DEPENDENCIES: PASS"
}
