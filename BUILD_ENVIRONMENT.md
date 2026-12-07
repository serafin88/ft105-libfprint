# FT105 Build Environment and Dependencies

Baseline: FT105 v1.0.0
Documented: December 7, 2026

## 1. Purpose

This document describes the reference build environment,
required development tools, recommended distribution
packages and runtime dependencies.

It addresses findings DOC-01 and DOC-02 from the
independent documentation handover audit.

Historical build evidence is distinguished from the
current package inventory.

The package versions installed after the final build
must not automatically be interpreted as the exact
historical versions used during compilation.

## 2. Reference platform

| Property | Value |
|----------|-------|
| Distribution | Linux Mint 22.3 Zena |
| Distribution base | Ubuntu 24.04 Noble |
| Architecture | x86_64 |
| Byte order | Little endian |
| Upstream libfprint | 1.94.10 |
| Build system | Meson and Ninja |
| Cryptographic backend | System OpenSSL 3 |
| Service manager | systemd |

Linux Mint 22.3 was used for development and physical
validation.

Other distributions require separate compatibility
validation.

The project does not currently establish support for
32-bit Linux or non-x86 architectures.

## 3. Pinned upstream source

Upstream repository:

    https://gitlab.freedesktop.org/libfprint/libfprint.git

Required release tag:

    v1.94.10

Required commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

Consolidated patch:

    patches/libfprint-1.94.10-ft105.patch

Patch SHA256:

    2aef9810c40b860826fe5930070a535051f13ec167e0f6151ee99419c22c507d

The portable build verifies the pinned upstream commit
and applies the consolidated patch to a clean snapshot.

Do not substitute an arbitrary newer libfprint version.

## 4. Historically confirmed build versions

The following versions were recovered from the original
final build log and Meson introspection metadata.

| Component | Confirmed version |
|-----------|-------------------|
| GCC | 13.3.0 |
| G++ | 13.3.0 |
| GCC distribution revision | 13.3.0-6ubuntu2~24.04.1 |
| GNU ld.bfd | 2.42 |
| Meson | 1.3.2 |
| Ninja | 1.11.1 |
| pkg-config | 1.8.1 |
| GLib | 2.80.0 |
| GIO Unix | 2.80.0 |
| GObject | 2.80.0 |
| GUsb | 0.4.8 |
| Cairo | 1.18.0 |
| GObject Introspection | 1.80.1 |
| Pixman | 0.42.2 |
| OpenSSL | 3.0.13 |
| GUdev | 238 |
| Udev | 255 |

Meson recorded Linux x86_64 as the build, host and
target architecture.

The original build also confirmed agreement between
the OpenSSL header and runtime versions.

Both reported:

    OpenSSL 3.0.13 30 Jan 2024

The original build detected GDB.

Valgrind was not available and was not required
for the successful final build.

These records establish the listed historical component
versions, but not a complete historical package snapshot.

## 5. Current reference environment

Inventory collected on December 7, 2026.

| Component | Current version |
|-----------|-----------------|
| Linux Mint | 22.3 |
| Kernel | 7.0.0-44-generic |
| glibc | 2.39 |
| Git | 2.43.0 |
| Python | 3.12.3 |
| GNU tar | 1.35 |
| GNU coreutils | 9.4 |
| GNU binutils | 2.42 |
| AppStream | 1.0.2 |
| systemd | 255.4-1ubuntu8.19 |
| OpenSSL | 3.0.13 |
| curl | 8.5.0 |
| fprintd | 1.94.3-1 |
| Fingwit | 1.1.1+mint22 |
| Distribution libfprint | 1:1.94.7+tod1-0ubuntu5~24.04.9 |

The distribution libfprint package is not the same
as the separately built FT105 libfprint library.

The project preserves the distribution-owned library.

The kernel and system package revisions listed here
describe the current reference system.

Their exact historical state at the time of the
final compilation has not been fully reconstructed.

## 6. Recommended build packages

The following package profile is intended for Linux
Mint 22.3 and its Ubuntu 24.04 package base.

It includes the compiler, build system, development
libraries, introspection tools, regression test
dependencies and engine acquisition tools.

It is a conservative reference package set rather
than a proven minimal dependency list.

Review the package installation transaction before
confirming it.

On a clean reference system:

    sudo apt update

    sudo apt install \
        build-essential \
        git \
        meson \
        ninja-build \
        pkg-config \
        python3 \
        binutils \
        coreutils \
        tar \
        appstream \
        libglib2.0-dev \
        libgusb-dev \
        libusb-1.0-0-dev \
        libcairo2-dev \
        libpixman-1-dev \
        libssl-dev \
        libgudev-1.0-dev \
        libudev-dev \
        systemd-dev \
        gobject-introspection \
        libgirepository1.0-dev \
        python3-gi \
        python3-cairo \
        python3-gi-cairo \
        umockdev \
        libumockdev-dev \
        gir1.2-umockdev-1.0 \
        curl \
        ca-certificates

The package list was derived from the production build
script, historical Meson dependency information and
the reference system package inventory.

APT package resolution was checked on the existing
reference system.

A separate clean-system build using only this package
profile remains to be validated.

Distribution security updates should not be disabled
merely to reproduce old package revision numbers.

## 7. Runtime packages

For a compatible system that will use the driver:

    sudo apt install \
        fprintd \
        libfprint-2-2 \
        systemd \
        udev \
        usbutils \
        util-linux \
        dbus

The package manager resolves additional library
dependencies.

The installer performs its own platform, release,
library ABI and configuration compatibility checks.

For PAM integration, the distribution may additionally
require libpam-fprintd.

Linux Mint Fingwit integration is optional.

Do not automatically modify an existing authentication
configuration merely to install the driver.

The bubblewrap package was used in development and
isolated engine validation.

GDB is useful for debugging but is not mandatory
for ordinary production builds.

## 8. Current distribution package inventory

The following table records selected packages installed
on the reference system when this document was created.

These versions are reference evidence, not mandatory
version locks or a complete dependency closure.

| Package | Installed version |
|---------|-------------------|
| appstream | 1.0.2-1build6 |
| binutils | 2.42-4ubuntu2.11 |
| bubblewrap | 0.9.0-1ubuntu0.3 |
| build-essential | 12.10ubuntu1 |
| ca-certificates | 20261130ubuntu0.24.04.1 |
| coreutils | 9.4-3ubuntu6.3 |
| curl | 8.5.0-2ubuntu10.16 |
| dbus | 1.14.10-4ubuntu4.1 |
| fingwit | 1.1.1+mint22 |
| fprintd | 1.94.3-1 |
| g++-13 | 13.3.0-6ubuntu2~24.04.1 |
| gcc-13 | 13.3.0-6ubuntu2~24.04.1 |
| gdb | 15.1-1ubuntu1~24.04.1 |
| gir1.2-umockdev-1.0 | 0.18.1-1build1 |
| git | 1:2.43.0-1ubuntu7.5 |
| gobject-introspection | 1.80.1-1 |
| libc6 | 2.39-0ubuntu8.12ii 	2.39-0ubuntu8.12 |
| libc6-dev | 2.39-0ubuntu8.12 |
| libcairo2 | 1.18.0-3build1ii 	1.18.0-3build1 |
| libcairo2-dev | 1.18.0-3build1 |
| libfprint-2-2 | 1:1.94.7+tod1-0ubuntu5~24.04.9 |
| libgirepository1.0-dev | 1.80.1-1 |
| libglib2.0-0t64 | 2.80.0-6ubuntu3.10ii 	2.80.0-6ubuntu3.10 |
| libglib2.0-dev | 2.80.0-6ubuntu3.10 |
| libgudev-1.0-0 | 1:238-5ubuntu1ii 	1:238-5ubuntu1 |
| libgudev-1.0-dev | 1:238-5ubuntu1 |
| libgusb-dev | 0.4.8-1build2 |
| libgusb2 | 0.4.8-1build2 |
| libpam-fprintd | 1.94.3-1 |
| libpixman-1-0 | 0.42.2-1build1ii 	0.42.2-1build1 |
| libpixman-1-dev | 0.42.2-1build1 |
| libssl-dev | 3.0.13-0ubuntu3.18 |
| libssl3t64 | 3.0.13-0ubuntu3.18ii 	3.0.13-0ubuntu3.18 |
| libsystemd0 | 255.4-1ubuntu8.19ii 	255.4-1ubuntu8.19 |
| libudev-dev | 255.4-1ubuntu8.19 |
| libudev1 | 255.4-1ubuntu8.19ii 	255.4-1ubuntu8.19 |
| libumockdev-dev | 0.18.1-1build1 |
| libusb-1.0-0-dev | 2:1.0.27-1 |
| meson | 1.3.2-1ubuntu1 |
| ninja-build | 1.11.1-2 |
| pkg-config | 1.8.1-2build1 |
| python3 | 3.12.3-0ubuntu2.1 |
| python3-cairo | 1.25.1-2build2 |
| python3-gi | 3.48.2-1 |
| python3-gi-cairo | 3.48.2-1 |
| systemd | 255.4-1ubuntu8.19 |
| systemd-dev | 255.4-1ubuntu8.19 |
| tar | 1.35+dfsg-3ubuntu0.4 |
| udev | 255.4-1ubuntu8.19 |
| umockdev | 0.18.1-1build1 |
| usbutils | 1:017-3build1 |
| util-linux | 2.39.3-9ubuntu6.7 |

## 9. Runtime library dependencies

The validated release binaries were inspected using
ldd on the reference system.

All reported dependencies were resolved.

### FT105 libfprint

The resolved dependency set includes:

- libgio-2.0.so.0
- libgobject-2.0.so.0
- libglib-2.0.so.0
- libgusb.so.2
- libm.so.6
- libpixman-1.so.0
- libcrypto.so.3
- libgudev-1.0.so.0
- libc.so.6
- libgmodule-2.0.so.0
- libz.so.1
- libmount.so.1
- libselinux.so.1
- libffi.so.8
- libpcre2-8.so.0
- libusb-1.0.so.0
- libjson-glib-1.0.so.0
- libudev.so.1
- libblkid.so.1
- libcap.so.2

This includes direct and transitive dependencies.

### Matching worker

The resolved shared library dependencies are:

- libcrypto.so.3
- libc.so.6

Both binaries use the x86_64 Linux dynamic loader.

The worker additionally requires a supported
proprietary Microarray engine at runtime.

The proprietary DLL is not required for compilation.

## 10. OpenSSL compatibility

The production build requires system OpenSSL 3.

The reference computer also contains an older
OpenSSL 1.1 runtime.

The build must not accidentally select old or
locally installed OpenSSL libraries or headers.

The production build script:

1. Restricts pkg-config discovery to system locations.
2. Clears conflicting include and library variables.
3. Clears external compiler and linker flags.
4. Creates a controlled OpenSSL header overlay.
5. Requires OpenSSL major version 3.
6. Compares header and runtime versions.
7. Links the worker against system libcrypto.so.3.

Reference system paths:

    /usr/include
    /usr/lib/x86_64-linux-gnu

Inspect the system OpenSSL executable with:

    /usr/bin/openssl version

The correct OpenSSL subcommand is version, not
--version.

The system OpenSSL dependency checks are deliberate
and must not be removed without validation.

## 11. Production build configuration

The loader is compiled using:

    -O0 -g -Wall -Werror

The remaining worker compilation uses:

    -O0 -g -Wall -Wextra -Werror

The libfprint build uses:

    --buildtype=release
    -Ddrivers=default
    -Dgtk-examples=false
    -Ddoc=false
    -Dintrospection=true
    -Dinstalled-tests=false

The consolidated patch adds FT105 to the default
driver configuration.

The build also supplies the controlled OpenSSL
include and library paths.

The current scripts/build.sh remains authoritative
for the complete compilation commands.

## 12. Clean build procedure

Obtain the project:

    git clone https://github.com/serafin88/ft105-libfprint.git
    cd ft105-libfprint

For reproduction of the original production sources,
select the original release commit or the audited
documentation revision.

Original public source commit:

    bc371a0

First audited documentation revision:

    635118eaded41085b4453e3e440b73167f573d3e

Second audited documentation and validation baseline:

    10243c066ce98f9b8e11be083776e197fb141b7d

The production source files are identical across
these three public revisions.

The second audited revision adds documentation
and validation tools without changing the validated
v1.0.0 production implementation.

The environment inventory describes historical
build and validation environments. It does not
establish an independently reproduced clean build.

Verify the source distribution:

    sha256sum --strict -c SHA256SUMS

Obtain the upstream repository:

    git clone https://gitlab.freedesktop.org/libfprint/libfprint.git libfprint

Verify the pinned upstream revision:

    git -C libfprint rev-parse 'v1.94.10^{commit}'

Install the required development packages.

Run the production build as a regular user:

    bash scripts/build.sh

The build generates:

    release-candidate/

It does not replace the validated release directory
or modify the installed system.

The supported proprietary engine can be obtained
separately using scripts/fetch-engine.sh.

See README.md for release promotion and installation.

## 13. Build acceptance criteria

A successful reference build requires:

- Correct upstream commit.
- Successful consolidated patch application.
- Successful OpenSSL compatibility validation.
- Successful worker compilation.
- Successful libfprint compilation.
- All 29 expected regression test programs passing.
- Successful USB hardware database validation.
- Successful offline AppStream validation.
- Resolved runtime library dependencies.
- Valid release candidate SHA256 manifest.

Verify the release candidate:

    (
        cd release-candidate &&
        sha256sum --strict -c SHA256SUMS
    )

Successful compilation does not establish
physical biometric correctness.

See TESTING.md for the documented physical
validation and its limitations.

## 14. Validated binary identity

The original final v1.0.0 library SHA256:

    cbb828970e74a492b86fbbf3800caa61bd26fe1cfb0bbbcd987cf3aedbe5a1c0

The original final v1.0.0 worker SHA256:

    b50747fc32d1d50d5b26bef108e7c1c7c02667465e6d189d59144e903b2f0fc9

These hashes identify the original validated
production binary artifacts.

They were checked again during preparation
of this document.

## 15. Reproducibility terminology

The project uses the term portable build to describe
a controlled build procedure based on a pinned
upstream source snapshot.

It does not imply that the resulting binaries
can run on every Linux distribution.

Functional reproducibility means that an independent
build completes and passes the applicable validation.

Binary reproducibility means that independent builds
produce byte-for-byte identical binary artifacts.

Binary reproducibility has not been established.

Build paths, debug information, compiler versions,
library revisions and other environmental differences
may affect binary identity.

Do not reject an independently built candidate solely
because its binary hash differs from the original
release.

Instead, investigate the differences and perform the
appropriate regression and physical validation.

Do not replace an expected hash merely to accept
an unexplained modification of an existing release.

## 16. Future build evidence

Future release builds should preserve:

- Exact project Git revision or source manifest.
- Upstream commit and patch SHA256.
- Operating system and kernel version.
- Architecture and glibc version.
- Compiler, linker and build tool versions.
- Selected distribution package versions.
- Meson dependency and compiler metadata.
- Build configuration.
- Regression test results.
- Release binary checksums.
- Physical validation results and limitations.

Retain sanitized evidence that does not contain
private machine identifiers, credentials or
biometric material.

## 17. Remaining validation

The original build environment has been partially
reconstructed from preserved historical evidence.

The current reference package inventory is available.

The recommended package profile has passed an APT
resolution simulation on the reference system.

Remaining work includes:

- Independent clean-system validation of the package
  installation profile.
- Automated collection of release environment metadata.
- Unified execution and reporting across all validation
  categories. Installer fixture regression execution and
  combined reporting are already implemented and validated:
  157/157 cases across ten suites.
  See scripts/run-installer-tests.py and
  scripts/merge-installer-reports.py.
- Validation on additional supported distributions.

Do not describe these outstanding tasks as completed.

See DEVELOPMENT.md, TESTING.md and AGENTS.md
for the broader maintenance requirements.
