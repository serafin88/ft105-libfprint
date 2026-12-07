# FT105 Source Distribution

Original release: December 6, 2026.
Documentation and audit resolution revision: December 7, 2026.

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

Follow the build requirements in [README.md](README.md).

See [BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md)
for dependency versions, environment requirements
and the [clean build procedure](BUILD_ENVIRONMENT.md#12-clean-build-procedure).

The documented clean build procedure has not yet
been independently validated on a clean system.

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
- BUILD_ENVIRONMENT.md
- PHYSICAL_VALIDATION.md
- IPC_AND_REBASE.md
- AUDIT_RESOLUTION.md
- VALIDATION_SUMMARY.json

The production driver and worker sources remain
unchanged from the original v1.0.0 source release.

See the documentation index in README.md.

## Additional validation tools

This revision includes:

- scripts/run-installer-tests.py
- scripts/merge-installer-reports.py
- scripts/test-image.py

Documented validation results:

- Installer fixture regression: 157/157 PASS.
- Synthetic image regression: 54/54 PASS.
- Final production build regression: 29/29 PASS.
- Additional physical validation of the original
  final v1.0.0 binaries.

See TESTING.md for reproduction procedures,
PHYSICAL_VALIDATION.md for physical test results,
and VALIDATION_SUMMARY.json for consolidated
machine-readable evidence.

The validation categories are separate and must
not be interpreted as a single comprehensive test.

See AUDIT_RESOLUTION.md for remaining limitations.

## Release identity

This is a documentation, test infrastructure and
validation evidence update to the original v1.0.0
source release.

The production driver, matching worker and installer
implementations remain unchanged.

SHA256SUMS identifies the reviewed public source
inventory and excludes the manifest itself.

Checksums provide integrity information, not
cryptographic publisher authentication.

Private environment-specific handover notes,
including AGENTS.local.md, are excluded.
