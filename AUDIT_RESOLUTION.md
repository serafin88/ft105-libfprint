# FT105 Independent Audit Resolution

Date: December 7, 2026
Project: FT105 libfprint
Release: 1.0.0

## 1. Original audit

This document records the response to the FT105
Independent Handover Audit dated December 7, 2026.

Audited source revision:

    635118eaded41085b4453e3e440b73167f573d3e

The original audit assigned an 87% documentation
handover readiness score.

This document does not assign a new independent
audit score or claim independent technical acceptance.

## 2. Resolution matrix

| Finding | Subject | Status |
|---------|---------|--------|
| DOC-01 | Reference build packages | Addressed |
| DOC-02 | Build environment versions | Addressed with limitations |
| DOC-03 | Unified installer regression | Addressed |
| DOC-04 | Machine-readable validation evidence | Partially addressed |
| DOC-05 | Additional physical reader | Open |
| DOC-06 | Synthetic image regression | Addressed |
| DOC-07 | IPC versioning policy | Documented |
| DOC-08 | Upstream rebase policy | Documented |
| DOC-09 | Future shared architecture | Deferred |
| DOC-10 | Security reporting channel | Addressed |

## 3. Build environment

DOC-01 and DOC-02 are addressed in
[BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md).

Historical build tool and dependency versions were
recovered from available build evidence.

The current reference system package inventory
and recommended dependency profile were recorded.

The recommended package profile passed APT
resolution testing.

Remaining limitations:

- No complete historical package snapshot.
- No independent clean-system validation using
  only the recommended dependency profile.
- No demonstrated binary reproducibility.

## 4. Installer regression

DOC-03 is addressed by:

    scripts/run-installer-tests.py
    scripts/merge-installer-reports.py

Combined fixture regression results:

| Scope | Cases | Result |
|-------|-------|--------|
| Unprivileged | 110 | PASS |
| Ownership-only | 47 | PASS |
| Combined | 157 | PASS |

All ten suites passed.

The ownership suites require a deliberately
isolated disposable test environment.

Combined report SHA256:

    66bb35f841c568e5ee973d2d4e00eb4e7bca2951ef259a56842dd13326dcf8ae

All twelve recorded source hashes were subsequently
verified against the current project files.

The earlier cumulative count of 177 installer
checks is historical development evidence.

The combined 157-case regression is a separate,
complete inventory run across the ten fixture suites.

These tests do not establish physical biometric
functionality or independent security assurance.

## 5. Machine-readable evidence

DOC-04 is partially addressed.

Available evidence includes:

- Combined installer fixture regression JSON.
- Synthetic image regression JSON.
- Final Meson regression JSON.
- Release binary SHA256 manifests.
- Source distribution SHA256 manifests.
- Final physical validation documentation.

A single comprehensive machine-readable report
covering every validation category and tied to a
final public source revision remains future work.

## 6. Hardware validation

DOC-05 remains open.

One physical FT105 reader was tested on two
computers using different USB controller families.

This does not constitute validation of two
independent reader specimens.

Additional physical readers and simultaneous
multi-device operation remain unvalidated.

## 7. Synthetic image regression

DOC-06 is addressed by:

    scripts/test-image.py

The test uses deterministic mathematical fixtures
rather than acquired fingerprint images.

It validates the current image-processing semantics,
decoder behavior, argument validation, output guards
and offset-sensitive mask behavior.

| Compiler profile | Result |
|------------------|--------|
| -O0 | 27/27 PASS |
| -O2 | 27/27 PASS |
| Combined | 54/54 PASS |

Production source files remained unchanged.

Report SHA256:

    0965d8a7861a749a1d711f55bbab7c0dfb4991a9188e0c1444b63557edd69918

This is an implementation regression test,
not independent biometric algorithm validation.

## 8. IPC and upstream maintenance

DOC-07 and DOC-08 are addressed at the
documentation level in:

[IPC_AND_REBASE.md](IPC_AND_REBASE.md).

The document records IPC compatibility rules,
proposed protocol versioning, coordinated updates
and the future upstream rebase procedure.

Protocol version negotiation has not been
implemented in the production runtime.

The validated upstream baseline remains:

    libfprint 1.94.10
    0c97a47d8ef405cd577b87058c1e89cae9d242e7

## 9. Deferred architecture work

DOC-09 is deferred.

It is not a requirement for completing the
standalone FT105 release documentation.

## 10. Security reporting

DOC-10 is addressed.

GitHub private vulnerability reporting was enabled
on December 7, 2026.

Security reporting channel:

https://github.com/serafin88/ft105-libfprint/security/advisories/new

See [SECURITY.md](SECURITY.md) for reporting
requirements and sensitive-data restrictions.

## 11. Final build identity

The validated FT105 1.0.0 release library SHA256:

    cbb828970e74a492b86fbbf3800caa61bd26fe1cfb0bbbcd987cf3aedbe5a1c0

The validated matching worker SHA256:

    b50747fc32d1d50d5b26bef108e7c1c7c02667465e6d189d59144e903b2f0fc9

Both hashes were matched to the preserved
original final build artifacts.

Final build regression:

    29/29 PASS

Meson regression report SHA256:

    044dea2ce96c66dc2427332b5178ab99bd0ec06cf80e8e7427f2b3053ad7506f

The release and release-candidate directories
were verified and found to be identical.

## 12. Final physical validation

Dedicated physical validation was repeated on
December 7, 2026, using the exact final binaries
and engine version 16.4.29.7.

Native S3, suspend-to-idle and S4 were tested
on the applicable reference computers.

Detailed results, unsuccessful individual attempts,
observed HID warnings and limitations are recorded in:

[PHYSICAL_VALIDATION.md](PHYSICAL_VALIDATION.md).

The observed HID suspend warnings remain unresolved.

No claim of universal hardware compatibility
or statistical biometric accuracy is made.

## 13. Source integrity

All 39 source, script and patch files included
in the original source distribution were compared
against the current project.

Result:

    Identical: 39
    Changed:    0
    Missing:    0

The original distribution checksum manifest passed.

The project license remained identical.

The documentation completion work did not require
replacement of the validated production binaries.

## 14. Remaining security and engineering work

The following limitations remain open:

- Comprehensive PE parser bounds validation.
- Comprehensive PE section permission validation.
- General PE relocation support.
- Independent security review and negative testing.
- Statistical biometric accuracy validation.
- Additional hardware and distribution validation.
- Continuous integration infrastructure.
- Comprehensive release evidence automation.
- Independent clean-system build validation.

Existing worker isolation, engine allowlisting
and integrity checks remain important safeguards.

They do not substitute for independent security
validation or comprehensive loader hardening.

See SECURITY.md, ENGINE.md and DEVELOPMENT.md
for implementation limitations.

## 15. Conclusion

The documentation handover deficiencies identified
by the original audit have been substantially
addressed.

Additional reproducible tests and final physical
validation evidence are available.

Remaining findings are explicitly recorded rather
than presented as completed work.

The original validated production release remains
unchanged.

This document records the project maintainer's
response to the original audit. It is not a new
independent audit or security certification.
