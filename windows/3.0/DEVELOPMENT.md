# Build and maintain the Windows manager

Use Windows 10 or 11 x64 and Windows PowerShell 5.1 x64 in a non-elevated
session. Connect an FT105 with its verified Microarray 16.4.29.7 driver.
From the version directory run:

    powershell.exe -NoProfile -File .\source\Development\Build.ps1

The build uses the Windows .NET Framework C# compiler, embeds the runtime
scripts, runs menu and exit-code checks, and asks for Diagnostics (8),
Help (9), and Exit (0). The output in Downloads includes a portable ZIP,
EXE, checksums and a development checkpoint. Build output can have a new
SHA256; compare distributed files against the release checksum list.

## Source layout and integrity

- Development/FT105-Launcher-v5.template.cs starts the terminal, verifies
  embedded resources, authenticates the child process and cleans staging.
- source/fingerprint-driver-manager.ps1 implements the menu and journals.
- source/fetch-windows-driver.ps1 obtains and checks the package.
- source/install-windows-driver.ps1 and manage-windows-driver.ps1 perform
  driver operations and verify the resulting state.
- source/uac-launcher.ps1 and invoke-ft105-elevated.ps1 carry the approval
  and worker exchange across elevation.
- deployment and bootstrap contain the separate protected deployment path.

Preserve resource hashes, size pins, approval binding, target matching,
signature checks and staging protections. Update dependent pins and
SHA256SUMS plus CHECKPOINT-SHA256SUMS when changing payload bytes. Retain
the exact source bytes when checking manifests. HANDOVER.md and
README-TESTING.md in the source directory contain historical checkpoint notes.

## Validation

RC8 live tests covered Install, Reinstall, Purge and recovery on Windows
10 build 19045, including two disconnected FT105 instances. The 3.0
release updates the visible version label. The same 3.0 executable passed
startup, Help and bound-driver diagnostics on Windows 10 build 19045 and
Windows 11 build 26300. Real driver changes require separate authorization.
Check both readers after any maintenance affecting a shared test system.

## Resume from a fresh checkout

Start in `windows/3.0`. Verify `downloads/SHA256SUMS` and
`source/CHECKPOINT-SHA256SUMS` from their respective directories. The build
runs directly from this tree on Windows with the prerequisites above.
It does not require the old checkpoint ZIPs, external DevTools or prior
operator logs. Use the same built EXE for the second-OS smoke test and
verify its SHA256 before execution.

When changing runtime source, update dependent literal hashes and sizes
from the changed files toward the launcher. Refresh the package manifest
and its build-script pin, then regenerate the checkpoint manifest last.

Historical test logs, harnesses and screenshots are outside this source
snapshot. The upstream driver package is acquired separately. Keep the
published binary and SHA256 for release provenance. The protected
deployment path was outside the final portable 3.0 smoke test.

## Licensing and distribution

The portable release ZIP must contain exactly:

- FT105.exe
- README-CZ.txt
- README-EN.txt
- LICENSE
- NOTICE.txt

The source checkpoint includes LICENSE and NOTICE.txt.
Its source inventory contains 19 files.

The runtime manifest retains its original nine entries,
including the six embedded PowerShell scripts.

For licensing-only distribution updates, preserve the
validated executable and runtime source bytes. Repackage
the existing executable with the updated documentation
and verify all archive entries and SHA256 checksums.

Do not redistribute the proprietary Microarray driver.

The original validated Windows 3.0 source and executable
remain available in commit:

    d89ed836ede0f65da5a0e4311c3dca409b2b12ef

The licensing update does not constitute a new
functional validation of the executable.
