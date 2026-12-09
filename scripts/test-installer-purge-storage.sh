#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)

set -euo pipefail
umask 077

cd "$(dirname "$0")/.."

source scripts/install-ft105.sh

TEMP="$(mktemp -d)"
trap 'rm -rf -- "$TEMP"' EXIT

# Keep simulated storage independent of the host filesystem.
mkdir "$TEMP/present-storage"

PASS=0
FAIL=0
TOTAL=0

test_case() (
    local NAME="$1"
    local TEST_FAILURE="$2"
    local EXPECTED="$3"
    local RC=0
    local STORAGE_MODE="${4:-present}"
    local FIXTURE_STATE

    STATE="/var/lib/fprint"

    case "$STORAGE_MODE" in
        present)
            FIXTURE_STATE="$TEMP/present-storage"
            ;;
        absent)
            FIXTURE_STATE="$TEMP/absent-storage"
            ;;
        *)
            echo "ERROR: Invalid fixture storage mode." >&2
            exit 1
            ;;
    esac

    # Redirect only the storage existence predicates.
    # All other tests retain the original Bash semantics.
    function [ {
        if [[ $# == 3 && $3 == ']' &&
              $2 == /var/lib/fprint &&
              ( $1 == -e || $1 == -L ) ]]; then
            builtin [ "$1" "$FIXTURE_STATE" ]
        else
            builtin [ "$@"
        fi
    }

    check_conflicts() {
        test "$TEST_FAILURE" != conflicts
    }

    validate_owned_directory() {
        echo "FIXTURE: Storage ownership check." >&2
        test "$TEST_FAILURE" != unsafe-directory
    }

    realpath() {
        case "$TEST_FAILURE:$2" in
            redirected-parent:/var/lib)
                echo /redirected/var/lib
                ;;

            redirected-storage:/var/lib/fprint)
                echo /redirected/fprint
                ;;

            *)
                printf '%s\n' "$2"
                ;;
        esac
    }

    systemctl() {
        test "$1" = show || return 1
        test "$2" = fprintd.service || return 1

        local PROP="$4"

        if [ "$TEST_FAILURE" = query-failure ]; then
            return 1
        fi

        case "$PROP" in
            StateDirectory)
                if [ "$TEST_FAILURE" = state-directory ]; then
                    echo custom-fprint
                else
                    echo fprint
                fi
                ;;

            Environment)
                case "$TEST_FAILURE" in
                    environment)
                        echo STATE_DIRECTORY=/custom/fprint
                        ;;

                    empty-environment)
                        echo
                        ;;

                    *)
                        echo "LD_LIBRARY_PATH=$LIB"
                        ;;
                esac
                ;;

            *)
                if [ "$TEST_FAILURE" = "$PROP" ]; then
                    echo /custom/path
                else
                    echo
                fi
                ;;
        esac
    }

    if [ "$TEST_FAILURE" = custom-path ]; then
        STATE="$TEMP/custom-storage"
    fi

    echo
    echo "=== $NAME ==="

    validate_purge_storage \
        > "$TEMP/result.log" 2>&1 || RC=$?

    cat "$TEMP/result.log"

    # Verify that the relevant storage branch was exercised.
    case "$TEST_FAILURE" in
        none|unsafe-directory|redirected-storage)
            if ! grep -Fxq \
                'FIXTURE: Storage ownership check.' \
                "$TEMP/result.log"; then
                echo "RESULT: FAIL (storage check not reached)"
                exit 1
            fi
            ;;
        empty-environment)
            if grep -Fxq \
                'FIXTURE: Storage ownership check.' \
                "$TEMP/result.log"; then
                echo "RESULT: FAIL (absent storage checked)"
                exit 1
            fi
            ;;
    esac

    if [ "$TEST_FAILURE" = redirected-storage ] &&
       ! grep -Fxq 'ERROR: Redirected fingerprint storage.' \
           "$TEMP/result.log"; then
        echo "RESULT: FAIL (redirected storage not detected)"
        exit 1
    fi

    if [ "$RC" -eq "$EXPECTED" ]; then
        if [ "$EXPECTED" -ne 0 ] ||
           grep -qx 'STANDARD PURGE STORAGE: PASS' \
               "$TEMP/result.log"; then

            echo "RESULT: PASS (exit=$RC)"
            exit 0
        fi
    fi

    echo "RESULT: FAIL (exit=$RC expected=$EXPECTED)"
    exit 1
)

run_case() {
    TOTAL=$((TOTAL + 1))

    if test_case "$@"; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
    fi
}

run_case "01 STANDARD ENABLED CONFIGURATION" none 0 present
run_case "02 STANDARD DISTRIBUTION CONFIGURATION" empty-environment 0 absent
run_case "03 REJECT CONFIGURATION CONFLICT" conflicts 1
run_case "04 REJECT CUSTOM STORAGE PATH" custom-path 1
run_case "05 REJECT CUSTOM STATE DIRECTORY" state-directory 1
run_case "06 REJECT BIND PATHS" BindPaths 1
run_case "07 REJECT READONLY BIND PATHS" BindReadOnlyPaths 1
run_case "08 REJECT ROOT DIRECTORY" RootDirectory 1
run_case "09 REJECT ROOT IMAGE" RootImage 1
run_case "10 REJECT TEMPORARY FILESYSTEM" TemporaryFileSystem 1
run_case "11 REJECT ENVIRONMENT FILES" EnvironmentFiles 1
run_case "12 REJECT PASSED ENVIRONMENT" PassEnvironment 1
run_case "13 REJECT CUSTOM ENVIRONMENT" environment 1
run_case "14 REJECT REDIRECTED PARENT" redirected-parent 1
run_case "15 REJECT REDIRECTED STORAGE" redirected-storage 1
run_case "16 REJECT UNSAFE STORAGE DIRECTORY" unsafe-directory 1
run_case "17 REJECT SYSTEMCTL QUERY FAILURE" query-failure 1

echo
echo "===== SUMMARY ====="
echo "PASS: $PASS/$TOTAL"
echo "FAIL: $FAIL/$TOTAL"

test "$FAIL" -eq 0
