# FT105 v1.0.1 - N-01 validation evidence

Validation date: December 9, 2026.

## Scope

This directory contains maintainer validation evidence
for the N-01 installer fixture portability correction.

The correction affects only:

    scripts/test-installer-purge-storage.sh

The production installer, driver, matching worker,
proprietary engine integration and upstream libfprint
version remain unchanged.

## Tested source identity

Public source baseline:

    3b2426a735f116c21aa96fed76a2052df6a9c8bb

Original fixture SHA256:

    d15fb0ef07909a172e1c278ee78c2ee143ece14f847bf8157248faecc7de350e

Corrected fixture SHA256:

    9557f962538b73a736254d0ec7b9e34a997b58b169e68f5a3a795ec650d4ee3f

Validated correction patch SHA256:

    c820150e5e33ed1f88d00f1ff782c82d2ed297daf016d939a2a053964bcb64af

The original baseline and corrected fixture identity
together identify the tested source configuration.

The release documentation was prepared after validation.

## Reference environments

| Component | Debian 13.8 | Mint 22.3 | Mageia 10 |
|-----------|-------------|-----------|-----------|
| Desktop | GNOME | XFCE | KDE |
| Bash | 5.2.37 | 5.2.21 | 5.3.0 |
| Python | 3.13.5 | 3.12.3 | 3.13.17 |
| Git | 2.47.3 | 2.43.0 | 2.52.1 |

Debian tool versions were recorded separately
after validation.

The distributions were tested in separate VirtualBox
laboratory environments.

Privileged ownership fixtures were executed using
sudo on Debian and Mint, and su on Mageia.

No privilege configuration changes were required.

## Published reports

| Report | Result | Publication format |
|--------|--------|--------------------|
| installer-fixtures-debian.json | 157/157 PASS | Original |
| installer-fixtures-mint.json | 157/157 PASS | Original |
| installer-fixtures-mageia.json | 157/157 PASS | Original |
| targeted-regression.json | 102/102 PASS | Derived summary |

The three combined reports are byte-identical copies
of the original machine-readable reports.

Their source inventories contain twelve SHA256 hashes
each and match the corrected release sources.

All six original input reports and all thirty selected
suite logs were verified against the recorded hashes.

The original input reports and raw logs are retained
privately and are not included in this distribution.

The targeted regression summary is derived from six
verified original logs, with separate executions for
the present and absent real storage conditions.

## Regression results

| Scope | Debian | Mint | Mageia | Total |
|-------|--------|------|--------|-------|
| Storage present | 17/17 | 17/17 | 17/17 | 51/51 |
| Storage absent | 17/17 | 17/17 | 17/17 | 51/51 |
| Unprivileged | 110/110 | 110/110 | 110/110 | 330/330 |
| Ownership | 47/47 | 47/47 | 47/47 | 141/141 |
| Combined | 157/157 | 157/157 | 157/157 | 471/471 |

The 102 targeted executions are separate repetitions
and are not part of the 471 combined installer cases.

All six targeted regression logs were byte-identical.

Common targeted log SHA256:

    e8f96d2d78fe984b749e2e8358761188f3a70493c41e0afbeac87981e4552821

The manifest and purge ownership suite logs were
also byte-identical across the three distributions.

## Evidence integrity

All three original evidence archives were copied
to the maintainer host and independently extracted.

All 111 evidence manifest entries were verified.

The public reports passed explicit field and value
allowlist checks before publication preparation.

No combined report required sanitization.

To verify this public directory:

    sha256sum --strict -c SHA256SUMS

The manifest identifies the public evidence files
and excludes itself.

Checksums verify integrity against the manifest.
They do not independently authenticate the publisher
or prove that the recorded tests were executed.

## Acceptance boundaries

N-01 is resolved at the standalone fixture validation
level. The temporary real storage workaround is no
longer required.

A separate build infrastructure defect remains open.
Full clean-system release validation remains pending
after its permanent correction.

These results do not establish new physical biometric,
PAM or production installation validation.

They do not constitute independent third-party runtime
verification or security certification.

Historical v1.0.0 evidence remains available in the
parent directory and must retain its original source
revision and checksum identities.

See ../../TESTING.md and ../../AUDIT_RESOLUTION.md
for the wider validation and audit context.
