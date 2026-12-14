# FT105 Maintainer and AI Agent Instructions

Source release: FT105 v1.0.2
Production implementation baseline: FT105 v1.0.0
Updated: December 14, 2026

## 1. Project purpose

Maintain native Linux support for the Microarray
FT105 fingerprint reader, USB ID 3274:8002.

The project integrates with libfprint and fprintd
and uses an isolated proprietary matching engine.

The project must remain maintainable without
access to its original development conversations.

## 2. Required reading

Before proposing significant changes, consult:

| Document | Purpose |
|----------|---------|
| README.md | Installation, building and operation |
| BUILD_ENVIRONMENT.md | Build environment, dependencies and reproducibility |
| ARCHITECTURE.md | Production architecture and source inventory |
| PROTOCOL.md | USB protocol and image processing |
| ENGINE.md | Windows engine integration |
| DEVELOPMENT.md | Engineering history and design decisions |
| SECURITY.md | Security model and limitations |
| TESTING.md | Validation evidence |
| PHYSICAL_VALIDATION.md | Final-build physical validation |
| IPC_AND_REBASE.md | IPC compatibility and upstream rebase policy |
| AUDIT_RESOLUTION.md | Independent audit findings and resolution status |
| VALIDATION_SUMMARY.json | Historical v1.0.0 validation evidence |
| VALIDATION_SUMMARY_1.0.1.json | Historical N-01 maintenance validation |
| VALIDATION_SUMMARY_1.0.2.json | P1 maintenance release validation |
| evidence/p1/README.md | P1 evidence provenance and integrity |
| evidence/n01/README.md | N-01 multidistribution evidence |
| SOURCE_PACKAGE.md | Source distribution identity |
| evidence/README.md | Public validation reports and provenance |
| TROUBLESHOOTING.md | Diagnostics and recovery |
| THIRD_PARTY.md | Provenance and licensing |
| CHANGELOG.md | Release history |

The current source code remains authoritative.

Do not assume documentation is correct when
the implementation demonstrates otherwise.

Report and resolve inconsistencies explicitly.

## 3. Development principles

- Preserve the validated production baseline.
- Use the active context-based sensor and capture interfaces.
- Do not use historical declarations in ma_sensor.h or
  ma_capture.h as production APIs.
- Preserve ma_sensor_validate_calibration and actively
  used constants and result values in both headers.
- See ARCHITECTURE.md, Active and historical sensor/capture
  interfaces, before modifying these headers.
- Inspect actual source code before editing.
- Identify the failing subsystem before changing it.
- Prefer small, reviewable and justified changes.
- Explain the purpose and risks of proposed changes.
- Preserve existing user modifications.
- Avoid destructive Git operations.
- Create recovery points before significant changes.
- Keep documentation synchronized with implementation.
- Distinguish evidence from assumptions.
- Never fabricate test results.

Use English for project documentation, source
comments and script messages.

## 4. Permissions and user approval

Perform ordinary development and builds as an
unprivileged user.

Never run an AI coding assistant as root.

Obtain explicit approval before:

- Installing or removing system components.
- Modifying system service configuration.
- Modifying PAM configuration.
- Removing enrolled fingerprints.
- Publishing or pushing project changes.
- Performing destructive operations.

Never request passwords or access tokens in chat.

Do not automatically suspend, hibernate, reboot
or shut down the computer.

Physical biometric tests require user interaction.

Wait for the operator to confirm readiness before
starting timed fingerprint operations.

Preserve a functioning password authentication
method throughout development and testing.

## 5. Canonical source tree

The authoritative production source inventory is
defined by scripts/build.sh and the consolidated
libfprint patch.

Historical source files and experimental variants
are not automatically part of the production build.

Do not edit an unused historical implementation
when the intended target is production code.

Do not modify historical recovery archives.

Inspect the project source tree and any nested
upstream Git repository separately.

## 6. Validated baseline

Upstream libfprint version:

    1.94.10

Pinned upstream commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

Consolidated patch:

    patches/libfprint-1.94.10-ft105.patch

Historical v1.0.0 final validated library SHA256:

    cbb828970e74a492b86fbbf3800caa61bd26fe1cfb0bbbcd987cf3aedbe5a1c0

Historical v1.0.0 final validated worker SHA256:

    b50747fc32d1d50d5b26bef108e7c1c7c02667465e6d189d59144e903b2f0fc9

See TESTING.md for exact release identification
and validation scope.

Do not replace a validated production release
with an untested build.

## 7. Hardware invariants

    USB ID: 3274:8002
    Fingerprint interface: 2
    Calibration size: 9896 bytes
    Raw frame size: 12690 bytes
    Decoded frame: 88 x 89 pixels
    Processed image: 88 x 88 pixels
    Processed image size: 7744 bytes
    Enrollment samples: 15
    Template size: 518984 bytes

Preserve USB interfaces 0 and 1.

Do not detach unrelated HID interfaces.

Do not perform unnecessary whole-device resets.

Do not write persistent sensor calibration data.

Do not change enrollment requirements, detection
thresholds or image processing without separate
justification and validation.

## 8. Authentication invariants

Authentication must fail closed.

Distinguish:

- Explicitly valid fingerprint match.
- Normal fingerprint mismatch.
- Invalid input.
- Communication failure.
- Worker failure.
- Timeout.
- Cancellation.

Only an explicitly valid match may be accepted
as successful biometric verification.

Never reuse an earlier capture as a successful
result for a new operation.

Never force enrollment completion.

Never weaken result validation merely to make
a test pass.

## 9. Engine isolation

The proprietary Windows engine must execute
inside an unprivileged worker process.

Do not load it directly inside privileged fprintd.

Production communication uses:

    /run/ft105/worker.sock

Preserve socket ownership, permissions and
peer credential validation.

Never allow privileged execution to fall back
to a user-controlled local worker.

Preserve systemd isolation and bounded IPC
communication.

The engine remains trusted for biometric decisions.

Process isolation does not establish biometric
accuracy or complete security.

## 10. Engine compatibility

Only explicitly validated engine versions are
supported by the current release.

    17.26.33.81
    16.4.29.7

Use the engine acquisition script to inspect
the pinned binary sizes and SHA256 checksums.

    bash scripts/fetch-engine.sh --list

Do not accept an unknown or modified DLL solely
because its filename or version appears correct.

Do not replace real cryptographic operations
with constant values or unconditional success.

Analyze proprietary binaries using read-only
tools or separate analysis copies.

Preserve original signed binaries privately.

See ENGINE.md and THIRD_PARTY.md.

## 11. Build and release management

Build as an ordinary user from the project root.

Use the corrected v1.0.2 build:

    bash scripts/build.sh

The build performs internal Git isolation and functional
validation of complete FT105 inclusion.

Do not bypass or weaken these checks.

Relevant BUILD regression:

    bash scripts/test-build-validation.sh

Expected result: 38/38 PASS.

See BUILD_ENVIRONMENT.md and TROUBLESHOOTING.md.

Preserve the pinned upstream baseline.

Preserve system OpenSSL 3 dependency validation.

Preserve the explicit production source inventory.

Build independent release candidates.

Verify candidate checksums before promotion.

Independently verify actual patch application,
FT105 driver registration, required compiled
objects and symbols, USB ID 3274:8002 support,
and the FT105 runtime autosuspend exclusion.

Do not accept a build solely because compilation,
existing regression tests or manifest verification
succeeded.

A candidate missing FT105 must not be promoted.

The current release build expects 29 passing
driver and unit regression test programs.

A future upstream revision may require deliberate
updates to the expected regression inventory.

Do not remove failing tests simply to obtain
a successful build.

Do not confuse a successful compilation with
successful physical biometric validation.

## 12. Installation management

Use the supported installer:

    scripts/install-ft105.sh

Preserve transactional behavior, locking,
integrity checks and rollback mechanisms.

Do not overwrite distribution-owned libfprint
binaries.

Preserve the installed engine and enrolled
fingerprints during normal updates.

Normal uninstallation preserves fingerprints.

Fingerprint purge requires separate explicit
interactive confirmation.

Never purge fingerprints as a routine diagnostic
or rollback operation.

## 13. Power management

Preserve asynchronous capture context recovery.

Preserve cancellation and completion ordering.

Preserve capture invalidation during suspend
and resume.

Preserve the opt-in idle-resume mechanism until
an alternative has been validated.

USB runtime autosuspend remains excluded for FT105.

Do not enable it without separate testing.

Distinguish s2idle, native S3, S4 and USB runtime
power management.

## 14. Validation requirements

Select regression and physical tests appropriate
to the affected subsystem.

Record the exact tested source and binary versions.

Relevant validation includes:

- Build and dependency checks.
- Automated regression tests.
- Positive and negative verification.
- Enrollment and identification.
- Cancellation and timeout handling.
- USB communication recovery.
- Hotplug and restart.
- Suspend and resume.
- PAM and password fallback.
- Installation and rollback.
- Existing fingerprint compatibility.

Distinguish simulated failure scenarios from
physical hardware testing.

Never claim that all historical tests were
performed against the latest binary revision.

The corrected N-01 fixture is independent of
the existence of real fingerprint storage.

Do not create, remove or change real fingerprint
storage merely to satisfy the fixture.

Preserve the distinction between historical v1.0.0
physical evidence, v1.0.1 fixture validation and v1.0.2
corrected BUILD validation.

N-01 standalone validation is complete.

The December 14 P1 software campaign completed 1069/1069
checks. Repeated targeted N-01 and supplementary BUILD
checks are excluded from that aggregate.

F-04 technical acceptance is complete.

A-03 technical acceptance is complete, with clean builds
exclusively from the final public revision pending.

Do not claim new physical validation or bitwise
reproducibility on the basis of P1 software checks.

See TESTING.md for existing evidence.

## 15. Biometric privacy

Never print, upload, publish or transfer:

- Raw fingerprint images.
- Processed fingerprint images.
- Enrolled biometric templates.
- Biometric USB or IPC payloads.
- Authentication memory dumps.
- Credentials or private access tokens.

Do not read raw biometric material into AI
assistant context.

Local automated tests may process sensitive
material without exposing its contents.

Review diagnostic output before sharing it.

## 16. Publication requirements

The Linux source distribution must exclude:

- Proprietary Windows driver binaries and archives.
- Private biometric data.
- Private development logs.
- Machine-specific recovery archives.
- Credentials and access tokens.
- AGENTS.local.md and other private notes.

The separately maintained Windows application distribution
under windows/ has its own reviewed source, application
binaries, licensing documentation and integrity manifests.

Review Git history as well as current files.

Preserve third-party authorship and license notices.

Review dependency licensing and redistribution
rights before publishing binary distributions.

Independent engineering and documentation audit
findings are tracked in AUDIT_RESOLUTION.md.

A comprehensive independent security audit has not
been completed.

## 17. Future integration

FT9201 is a separate FocalTech driver project.

    USB ID: 2808:93a9

Complete FT105 before resuming standalone
FT9201 development.

Follow the approved development sequence in
DEVELOPMENT.md.

Preserve and validate both drivers independently
before combining them.

Shared infrastructure may include the PE loader,
Windows compatibility functions, isolated workers,
build tooling and installation management.

Do not assume identical USB protocols, image
geometry, enrollment requirements or template
formats.

The combined implementation must preserve both
devices and unrelated supported libfprint drivers.

General libfprint changes require independent
upstream review and separate regression testing.

Check current upstream behavior before submitting
previously developed corrections.

## 18. Definition of completion

A project is complete only when an independent
maintainer can use its source and documentation to:

- Understand the architecture.
- Obtain required dependencies.
- Build the project.
- Install and remove it safely.
- Diagnose failures.
- Repeat documented tests.
- Understand significant engineering decisions.
- Identify unresolved limitations.
- Continue development responsibly.

Access to the original development conversations
must not be a prerequisite.

Update the documentation whenever significant
implementation decisions change.

## 19. Handover procedure

At the end of a development session, record:

- Current project status.
- Changed files.
- Reason for each significant change.
- Completed validation.
- Failed or incomplete validation.
- Known blockers.
- Recovery point.
- Recommended next step.

Do not describe incomplete work as finished.

Keep private environment-specific information
in a separate local handover document.

Public documentation must remain useful without
that private document.
