# FT105 v1.0.2 - P1 validation evidence

## Overview

This directory contains public validation evidence for the
FT105 Linux source maintenance release v1.0.2.

The validation campaign was performed on 2026-12-14.

The primary purpose of this maintenance release is to correct
the portable build validation workflow and prevent false
successful builds in which the FT105 driver was not actually
integrated into libfprint.

The upstream libfprint version remains 1.94.10, based on commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

The evidence documents maintainer-performed software validation.
It is not a third-party certification.

## Validation environments

All four environments used the x86_64 architecture.

| Environment | Distribution | Desktop | Role |
|---|---|---|---|
| Serafin | Linux Mint 22.3 | Cinnamon | Maintainer workstation |
| Mint | Linux Mint 22.3 | XFCE | Reference VM |
| Debian | Debian 13.8 | GNOME Wayland | Reference VM |
| Mageia | Mageia 10 | KDE Plasma Wayland | Reference VM |

The three reference virtual machines were isolated validation
environments with separately prepared distribution installations
and recorded development dependencies.

## Main validation results

| Category | Serafin | Mint | Debian | Mageia | Total |
|---|---:|---:|---:|---:|---:|
| Meson regression | 29 | 29 | 29 | 29 | 116 |
| HWDB exclusion | 1 | 1 | 1 | 1 | 4 |
| BUILD validation | 38 | 38 | 38 | 38 | 152 |
| Synthetic image | 54 | 54 | 54 | 54 | 216 |
| Unprivileged installer | 110 | 110 | 110 | 110 | 440 |
| Privileged ownership | Not run | 47 | 47 | 47 | 141 |
| **Total passed** | **232** | **279** | **279** | **279** | **1069** |

Main campaign result: **1069/1069 PASS**.

This aggregate combines test programs and individual fixture
cases executed across multiple environments. It must not be
interpreted as 1069 distinct test definitions.

All four environments used identical normalized Meson
regression test sets, BUILD regression case inventories,
synthetic image test profiles and installer suite inventories.

The synthetic image tests include 27 cases under each of
the O0 and O2 compiler optimization profiles.

## Privileged installer validation

The maintainer workstation intentionally excluded privileged
ownership fixture suites.

The two omitted suites were:

- Manifest and ownership validation: 30 cases.
- Privileged purge fixtures: 17 cases.

These suites were executed successfully in all three isolated
reference virtual machines, with 141/141 successful checks.

The smaller workstation aggregate is therefore a deliberate
scope difference, not a failed validation result.

The original workstation installer report identifies both
omitted suites as SKIP with reason outside_selected_scope.

## Supplementary evidence

The following repeated checks are documented separately and
are not added to the main campaign aggregate:

| Supplementary validation | Passed |
|---|---:|
| Targeted N-01 regression in four environments | 68/68 |
| Additional workstation BUILD regression | 38/38 |

The original workstation BUILD validation results were
recorded in maintainer documentation and the individual
case logs were preserved.

However, the original standalone summary log containing
all 38 case result lines could not be located during
publication preparation.

A supplementary run of the same canonical BUILD regression
implementation was therefore performed on 2026-12-14.

The supplementary run passed 38/38 cases and confirmed
the original false-success reproduction fixture.

The original individual case logs remained unchanged.

The detailed workstation BUILD case records in the public
JSON report are derived from this supplementary run.
They are not represented as the original summary log.

The original campaign count remains unchanged.

## Evidence provenance

The public reports are sanitized or derived representations
of preserved validation evidence.

Meson and HWDB results were derived directly from original
machine-generated JSON records.

The original Meson reports from the Mint and Mageia reference
virtual machines were recovered from their preserved corrected
build directories during publication preparation.

Their association with the corrected builds was checked
using build logs and validation candidate identities.

The supplementary evidence archives were transferred and
independently verified. The original validation archives
were preserved.

No Meson or HWDB tests were repeated during evidence recovery.

Other report categories were derived from the preserved
synthetic image JSON reports, installer JSON reports,
BUILD regression summaries and targeted N-01 logs.

The reports include SHA256 identities of their original
input records where applicable.

The source_name properties in provenance records are
logical evidence identifiers, not downloadable raw report
paths.

Private filesystem paths, raw environment variables,
command lines and diagnostic output are not included
in the public JSON reports.

Original private validation records are not redistributed
as part of this evidence directory.

## Source and artifact identity

The canonical implementation manifest identifies nine
implementation and validation files.

The public C/H source manifest identifies 24 driver source
and header files.

Both manifests were checked against the isolated publication
workspace.

Source hashes contained in the original synthetic image
and installer reports were also verified against that
workspace.

All 64 report source hash references matched.

The validation candidate identities in the public reports
identify artifacts produced by the corrected builds.

The workstation candidate identities were checked against
local artifact files. Reference VM identities were checked
against preserved candidate identity records.

These hashes do not identify newly distributed production
release binaries.

Matching source hashes do not establish bitwise
reproducibility between independently compiled binaries.

## Environment information

Each validation report contains selected recorded toolchain
and dependency versions.

These are selected relevant environment records, not complete
contemporaneous inventories of every installed package.

| Component | Mint VM | Debian VM | Mageia VM |
|---|---|---|---|
| GCC | 13.3.0 | 14.2.0 | 15.2.0 |
| GNU binutils | 2.42 | 2.44 | 2.45.1 |
| Git | 2.43.0 | 2.47.3 | 2.52.1 |
| Meson | 1.3.2 | 1.7.0 | 1.10.1 |
| Ninja | 1.11.1 | 1.12.1 | 1.13.1 |
| Python | 3.12.3 | 3.13.5 | 3.13.17 |
| glibc | 2.39 | 2.41 | 2.42 |
| GUsb | 0.4.8 | 0.4.9 | 0.4.9 |
| System OpenSSL | 3.0.13 | 3.5.10 | 3.5.9 |

## Evidence files

- [Maintainer workstation](validation-serafin.json)
- [Linux Mint XFCE](validation-mint.json)
- [Debian GNOME](validation-debian.json)
- [Mageia KDE](validation-mageia.json)
- [Canonical implementation manifest](canonical-implementation.sha256)
- [Public C/H source manifest](public-source-files.sha256)
- [Aggregate validation summary](../../VALIDATION_SUMMARY_1.0.2.json)
- [Evidence integrity manifest](SHA256SUMS)

## Integrity verification

From the repository root:

    sha256sum --strict -c evidence/p1/SHA256SUMS
    sha256sum --strict -c evidence/p1/canonical-implementation.sha256
    sha256sum --strict -c evidence/p1/public-source-files.sha256

The evidence integrity manifest covers this README, all four
environment reports, both source manifests and the aggregate
validation summary.

The manifest does not include itself.

SHA256 hashes provide file identity and integrity checking.
They are not digital signatures and do not independently
establish the authenticity of maintainer-generated evidence.

## Limitations

This campaign establishes selected source-level, build-level
and software fixture validation results.

It does not establish:

- Physical fingerprint reader operation.
- Biometric matching accuracy.
- Production installation safety in every environment.
- Compatibility with every Linux distribution.
- Bitwise binary reproducibility.
- New production release binary validation.
- Complete security validation of the IPC and PE loader.

Clean builds exclusively from the final public release
revision are a separate verification activity.

That activity was pending when this evidence was prepared.

The reports preserve this historical validation state.

## Historical evidence

Earlier release evidence remains available separately.

This P1 evidence supplements rather than replaces the
historical validation records for releases v1.0.0 and v1.0.1.
