# FT105 Independent Audit Resolution

Original audit date: December 7, 2026
Project: FT105 libfprint
Audited production baseline: 1.0.0
Current source release: 1.0.2

Sections 1 through 16 retain the original audit
context and subsequent resolution updates.

Section 17 records the December 9 maintainer
laboratory campaigns and v1.0.1 release status.

Section 18 records the December 14 P1 correction,
technical acceptance and remaining public revision verification.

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
- The original campaign did not demonstrate a
  clean-system build without the temporary workaround.
  Subsequent corrected-build validation is documented
  in section 18.
- The exact recommended package profile alone is not
  established as sufficient for every clean system.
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
| F-04 | Clean-system build verification | Technical acceptance complete; see section 18 |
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

### 16.3 Clean-system build validation

Historical status before the P1 correction: F-04 open.

See section 18 for the December 14 technical acceptance.

The initial multidistribution laboratory campaign
was completed on December 9, 2026.

The original planning parameters are retained below
for historical context. See section 17 for the
actual reference distributions, results and
remaining acceptance requirements.

Originally proposed virtual machine configuration:

- Hypervisor: VirtualBox.
- Architecture: x86_64.
- Virtual CPUs: 2.
- Memory: 4096 MiB.
- Virtual disk: 40 GB, dynamically allocated.
- Swap: approximately 2 GB.
- Network: NAT.
- Parallel build jobs: 2.
- One active virtual machine at a time.

Originally proposed distribution targets:

- Linux Mint 22.3.
- Ubuntu 24.04 LTS.
- Debian 13.

Originally proposed additional distribution targets:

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

The laboratory environment has now been established
and used for the initial reference campaign.

The initial December 9 builds required temporary
Git discovery isolation.

The December 14 P1 technical acceptance is documented
in section 18. Verification exclusively from the final
public revision remains pending.

See [BUILD_ENVIRONMENT.md](BUILD_ENVIRONMENT.md).

### 16.4 Deferred historical declaration cleanup

The historical declarations identified under F-03
will be removed in a separate FT105 source change
after PE loader hardening and validation.

FT105 must complete its final validation and stable
release preparation before standalone FT9201
development resumes.

This supersedes the earlier development sequence
that placed the declaration cleanup after FT9201.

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

The established virtual build laboratory contributes
to distribution-level build validation but does
not replace physical hardware testing.

### 16.6 Release impact

The second audit documentation corrections preserve
the validated FT105 v1.0.0 production implementation.

The December 7 documentation corrections did not
include production source changes, replacement
binaries or newly executed validation tests.

The subsequent December 9 laboratory campaigns
are recorded separately in section 17.

Historical validation evidence remains associated
with its recorded source and artifact identities.

Open engineering and security findings remain open.

This section records the maintainer's response
to the second audit, not an independent audit
verdict or security certification.

## 17. Multidistribution validation and v1.0.1

Validation date: December 9, 2026.

This section records subsequent maintainer laboratory
validation, not a new independent third-party audit.

### 17.1 Initial reference campaign

Tested public source revision:

    3b2426a735f116c21aa96fed76a2052df6a9c8bb

Actual reference distributions:

- Linux Mint 22.3 XFCE.
- Debian 13.8 GNOME.
- Mageia 10 KDE.

The original clean-system snapshots and completed
validation snapshots were preserved.

All three distributions reproduced a build
infrastructure defect involving Git repository
discovery during consolidated patch application.

The N-01 fixture portability defect was reproduced
on Debian and Mageia.

After the documented temporary workarounds, each
distribution passed:

- Meson regression: 29/29.
- Hardware database validation: 1/1.
- Synthetic image regression: 54/54.
- Installer fixtures: 157/157.

These results describe the original baseline
campaign with workarounds. They do not establish
successful execution of the unchanged build
procedure without workarounds.

### 17.2 N-01 - Installer fixture portability

Priority: P2.
Status: RESOLVED - standalone validation complete.

The original purge-storage fixture depended on
the existence of the real fingerprint storage
directory.

On systems without that directory, the mocked
ownership and redirected-storage checks could
be bypassed, producing false regression failures.

The corrected fixture uses controlled temporary
storage conditions and explicitly verifies that
the expected validation branch is exercised.

Only the test fixture was modified:

    scripts/test-installer-purge-storage.sh

Corrected fixture SHA256:

    9557f962538b73a736254d0ec7b9e34a997b58b169e68f5a3a795ec650d4ee3f

The production installer remains unchanged.

| Scope | Debian | Mint | Mageia |
|-------|--------|------|--------|
| Real storage present | 17/17 | 17/17 | 17/17 |
| Real storage absent | 17/17 | 17/17 | 17/17 |
| Unprivileged | 110/110 | 110/110 | 110/110 |
| Ownership | 47/47 | 47/47 | 47/47 |
| Combined | 157/157 | 157/157 | 157/157 |

Combined installer cases: 471/471 PASS.

Separate targeted executions: 102/102 PASS.

All six targeted regression logs were byte-identical.
Both ownership suite logs were also byte-identical
across the three distributions.

The complete corrected installer regressions
required no real fingerprint storage workaround.

All three original evidence archives were copied
to the maintainer host. All 111 manifest entries,
six original input reports and thirty selected
suite logs were verified.

The three original combined reports and a derived
targeted regression summary are available in:

    evidence/n01/

The corrected fixture is included in source
release v1.0.1.

### 17.3 Build infrastructure defect

Historical v1.0.1 status: OPEN.
See section 18 for the subsequent correction.
Proposed priority: P1.

The unchanged build script may discover the
enclosing project Git repository when applying
the consolidated patch to extracted upstream sources.

Git can skip all eight intended patch target files
while returning a successful exit status.

The resulting build may omit FT105 registration,
required compiled objects and symbols, and support
for USB identifier 3274:8002.

The existing autosuspend exclusion check can pass
even when FT105 itself is absent.

The defect was reproduced on all three reference
distributions.

Temporary workaround, from the project root:

    mkdir -p build
    GIT_CEILING_DIRECTORIES="$PWD/build" bash scripts/build.sh

The permanent correction must include regression
coverage for Git discovery isolation and independent
functional verification that FT105 was included.

Do not promote an affected build candidate.

The build script remains unchanged in v1.0.1.

The executable functional build acceptance
procedure is documented in BUILD_ENVIRONMENT.md,
section 13.1.

Its diagnostic commands were verified against the
preserved final v1.0.0 production build.

This does not constitute a new compilation or
resolution of the underlying build defect.

### 17.4 Remaining acceptance requirements

Historical v1.0.1 status: F-04 / A-03 open.
See section 18 for subsequent technical acceptance.

At that historical stage, full clean-system
multidistribution revalidation was still required.

The subsequent P1 technical acceptance and remaining
public revision verification are documented in section 18.

F-06 / A-01 and F-08 / A-02 remain open
priority P1 engineering items.

The N-01 correction does not resolve these
separate engineering findings.

No new production binaries, production installation,
PAM validation or physical biometric validation
are claimed for v1.0.1.

Historical v1.0.0 evidence retains its original
source and binary identities.

See TESTING.md, BUILD_ENVIRONMENT.md and
VALIDATION_SUMMARY_1.0.1.json.

## 18. P1 correction and v1.0.2 technical acceptance

Date: December 14, 2026.

The portable BUILD Git discovery defect has been corrected
without modifying production driver or worker sources.

The corrected build was validated on the maintainer workstation
and all three prepared reference virtual machines.

The original campaign completed 1069/1069 software checks.
Repeated targeted N-01 and supplementary BUILD checks are
reported separately.

### 18.1 Finding status

The following IDs refer to the second independent handover
audit and, where specified, the third audit.

| Finding | Current maintainer resolution |
|---|---|
| F-04 | Resolved within P1 technical acceptance scope |
| A-03 | Technical acceptance complete; final public revision verification pending |
| F-03 | Historical declaration cleanup deferred |
| F-05 | External engine availability remains open |
| F-06 / A-01 | PE loader hardening remains open |
| F-08 / A-02 | Negative IPC and loader testing remains open |

Identically numbered findings from other audit documents
must not be treated as automatically resolved.

The final public revision verification for A-03 requires
clean builds exclusively from the published source revision
without private implementation overlays.

### 18.2 Evidence

- [Validation summary](VALIDATION_SUMMARY_1.0.2.json)
- [Multidistribution evidence](evidence/p1/README.md)
- [Corrected build environment](BUILD_ENVIRONMENT.md)
- [Validation procedure](TESTING.md)

The public evidence records selected environment versions,
source identities, candidate identities and test results.

No independent audit score or third-party security
certification is assigned by this maintainer update.

### 18.3 Remaining engineering work

External engine availability improvements must preserve
licensing restrictions and strict engine integrity checks.

Negative IPC and loader regression testing remains the next
security engineering prerequisite before substantial PE loader
hardening.

Physical reader validation and binary reproducibility remain
separate acceptance boundaries.

The remaining audit findings are not closed by this release.
