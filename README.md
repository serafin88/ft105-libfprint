# Microarray FT105 Linux Driver

Current source release: **v1.0.1**.
Release type: maintenance and test infrastructure update.
Production implementation baseline: v1.0.0.
Upstream libfprint: v1.94.10.

Linux fingerprint reader support for the Microarray FT105
(USB ID `3274:8002`), integrated with libfprint and fprintd.

The project provides fingerprint enrollment, verification,
identification and integration with standard Linux biometric
authentication mechanisms.

## Windows 10 and 11

**FT105 Fingerprint Driver Manager 3.0** is a portable Windows x64 application
for the Microarray FT105 (USB ID `3274:8002`). Extract the ZIP to a writable
folder and run `FT105.exe` from a standard user session. The application
can download and verify the Microarray driver package separately.

- [Download portable ZIP](https://github.com/serafin88/ft105-libfprint/raw/refs/heads/main/windows/3.0/downloads/FT105-3.0-x64.zip)
- [Download standalone EXE](https://github.com/serafin88/ft105-libfprint/raw/refs/heads/main/windows/3.0/downloads/FT105.exe)
- [SHA256 checksums](windows/3.0/downloads/SHA256SUMS)
- [English user guide](windows/3.0/source/README-EN.txt) · [Český návod](windows/3.0/source/README-CZ.txt)
- [Windows source code](windows/3.0/source) · [Build and maintenance guide](windows/3.0/DEVELOPMENT.md)

## Release status

Version 1.0.1 resolves the N-01 installer fixture
portability defect. The production driver, matching
worker, installer and proprietary engine integration
remain unchanged.

The corrected fixture passed all 157 installer cases
on each of Debian 13.8, Linux Mint 22.3 and Mageia 10.

A further 102 targeted regression executions passed
with the real fingerprint storage directory present
and absent.

**Known build issue:** when building from a Git checkout,
the enclosing repository may cause Git to skip the
project patch without reporting failure.

Use the documented temporary workaround in the
[build instructions](#building-from-source).

Do not install a candidate merely because compilation
and the existing automated build checks succeeded.

Full clean-system release validation remains pending
after permanent correction of this build defect.

## Features

- Native libfprint integration.
- Asynchronous USB communication.
- Fingerprint enrollment with 15 samples.
- Fingerprint verification and identification.
- Cancellation and communication error recovery.
- USB hotplug support.
- Suspend-to-idle (s2idle) support.
- Suspend-to-RAM (S3) support.
- Hibernation (S4) support.
- Isolated, unprivileged fingerprint matching worker.
- Standard fprintd fingerprint storage.
- PAM and Linux Mint Fingwit integration.
- Transactional installation management.
- Installation integrity verification.
- Support for two validated Microarray engine versions.
- Automatic engine download from the manufacturer.
- Local DLL and ZIP archive import.
- Strict engine size and SHA256 validation.
- Optional fingerprint removal during uninstallation.

## Supported hardware

| Manufacturer | Device | USB ID |
|--------------|--------|--------|
| Microarray | FT105 | 3274:8002 |

The driver communicates exclusively with the vendor-specific
USB interface. Existing HID interfaces are left untouched.

Other Microarray devices are not considered supported unless
explicitly validated.

## System requirements

The current release targets:

- Linux x86_64.
- systemd and fprintd.
- OpenSSL 3.
- Compatible GLib, GUsb, GUdev and Pixman libraries.
- A compatible distribution-provided libfprint ABI.
- One of the supported 64-bit Microarray fingerprint engine DLLs.

Development and release validation included two computers
running Linux Mint 22.3.

The final dual-engine build was physically validated on
both computers using engine 16.4.29.7.
See [PHYSICAL_VALIDATION.md](PHYSICAL_VALIDATION.md)
for results, anomalies and limitations.

Compatibility with other Linux distributions is subject to
dependency, ABI and functional validation. Compatibility
checks alone do not guarantee successful operation.

## Architecture

The project consists of two main components:

1. A native libfprint driver responsible for USB communication,
   image acquisition and biometric operation management.
2. An isolated worker responsible for fingerprint processing
   using the original Microarray fingerprint engine.

The proprietary fingerprint engine is not executed directly
inside the privileged fprintd process.

Production communication between fprintd and the worker uses
a restricted Unix-domain socket and systemd socket activation.

See SECURITY.md for security details and limitations.

## Fingerprint engine

The driver requires one supported version of the original
Windows fingerprint engine:

    MicroarrayFingerprintAdapter.dll

| Version | Size (bytes) | Acquisition |
|---------|-------------:|-------------|
| 17.26.33.81 | 194200 | Local import |
| 16.4.29.7 | 236160 | Automatic download or local import |

Version 16.4.29.7 is recommended because it can be obtained
directly from the manufacturer using the supplied script.

List supported versions and SHA256 checksums:

    bash scripts/fetch-engine.sh --list

Download the validated engine:

    bash scripts/fetch-engine.sh --download

Alternatively, import a locally obtained DLL or ZIP archive:

    bash scripts/fetch-engine.sh --import /path/to/driver.zip

Verify the selected local engine:

    bash scripts/fetch-engine.sh --check

Run these commands as a regular user.

Automatic download uses a fixed manufacturer URL and verifies
the expected archive size and SHA256 checksum before accepting
the engine. The download server currently uses HTTP.

Only explicitly supported engine sizes and checksums are
accepted. Unknown or modified engines are rejected.

An existing valid engine is preserved rather than overwritten.
An invalid existing engine must be resolved manually.

Keep only one selected engine DLL in the installation input
directory, blobs/. Additional versions should be stored
separately.

Both supported engines successfully processed the same
enrollment and verification samples during cross-engine tests.
This does not guarantee compatibility with arbitrary versions.

The installer preserves the installed engine during --update.
To change engine versions, use normal uninstallation without
--purge, followed by installation with the selected engine.
Create a recovery backup first.

The proprietary DLL is not included in the project's
open-source license. Do not redistribute it or its original
driver archive without appropriate authorization.

## Installation

Installation requires a validated release/ directory
and a supported engine in blobs/.

Obtain or import the engine using the instructions above.

Before installation, review the system configuration and
verify compatibility:

    bash scripts/install-ft105.sh --check
    bash scripts/install-ft105.sh --check-conflicts

Resolve reported configuration conflicts before continuing.

Install the verified release:

    sudo bash scripts/install-ft105.sh --install

The installer uses dedicated files under /usr/local/lib/ft105
and systemd configuration files.

Distribution-provided libfprint binaries are not overwritten.

The installer does not automatically configure PAM.
Fingerprint authentication must be enabled using the
appropriate tools provided by the Linux distribution.

## Fingerprint enrollment and verification

Use the distribution's fingerprint management interface or
the standard fprintd utilities.

For example, from a local user session:

    fprintd-enroll -f right-index-finger
    fprintd-verify -f right-index-finger

Enrollment requires 15 accepted fingerprint samples.

Lift your finger between scans and follow the instructions
provided by the enrollment application.

Keep password authentication available as a fallback.

## Driver management

| Option | Description |
|--------|-------------|
| --install | Install the FT105 driver |
| --enable | Enable the installed driver |
| --disable | Disable the driver without removing it |
| --update | Update installed driver binaries |
| --uninstall | Remove the driver and preserve fingerprints |
| --uninstall --purge | Remove the driver and all enrolled FT105 fingerprints |
| --status | Display installation status |
| --check | Check system compatibility |
| --check-conflicts | Check fprintd configuration conflicts |
| --help | Display available commands |

Management operations that modify the system require root
privileges.

Example:

    bash scripts/install-ft105.sh --status
    sudo bash scripts/install-ft105.sh --disable
    sudo bash scripts/install-ft105.sh --enable

Updates preserve the fingerprint engine and enrolled
fingerprints.

Installation management includes integrity verification,
configuration conflict detection and recovery mechanisms.

## Uninstallation

To remove the driver while preserving enrolled fingerprints:

    sudo bash scripts/install-ft105.sh --uninstall

To remove the driver and enrolled FT105 fingerprints:

    sudo bash scripts/install-ft105.sh --uninstall --purge

WARNING: The purge operation removes FT105 fingerprints
belonging to all users of the computer.

The operation requires explicit interactive confirmation
by entering PURGE.

Fingerprints belonging to other drivers are preserved.

Purging removes fingerprint files from standard fprintd
storage. It does not provide forensic secure erasure.

## Building from source

The build is based on libfprint v1.94.10.

Upstream commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

The upstream Git repository must be available in the
libfprint directory, including the required release tag.

Required build tools include:

- GCC
- Git
- Meson
- Ninja
- pkg-config
- Python 3
- GNU tar and core utilities
- GNU binutils
- AppStream validation tools

The development libraries required by libfprint and OpenSSL 3
must also be installed. Exact package names depend on the
distribution.

### Required build workaround

The unchanged build script has a known Git repository
discovery defect.

The upstream source is extracted below the project
build directory. Git may discover the enclosing
project repository when applying the consolidated
patch.

The patch can then be skipped while Git reports
success. Compilation may complete without FT105
being registered or linked into libfprint.

The defect was reproduced on all three laboratory
reference distributions.

Until the permanent correction is available, run
the following commands from the project root as
a regular user:

    mkdir -p build
    GIT_CEILING_DIRECTORIES="$PWD/build" bash scripts/build.sh

This isolates Git discovery from the enclosing
project repository during the build.

The workaround does not modify production sources
or the installed system.

See [BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md)
for additional build acceptance requirements.

The build script:

1. Verifies the pinned upstream revision.
2. Creates an independent source and build directory.
3. Applies the project patch.
4. Copies the FT105 driver sources.
5. Validates the system OpenSSL headers and runtime.
6. Builds the fingerprint matching worker.
7. Builds libfprint with the default driver set and FT105.
8. Runs driver and unit regression tests.
9. Validates the generated USB autosuspend hardware database.
10. Performs offline AppStream validation.
11. Creates a release candidate and SHA256 manifest.

The build refuses to overwrite an existing release-candidate
directory. Preserve or move an existing candidate before
starting another build.

Building does not modify the installed system driver.

The build creates release-candidate/, not release/.

Before promotion, independently verify that FT105
is registered and compiled into libfprint, that the
USB identifier 3274:8002 is supported, and that the
generated hardware database correctly excludes FT105
from runtime autosuspend.

The absence of FT105 from the hardware database alone
is insufficient: a build without FT105 could also
appear to satisfy that exclusion.

See [BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md)
section 13.1 for the executable acceptance checks. A candidate that fails these checks must
not be installed.

Only after functional build acceptance, for a first
installation with no existing release directory,
validate the manifest and promote the candidate:

    (cd release-candidate && sha256sum --strict -c SHA256SUMS)
    test ! -e release && test ! -L release && mv release-candidate release

Preserve an existing release before promoting a replacement.

## Testing

The project has undergone automated regression testing and
physical testing of one FT105 reader on two computers.

Validated operations include installation, updates,
enrollment, verification, password fallback, hotplug,
restarts, suspend-to-idle, suspend-to-RAM, hibernation
and uninstallation.

The v1.0.1 maintenance release adds the following
installer fixture validation:

- Debian 13.8 GNOME: 157/157 PASS.
- Linux Mint 22.3 XFCE: 157/157 PASS.
- Mageia 10 KDE: 157/157 PASS.
- Separate targeted storage regressions: 102/102 PASS.

All six targeted regression logs were byte-identical.
No workaround involving the real fingerprint storage
directory was required for the complete corrected
installer regressions.

These are isolated fixture tests, not new physical
biometric or production installation tests.

See [TESTING.md](TESTING.md) and
[evidence/n01/README.md](evidence/n01/README.md)
for detailed results and test limitations.

## Security and privacy

Fingerprint matching is performed in an isolated worker.

Authentication errors, invalid responses and communication
failures must never be treated as successful matches.

The proprietary fingerprint engine remains part of the
trusted authentication system.

This project has not undergone an independent security audit.

Never publish fingerprint images, templates, biometric
captures or other sensitive authentication data.

## Known limitations

- The current release targets Linux x86_64.
- The proprietary Microarray fingerprint engine is required.
- Compatibility with all Linux distributions is not established.
- Other fingerprint reader models are not supported by this
  driver.
- Hardware testing with multiple FT105 devices connected
  simultaneously has not been performed.
- Statistical false acceptance and false rejection rates
  have not been independently established.
- USB runtime autosuspend is not enabled by this project
  for the FT105.
- The current portable build is based on a pinned libfprint
  release and requires validation when rebased.
- The known Git discovery build defect requires the
  documented temporary workaround.
- Full clean-system release validation after permanent
  build correction remains pending.

## Documentation index

The project documentation is intended to support
independent maintenance without access to the
original development conversations.

| Document | Purpose |
|----------|---------|
| [ARCHITECTURE.md](ARCHITECTURE.md) | Production architecture and source inventory |
| [BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md) | Build environment, dependencies and reproducibility |
| [PROTOCOL.md](PROTOCOL.md) | USB protocol, calibration and image processing |
| [ENGINE.md](ENGINE.md) | Windows engine integration and compatibility layer |
| [DEVELOPMENT.md](DEVELOPMENT.md) | Engineering history and design decisions |
| [TROUBLESHOOTING.md](TROUBLESHOOTING.md) | Diagnostics and recovery procedures |
| [CHANGELOG.md](CHANGELOG.md) | Release history and significant changes |
| [SECURITY.md](SECURITY.md) | Security architecture and limitations |
| [TESTING.md](TESTING.md) | Automated and physical validation evidence |
| [PHYSICAL_VALIDATION.md](PHYSICAL_VALIDATION.md) | Final-build physical validation |
| [IPC_AND_REBASE.md](IPC_AND_REBASE.md) | IPC compatibility and upstream rebase policy |
| [AUDIT_RESOLUTION.md](AUDIT_RESOLUTION.md) | Independent audit findings and resolution status |
| [VALIDATION_SUMMARY.json](VALIDATION_SUMMARY.json) | Historical v1.0.0 validation evidence |
| [VALIDATION_SUMMARY_1.0.1.json](VALIDATION_SUMMARY_1.0.1.json) | v1.0.1 maintenance release validation |
| [evidence/n01/README.md](evidence/n01/README.md) | N-01 multidistribution evidence |
| [SOURCE_PACKAGE.md](SOURCE_PACKAGE.md) | Source distribution identity and preparation |
| [evidence/README.md](evidence/README.md) | Public validation reports and integrity manifest |
| [THIRD_PARTY.md](THIRD_PARTY.md) | Source provenance and licensing |
| [AGENTS.md](AGENTS.md) | Maintainer and AI agent instructions |

New maintainers should begin with ARCHITECTURE.md
and DEVELOPMENT.md before making significant changes.

The production source code remains authoritative.

Documentation updates must distinguish confirmed
behavior, experimental results and unresolved questions.

## License

See LICENSE and the applicable upstream license notices.

Licensing and redistribution rights for third-party
components must be reviewed separately.

The proprietary fingerprint engine is not automatically
covered by the project's source code license.

