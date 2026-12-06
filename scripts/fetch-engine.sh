#!/usr/bin/env bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek

set -euo pipefail

PROJECT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"

exec python3 - "$PROJECT" "$@" <<'PY'
import argparse
import hashlib
import io
import os
import stat
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ENGINE = "MicroarrayFingerprintAdapter.dll"
ENGINES = {
    194200: (
        "17.26.33.81",
        "11b2223a75bf206b3500ba5764e9a4fbf"
        "5e58422549fa6a6d3f5598f3fa77728"
    ),
    236160: (
        "16.4.29.7",
        "309447451e7f6a7a020f11af9c2fa5fd6"
        "f88f6b0015e370d09af5c10f0f8a9cb"
    ),
}

DOWNLOAD_URL = "http://www.redma.com.cn/drivers/a05driver.zip"
DOWNLOAD_VERSION = "16.4.29.7"
DOWNLOAD_SIZE = 259892
DOWNLOAD_HASH = (
    "4a519cf9102fec4582ee1bb5e827e2cddb"
    "5990bfd2d07a9afab068c155429721"
)

MAX_ARCHIVE = 20 * 1024 * 1024
MAX_BUDGET = 64 * 1024 * 1024
MAX_ENTRIES = 4096
MAX_DEPTH = 2

project = Path(sys.argv[1])
directory = project / "blobs"
destination = directory / ENGINE

budget = MAX_BUDGET
entries = 0


def engine_version(data):
    entry = ENGINES.get(len(data))

    if entry is None:
        return None

    version, digest = entry

    if hashlib.sha256(data).hexdigest() != digest:
        return None

    return version


def valid(data):
    return engine_version(data) is not None


def read_file(path, limit):
    fd = os.open(
        path,
        os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    )

    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())

        if not stat.S_ISREG(info.st_mode):
            raise ValueError(f"Not a regular file: {path}")

        if info.st_size > limit:
            raise ValueError(f"File too large: {path}")

        data = stream.read(limit + 1)

    if len(data) > limit:
        raise ValueError(f"File too large: {path}")

    return data


def scan(data, depth=0):
    global budget, entries

    if valid(data):
        return data

    if depth > MAX_DEPTH:
        return None

    source = io.BytesIO(data)

    if not zipfile.is_zipfile(source):
        return None

    with zipfile.ZipFile(source) as archive:
        for entry in archive.infolist():
            entries += 1

            if entries > MAX_ENTRIES:
                raise ValueError("Archive entry limit exceeded.")

            if entry.is_dir():
                continue

            name = entry.filename.lower()

            candidate = (
                name.endswith(".dll")
                and entry.file_size in ENGINES
            )

            nested = (
                name.endswith(".zip")
                and depth < MAX_DEPTH
                and entry.file_size <= MAX_ARCHIVE
            )

            if not candidate and not nested:
                continue

            budget -= entry.file_size

            if budget < 0:
                raise ValueError("Archive expansion limit exceeded.")

            with archive.open(entry) as stream:
                content = stream.read(entry.file_size + 1)

            if len(content) != entry.file_size:
                raise ValueError("Archive member size mismatch.")

            if candidate and valid(content):
                print(f"ENGINE FOUND: {entry.filename!r}")
                return content

            if nested:
                result = scan(content, depth + 1)

                if result is not None:
                    return result

    return None


def list_engines():
    print("===== SUPPORTED FT105 ENGINES =====")

    for size, (version, digest) in ENGINES.items():
        print()
        print(f"VERSION: {version}")
        print(f"SIZE: {size} bytes")
        print(f"SHA256: {digest}")
        print("STATUS: SUPPORTED")

        if version == DOWNLOAD_VERSION:
            print("SOURCE: Automatic download or local import")
            print("RECOMMENDED: YES")
        else:
            print("SOURCE: Local import only")

    print()
    print("Other engine versions are untested.")
    print("Compatibility and correct biometric matching")
    print("cannot be guaranteed for unknown engines.")
    print("===== END =====")


def check():
    if directory.is_symlink() or destination.is_symlink():
        raise ValueError("Unexpected symbolic link.")

    data = read_file(destination, max(ENGINES))

    if not valid(data):
        raise ValueError(
            "Existing engine failed validation.\n"
            "WARNING: Unknown, modified or corrupted engine.\n"
            "Use --list to display supported engine versions."
        )

    print(f"ENGINE: {destination}")
    print(f"SIZE: {len(data)} bytes")
    print(f"VERSION: {engine_version(data)}")
    print(f"SHA256: {hashlib.sha256(data).hexdigest()}")
    print("ENGINE VALIDATION: PASS")


def import_engine(source):
    data = read_file(source, MAX_ARCHIVE)
    engine = scan(data)

    if engine is None:
        raise ValueError(
            "No supported FT105 engine found.\n"
            "WARNING: Unknown or modified engines are untested "
            "and may not function correctly.\n"
            "Import refused for authentication safety.\n"
            "Use --list to display supported engine versions."
        )

    print("IMPORTED ENGINE VALIDATION: PASS")

    save_engine(engine)


def save_engine(engine):
    if not valid(engine):
        raise ValueError("Unsupported engine.")

    if directory.is_symlink():
        raise ValueError("Unexpected blobs directory symbolic link.")

    directory.mkdir(exist_ok=True)

    if os.path.lexists(destination):
        check()
        print("Existing validated engine preserved.")
        return

    fd, temporary = tempfile.mkstemp(
        prefix=".engine-",
        dir=directory
    )

    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(engine)
            stream.flush()
            os.fsync(stream.fileno())

        os.link(temporary, destination)

    finally:
        os.unlink(temporary)

    check()
    print("ENGINE IMPORT: SUCCESS")


def download_engine():
    if directory.is_symlink():
        raise ValueError("Unexpected blobs directory symbolic link.")

    if os.path.lexists(destination):
        check()
        print("Existing validated engine preserved.")
        return

    print(f"DOWNLOAD SOURCE: {DOWNLOAD_URL}", flush=True)

    result = subprocess.run(
        [
            "curl",
            "-q",
            "--fail",
            "--silent",
            "--show-error",
            "--proto", "=http",
            "--connect-timeout", "15",
            "--max-time", "60",
            "--max-filesize", str(DOWNLOAD_SIZE),
            "--",
            DOWNLOAD_URL
        ],
        stdout=subprocess.PIPE,
        check=True
    )

    data = result.stdout

    if len(data) != DOWNLOAD_SIZE:
        raise ValueError("Downloaded archive size mismatch.")

    if hashlib.sha256(data).hexdigest() != DOWNLOAD_HASH:
        raise ValueError("Downloaded archive checksum mismatch.")

    print("DOWNLOAD ARCHIVE VALIDATION: PASS")

    engine = scan(data)

    if engine is None or engine_version(engine) != DOWNLOAD_VERSION:
        raise ValueError("Expected downloadable engine not found.")

    print("DOWNLOADED ENGINE VALIDATION: PASS")

    save_engine(engine)

    print("ENGINE DOWNLOAD: SUCCESS")


parser = argparse.ArgumentParser(
    description="Download, import and validate FT105 fingerprint engines."
)

mode = parser.add_mutually_exclusive_group(required=True)

mode.add_argument(
    "--check",
    action="store_true",
    help="Validate the existing engine."
)

mode.add_argument(
    "--import",
    dest="source",
    type=Path,
    metavar="FILE",
    help="Import the engine from a local DLL or ZIP archive."
)

mode.add_argument(
    "--download",
    action="store_true",
    help="Download the validated engine from the manufacturer."
)

mode.add_argument(
    "--list",
    action="store_true",
    help="List supported engine versions and checksums."
)

args = parser.parse_args(sys.argv[2:])

try:
    if os.geteuid() == 0:
        raise ValueError("Run this script as a regular user.")

    if args.list:
        list_engines()
    elif args.check:
        check()
    elif args.download:
        download_engine()
    else:
        import_engine(args.source)

except (
    OSError,
    ValueError,
    RuntimeError,
    zipfile.BadZipFile,
    subprocess.SubprocessError,
    NotImplementedError
) as error:
    print(f"ERROR: {error}", file=sys.stderr)
    sys.exit(1)
PY
