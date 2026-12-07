# FT105 Source Distribution

Original release: December 6, 2026.
Documentation revision: December 7, 2026.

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

The source archive contains only the reviewed
public source inventory.

Archive creation and public publication are
separate release management operations.

## Maintainer documentation

This documentation revision includes:

- ARCHITECTURE.md
- PROTOCOL.md
- ENGINE.md
- DEVELOPMENT.md
- TROUBLESHOOTING.md
- CHANGELOG.md
- AGENTS.md

The production driver and worker sources remain
unchanged from the original v1.0.0 source release.

See the documentation index in README.md.

Private environment-specific handover notes,
including AGENTS.local.md, are excluded.
