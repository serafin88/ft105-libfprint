# FT105 Testing and Validation

Current source release: v1.0.2.
Production implementation baseline: v1.0.0.

Historical validation completed on December 6, 2026.

Additional final-build physical validation was completed
on December 7, 2026. See
[PHYSICAL_VALIDATION.md](PHYSICAL_VALIDATION.md).

This document distinguishes automated regression tests,
simulated failure scenarios and physical hardware tests.

The December 9, 2026 laboratory campaigns are
documented separately from the original production
validation.

See the multidistribution baseline and N-01
maintenance release sections below.

## 1. Release identification

Upstream libfprint version: 1.94.10

Upstream commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

Historical v1.0.0 final release SHA256 checksums:

    cbb828970e74a492b86fbbf3800caa61bd26fe1cfb0bbbcd987cf3aedbe5a1c0  libfprint-2.so.2.0.0
    b50747fc32d1d50d5b26bef108e7c1c7c02667465e6d189d59144e903b2f0fc9  ma_engine_worker

Installer SHA256:

    dae49973d93c0cddb998a8dd422f6831c686d4b64a3bf6d7499e9738bf13f4e0

Final consolidated patch SHA256:

    2aef9810c40b860826fe5930070a535051f13ec167e0f6151ee99419c22c507d

The final build was deployed and physically smoke-tested on
Serafin on December 6, 2026.

Earlier release binaries were physically tested on both
computers. Their results are retained in this document but
are not attributed to the final binary revision.

Earlier single-engine release SHA256:

    774f3637994948799f90408514ab57a2a4b1b6ccf2bbe303bdeddf99a1a9821a  libfprint-2.so.2.0.0
    ec07c4ea07ce362efd91f6ba5ab34b3523bb5ad9b78579c8df8d07eee968828f  ma_engine_worker

## 2. Test environments

| Property | Primary computer | Secondary computer |
|----------|------------------|--------------------|
| Host | Serafin | Veteran |
| Distribution | Linux Mint 22.3 | Linux Mint 22.3 |
| Architecture | x86_64 | x86_64 |
| Desktop | Cinnamon | Cinnamon |
| Fingerprint reader | Microarray FT105 | Microarray FT105 |
| USB ID | 3274:8002 | 3274:8002 |

The secondary computer uses a Gigabyte GA-945GCM-S2L
motherboard and an Intel Core 2 Duo processor.

The same physical fingerprint reader was moved between
the two computers.

Simultaneous operation of multiple physical FT105 readers
has not been tested.

## 3. Libfprint regression tests

### Extended development build

- Individual C test cases: 175/175 passed.
- Extended Meson test suite: 123/124 passed.
- USB hardware database validation: passed.
- Offline AppStream metadata validation: passed.

The remaining extended suite failure was caused by an
unavailable external URL during online AppStream validation.
Offline metadata validation completed successfully.

### Release build

| Test group | Result |
|------------|--------|
| Driver regression tests | 26/26 PASS |
| Unit test programs | 3/3 PASS |
| USB hardware database test | PASS |
| Offline AppStream validation | PASS |

These results do not constitute physical testing of every
other fingerprint reader supported by libfprint.

## 4. Portable build validation

The historical v1.0.0 portable build successfully
verified:

- Pinned upstream revision.
- Application of the consolidated project patch.
- Compilation of the isolated worker.
- OpenSSL 3 header and runtime compatibility.
- Compilation of libfprint with default drivers and FT105.
- Driver and unit regression tests.
- Dynamic library dependencies.
- Candidate SHA256 manifest.

The final build script also contains explicit checks for
regression coverage, USB hardware database generation and
offline AppStream validation.

The final revised build script completed successfully
from start to finish on December 6, 2026.

Final build results:

- Driver and unit regression tests: 29/29 PASS.
- USB autosuspend hardware database validation: PASS.
- Offline AppStream validation: PASS (two informational notices).
- Worker and library dependency validation: PASS.
- Candidate SHA256 manifest: PASS.

## 5. Installer regression tests

The installer was tested incrementally throughout
development.

Covered areas include:

- Configuration conflict detection.
- Installation ownership and permission validation.
- Installation manifest generation and verification.
- Management locking.
- Enable and disable transactions.
- Binary update transactions.
- Rollback mechanisms.
- Uninstallation.
- Runtime directory cleanup.
- Fingerprint purge argument validation.
- Interactive purge confirmation.
- Fingerprint storage validation.
- Mount point safety checks.
- Offline fingerprint removal.
- Partial failure handling.
- Preservation of unrelated fingerprint files.

A cumulative total of 177 installer checks passed during
development.

This is a historical cumulative count, not the result of
one complete execution of every test against the final
installer revision.

Additional dual-engine development checks:

| Test group | Result |
|------------|--------|
| FLS compatibility functions | 14/14 PASS |
| Engine downloader and importer | 26/26 PASS |
| Installer engine validation | 11/11 PASS |
| Runtime directory cleanup | 7/7 PASS |
| Configuration transactions | 11/11 PASS |
| Update transactions | 15/15 PASS |

The configuration and update transaction suites were rerun
against the final installer: 26/26 PASS.

Failure injection and rollback scenarios include simulated
operations. They must not be interpreted as physical tests
of every possible production failure.

## 6. PAM test script

The isolated PAM test environment was physically validated
using the release candidate.

Validated operations:

- Temporary isolated fprintd storage.
- Enrollment of 15 fingerprint samples.
- Positive fingerprint authentication.
- Negative fingerprint authentication.
- Cleanup of temporary services and files.
- Restoration of the original production environment.

The English-only revision was subsequently validated
with synthetic input events.

| Display scenario | Result |
|------------------|--------|
| Enrollment progress | PASS |
| Enrollment retry events | PASS |
| Premature enrollment completion | PASS |
| Excessive enrollment stage count | PASS |
| Positive PAM display | PASS |
| Negative PAM display | PASS |
| Verification timeout | PASS |
| Output without trailing newline | PASS |

Each scenario was tested under both C and Czech locale
settings.

Result: 16/16 PASS.

Output, ANSI color sequences, return codes and generated
synthetic logs matched the original English implementation.

The language change did not modify the release binaries
or the installer.

These display tests do not represent new biometric tests.

A subsequent physical isolated PAM test used engine 16.4.29.7.
Enrollment completed with 15 samples, the correct finger was
accepted, the incorrect finger was rejected, and temporary
environment cleanup completed successfully.

This test used the pre-final dual-engine candidate.

## 7. Physical hardware validation

| Test | Result |
|------|--------|
| Clean installation | PASS |
| Enrollment with 15 samples | PASS |
| Correct fingerprint verification | PASS |
| Unregistered fingerprint rejection | PASS |
| Identification | PASS |
| PAM authentication | PASS |
| Cinnamon fingerprint unlocking | PASS |
| Password fallback | PASS |
| USB hotplug and recovery | PASS |
| System restart | PASS |
| Driver disable and enable | PASS |
| Binary update | PASS |
| Fingerprint preservation during update | PASS |
| Uninstallation preserving fingerprints | PASS |
| Cancelled fingerprint purge | PASS |
| Confirmed fingerprint purge | PASS |
| Clean reinstallation after purge | PASS |
| Final uninstallation and cleanup | PASS |

Normal fingerprint rejection may occur even when the
correct finger is presented.

A rejected sample is not automatically evidence of a USB
communication or driver failure.

## 8. Power management

| Sleep mode | Serafin | Veteran |
|------------|---------|---------|
| Suspend-to-idle (s2idle) | Not tested | PASS |
| Standby (S1) | Not tested | Not tested |
| Suspend-to-RAM (S3) | PASS | Unsupported |
| Hibernation (S4) | PASS | PASS |

Physical validation included fingerprint authentication
after resume and unlocking the Cinnamon desktop.

The secondary computer completed two suspend-to-idle
cycles and two hibernation cycles with FT105 connected.

The final cycle of each mode included successful
fingerprint-based desktop unlocking.

Both the earlier single-engine release and the pre-final
dual-engine candidate were validated on Serafin using native
S3 and S4.

The kernel journal confirmed ACPI S3 and ACPI S4 on December
6, 2026. Desktop unlocking and subsequent verification
succeeded in both modes.

After S4, USB and fprintd device identifiers changed.
The driver recovered and authentication remained functional.

The final recompiled binaries subsequently passed a physical
production smoke test. Dedicated sleep and resume tests were repeated with
those exact final binaries on December 7, 2026.
See PHYSICAL_VALIDATION.md for the results.

No failed FT105 services were observed during the final
system checks.

USB runtime autosuspend is intentionally excluded from
the generated FT105 hardware database configuration.

## 9. Final production deployment

The development installation on Serafin was migrated to
the standard managed installation format.

Validated operations:

- Recovery backup creation.
- Installation manifest generation.
- Configuration conflict detection.
- Standard installer update transaction.
- Candidate binary verification.
- Fingerprint preservation.
- Final installation integrity verification.

Four previously enrolled fingerprints were successfully
authenticated after migration and update:

- Right index finger.
- Right middle finger.
- Right ring finger.
- Right little finger.

An unenrolled finger was rejected.

Password fallback remained functional.

Earlier release authentication result: 6/6 PASS.

The dual-engine candidate was subsequently installed with
engine 16.4.29.7 using normal uninstallation and reinstallation
without purging the enrolled fingerprints.

All four existing fingerprints remained usable, an unenrolled
finger was rejected, and password fallback succeeded.

Dual-engine candidate authentication result: 6/6 PASS.

The final recompiled release was then installed using the
standard update transaction.

The installed engine and all existing biometric templates
remained byte-for-byte unchanged.

Final production smoke test:

| Operation | Result |
|-----------|--------|
| Correct fingerprint verification | PASS |
| Incorrect fingerprint rejection | PASS |
| PAM authentication without password | PASS |

Final production smoke test: 3/3 PASS.

## 10. Secondary computer cleanup

After physical testing, the FT105 installation and enrolled
FT105 fingerprints were removed from the secondary computer.

The original PAM configuration was restored.

All five common PAM configuration files matched their
original backup byte for byte.

Temporary passwordless sudo configuration and temporary
FT105 installation files were removed.

The separately configured swap file, hibernation support,
screen locking and SSH access were retained.

## 11. Test evidence

Development and validation logs are retained locally.

Important locations include:

    build/remote-lifecycle/
    build/live-pam-tests/
    build/dual-engine.d3oc3z/logs/
    build/portable.0ylpXH/libfprint-build/validation-logs/
    build/final-build.PgAwlS/build.log
    probes/full-regression-20261206/
    probes/

Some final physical test results were recorded manually
during interactive testing rather than in dedicated
standalone log files.

Development directories may contain sensitive biometric
test material and proprietary components.

Do not publish complete development directories or logs
without reviewing their contents.

## 12. Dual-engine compatibility

Both supported engine versions completed lifecycle tests
and enrollment with 15 samples.

The final worker was tested with enrollment templates
generated by each engine and verified by both engines.

| Enrollment engine | 17.26.33.81 verification | 16.4.29.7 verification |
|-------------------|--------------------------|-------------------------|
| 17.26.33.81 | 10/10 PASS | 10/10 PASS |
| 16.4.29.7 | 10/10 PASS | 10/10 PASS |

Each combination included five positive and five negative
verification samples.

Final results:

- Engine lifecycle: 2/2 PASS.
- Enrollment samples: 30/30 PASS.
- Compatibility combinations: 4/4 PASS.
- Biometric verification: 40/40 PASS.

The final worker ran inside a restricted Bubblewrap
environment during these tests.

Biometric templates generated for the matrix remained in
process memory. No biometric payloads were printed.

The results demonstrate compatibility for the tested samples.
They are not statistical estimates of biometric accuracy.

## 13. Validation limitations

The completed testing does not establish:

- Statistical false acceptance rates.
- Statistical false rejection rates.
- Resistance to fingerprint spoofing.
- Independent security certification.
- Compatibility with every Linux distribution.
- Compatibility with every hardware configuration.
- Correct operation with multiple physical FT105 readers.
- Physical compatibility with every other libfprint driver.
- Successful recovery from every possible system failure.
- Compatibility with future libfprint or fprintd versions.

Further development must preserve the tested release
baseline and distinguish simulated tests from physical
biometric validation.

## Additional validation completed on December 7, 2026

This section retains historical validation evidence.

Its recorded report and source identities predate
the N-01 fixture correction in v1.0.1.

To reproduce the historical source configuration,
use the revision identified in VALIDATION_SUMMARY.json.

For current maintenance release regression testing,
use the corrected v1.0.1 fixture sources.

### Unified installer fixture regression

| Scope | Result |
|-------|--------|
| Unprivileged | 110/110 PASS |
| Ownership-only | 47/47 PASS |
| Combined | 157/157 PASS |

All ten fixture suites passed.

Test tools:

    scripts/run-installer-tests.py
    scripts/merge-installer-reports.py

#### Reproducing the installer fixture regression

Run the eight unprivileged suites as an ordinary user:

    python3 scripts/run-installer-tests.py

Expected result:

    Selected suites: 8/8 PASS
    Selected expected cases: 110
    Selected scope: PASS

The runner prints the generated report path.

The two ownership suites require an isolated disposable
test environment with functional root ownership changes.

Run the following command only inside that environment,
using the same source revision:

    python3 scripts/run-installer-tests.py \
        --ownership-only --isolated-test-system

Expected result:

    Selected suites: 2/2 PASS
    Selected expected cases: 47
    Selected scope: PASS

Do not run the ownership suites on a production system.

Preserve each generated report.json together with its
suite log files. Transfer the ownership report directory
back to the ordinary-user review environment.

Combine both reports as an ordinary user:

    python3 scripts/merge-installer-reports.py \
        /path/to/unprivileged/report.json \
        /path/to/ownership/report.json

Expected result:

    Suites: 10/10 PASS
    Cases: 157/157 PASS

The merger verifies the recorded source hashes,
suite inventory, execution scopes and log summaries.

The resulting JSON report identifies the tested source
files and the input reports by SHA256.

These fixture tests are separate from physical hardware,
interactive PAM and production installation validation.

Combined report SHA256:

    66bb35f841c568e5ee973d2d4e00eb4e7bca2951ef259a56842dd13326dcf8ae

All twelve recorded source hashes were subsequently
verified against the project files available during
the December 7 audit resolution.

The historical purge-storage fixture hash is not
expected to match the corrected v1.0.1 fixture.

The new report identities and source inventories
are recorded separately below.

The historical cumulative count of 177 installer checks
is distinct from this unified 157-case fixture regression.

### Synthetic image regression

Run as an ordinary user:

    python3 scripts/test-image.py

| Compiler profile | Result |
|------------------|--------|
| -O0 | 27/27 PASS |
| -O2 | 27/27 PASS |
| Combined | 54/54 PASS |

Report SHA256:

    0965d8a7861a749a1d711f55bbab7c0dfb4991a9188e0c1444b63557edd69918

Production source files remained unchanged.

The tests use deterministic non-biometric fixtures.
They do not require a physical reader or proprietary engine.

### Audit resolution

See [AUDIT_RESOLUTION.md](AUDIT_RESOLUTION.md)
for the original audit findings, supporting evidence,
resolution status and remaining limitations.

See [VALIDATION_SUMMARY.json](VALIDATION_SUMMARY.json)
for the consolidated machine-readable validation
summary, source hashes and release artifact identity.

## Historical v1.0.0 public validation report archive

The [public evidence directory](evidence/README.md)
contains the following historical validation reports:

- [Installer fixtures](evidence/installer-fixtures.json):
  157/157 checks across ten suites.
- [Synthetic image regression](evidence/synthetic-image.json):
  54/54 checks across two compiler optimization profiles.
- [Meson regression](evidence/meson-regression.json):
  29/29 test programs.

The installer and synthetic image reports are original,
byte-identical validation reports.

The Meson report is a sanitized derivative of the
original JSON Lines report. Environment variables,
command lines, timestamps and diagnostic output
are excluded from the public version.

Verify the published evidence from the project root:

    (cd evidence && sha256sum --strict -c SHA256SUMS)

See [VALIDATION_SUMMARY.json](VALIDATION_SUMMARY.json)
for the source revision, original report hashes,
public report hashes and validated artifact identities.

The reports were published retrospectively.
No validation tests were rerun for their publication.

These records remain maintainer validation evidence,
not independent runtime verification.

Raw diagnostic logs and original installer input-run
reports remain private.

## Historical evidence and document provenance

The original VALIDATION_SUMMARY.json is retained
byte-identically as historical v1.0.0 evidence.

Its recorded validation source revision is:

    10243c066ce98f9b8e11be083776e197fb141b7d

The historical summary also records a checksum for
AUDIT_RESOLUTION.md.

That document checksum belongs to the subsequent
documentation revision:

    3b2426a735f116c21aa96fed76a2052df6a9c8bb

Historical audit document SHA256:

    2901ebc2fa3ee9db237beb495446cc5533ff563017413ef7aeff103b06885f53

This relationship was verified against the Git
history on December 9, 2026.

The updated audit document in v1.0.1 is not
expected to have the historical checksum.

The historical summary must therefore be interpreted
using the recorded evidence and document revisions,
rather than as an integrity manifest for the current
working tree.

See VALIDATION_SUMMARY_1.0.1.json for the separate
maintenance release evidence and current audit
documentation identity.

## Multidistribution baseline validation - December 9, 2026

### Scope and source identity

The initial laboratory campaign was performed against
the unchanged public source revision:

    3b2426a735f116c21aa96fed76a2052df6a9c8bb

Each reference distribution was prepared in a
separate VirtualBox environment.

Original clean-system snapshots and completed
baseline validation snapshots were preserved.

No physical fingerprint reader was used for these
virtual machine regression campaigns.

### Reference environments

| Component | Debian 13.8 | Mint 22.3 | Mageia 10 |
|-----------|-------------|-----------|-----------|
| Desktop | GNOME | XFCE | KDE |
| Bash | 5.2.37 | 5.2.21 | 5.3.0 |
| Python | 3.13.5 | 3.12.3 | 3.13.17 |
| Git | 2.47.3 | 2.43.0 | 2.52.1 |

The tool versions above identify the recorded
N-01 validation environments.

Debian tool versions were recorded separately
after validation.

### Defects identified

Two separate infrastructure defects were identified:

- Git discovery during consolidated patch application.
- N-01 purge-storage fixture portability.

The Git discovery defect was reproduced on all
three reference distributions.

The N-01 defect was reproduced on Debian and
Mageia, where real fingerprint storage was absent.

Successful baseline validation required temporary
workarounds for the applicable defects.

### Baseline regression results

| Scope | Debian | Mint | Mageia |
|-------|--------|------|--------|
| Meson regression programs | 29/29 | 29/29 | 29/29 |
| Hardware database | 1/1 | 1/1 | 1/1 |
| Synthetic image | 54/54 | 54/54 | 54/54 |
| Unprivileged installer | 110/110 | 110/110 | 110/110 |
| Ownership installer | 47/47 | 47/47 | 47/47 |

The campaign recorded 241/241 successful checks
per distribution after the documented workarounds.

The aggregate execution count was 723/723.

These counts combine separate validation categories
for campaign accounting only. They are not a measure
of unique test coverage or comprehensive correctness.

The original build procedure did not pass without
the Git discovery workaround.

Final clean-system acceptance remains pending.

## v1.0.1 - N-01 fixture portability validation

Validation date: December 9, 2026.

### Correction identity

The validated correction modifies only:

    scripts/test-installer-purge-storage.sh

Original fixture SHA256:

    d15fb0ef07909a172e1c278ee78c2ee143ece14f847bf8157248faecc7de350e

Corrected fixture SHA256:

    9557f962538b73a736254d0ec7b9e34a997b58b169e68f5a3a795ec650d4ee3f

Correction patch SHA256:

    c820150e5e33ed1f88d00f1ff782c82d2ed297daf016d939a2a053964bcb64af

The tested configuration consists of the original
public baseline and the corrected fixture.

Release documentation was prepared after validation.

The production installer SHA256 remains:

    dae49973d93c0cddb998a8dd422f6831c686d4b64a3bf6d7499e9738bf13f4e0

No production installer behavior was modified.

### Targeted regression

The corrected fixture was executed independently
with real fingerprint storage present and absent
on each reference distribution.

| Condition | Debian | Mint | Mageia | Total |
|-----------|--------|------|--------|-------|
| Real storage present | 17/17 | 17/17 | 17/17 | 51/51 |
| Real storage absent | 17/17 | 17/17 | 17/17 | 51/51 |

All six executions passed.

All six logs were byte-identical.

Common log SHA256:

    e8f96d2d78fe984b749e2e8358761188f3a70493c41e0afbeac87981e4552821

The targeted regression can be executed as an
ordinary user:

    bash scripts/test-installer-purge-storage.sh

Expected result:

    PASS: 17/17
    FAIL: 0/17

Do not modify real fingerprint storage merely
to satisfy this test fixture.

Present and absent real storage validation
was performed in controlled laboratory systems.

### Complete installer fixture regression

| Suite | Debian | Mint | Mageia | Total |
|-------|--------|------|--------|-------|
| conflicts | 25/25 | 25/25 | 25/25 | 75/75 |
| manifest | 30/30 | 30/30 | 30/30 | 90/90 |
| purge-failure | 3/3 | 3/3 | 3/3 | 9/9 |
| purge-integration | 9/9 | 9/9 | 9/9 | 27/27 |
| purge-offline | 12/12 | 12/12 | 12/12 | 36/36 |
| purge-storage | 17/17 | 17/17 | 17/17 | 51/51 |
| purge | 17/17 | 17/17 | 17/17 | 51/51 |
| transactions | 11/11 | 11/11 | 11/11 | 33/33 |
| uninstall | 18/18 | 18/18 | 18/18 | 54/54 |
| update | 15/15 | 15/15 | 15/15 | 45/45 |
| Combined | 157/157 | 157/157 | 157/157 | 471/471 |

All thirty selected suite executions passed.

Each distribution completed 110 unprivileged
cases and 47 isolated ownership cases.

All complete installer regressions were performed
without the real fingerprint storage directory.

Privileged ownership fixtures were executed using
sudo on Debian and Mint.

On Mageia, the laboratory user was not authorized
through sudoers. The required privileged execution
was completed using su instead.

No privilege configuration changes were made.

Both ownership suite logs were byte-identical
across the three distributions.

Common manifest.log SHA256:

    5b2a0f784e5775d84a7d93cd803a44652c0bde28eb6f32d0db3e1603ca0b9ac9

Common purge.log SHA256:

    8ce69bec1a46c45739f862e08d0868730248275cc3e6fcfa58c94e4c243d0bc0

### Public report identities

Debian combined report:

    21211e40659428f0fd356bfcb79255dc7dc836157c0cb238dfb3da507ed41399

Mint combined report:

    7a5cc0a5b2159d850ee9669cba86629388257fd3dd664c8c9e5178abe5ac7bd2

Mageia combined report:

    ea35b8570865c52008aa815e9ba3d4e68f80e861bd53335bf801fe2c46d879c2

Derived targeted regression summary:

    33dae9621a4991a56d5a47ac5850755f1a5b3e8a7afa95634e7964e46eb095d9

The three combined reports are original,
byte-identical machine-readable reports.

Their twelve-source hash inventories are identical
and match the corrected release sources.

All six original input reports and all thirty
selected suite logs were verified.

The targeted regression summary is a derived
record, not an original runner report.

See [N-01 evidence](evidence/n01/README.md).

Verify the new evidence directory:

    (cd evidence/n01 && sha256sum --strict -c SHA256SUMS)

### Evidence preservation

All three evidence archives were copied to the
maintainer host and independently extracted.

All 111 evidence manifest entries were verified.

All nine laboratory snapshots were preserved:

- Three original clean-system snapshots.
- Three original baseline validation snapshots.
- Three N-01 validation snapshots.

The public distribution excludes private recovery
archives, raw diagnostic logs, original input-run
reports and environment-specific handover notes.

### Acceptance boundaries

N-01 standalone fixture validation is complete.

The 471 complete installer fixture cases and 102
separate targeted executions must remain distinct
from the original baseline campaign.

The production implementation and existing validated
production binary artifacts remain unchanged.

No new physical biometric tests, PAM validation
or production installation tests are claimed for
v1.0.1.

These are maintainer laboratory validation results,
not independent third-party runtime verification
or security certification.

At the conclusion of the v1.0.1 campaign,
the build infrastructure defect remained open.

The subsequent correction and multidistribution
revalidation are documented in the v1.0.2 section below.

See [VALIDATION_SUMMARY_1.0.1.json](VALIDATION_SUMMARY_1.0.1.json)
for machine-readable maintenance release evidence.

Historical v1.0.0 evidence remains available in
[VALIDATION_SUMMARY.json](VALIDATION_SUMMARY.json).

## v1.0.2 - P1 corrected-build validation

Validation date: December 14, 2026.

The BUILD infrastructure correction was validated on the
maintainer workstation and three reference virtual machines.

The production implementation and pinned upstream revision
remain unchanged.

### Main campaign

| Category | Workstation | Mint | Debian | Mageia | Total |
|---|---:|---:|---:|---:|---:|
| Meson regression | 29 | 29 | 29 | 29 | 116 |
| HWDB exclusion | 1 | 1 | 1 | 1 | 4 |
| BUILD regression | 38 | 38 | 38 | 38 | 152 |
| Synthetic image | 54 | 54 | 54 | 54 | 216 |
| Unprivileged installer | 110 | 110 | 110 | 110 | 440 |
| Privileged ownership | Not run | 47 | 47 | 47 | 141 |
| Total | 232 | 279 | 279 | 279 | 1069 |

Result: **1069/1069 PASS**.

The aggregate combines test programs and individual fixture
cases executed across multiple environments.

The 47 privileged ownership cases were intentionally excluded
on the maintainer workstation and passed on all three VMs.

### BUILD regression reproduction

Run as a regular user:

    bash scripts/test-build-validation.sh

Expected result:

    BUILD VALIDATION REGRESSION: 38/38 PASS

The fixture reproduces the original Git false-success defect
and verifies the corrected validation behavior.

### Supplementary results

- Repeated targeted N-01 regression: 68/68 PASS.
- Supplementary workstation BUILD regression: 38/38 PASS.

Neither supplementary result is added to the main aggregate.

The supplementary workstation run supplies detailed public
BUILD case records because the original standalone summary
log could not be located. Original case logs were preserved.

### Public evidence

- [Validation summary](VALIDATION_SUMMARY_1.0.2.json)
- [P1 evidence and provenance](evidence/p1/README.md)

From the repository root:

    sha256sum --strict -c evidence/p1/SHA256SUMS
    sha256sum --strict -c evidence/p1/canonical-implementation.sha256
    sha256sum --strict -c evidence/p1/public-source-files.sha256

### Acceptance boundaries

No new physical reader, production installation or PAM
validation is claimed for v1.0.2.

The P1 campaign does not establish binary reproducibility,
comprehensive security assurance or statistical biometric accuracy.

Clean builds exclusively from the final public revision
remain a separate verification activity.
