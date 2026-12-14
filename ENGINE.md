# FT105 Biometric Engine Integration

Production implementation baseline: FT105 v1.0.0
Applicable source release: FT105 v1.0.2
Documented: December 7, 2026
Release applicability updated: December 14, 2026

The v1.0.1 and v1.0.2 source maintenance releases do not
modify the matching engine integration, PE loader,
Windows compatibility functions or worker behavior.

The supported engine identities and existing
compatibility limitations remain unchanged.

PE loader hardening and negative regression
coverage remain separate engineering tasks.

## 1. Scope

This document describes the integration of the
proprietary Microarray Windows fingerprint engine
with the native Linux FT105 driver.

It records implementation behavior, compatibility
requirements, architectural decisions and known
limitations.

It is not an official Microarray engine specification.

Primary implementation references:

    src/ma_engine.c
    src/ma_engine.h
    src/ma_engine_worker.c
    src/ma_loader.c
    src/ma_loader.h
    src/ma_winapi.c
    src/ma_bcrypt.c
    src/ma_crypto.c
    src/ma_client.c
    src/ma_enroll_session.c

## 2. Supported engines

Original engine filename:

    MicroarrayFingerprintAdapter.dll

Supported architecture:

    Windows x86_64 PE32+

Validated versions:

| Version | Size | Acquisition |
|---------|------|-------------|
| 17.26.33.81 | 194200 bytes | Local import |
| 16.4.29.7 | 236160 bytes | Manufacturer download or local import |

Version 16.4.29.7 is the recommended downloadable engine.

SHA256 for version 17.26.33.81:

    11b2223a75bf206b3500ba5764e9a4fbf5e58422549fa6a6d3f5598f3fa77728

SHA256 for version 16.4.29.7:

    309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb

The supported engines were physically validated.

Cross-engine testing demonstrated compatibility for
the tested enrollment and verification samples.

See TESTING.md for exact results and limitations.

The engine binaries are proprietary and must not be
included in public source distributions without
appropriate redistribution authorization.

## 3. Execution model

The engine is executed in a separate native Linux
worker process.

The implementation does not require Wine or a
complete Windows installation.

The worker provides:

- PE image loading.
- Windows x64 calling convention compatibility.
- Required Windows API compatibility functions.
- Windows Biometric Framework interface integration.
- Native cryptographic operations.
- Temporary in-memory biometric storage.
- A restricted binary IPC protocol.

The privileged fprintd process must not execute the
proprietary Windows DLL directly.

Production worker instances run without root
privileges under systemd isolation.

The worker deliberately refuses execution as root.

See SECURITY.md for the complete trust model.

## 4. PE loader

The loader originates from the OMGrant FT9201 project.

Original attribution and licensing must be preserved.

See THIRD_PARTY.md for the reference repository and
source provenance.

The production loader performs these operations:

1. Read the selected Windows DLL.
2. Locate the PE headers and section table.
3. Allocate a temporary image buffer.
4. Copy headers and section contents.
5. Resolve supported named imports.
6. Write the prepared image to a memfd.
7. Reserve the preferred image address.
8. Map headers and sections with their permissions.
9. Prepare the required TLS environment.
10. Execute initialization callbacks and DLL entry.
11. Provide named export lookup.

The image is loaded at its preferred base address.

The current implementation does not perform general
PE relocation processing.

Failure to reserve the required address must be
treated as a loader failure.

Unknown named imports and ordinal imports are
rejected.

The loader must not silently substitute an arbitrary
success-returning function for an unknown import.

## 5. Memory protection

The temporary image preparation buffer is writable
and not executable.

The prepared image is copied into an anonymous
memory-backed file created with memfd_create.

The final image is mapped using section-specific
memory permissions.

This approach allows the validated DLLs to execute
under the production MemoryDenyWriteExecute policy.

The intended protection is:

    Code: read and execute
    Data: read and write
    Headers: read only

The implementation derives section permissions
from the PE section characteristics.

Important limitation:

The current loader is not a fully hardened parser
for arbitrary or malformed PE files.

It does not comprehensively validate every offset,
size, pointer, directory or section characteristic.

In particular, it does not independently reject
every possible writable-executable section layout.

Do not rely on the loader alone to validate an
untrusted executable.

Production engine integrity is enforced by the
supported size and SHA256 allowlist, installer
validation, root-owned installation paths and
worker isolation.

These controls do not establish formal security.

## 6. Windows calling convention

Windows engine functions and compatibility callbacks
use the Microsoft x64 ABI.

The implementation declares them using:

    __attribute__((ms_abi))

Linux x86_64 normally uses a different calling
convention.

Do not remove the ABI attributes or change callback
signatures without reviewing their binary interface.

The engine relies on implementation-specific
structure layouts, function offsets and data sizes.

A successful compilation does not establish
binary-interface compatibility.

## 7. Thread environment and GS handling

The loader provides minimal Windows-compatible
thread and process environment structures.

These include a synthetic TEB and PEB, TLS storage
and the Windows-style GS base.

The loader entry and leave functions save and restore
the calling thread's original GS base.

Relevant interfaces:

    ma_loader_enter()
    ma_loader_leave()

Windows engine calls must remain inside a correctly
established compatibility environment.

Nested loader entry is rejected.

A failure to restore the GS base is treated as an
engine error.

The compatibility implementation contains global
state and is designed for a single-threaded engine
worker.

Do not assume it is safe to invoke the engine
concurrently from multiple Linux threads.

## 8. TLS and FLS compatibility

The loader implements the limited thread-local and
fiber-local storage behavior required by the
supported DLLs.

The FLS implementation provides 128 slots.

Each slot tracks allocation state, stored value and
an optional cleanup callback.

FlsFree reserves the slot while its cleanup callback
is executing.

Invalid slot indices and unallocated slots are
rejected.

The FLS implementation is intentionally limited
to the single-threaded worker execution model.

It does not implement a general Windows fiber
scheduler or complete thread-exit semantics.

Do not extend this mechanism to concurrent engine
execution without a separate design review.

## 9. Windows API compatibility

Compatibility functions are implemented in:

    ma_loader.c
    ma_winapi.c
    ma_bcrypt.c
    ma_crypto.c

Supported behavior covers selected operations from
the following areas:

- Heap allocation.
- TLS and FLS.
- Module and symbol lookup.
- Registry access.
- File and directory operations.
- Console and diagnostic output.
- String conversion.
- Environment handling.
- Time and system information.
- Cryptographic hashing.

Some compatibility functions are deliberately
limited approximations or stubs.

Their existence does not establish complete Windows
API semantics.

Registry and filesystem functions must not provide
unnecessary access to the host environment.

Synchronization, thread and exception emulation
are particularly limited.

Before supporting another DLL, inspect its imports,
actual API use and runtime requirements.

## 10. Cryptographic compatibility

The Windows BCrypt interface required by the engine
is implemented using real native hashing operations.

The supported algorithms are:

| Algorithm | Digest size |
|-----------|-------------|
| SHA1 | 20 bytes |
| SHA256 | 32 bytes |

The BCrypt compatibility layer supports:

    BCryptOpenAlgorithmProvider
    BCryptGetProperty
    BCryptCloseAlgorithmProvider
    BCryptCreateHash
    BCryptHashData
    BCryptFinishHash
    BCryptDestroyHash

The native backend uses OpenSSL EVP digest functions.

The hash implementation supports incremental input,
rather than treating each input fragment as a separate
complete digest.

Unsupported algorithms, flags and secret-key modes
are rejected.

The implemented hashing subset does not constitute
a complete BCrypt replacement.

SHA1 exists here for compatibility with the original
engine, not as a recommendation for new security
protocols.

Never replace cryptographic operations with constant
digests or unconditional success responses.

## 11. OpenSSL dependency

The worker requires system OpenSSL 3.

The native cryptographic backend is implemented in:

    src/ma_crypto.c

The portable build verifies agreement between the
OpenSSL header and runtime versions.

Older locally installed OpenSSL libraries previously
caused build conflicts.

The build therefore explicitly discovers system
libraries and prepares a controlled header overlay.

Do not remove these checks merely because the build
works on one development computer.

Dependency licensing and public binary redistribution
must be considered separately.

## 12. Engine lifecycle

The engine exposes the Windows Biometric Framework
entry point:

    WbioQueryEngineInterface

The integration obtains the engine interface and
attaches an initialized pipeline context.

The engine context is owned by the worker process.

The implementation tracks whether the engine has
opened successfully, encountered a fatal error or
started an enrollment operation.

Failed engine states must not be reused as though
they were successful initializations.

Normal worker shutdown cancels active enrollment
where possible and detaches the engine.

Process termination provides the final lifetime
boundary for the mapped DLL and global engine state.

The loader is not a general dynamic unloading
framework.

## 13. Enrollment integration

Enrollment uses the engine's create, sample
acceptance, update, status and commit operations.

The production integration requires exactly 15
accepted samples.

Both the reported engine status and its internal
sample counter are checked.

Unexpected counter progression or status values
cause an error.

The integration does not force completion merely
because the native driver has submitted enough
images.

Successful commit exports one opaque template:

    Template size: 518984 bytes

The template is transferred to the native driver
through the worker protocol.

The native driver stores it using the standard
libfprint and fprintd storage mechanisms.

The internal template format is not completely
reverse engineered.

It must not be assumed to be compatible with other
Microarray devices or arbitrary engine versions.

## 14. Sample representation

The engine accepts a processed grayscale image.

    Width: 88
    Height: 88
    Pixel data size: 7744 bytes

The native image is wrapped in the sample structure
expected by the supported Windows engine.

The sample wrapper contains image geometry and
the processed pixel data.

The exact binary layout is implemented in
ma_engine_enroll_add() and ma_engine_verify().

The sample wrapper is a compatibility structure,
not the raw sensor USB frame.

USB image processing must remain consistent with
the documented pipeline in PROTOCOL.md.

## 15. Temporary storage adapter

The Windows engine expects storage adapter callbacks.

The native integration supplies temporary in-memory
records for enrollment commit and verification.

These records are not a persistent fingerprint
database.

The engine-facing identity is an internal adapter
identifier, not the Linux account identity.

Actual user and finger ownership are managed by
libfprint and fprintd.

Enrollment commit validates the received storage
record and the expected template representation.

Verification supplies the selected enrolled template
through the expected storage callback sequence.

The engine worker must not be granted direct access
to persistent fprintd fingerprint storage.

## 16. Verification results

The engine interface distinguishes a successful
comparison, a normal mismatch and an operation error.

The public native result values are:

    MA_VERIFY_ERROR = -1
    MA_NO_MATCH     =  0
    MA_MATCH        =  1

A successful result requires the expected engine
operation and validated result combination.

The implementation also checks that the current
verification actually accessed its selected template.

Do not treat arbitrary engine return values as
successful authentication.

Do not convert engine failures into matches.

Do not remove storage, lifecycle or result validation
to accommodate an incompatible engine.

The source code remains authoritative for the exact
engine-specific return-value combinations.

## 17. Identification

The native driver implements identification by
comparing a captured image against enrolled
candidate templates.

Each candidate uses a separate worker client
session.

The Windows engine does not need access to the
complete Linux fingerprint database.

A valid match ends the candidate search.

An engine failure or cancelled operation is reported
as an error rather than a successful identification.

The engine's internal adapter identity must not be
confused with the selected Linux fingerprint record.

## 18. Worker protocol

See [IPC_AND_REBASE.md](IPC_AND_REBASE.md) for IPC
compatibility rules and proposed future versioning.

The native driver communicates with the engine
worker using the binary protocol described in
ARCHITECTURE.md.

Production connections use:

    /run/ft105/worker.sock

The protocol transfers processed images, opaque
templates and operation result values.

Diagnostic messages are separated from binary
protocol output.

The client applies bounded communication deadlines.

The current protocol uses fixed payload sizes.

Changes to image dimensions or template sizes
require coordinated client, worker and driver
changes.

The current protocol has no general version
negotiation mechanism.

FT9201 must not automatically inherit the FT105
template size or command semantics.

## 19. Supporting another engine version

A new engine version is a separate compatibility
and security validation project.

Required review includes:

- Legitimate binary provenance.
- Exact file size and SHA256.
- Available vendor signature evidence.
- PE architecture and section layout.
- Imported functions and exported interfaces.
- Required Windows API behavior.
- Engine lifecycle.
- Sample acceptance and enrollment.
- Positive and negative verification.
- Existing template compatibility.
- Cancellation and failure recovery.
- Worker isolation compatibility.

Successful DLL loading is not sufficient.

Successful enrollment is not sufficient.

A new engine must not enter production solely
because it returned one successful match.

Preserve the currently validated engine until the
replacement has completed the appropriate tests.

## 20. Safe binary analysis

Always analyze a separate copy of the proprietary
engine or use read-only inspection tools.

Record original file sizes and cryptographic hashes.

Avoid commands that can rewrite the input PE image.

For example, objcopy may modify its input file when
no separate output file is supplied.

Do not use a stripped, rewritten or otherwise
modified analysis copy for production authentication.

Preserve original signed binaries and driver catalogs
privately.

Never include biometric captures, templates or
authentication memory dumps in published analysis.

## 21. Known limitations

The current implementation does not establish:

- Complete Windows API compatibility.
- General PE relocation support.
- Comprehensive malformed PE validation.
- Concurrent engine execution safety.
- Complete Windows exception handling.
- Complete proprietary template interpretation.
- Compatibility with arbitrary engine versions.
- Independent biometric accuracy statistics.
- Independent security certification.

The proprietary DLL remains trusted for biometric
decisions despite process isolation.

Future improvements should retain strict input
validation and fail-closed authentication behavior.

Do not confuse compatibility with security assurance.

## 22. Related documentation

ARCHITECTURE.md:
    Native driver and worker architecture.

PROTOCOL.md:
    Sensor communication and image processing.

SECURITY.md:
    Security controls and trust boundaries.

TESTING.md:
    Automated and physical validation evidence.

THIRD_PARTY.md:
    Provenance, licensing and engine integrity.

README.md:
    Build, installation and operation instructions.
