# FT105 Source Distribution

Prepared on December 6, 2026.

This package contains the FT105 driver source code,
worker source code, upstream patch, build scripts,
installation tools and documentation.

It does not include compiled binaries, proprietary
fingerprint engines, biometric data or private logs.

## Obtain the upstream source

From the extracted package directory:

    git clone https://gitlab.freedesktop.org/libfprint/libfprint.git libfprint

Verify the required upstream revision:

    git -C libfprint rev-parse 'v1.94.10^{commit}'

Expected commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

## Build and install

Follow the build requirements in README.md.

Build as a regular user:

    bash scripts/build.sh

Obtain the supported fingerprint engine:

    bash scripts/fetch-engine.sh --download

Automatic download requires curl and Python 3.

Alternatively, import a supported locally obtained
engine using fetch-engine.sh --import.

Review README.md before promoting the release candidate
or performing privileged installation operations.

## Licensing

See LICENSE, LICENSES/, source file notices and
THIRD_PARTY.md.

The proprietary fingerprint engine is not included.

Public binary redistribution requires separate review
of the applicable dependency and linking conditions.

This source archive is prepared for local review.
Its creation does not constitute public publication.
