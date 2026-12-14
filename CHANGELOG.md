# FT105 Changelog

This document records significant project changes.

Detailed engineering decisions and development history
are maintained in DEVELOPMENT.md.

Validation evidence is maintained in TESTING.md.

## [Unreleased]

No additional changes recorded.

## [1.0.2] - 2026-12-14

Linux source maintenance release.

Production implementation baseline: v1.0.0.
Upstream libfprint: v1.94.10.

### Fixed

- Corrected the portable BUILD Git repository discovery defect.
- Isolated patch application from enclosing Git repositories
  and inherited Git repository settings.
- Added complete forward and reverse patch validation.
- Added explicit verification of all eight patch targets.
- Added functional FT105 driver registration, compiled object,
  defined ELF symbol and supported USB device checks.
- Strengthened HWDB content and FT105 exclusion validation.
- Added candidate artifact and runtime dependency validation
  before finalization.
- Preserved existing release candidates and installed systems.

### Added

- scripts/lib/build-validation.sh
- scripts/test-build-validation.sh
- 38 BUILD validation regression cases.

The corrected build no longer requires the temporary
Git discovery isolation workaround.

### Validation

The December 14 P1 campaign completed:

| Environment | Result |
|---|---:|
| Maintainer workstation | 232/232 PASS |
| Linux Mint 22.3 XFCE VM | 279/279 PASS |
| Debian 13.8 GNOME VM | 279/279 PASS |
| Mageia 10 KDE VM | 279/279 PASS |
| Total | 1069/1069 PASS |

The workstation intentionally excluded 47 privileged
ownership fixture cases. These passed in all three VMs.

Repeated targeted N-01 checks (68/68) and supplementary
workstation BUILD checks (38/38) are excluded from the
main campaign aggregate.

### Documentation and evidence

- Added VALIDATION_SUMMARY_1.0.2.json.
- Added sanitized multidistribution evidence under evidence/p1/.
- Added canonical implementation and public C/H source manifests.
- Updated build, testing and audit-resolution documentation.
- Reorganized the repository README into Linux and Windows sections.
- Preserved historical v1.0.0 and v1.0.1 evidence.

### Release boundaries

The production driver, worker, consolidated upstream patch,
installer and engine acquisition implementation remain unchanged.

F-04 technical acceptance is complete.
A-03 technical acceptance is complete, with clean builds from
the final public revision pending.

No new production binaries, physical reader validation,
production installation or biometric accuracy claims are made.

Windows FT105 Fingerprint Driver Manager 3.0 remains unchanged.

See AUDIT_RESOLUTION.md and evidence/p1/README.md.

## [1.0.1] - 2026-12-09

Source maintenance release.

Production implementation baseline: v1.0.0.
Upstream libfprint: v1.94.10.

### Fixed

- Resolved N-01 installer purge-storage fixture
  portability.
- Removed the fixture's dependency on the existence
  of the real fingerprint storage directory.
- Added controlled temporary present and absent
  storage conditions.
- Added explicit verification that the expected
  ownership validation and redirected-storage
  rejection branches are exercised.

The correction modifies only:

    scripts/test-installer-purge-storage.sh

Corrected fixture SHA256:

    9557f962538b73a736254d0ec7b9e34a997b58b169e68f5a3a795ec650d4ee3f

The production installer and driver remain unchanged.

### Multidistribution validation

- Completed the initial clean-system laboratory
  campaign on Linux Mint 22.3 XFCE, Debian 13.8 GNOME
  and Mageia 10 KDE.
- Passed 241/241 recorded automated checks on each
  reference distribution after the documented
  temporary workarounds.
- Independently validated the corrected N-01 fixture
  with real fingerprint storage present and absent.
- Passed 102/102 separate targeted regression
  executions across the three distributions.
- Passed 157/157 complete installer fixture cases
  on each distribution without the temporary
  storage workaround.
- Verified byte-identical targeted regression logs
  and ownership suite logs across all distributions.
- Preserved and independently verified all three
  original evidence archives.

### Public validation evidence

- Added three original combined installer reports
  under evidence/n01/.
- Added a derived targeted regression summary.
- Added a separate public evidence checksum manifest.
- Added VALIDATION_SUMMARY_1.0.1.json.
- Preserved historical v1.0.0 validation evidence
  with its original source and artifact identities.

### Known build infrastructure defect

The initial laboratory campaign identified a Git
repository discovery defect in the portable build.

The defect can cause Git to skip all eight intended
patch target files without returning an error.

A build may therefore complete without FT105 being
registered or compiled into libfprint.

The build script remains unchanged in this release.

Temporary workaround, from the project root:

    mkdir -p build
    GIT_CEILING_DIRECTORIES="$PWD/build" bash scripts/build.sh

Independent functional build acceptance is required
before candidate promotion.

The permanent build correction and full clean-system
revalidation remain pending.

See BUILD_ENVIRONMENT.md and TROUBLESHOOTING.md.

### Documentation and audit history

The following subsections also incorporate the
documentation and audit-resolution changes prepared
after the original v1.0.0 source publication.

### Documentation

- Added ARCHITECTURE.md with a detailed production
  architecture and canonical source inventory.
- Added PROTOCOL.md documenting USB communication,
  calibration and image processing.
- Added ENGINE.md documenting proprietary engine
  integration, PE loading and compatibility functions.
- Added DEVELOPMENT.md preserving engineering history,
  design decisions and maintenance requirements.
- Added TROUBLESHOOTING.md with diagnostic procedures
  and recovery guidance.
- Added CHANGELOG.md to track future project revisions.
- Established independent project maintainability
  as a documentation completion requirement.

### Maintenance

- Documented the distinction between canonical
  production sources and historical experiments.
- Documented the requirements for preserving
  validated biometric compatibility.
- Identified future PE loader hardening opportunities.
- Documented limitations of Windows API emulation.
- Documented safe proprietary binary analysis.
- Established requirements for future shared
  FT105 and FT9201 infrastructure.

### Validation and audit resolution

- Added BUILD_ENVIRONMENT.md with reference package
  requirements and recovered build environment metadata.
- Added a unified installer fixture regression runner.
- Added combined machine-readable installer reporting.
- Validated all ten installer fixture suites: 157/157 PASS.
- Verified all twelve recorded installer test source hashes.
- Added deterministic non-biometric image regression tests.
- Validated image processing under -O0 and -O2:
  54/54 PASS.
- Repeated physical validation using the exact final
  v1.0.0 production binaries.
- Repeated S3, S4 and suspend-to-idle validation
  on applicable reference hardware.
- Documented unresolved HID suspend warnings.
- Added PHYSICAL_VALIDATION.md with detailed results,
  binary identities, anomalies and limitations.
- Added IPC_AND_REBASE.md with IPC compatibility rules,
  proposed versioning and upstream maintenance policy.
- Added AUDIT_RESOLUTION.md recording the original
  independent audit findings and resolution status.
- Verified the integrity of the original source distribution.
- Confirmed during the December 7 audit resolution
  that all 39 original distributed source, script
  and patch files remained unchanged.
- Subsequently corrected one original test fixture
  for v1.0.1. Production sources, the consolidated
  patch and production installer remain unchanged.
- Confirmed final release and release candidate identity.
- Matched the final production binaries to the preserved
  build artifacts and their 29/29 regression results.

### Second independent handover audit

- Bound historical validation evidence to its
  published source revision.
- Completed build environment documentation references.
- Clarified active and historical sensor/capture APIs.
- Published original installer and synthetic image
  reports and a sanitized Meson regression report.
- Added a public evidence integrity manifest.
- Recorded the resolution status of all twelve
  second-audit findings.
- Planned isolated multi-distribution build validation,
  subsequently executed on December 9, 2026.
- Documented historical declaration cleanup requirements.
- Revised the development sequence to complete FT105,
  including its declaration cleanup and final validation,
  before resuming standalone FT9201 development.
- Preserved the validated FT105 production baseline.
- Recorded remaining security and engineering priorities.

### Release impact

The changes listed in this section concern documentation,
test infrastructure and additional validation evidence.

They do not modify the validated v1.0.0 driver,
matching worker, installer or proprietary engine.

Additional physical validation was completed on
December 7, 2026, using the exact final production
binaries.

See PHYSICAL_VALIDATION.md, TESTING.md and
AUDIT_RESOLUTION.md for results and limitations.

Version 1.0.1 is a source maintenance release,
not a new validated production binary revision.

No new production binaries, physical biometric
validation, PAM validation, production installation
or independent security certification are claimed
for this maintenance release.

N-01 is resolved at the standalone fixture
validation level.

F-04 remains open until permanent build correction
and full clean-system revalidation are completed.

## [1.0.0] - 2026-12-06

Initial public FT105 source release.

### Hardware support

- Added native support for Microarray FT105.
- Supported USB identifier 3274:8002.
- Restricted device access to USB interface 2.
- Preserved existing HID interfaces.
- Implemented sensor initialization.
- Implemented calibration acquisition and validation.
- Implemented raw image acquisition and decoding.
- Implemented reference-based image processing.
- Implemented stable finger placement and removal
  detection.

### Biometric operations

- Added fingerprint enrollment.
- Added verification of individual fingerprints.
- Added identification across enrolled fingerprints.
- Required 15 accepted enrollment samples.
- Implemented standard fprintd template storage.
- Validated existing fingerprint compatibility
  across supported engine versions.
- Integrated with PAM and Linux Mint Fingwit.

### Reliability

- Implemented asynchronous USB communication.
- Implemented asynchronous biometric operations.
- Added per-device sensor and capture contexts.
- Added bounded USB and worker communication.
- Added cancellation handling.
- Added short-transfer detection.
- Added capture context invalidation and recovery.
- Added USB hotplug recovery.
- Added suspend and resume handling.
- Excluded FT105 from USB runtime autosuspend.

### Engine integration

- Integrated the original Microarray Windows
  fingerprint matching engine.
- Adapted the existing FT9201 native PE loader.
- Implemented required Microsoft x64 ABI calls.
- Implemented engine lifecycle management.
- Implemented temporary storage adapter callbacks.
- Added GS base preservation and restoration.
- Added limited single-threaded FLS support.
- Added real SHA1 and SHA256 hashing through
  system OpenSSL 3.
- Added explicit engine result validation.

### Supported engine versions

- 17.26.33.81: local import.
- 16.4.29.7: manufacturer download or local import.

Both supported binaries are identified by pinned
file sizes and SHA256 checksums.

### Security

- Separated proprietary matching from privileged
  fprintd execution.
- Added an unprivileged matching worker.
- Added restricted Unix-domain socket communication.
- Added systemd socket activation.
- Added worker sandboxing.
- Added socket ownership and permission validation.
- Added peer credential validation.
- Prevented root execution of the matching worker.
- Prevented privileged fallback to a user-controlled
  local worker.
- Distinguished valid matches, mismatches and errors.
- Preserved password authentication fallback.

### Installation management

- Added compatibility checks.
- Added service configuration conflict checks.
- Added installation integrity manifests.
- Added exclusive management locking.
- Added transactional installation and updates.
- Added enable and disable operations.
- Added rollback mechanisms.
- Preserved enrolled fingerprints during updates.
- Preserved enrolled fingerprints during normal
  uninstallation.
- Added explicitly confirmed fingerprint purge.
- Preserved unrelated fingerprint drivers.
- Preserved distribution-owned libfprint binaries.

### Engine acquisition

- Added supported engine inventory.
- Added manufacturer archive download.
- Added local DLL and ZIP import.
- Added bounded archive processing.
- Added pinned archive and DLL integrity validation.
- Preserved existing valid engine files.
- Rejected unsupported or modified engines.

### Libfprint core changes

The release includes five general libfprint changes:

- Cleanup following failed USB OPEN.
- Rollback following cancelled OPEN.
- Deferred suspend completion and state handling.
- Rejection of OPEN on removed devices.
- Optional idle-resume callback support.

These changes require independent upstream review.

They are not represented as accepted upstream changes.

### Build and distribution

- Pinned libfprint 1.94.10.
- Added a consolidated project patch.
- Added an explicit production source inventory.
- Added independent clean source builds.
- Added system OpenSSL dependency validation.
- Added release candidate generation.
- Added SHA256 release manifests.
- Preserved existing releases during candidate builds.

### Validation highlights

- Final build regression tests: 29/29 PASS.
- USB hardware database validation: PASS.
- Offline AppStream validation: PASS.
- Final installer transaction tests: 26/26 PASS.
- Dual-engine compatibility comparisons: 40/40 PASS.
- Final production smoke test: 3/3 PASS.
- Physical testing performed on two computers.
- Earlier release revisions validated with S3,
  S4 and suspend-to-idle where supported.

See TESTING.md for exact release revisions,
test conditions and validation limitations.

### Known limitations

- Linux x86_64 only.
- Requires a supported proprietary engine.
- No comprehensive independent security audit.
- No independently established biometric error rates.
- No comprehensive malformed PE validation.
- No general PE relocation support.
- No verified simultaneous multi-reader operation.
- Limited Windows API compatibility.
- Runtime USB autosuspend remains disabled.

### Publication

- Published open-source project sources.
- Included licensing and source provenance information.
- Excluded proprietary Windows binaries.
- Excluded biometric samples and private logs.
- Preserved a separate private recovery archive.

## Versioning guidelines

Future releases should follow semantic versioning
where practical.

### Major version

Use for incompatible public interfaces, storage
formats or major architectural transitions.

### Minor version

Use for backward-compatible functionality,
additional hardware support or significant features.

### Patch version

Use for backward-compatible reliability,
security, compatibility or maintenance fixes.

Documentation-only updates may be published without
rebuilding unchanged production binaries.

Document the exact source revision and binary
checksums associated with each validated release.

Do not reuse an existing release tag for modified
source content.

Do not describe a proposed or untested change
as a validated release feature.

## Maintenance rules

For every significant change, record:

- What changed.
- Why it changed.
- Compatibility implications.
- Validation status.
- Known remaining limitations.

Use DEVELOPMENT.md for detailed engineering decisions.

Use TESTING.md for test evidence.

Use SECURITY.md for security implications.

Update the relevant technical documentation when
implementation behavior changes.

Never include credentials, biometric data,
proprietary binaries or sensitive private logs
in the changelog.
