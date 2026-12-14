# Third-Party Components and Source Provenance

Last reviewed: December 6, 2026.

Release applicability updated: December 14, 2026.

The v1.0.1 and v1.0.2 source maintenance releases do not change
the third-party component versions, upstream
libfprint baseline, proprietary engine identities
or production source provenance.

The original provenance and licensing review below
remains applicable to the unchanged components.

This release does not introduce new third-party
dependencies or proprietary binary redistribution.

This applicability update is not a new independent
legal or licensing review.

## libfprint

Repository:
https://gitlab.freedesktop.org/libfprint/libfprint

Version: 1.94.10

Base commit:
0c97a47d8ef405cd577b87058c1e89cae9d242e7

License: LGPL-2.1-or-later.

The FT105 project integrates with libfprint and includes
modifications to its core implementation, build system
and regression tests.

Original copyright and license notices must be retained.

The consolidated project patch includes dated modification
notices for all eight modified upstream files.

## FT9201 Linux Driver

Repository:
https://github.com/OMGrant/ft9201-libfprint

Author: OMGrant

Reference commit:
fcf5499c6ddadf0d2a03be14b173609e760a7ec6

License: LGPL-2.1-or-later.

Original source:
src/ft_engine.c

The FT105 PE loader is derived from the FT9201 native
Windows fingerprint engine loader.

The implementation has been adapted for the Microarray
fingerprint engine and integrated with a separate,
unprivileged matching worker.

Original authorship and licensing must be preserved.

Source comparison identified substantial matching code
in ma_engine_original.c and ma_loader.c.

Other components derived from the original implementation
must retain appropriate attribution as well.

## libfprint-microarray

Author: Jason Dillon

Reference commit:
82cd97eef8cddc551c067557f6e4b3af6426b9ba

Repository license: MIT.

The source file src/microarray.c declares
LGPL-2.1-or-later.

This project was consulted as a technical reference.

The source comparison performed on December 6, 2026,
did not identify matching blocks of five or more
non-empty normalized source lines in the examined files.

This comparison does not establish independent authorship
or exclude all possible derivative material.

## MAFP8800 Fingerprint Driver

Repository:
https://github.com/IngeniousIdiocy/mafp8800-fingerprint-driver

Author: Mark Shank

Reference commit:
e0ecfc251d0a5bd39635c0468ff03a8468086d48

License: LGPL-2.1-or-later.

The license is explicitly declared in mafp8800.c
and README.md.

This project was consulted as a technical reference.

The source comparison performed on December 6, 2026,
did not identify matching blocks of five or more
non-empty normalized source lines in the examined files.

## OpenSSL

Repository:
https://github.com/openssl/openssl

Runtime dependency: OpenSSL 3.

License: Apache-2.0.

The FT105 project uses the system-provided libcrypto
library.

OpenSSL is not bundled as part of the FT105 release.

Applicable dependency licensing and linking conditions
must be reviewed before public binary distribution.

## Proprietary Microarray components

The following files are third-party proprietary material:

- MicroarrayFingerprintAdapter.dll
- MicroarrayFingerprintDevice.dll
- MicroarrayFingerprintDevice.inf
- biometrics.cat
- FT105 Fingerprint Reader Driver.zip

The FT105 fingerprint matching worker requires one of
two explicitly validated versions of the original
MicroarrayFingerprintAdapter.dll.

| Version | Size (bytes) | SHA256 |
|---------|-------------:|--------|
| 17.26.33.81 | 194200 | 11b2223a75bf206b3500ba5764e9a4fbf5e58422549fa6a6d3f5598f3fa77728 |
| 16.4.29.7 | 236160 | 309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb |

The second engine is available from the manufacturer:

    http://www.redma.com.cn/drivers/a05driver.zip

Validated archive size: 259892 bytes.

Validated archive SHA256:

    4a519cf9102fec4582ee1bb5e827e2cddb5990bfd2d07a9afab068c155429721

The downloader verifies the archive and engine against
these pinned values.

The downloadable DLL and accompanying driver catalog
passed Windows Authenticode validation.

Availability from the manufacturer does not establish
permission to redistribute the proprietary files.

These files are not relicensed by the FT105 project.

Public redistribution rights have not been established.

Do not include these files in public release archives
or public source repositories without authorization.

## Publication requirements

Before publishing the project:

- Preserve original copyright and license notices.
- Attribute derived source code to its original authors.
- Document modifications and their dates.
- Include applicable license texts.
- Provide corresponding source code for distributed
  modified LGPL binaries.
- Review dependency licensing.
- Exclude proprietary vendor files.
- Exclude biometric data and sensitive development logs.
- Review Git history for accidentally included material.
- Review provenance of all distributed source files.

The source comparison is indicative and does not
constitute a comprehensive legal or copyright audit.


## Windows FT105 Fingerprint Driver Manager 3.0

The Windows manager has separate licensing and component
provenance documentation.

See:

- [Windows 3.0 license](windows/3.0/source/LICENSE)
- [Windows 3.0 notice](windows/3.0/source/NOTICE.txt)
- [Windows 3.0 third-party components](windows/3.0/THIRD_PARTY.md)

The original proprietary Microarray driver remains
excluded from the project license and distribution.
