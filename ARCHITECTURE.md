# FT105 Architecture

Production implementation baseline: FT105 v1.0.0
Applicable source release: FT105 v1.0.2
Documented: December 7, 2026
Release applicability updated: December 14, 2026

Version 1.0.1 corrected the installer test fixture.
Version 1.0.2 additionally corrects BUILD infrastructure
and expands software validation evidence.

The production architecture and implementation
described in this document remain unchanged.

## 1. Purpose

This document describes the production architecture of
the Microarray FT105 Linux fingerprint driver.

It is intended to allow future maintainers to understand,
modify and extend the project without access to the
original development conversations.

The current source code remains authoritative.

## 2. System architecture

    Desktop / PAM / Fingwit
              |
           fprintd
              |
       Modified libfprint
              |
        Native FT105 driver
          /           \
    USB sensor      IPC client
                         |
                Restricted Unix socket
                         |
                Unprivileged worker
                         |
                  Native PE loader
                         |
                Microarray engine DLL

The project separates hardware communication from
proprietary biometric processing.

The privileged fprintd process must not execute the
Windows fingerprint engine directly.

The worker does not need direct USB access or access
to persistent fingerprint storage.

## 3. Canonical source files

The production build uses an explicit source allowlist
defined in scripts/build.sh.

### Native libfprint integration

| File | Responsibility |
|------|----------------|
| ft105.c | Driver registration, asynchronous USB state machines and biometric operations |
| ma_sensor.h | Sensor constants and interface declarations |
| ma_capture.h | Capture result definitions and interface declarations |
| ma_context.c | Per-device sensor and capture context management |
| ma_context.h | Sensor and capture context structures |
| ma_image.c | Frame decoding, finger detection and image processing |
| ma_image.h | Image geometry and processing interfaces |
| ma_client.c | Worker connection, IPC transport and response validation |
| ma_client.h | Worker client interfaces |
| ma_engine.h | Shared engine constants and result definitions |
| bio_task.c | Asynchronous biometric task execution |
| bio_task.h | Biometric task interfaces |
| ma_enroll_session.c | Enrollment session and worker lifecycle management |
| ma_enroll_session.h | Enrollment session interfaces |

### Isolated worker

| File | Responsibility |
|------|----------------|
| ma_engine_worker.c | Worker entry point and IPC command dispatcher |
| ma_engine.c | Microarray engine integration |
| ma_loader.c | Native Windows PE loader and compatibility infrastructure |
| ma_loader.h | Loader interfaces |
| ma_winapi.c | Windows API compatibility functions |
| ma_winapi.h | Windows ABI and compatibility declarations |
| ma_bcrypt.c | Windows BCrypt hashing compatibility |
| ma_bcrypt.h | BCrypt interface declarations |
| ma_crypto.c | Native OpenSSL cryptographic operations |
| ma_crypto.h | Native cryptographic interfaces |

The worker also uses the shared ma_engine.h header.

Historical files containing names such as _working,
_original, _legacy or _v1 are not automatically part
of the production build.

Always consult scripts/build.sh and the consolidated
Meson patch before modifying a source file.

## 4. Hardware and image geometry

| Property | Value |
|----------|-------|
| USB vendor ID | 0x3274 |
| USB product ID | 0x8002 |
| Fingerprint interface | 2 |
| Calibration data size | 9896 bytes |
| Raw frame size | 12690 bytes |
| Decoded frame geometry | 88 x 89 |
| Decoded frame pixels | 7832 |
| Processed image geometry | 88 x 88 |
| Processed image size | 7744 bytes |
| Enrollment samples | 15 |
| Biometric template size | 518984 bytes |

USB interfaces 0 and 1 belong to HID functions.

The driver must leave these interfaces untouched.

The raw USB frame, decoded sensor frame and processed
engine image are different representations.

Their dimensions and sizes must not be interchanged.

## 5. Device lifecycle

The FT105 driver is implemented as an FpDevice subclass.

Each device contains its own:

- MaSensorContext.
- MaCaptureContext.

The sensor context manages USB ownership, configuration
state and capture gain.

The capture context maintains decoded reference and
current frames together with capture validity state.

Initialization is performed through an asynchronous
state machine in ft105.c.

The initialization sequence reads calibration data,
configures the sensor and prepares the reference image.

Capture must not begin until initialization has
completed successfully.

Invalidated capture state requires recovery before
another biometric operation may proceed.

## 6. Image acquisition

The production capture path is implemented using
asynchronous USB transfers in ft105.c.

The general data flow is:

    USB frame
        |
    Raw frame decoding
        |
    Reference comparison
        |
    Finger detection
        |
    Image processing
        |
    88 x 88 engine image

ma_context.c coordinates the per-device capture state.

ma_image.c implements the image transformations.

The scan operation uses a monotonic 30-second deadline.

Communication failures may invalidate the capture
context. A subsequent scan can initiate asynchronous
sensor recovery.

Finger status is reported through libfprint.

Cancelled or failed captures must never return a
previously captured image as a successful result.

## 7. Asynchronous operations

USB communication uses libfprint state machines.

Potentially blocking biometric worker operations are
executed outside the main event loop using GTask.

bio_task.c provides the shared task execution wrapper.

The task wrapper checks cancellation before invoking
the biometric job.

Task completion is not delivered prematurely while a
cancelled background operation is still executing.

Operation data must remain valid until the associated
background task has completed.

## 8. Enrollment

Enrollment is managed through ma_enroll_session.c
and the enrollment callbacks in ft105.c.

The enrollment session maintains communication with
the biometric worker across the enrollment operation.

The engine receives 15 accepted fingerprint samples.

The user must lift the finger between samples.

Successful enrollment produces an opaque biometric
template of exactly 518984 bytes.

The template is stored through standard libfprint and
fprintd mechanisms.

The proprietary template must not be interpreted as
a raw fingerprint image.

Failed or cancelled enrollment must not produce a
successful fingerprint registration.

## 9. Verification

Verification compares a processed fingerprint image
with one previously enrolled template.

The native driver obtains the stored template and
submits the biometric operation through ma_client.c.

The worker returns one of the defined verification
results:

    -1 = error
     0 = no match
     1 = match

Only an explicitly valid match result may be accepted
as successful biometric verification.

A communication failure is not a biometric mismatch.

Cancellation and invalid responses must not be
converted into authentication success.

## 10. Identification

Identification compares one captured image against
multiple enrolled fingerprint templates.

The identification job iterates over the candidates.

A separate worker client session is opened for each
candidate comparison and closed afterwards.

The first valid match terminates the search.

Internally the identification job returns:

    0    = no matching candidate
    1..N = matching candidate index plus one
    error = failed or cancelled operation

These internal candidate indices must not be confused
with the worker verification result values.

An engine or communication error terminates the
operation rather than being silently interpreted
as a negative fingerprint comparison.

## 11. Worker communication

Production communication uses:

    /run/ft105/worker.sock

The socket is managed through systemd socket activation.

The worker reads commands from its standard input
and writes binary protocol responses through a
dedicated output stream.

Diagnostic output is separated from protocol output.

Each command is represented by one ASCII byte.

| Command | Operation |
|---------|-----------|
| H | Handshake |
| B | Begin enrollment |
| A | Add fingerprint sample |
| F | Finish enrollment |
| C | Cancel enrollment |
| V | Verify fingerprint |
| Q | Close session |

Responses begin with a four-byte little-endian
result value.

Command A consumes a 7744-byte processed image.

Command V consumes a 7744-byte processed image
followed by a 518984-byte template.

Successful command F returns a 518984-byte template
after the result value.

The production client uses bounded communication
deadlines. The IPC timeout constant is 15000 ms.

Unknown commands, incomplete payloads and invalid
responses must be rejected.

Protocol changes require coordinated modifications
to the client, worker and regression tests.

## 12. Engine compatibility layer

The proprietary Microarray Windows engine is loaded
using ma_loader.c.

The compatibility implementation provides the Windows
ABI and required Windows API behavior.

The implementation does not attempt to provide a
complete Windows runtime environment.

ma_bcrypt.c implements the required Windows hashing
interfaces using the native cryptographic backend
provided by ma_crypto.c.

Cryptographic operations use system OpenSSL 3.

The supported engine versions and their pinned
checksums are documented in THIRD_PARTY.md.

Unknown or modified engine binaries require separate
validation before use.

## 13. Power management

The driver implements suspend and resume callbacks.

If a biometric operation is active during suspend,
its cancellable is cancelled.

Suspend completion waits until the active operation
has finished.

The capture context is invalidated before suspend
completion and again on resume.

Subsequent capture operations perform recovery when
the capture context is no longer ready.

The driver enables the project-specific
resume_when_idle behavior.

This allows capture invalidation when the device
resumes without an active biometric operation.

USB runtime autosuspend is intentionally excluded
for FT105.

Do not remove these mechanisms without validating
the complete suspend and resume lifecycle.

## 14. Build architecture

The project is based on libfprint 1.94.10.

Pinned upstream commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

Consolidated patch:

    patches/libfprint-1.94.10-ft105.patch

The portable build creates an independent source
tree from the pinned upstream commit.

It applies the consolidated patch and copies only
the canonical production source files.

The worker and libfprint library are built separately.

The resulting libfprint includes the default driver
set together with FT105.

The build validates the system OpenSSL headers and
runtime before compilation.

The build creates release-candidate/ and does not
automatically replace the validated release or
modify the installed system.

## 15. Maintenance invariants

Future changes must preserve:

- Per-device sensor and capture state.
- Asynchronous USB and biometric operations.
- Correct cancellation and timeout handling.
- Recovery after communication failure.
- Isolation of the proprietary engine.
- Explicit authentication result validation.
- Standard fprintd fingerprint storage.
- Existing enrollment template compatibility.
- Password authentication fallback.
- Suspend and resume recovery.
- Preservation of unrelated fingerprint drivers.
- Transactional installation and rollback.

Do not reduce enrollment requirements or change
recognition parameters merely to make tests pass.

Do not weaken security controls to accommodate
an unidentified proprietary engine.

## 16. Validation and limitations

See TESTING.md for the exact release validation
results and hardware testing limitations.

See SECURITY.md for trust boundaries, worker
isolation and known security limitations.

See THIRD_PARTY.md for source provenance,
engine checksums and licensing considerations.

This architecture is specific to FT105.

Other fingerprint readers may require different
USB protocols, image geometry, enrollment rules,
template formats and worker interfaces.

Do not assume that FT9201 or another Microarray
device is compatible with FT105 implementation
details.


## Active and historical sensor/capture interfaces

The validated v1.0.0 source baseline retains several
historical function declarations in ma_sensor.h and
ma_capture.h.

Their presence does not indicate that these interfaces
are implemented or supported by the production driver.

### Active production interface

The production driver uses per-device contexts:

- MaSensorContext
- MaCaptureContext

The active context interface is declared in ma_context.h
and implemented in ma_context.c.

USB operations and asynchronous device lifecycle
management are implemented in ft105.c.

The following non-context function remains active:

    ma_sensor_validate_calibration()

It is declared in ma_sensor.h, implemented in
ma_context.c and used by both ft105.c and ma_context.c.

Do not remove or classify this function as obsolete.

### Historical sensor declarations

The following declarations in ma_sensor.h have no
corresponding implementation or call reference in the
reviewed public production source inventory:

- ma_sensor_open
- ma_sensor_close
- ma_sensor_reset
- ma_sensor_chip_id
- ma_sensor_read_calibration
- ma_sensor_configure
- ma_sensor_capture

### Historical capture declarations

The following declarations in ma_capture.h have no
corresponding implementation or call reference in the
reviewed public production source inventory:

- ma_capture_open
- ma_capture_close
- ma_capture_wait_finger
- ma_capture_get_image
- ma_capture_feed_frame
- ma_capture_process_current
- ma_capture_is_ready
- ma_capture_invalidate
- ma_capture_commit_open

New production code must use the active context-based
interfaces rather than these historical declarations.

### Active header contents

Both headers remain necessary.

ma_sensor.h provides actively used constants:

- MA_CALIBRATION_SIZE
- MA_RAW_FRAME_SIZE

It also declares the active calibration validator.

ma_capture.h provides actively used result constants:

- MA_CAPTURE_ERROR
- MA_CAPTURE_OK
- MA_CAPTURE_BAD_IMAGE

No direct production references were found for
MA_USB_VENDOR, MA_USB_PRODUCT, MA_CAPTURE_TIMEOUT
or the MaCaptureResult typedef in the reviewed inventory.

### Verification evidence

Reviewed on December 7, 2026 against public commit:

    10243c066ce98f9b8e11be083776e197fb141b7d

The review included:

- Public source and patch symbol references.
- Header inclusion references.
- Build source inventory.
- Constant and type references.
- Symbol inspection of the existing final release
  library and matching worker using nm.

The final libfprint library contains eleven active
context functions and ma_sensor_validate_calibration.

None of the sixteen historical function names were
found in the inspected final release symbols.

No new compilation or runtime test was performed
for this documentation review.

### Maintenance policy

The historical declarations are deliberately retained
in source release v1.0.1 to preserve the validated
v1.0.0 production implementation baseline.

Their removal is deferred to a separate, reviewed
source cleanup change with build and regression
validation.

Under the approved development sequence, this
cleanup follows PE loader hardening and validation.

The sixteen historical declarations must be removed
without disturbing active interfaces, required
constants or context definitions.

FT105 must complete its final validation and stable
release preparation before standalone FT9201
development resumes.

See DEVELOPMENT.md and AUDIT_RESOLUTION.md.

Do not remove either header wholesale.

This addresses the interface ambiguity identified
as F-03 in the second independent handover audit.
Physical source cleanup remains deferred.

## v1.0.2 build applicability

The corrected portable BUILD implementation performs
explicit functional acceptance before candidate finalization.

The production architecture, driver and worker source
inventory remain unchanged.

See BUILD_ENVIRONMENT.md and evidence/p1/README.md.
