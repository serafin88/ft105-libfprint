# FT105 Development History and Design Decisions

Source release: FT105 v1.0.2
Production implementation baseline: FT105 v1.0.0
Documented: December 7, 2026

## 1. Purpose

This document preserves the engineering knowledge
accumulated during FT105 development.

Its purpose is to allow future maintainers to continue
development without access to the original conversations,
experimental sessions or private development logs.

This is a retrospective organized by technical milestones,
not a complete chronological development journal.

The production source code remains authoritative.

## 2. Original objective

The project was created to provide native Linux support
for the Microarray FT105 fingerprint reader.

    USB ID: 3274:8002

The objective was not merely to obtain a successful
fingerprint comparison.

The final implementation was intended to support:

- Native libfprint and fprintd integration.
- Enrollment of multiple fingerprints.
- Verification and identification.
- Desktop and PAM authentication.
- Cancellation and failure recovery.
- USB hotplug.
- Suspend and resume.
- Safe installation and removal.
- Reproducible builds.
- Maintainable source code.

The project targets Linux x86_64.

## 3. Initial research

Development used several existing fingerprint driver
implementations as technical references.

These included:

- OMGrant's FT9201 Linux driver.
- Jason Dillon's libfprint-microarray project.
- Mark Shank's MAFP8800 fingerprint driver.

The original FT9201 PE loader provided the starting
point for executing a Windows fingerprint engine
inside a native Linux process.

The FT105 sensor communication, image processing
and engine integration required device-specific work.

See THIRD_PARTY.md for attribution, reference commits
and licensing information.

Do not assume that related fingerprint readers
implement interchangeable protocols.

## 4. Sensor communication

Early development separated sensor communication
from fingerprint matching.

The FT105 exposes multiple USB interfaces.

Interfaces 0 and 1 belong to HID functions.
Interface 2 is the fingerprint interface.

Decision:

    Claim only interface 2.

This avoids unnecessary interference with existing
HID functionality.

The final implementation does not intentionally
reset the entire USB device.

Persistent sensor calibration data must not be
modified during normal operation.

The known USB commands, endpoints, initialization
sequence and transfer formats are documented in
PROTOCOL.md.

## 5. Calibration handling

Calibration data is required for sensor configuration
and image interpretation.

The validated calibration response contains 9896 bytes.

The implementation verifies:

- Response length.
- Expected chip marker.
- Calibration checksum.
- Decoded reference geometry.
- Reference pixel value range.

The calibration data provides the sensor gain,
configuration parameters and reference image.

Decision:

    Do not substitute arbitrary calibration values
    when initialization fails.

An invalid calibration response must prevent normal
capture initialization.

The calibration reference and an enrolled fingerprint
template are different types of data.

## 6. Image processing

The raw sensor frame is not directly compatible
with the Windows matching engine.

The production processing pipeline converts:

    12690-byte raw USB frame
                |
        88 x 89 decoded pixels
                |
        88 x 88 grayscale image

Development established the required frame offsets,
pixel packing and reference decoding.

Image processing includes nonlinear correction,
column stripe removal and local contrast estimation.

The implementation preserves explicit signed
integer arithmetic and wrapping behavior.

Decision:

    Preserve validated image-processing behavior
    during structural refactoring.

Apparently minor arithmetic or indexing changes
may alter biometric compatibility.

In particular, the reference-row offset used during
nonlinear transformation differs from the original
indices used by the block mask.

This behavior is retained in the validated baseline.

Do not assume that changing it is automatically
an improvement.

Any such change requires image-level comparison
and physical biometric validation.

## 7. Finger placement and removal

Reliable fingerprint acquisition requires stable
finger placement rather than a single detection event.

The final implementation requires:

- Three consecutive finger-present frames.
- Two consecutive finger-absent frames for removal.

Enrollment requires the user to lift the finger
between accepted samples.

Decision:

    Keep finger detection separate from biometric
    matching.

A detected finger is not necessarily a good image,
and a good image is not necessarily a valid match.

Do not weaken detection or enrollment requirements
merely to reduce the duration of a test.

## 8. Transition to asynchronous operation

Historical sensor and capture implementations
include synchronous and experimental code.

The final native driver uses asynchronous
libfprint USB state machines.

Potentially blocking biometric operations execute
through background GTask jobs.

Decision:

    Do not block the libfprint main event loop
    while waiting for biometric processing.

The final design separates:

- Sensor initialization.
- Image acquisition.
- Image processing.
- Enrollment session management.
- Biometric worker communication.

Historical implementations remain useful as
development references but are not automatically
part of the production execution path.

The explicit source allowlist in scripts/build.sh
identifies the canonical production sources.

## 9. Per-device state

The production driver uses separate sensor and
capture contexts for each FpDevice instance.

Relevant components:

    MaSensorContext
    MaCaptureContext

Decision:

    Keep native sensor and capture state associated
    with the corresponding device instance.

Avoid introducing global native capture state.

The proprietary engine integration still uses
process-local global state.

That state is contained within a separate worker
process rather than shared across all native
libfprint devices.

Simultaneous physical operation of multiple FT105
readers has not yet been validated.

## 10. USB cancellation and recovery

USB communication uses command/response sequences.

Interrupting a transaction at an arbitrary point
may leave the sensor's protocol state inconsistent.

The production implementation uses bounded USB
transfer timeouts and checks cancellation at
defined transaction or frame boundaries.

Decision:

    Complete or fail the current transaction safely
    rather than blindly interrupting every transfer.

Short transfers and communication failures invalidate
the capture context.

A later capture can perform asynchronous recovery.

Cancellation must never produce a successful result
using an earlier image.

The recovery mechanism must not be removed merely
because uninterrupted verification works correctly.

## 11. Windows engine integration

The original proprietary Microarray matching engine
is required for the validated implementation.

The project does not independently implement the
complete fingerprint matching algorithm.

The Windows engine is executed using a native PE
loader and selected compatibility functions.

Development established the required:

- Microsoft x64 calling convention.
- Engine lifecycle.
- Sample representation.
- Enrollment operations.
- Storage adapter callbacks.
- Template representation.
- Verification result handling.

The engine integration validates its operation state
and requires consistent enrollment progress.

Enrollment requires 15 accepted samples.

The resulting template size is 518984 bytes.

See ENGINE.md for the implementation details.

## 12. Engine isolation

Executing proprietary Windows code directly inside
a privileged authentication service introduces
unnecessary host security exposure.

Decision:

    Execute the matching engine in a separate,
    unprivileged worker process.

The native driver retains USB communication and
libfprint integration.

The worker handles proprietary biometric processing.

Production communication uses a restricted Unix
socket with systemd socket activation.

Root execution must not fall back to a
user-controlled local engine process.

The worker refuses execution with effective UID 0.

The engine's process boundary also provides a
practical lifetime boundary for global loader
and matching state.

Isolation reduces host exposure but does not remove
the need to trust the engine's biometric decisions.

## 13. PE mapping and compatibility functions

The loader prepares an image in a writable,
non-executable buffer and maps it through a
memory-backed file.

Section permissions are derived from PE metadata.

This permits the supported engines to operate under
the production MemoryDenyWriteExecute policy.

The Microsoft ABI and synthetic Windows thread
environment remain necessary.

The caller's GS base is saved and restored around
engine execution.

The compatibility implementation is intentionally
limited to the requirements of the supported engines.

Do not interpret the existing loader as a complete
or security-hardened Windows runtime.

Comprehensive PE bounds validation and general
relocation support remain future engineering work.

## 14. Cryptographic operations

The engine requires selected Windows BCrypt
hashing operations.

The native implementation uses real OpenSSL EVP
digest operations.

Decision:

    Implement actual cryptographic behavior.

Constant digests, unconditional success responses
and fake cryptographic verification are not acceptable
production compatibility mechanisms.

The production implementation supports incremental
SHA1 and SHA256 hashing.

Historical cryptographic implementations must not
replace the validated production backend without
separate testing.

## 15. OpenSSL build conflicts

An older locally installed OpenSSL version caused
header and library selection conflicts during
development.

A build could otherwise combine incompatible
headers and runtime libraries.

The final portable build explicitly discovers
the system OpenSSL installation.

It clears conflicting environment variables,
prepares a controlled header overlay and verifies
header/runtime version agreement.

Decision:

    Use the distribution-provided OpenSSL 3
    development and runtime environment.

Do not remove the discovery and validation logic
without testing on affected configurations.

## 16. Enrollment and template handling

Enrollment must reflect actual engine progress.

The engine integration validates both operation
status and the internal accepted-sample counter.

The final implementation requires consistent
progress through all 15 samples.

A template is accepted only after successful
engine commit and validated storage callback data.

Decision:

    Do not manufacture enrollment completion
    when the engine reports incomplete progress.

Templates remain opaque proprietary biometric data.

The native driver uses standard fprintd storage.

The worker does not need access to the persistent
fingerprint database.

## 17. Verification and identification

Verification compares one processed image against
one enrolled template.

Identification compares one image against multiple
candidate templates.

The native identification implementation opens
a separate worker session for each candidate.

Decision:

    Isolate candidate comparisons from previous
    engine matching state.

The first explicitly valid match ends the search.

Normal mismatch, engine failure and cancelled
operation remain distinct outcomes.

Do not treat an unknown engine result or broken
communication channel as successful authentication.

## 18. Suspend and resume

Successful authentication before suspend does not
establish that sensor state remains valid after resume.

The final driver invalidates capture state during
suspend and resume.

Active operations are cancelled and suspend
completion waits for their termination.

Subsequent capture can rebuild the sensor context.

An optional libfprint idle-resume mechanism was
introduced because hardware state may require
invalidation even when no biometric operation
was active during suspend.

Decision:

    Reinitialize invalid hardware context
    rather than relying on stale software state.

FT105 is excluded from automatic USB runtime
autosuspend configuration.

System suspend and USB runtime autosuspend are
different mechanisms and require separate tests.

Physical S3, S4 and s2idle results are recorded
in TESTING.md.

## 19. General libfprint corrections

FT105 integration exposed several areas of
libfprint core behavior requiring improvement.

Five general changes were developed:

1. Release the GUsb device after a failed OPEN.
2. Roll back OPEN when cancellation occurs before
   successful completion is delivered.
3. Correct deferred suspend completion and
   suspended-state tracking.
4. Reject opening a removed device.
5. Provide an opt-in idle-resume callback.

The idle-resume behavior is disabled by default
for drivers that do not request it.

Decision:

    Keep general libfprint corrections separable
    from device-specific implementation changes.

These changes require independent upstream review.

Before submission, check the current upstream
implementation and its regression coverage.

Do not assume that every proposed correction is
still required in a newer libfprint release.

## 20. Installation architecture

Replacing distribution-owned libraries directly
would complicate recovery and package management.

Decision:

    Install the modified library into a dedicated
    project-owned system location.

Production installation uses:

    /usr/local/lib/ft105/

The fprintd service configuration selects the
project library.

The distribution-provided library remains intact.

The installer supports integrity validation,
configuration checks, locking and transactional
management operations.

Updates preserve the selected engine and enrolled
fingerprints.

Normal uninstallation preserves fingerprints.

Fingerprint removal is a separate, explicitly
confirmed purge operation.

Do not bypass installer checks to obtain a
temporarily successful installation.

## 21. Dual-engine support

The original validated engine was version:

    17.26.33.81

A second engine was subsequently validated:

    16.4.29.7

The second engine is available from the
manufacturer through a driver archive.

Supporting it required reviewing the compatibility
environment, including limited FLS behavior.

The final worker completed cross-engine tests
using templates enrolled by both versions.

All four enrollment/verification combinations
passed for the selected test samples.

Decision:

    Support an explicit allowlist of validated
    engine binaries.

Version numbers alone are not sufficient evidence
of compatibility or binary authenticity.

The acquisition script checks archive and DLL
integrity against pinned sizes and SHA256 hashes.

Existing valid engines are not silently replaced.

The downloadable engine is recommended because
of its direct manufacturer availability.

The complete evidence and limitations are
documented in TESTING.md and THIRD_PARTY.md.

## 22. Portable build and release promotion

The production build is based on libfprint 1.94.10.

Pinned upstream commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

The build uses a clean upstream source snapshot,
a consolidated patch and the canonical FT105 sources.

Decision:

    Do not build releases from an uncontrolled
    experimental upstream working tree.

The build creates a separate release candidate.

The existing validated release is preserved until
the candidate has been reviewed and promoted.

The final release build completed 29 of 29
driver and unit regression test programs.

Additional checks cover USB hardware database
generation, AppStream metadata and dependencies.

A successful build alone does not establish
physical biometric correctness.

## 23. Validation milestones

Development included:

- Automated driver and unit regression tests.
- Installer transaction and failure tests.
- Physical enrollment and verification.
- Multi-finger identification.
- Isolated PAM testing.
- Password fallback.
- Installation, update and removal.
- Fingerprint preservation.
- USB hotplug.
- Restart and power-management testing.
- Cross-engine compatibility testing.

Two independent Linux Mint 22.3 computers
were used for physical testing.

The same FT105 reader was moved between them.

The final production smoke test passed.

Historical and final release results must not
be combined as if every test ran against the
same binary revision.

TESTING.md remains the authoritative validation
summary.

## 24. Lessons learned

The following practices should be retained:

- Preserve a known-good baseline before changes.
- Separate sensor and engine troubleshooting.
- Verify actual responses rather than assumptions.
- Change one significant subsystem at a time.
- Use real cryptographic implementations.
- Keep proprietary code outside privileged services.
- Distinguish cancellation, mismatch and failure.
- Preserve existing biometric compatibility.
- Test negative authentication cases.
- Validate recovery, not only normal operation.
- Keep experimental builds out of production.
- Verify binary integrity before and after analysis.
- Document unresolved limitations explicitly.

Use read-only binary inspection or separate
analysis copies.

Never assume an analysis tool leaves its input
unchanged.

## 25. Historical experimental files

Private development directories may contain
alternative implementations, probes and snapshots.

Examples include files with names containing:

    _original
    _working
    _legacy
    _strict
    _v1
    _v2
    _v3

These names do not establish which implementation
is correct or production-ready.

Consult the current build script and consolidated
patch to identify active sources.

Do not restore an experimental implementation
merely because its filename suggests success.

Private experimental material may contain
proprietary or sensitive information.

It must not be published without review.

## 26. Release and publication

FT105 v1.0.0 was published on December 6, 2026.

Public source repository:

    https://github.com/serafin88/ft105-libfprint

The public source distribution excludes proprietary
engine binaries, biometric samples and private
development logs.

A separate private recovery archive preserves
development and recovery material.

Source publication does not establish permission
to redistribute third-party proprietary components.

Dependency licensing and public binary distribution
require separate consideration.

The v1.0.1 source maintenance release incorporates
the N-01 fixture portability correction, documentation
updates and multidistribution validation evidence.

The production implementation and existing validated
binary artifacts remain unchanged from v1.0.0.

## 27. Remaining engineering work

The original production implementation is functional
within its documented validation scope.

The initial multidistribution laboratory campaign
revealed a separate build infrastructure defect.

Permanent build correction and clean-system
revalidation are required before final FT105
release acceptance.

Current engineering priorities include:

- Permanent Git discovery isolation during patch
  application and independent build acceptance.
- Negative IPC and PE loader regression tests
  before substantial loader hardening.
- PE loader hardening and validation.
- Removal of sixteen historical declarations after
  validation of the hardened FT105 implementation.

Further engineering improvements include:

- Comprehensive PE format validation.
- Explicit rejection of writable-executable sections.
- Review of TLS initialization ordering.
- Review of partial loader initialization failures.
- Improved compatibility API validation.
- Review of sensitive-memory cleanup.
- IPC protocol versioning. See
  [IPC_AND_REBASE.md](IPC_AND_REBASE.md) for the proposed
  versioning and upstream rebase policy.
- Additional malformed-input regression tests.
- Simultaneous multi-device hardware validation.
- Independent security review.

These items are engineering review targets.

They are not claims of confirmed authentication
vulnerabilities in the validated release.

Do not destabilize the current production baseline
while implementing optional improvements.

## 28. FT9201 and future integration

FT9201 is a separate fingerprint driver project.

    USB ID: 2808:93a9

The approved development sequence is:

1. Validate the unchanged FT105 baseline across
   the three reference distributions.
2. Correct and validate N-01 fixture portability.
3. Add negative IPC and PE loader regression tests.
4. Harden the PE loader.
5. Validate the hardened FT105 implementation.
6. Remove sixteen historical declarations from
   ma_sensor.h and ma_capture.h, preserve active
   interfaces and constants, complete final FT105
   validation, documentation and recovery material,
   and prepare a stable FT105 release.
7. Resume, complete and independently validate
   standalone FT9201.
8. Integrate FT105 and FT9201.
9. Validate the shared architecture.
10. Prepare general libfprint corrections for
    independent upstream review.

The initial laboratory execution of step 1 and
the standalone N-01 validation under step 2
were completed on December 9, 2026.

Permanent build infrastructure correction and
full clean-system revalidation are required as
additional work before proceeding to step 3.

The original production implementation and
validated artifacts must be preserved throughout.

FT105 will be completed before standalone FT9201
development resumes.

Shared infrastructure may include the PE loader,
Windows compatibility functions, worker isolation,
build tooling and installation management.

Device-specific USB protocols, image geometry,
engine requirements and template formats must
remain distinct where required.

Do not force both devices into an identical
implementation merely for code reuse.

## 29. Documentation completion standard

A project is not considered fully complete solely
because its current implementation works.

The source distribution and documentation should
allow an independent maintainer to:

- Understand the architecture.
- Obtain required third-party components.
- Build the project.
- Install and remove it safely.
- Diagnose failures.
- Repeat documented tests.
- Understand major engineering decisions.
- Identify known limitations.
- Modify the implementation responsibly.

The documentation must not depend on access to
the original development conversations.

This standard applies to future project revisions.

Update the relevant documentation whenever
implementation or architecture changes.

## 30. Maintaining this document

Record significant engineering decisions together
with their reasons and validation status.

Distinguish:

- Confirmed observations.
- Implementation decisions.
- Experimental results.
- Hypotheses.
- Unresolved questions.

Do not fabricate historical events or successful
test results.

Keep machine-specific paths, private recovery
locations and sensitive development notes outside
public documentation.

Never include fingerprint images, templates,
credentials or authentication memory dumps.

## 31. N-01 fixture portability correction

The multidistribution laboratory campaign identified
an incorrect dependency of the purge-storage
fixture on real system storage.

The production installer intentionally checks
whether real fingerprint storage exists before
performing its ownership and redirected-path
validation.

The original fixture mocked the validation helpers
but did not control this existence condition.

The corrected fixture establishes temporary
present and absent storage scenarios and limits
the existence-check substitution to the tested
storage path.

The fixture also checks that the expected ownership
validation and redirected-storage rejection branches
are actually exercised.

No production installer behavior was changed.

The corrected fixture passed identical targeted
regressions on Debian 13.8, Mint 22.3 and Mageia 10
with real fingerprint storage present and absent.

All three complete installer fixture regressions
passed without the temporary storage workaround.

The v1.0.1 source release includes this correction
and its public evidence.

See AUDIT_RESOLUTION.md, TESTING.md and
evidence/n01/README.md.

At the conclusion of the v1.0.1 campaign,
the separate Git discovery build defect remained open.

The subsequent permanent correction is documented
in section 32.

## 32. P1 portable BUILD correction

The December 9 reference campaign identified a false-success
condition caused by Git discovering an enclosing repository.

The consolidated patch could be skipped while Git reported
success. Compilation and the existing HWDB exclusion check
could therefore succeed without FT105 actually being included.

Version 1.0.2 introduces internal Git isolation, complete
patch validation and explicit functional FT105 build checks.

The standalone BUILD regression contains 38 cases.

The corrected implementation was validated across four
environments with 1069/1069 main campaign checks passing.

Production driver, worker and installer implementations
remain unchanged.

See BUILD_ENVIRONMENT.md, TESTING.md and evidence/p1/.

External engine availability, negative IPC and loader testing,
and PE loader hardening remain separate engineering tasks.
