# FT105 Fingerprint Driver Manager V3

Development validation package
Date: 2026-12-12

Production release: NOT APPROVED

## Supported hardware

USB VID: 3274
USB PID: 8002
Biometric interface: MI_02
Expected driver version: 16.4.29.7

FT9201 is not an installation or removal target.

## Package inventory

source/      Six runtime PowerShell components
deployment/  Protected deployment utility
bootstrap/   Reviewed bootstrap text
SHA256SUMS   Package integrity manifest

No proprietary driver binaries are distributed.

## Native test requirements

Native x64 Windows PowerShell 5.1.
Windows 11 and Windows 10 test installations.

Start the interactive manager without elevation.

Administrative operations require separate authorization.

Do not automatically elevate scripts located in Downloads.

The bootstrap text must be independently verified against
the known Linux checkpoint hash before trusted execution.

Do not use ExecutionPolicy Bypass.
Do not globally change the execution policy.

## Native validation sequence

### Phase 1 - Read-only baseline

- Verify transferred package identities.
- Record Windows build and PowerShell version.
- Record administrator token state.
- Record FT105 and FT9201 device inventory.
- Record expected driver package and active binding.
- Record Windows Hello functional baseline.

### Phase 2 - Protected deployment

- Verify the bootstrap text against the trusted hash.
- Prepare the protected deployment utility.
- Verify its identity and effective permissions.
- Preview deployment.
- Deploy only with explicit operator authorization.
- Verify all six deployed component hashes.
- Verify standard-user read and execute permissions.
- Verify standard-user write access is denied.
- Verify existing identical deployment handling.

### Phase 3 - Interactive and CLI validation

- Launch the manager without elevation.
- Verify status panel and diagnostic refresh.
- Verify Help, Exit and invalid menu input.
- Verify CLI exit codes.
- Verify WhatIf and NoElevation behavior.
- Verify confirmation cancellation.
- Verify missing and existing local package handling.
- Verify acquisition and package validation.

### Phase 4 - Administrative operations

Each destructive or mutating test requires explicit
operator authorization.

- Verify UAC cancellation.
- Verify trusted worker invocation.
- Verify cross-token mutex behavior.
- Verify approval fingerprint revalidation.
- Verify installation with the expected driver present.
- Verify removal of the exact FT105 driver package.
- Verify installation after removal.
- Verify reinstall coordination.
- Verify local cleanup.
- Verify Purge privilege separation.
- Verify recovery after partial or failed operations.

### Phase 5 - Final functional verification

- Restore the agreed working FT105 configuration.
- Verify expected active driver identity.
- Verify Windows Hello using existing enrollment.
- Verify FT9201 remains unaffected.
- Record final driver store and device inventory.
- Record all deviations and unresolved issues.

## Restrictions

No forced driver removal.
No automatic Windows restart.
No automatic shutdown or suspend.
No biometric database modification.
No enrollment deletion.
No manual Driver Store file deletion.
No unrelated driver modification.
No automatic deployment overwrite.

If a reboot is required, record the pending state.
Perform a manual reboot only when separately authorized.

Stop after unexpected native behavior.
Preserve logs and recovery staging.

Repeat native validation on Windows 10 after
the Windows 11 validation sequence.
