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

The consolidated machine-readable evidence summary
is available in [VALIDATION_SUMMARY.json](VALIDATION_SUMMARY.json).

The summary identifies the automated validation reports,
validated production artifacts, recorded source hashes
and physical validation documentation.

The public evidence baseline is commit:

    10243c066ce98f9b8e11be083776e197fb141b7d

The revision binding was recorded after publication
in a subsequent documentation update. A Git commit
cannot contain its own final commit hash.

The recorded results are historical maintainer
validation evidence, not newly executed tests or
independent runtime verification.

The underlying automated validation reports are
available in [evidence/](evidence/README.md).

Published evidence includes:

- Original combined installer fixture report.
- Original synthetic image regression report.
- Sanitized final Meson regression report.

The public reports have their own SHA256 manifest.
Original report identities and public derivative
identities are recorded separately.

Raw diagnostic logs and original installer input-run
reports remain private.

This addresses F-07 of the second independent
handover audit within the stated publication scope.

Complete machine-generated evidence for every
validation category remains future work.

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

## 16. Second independent handover audit

The second independent documentation handover
audit was reviewed on December 7, 2026.

The following matrix records the maintainer's
response to its findings.

### 16.1 Resolution matrix

| ID | Finding | Resolution status |
|----|---------|-------------------|
| F-01 | Validation evidence revision binding | Addressed |
| F-02 | Documentation indexes | Addressed |
| F-03 | Historical API declarations | Documented; source cleanup deferred |
| F-04 | Clean-system build verification | Open; validation planned |
| F-05 | External engine availability | Open; maintenance planning |
| F-06 | PE loader hardening | Open; priority P1 |
| F-07 | Public validation reports | Addressed within publication scope |
| F-08 | Negative IPC and loader testing | Open; priority P1 |
| F-09 | Resource lifecycle contracts | Open; required before major refactoring |
| F-10 | Release signatures and security evidence | Open |
| F-11 | IPC version negotiation | Open; required before independent upgrades |
| F-12 | Additional hardware, distributions and CI | Open |

### 16.2 Completed documentation corrections

F-01:

The validation summary now identifies the previously
published source revision associated with the
recorded validation evidence.

The retrospective nature of this revision binding
is explicitly documented.

F-02:

The README, agent instructions and source package
documentation now reference the build environment
and clean-build procedure.

F-03:

Sixteen historical function declarations were
identified in ma_sensor.h and ma_capture.h.

The active calibration validation interface,
required constants and context API were distinguished
from historical declarations.

See [ARCHITECTURE.md](ARCHITECTURE.md).

No production source changes were made.

F-07:

Two original automated validation reports and one
sanitized Meson regression report are available in
[evidence/](evidence/README.md).

Original and published report identities are
recorded separately.

Raw diagnostic logs and original installer input-run
reports remain private.

### 16.3 Planned clean-system build validation

F-04 remains open.

The maintainer plans to establish an isolated,
multi-distribution build validation environment
on a separate physical computer.

Reference virtual machine configuration:

- Hypervisor: VirtualBox.
- Architecture: x86_64.
- Virtual CPUs: 2.
- Memory: 4096 MiB.
- Virtual disk: 40 GB, dynamically allocated.
- Swap: approximately 2 GB.
- Network: NAT.
- Parallel build jobs: 2.
- One active virtual machine at a time.

Initial distribution targets:

- Linux Mint 22.3.
- Ubuntu 24.04 LTS.
- Debian 13.

Additional distribution targets:

- Fedora.
- openSUSE.
- Arch Linux.

Clean installation snapshots should be preserved
before installing project-specific dependencies.

Each validation run should record:

- Distribution and version.
- Kernel, compiler and build tool versions.
- Installed dependency versions.
- Exact public project revision.
- Pinned upstream libfprint revision.
- Build commands and results.
- Applicable automated regression results.
- Generated artifact SHA256 identities.
- Missing dependencies and distribution-specific issues.

Build procedures should follow the public
documentation without importing files from the
original development workspace.

Successful compilation does not establish physical
reader compatibility, PAM integration, statistical
biometric accuracy or bit-for-bit reproducibility.

The validation environment is planned, not yet
established or tested.

See [BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md).

### 16.4 Deferred historical declaration cleanup

The historical declarations identified under F-03
will be removed in a separate source change after
standalone FT9201 development is completed,
preferably before shared architecture work begins.

The existing validated FT105 baseline must remain
available.

The unchanged reference and cleaned implementation
should be built in the same isolated environment.

Validation should include:

- Meson regression tests.
- Synthetic image regression tests.
- Symbol and binary identity comparison.
- Investigation of executable code differences.
- Targeted physical regression where equivalence
  cannot be established confidently.

Active interfaces and required constants must
remain intact.

No production installation should be replaced
before successful validation.

### 16.5 Remaining engineering priorities

F-05:

Improve long-term engine acquisition and availability
documentation while preserving licensing restrictions
and supported engine integrity checks.

F-06:

Strengthen PE loader bounds checking, section
validation, relocation handling and permission
enforcement before expanding accepted engine inputs.

F-08:

Introduce negative regression tests for malformed
IPC messages, loader inputs and failure handling
before substantial changes to these components.

F-06 and F-08 remain priority P1 engineering items.

F-09:

Define resource ownership and lifecycle contracts
before major architectural refactoring.

F-10:

Improve release authenticity, signature policy
and independent security validation evidence.

F-11:

Introduce explicit IPC version negotiation before
independent component upgrades or shared worker
deployment.

See [IPC_AND_REBASE.md](IPC_AND_REBASE.md).

F-12:

Expand validation to additional physical reader
specimens, Linux distributions and continuous
integration infrastructure.

The planned virtual build laboratory contributes
to distribution-level build validation but does
not replace physical hardware testing.

### 16.6 Release impact

The second audit documentation corrections preserve
the validated FT105 v1.0.0 production implementation.

No production source changes, replacement binaries
or newly executed validation tests are claimed.

Historical validation evidence remains associated
with its recorded source and artifact identities.

Open engineering and security findings remain open.

This section records the maintainer's response
to the second audit, not an independent audit
verdict or security certification.
