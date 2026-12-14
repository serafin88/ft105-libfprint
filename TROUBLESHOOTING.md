# FT105 Troubleshooting and Recovery

Source release: FT105 v1.0.2
Production implementation baseline: FT105 v1.0.0
Documented: December 7, 2026

## 1. Purpose

This document provides diagnostic and recovery procedures
for the Microarray FT105 Linux fingerprint driver.

The objective is to identify the failing subsystem
before modifying source code or production configuration.

Always preserve a working password authentication method.

Do not remove enrolled fingerprints as the first
troubleshooting step.

## 2. Initial diagnostic strategy

Investigate problems in the following order:

1. Physical USB device availability.
2. Installation and binary integrity.
3. System compatibility.
4. fprintd configuration.
5. Native sensor initialization.
6. Image acquisition.
7. Worker activation and communication.
8. Proprietary engine initialization.
9. Biometric operation.
10. Desktop and PAM integration.

Do not assume that every authentication failure
originates in the proprietary matching engine.

## 3. Basic system information

Collect the relevant system versions:

    cat /etc/os-release
    uname -r
    uname -m

On Debian-based distributions:

    dpkg-query -W fprintd libfprint-2-2

Inspect OpenSSL:

    openssl version
    pkg-config --modversion openssl

The pkg-config command requires the appropriate
development environment.

Record the installed FT105 release and engine version.

Do not include credentials, unrelated personal
information or biometric payloads in diagnostic reports.

## 4. USB device not detected

Check the USB device:

    lsusb -d 3274:8002

The expected USB identifier is:

    3274:8002

If the device is absent:

- Check the physical USB connection.
- Try another suitable USB port.
- Disconnect and reconnect the reader.
- Inspect relevant kernel messages.

For example:

    journalctl -k -b --no-pager -n 100

Do not start modifying the biometric engine
while the USB device itself is unavailable.

If the USB device is present but unavailable to
fprintd, continue with installation and configuration
checks.

## 5. Installation status

Run the following from the project directory:

    bash scripts/install-ft105.sh --status

Check platform and library compatibility:

    bash scripts/install-ft105.sh --check

Check for conflicting service configuration:

    bash scripts/install-ft105.sh --check-conflicts

These diagnostic operations do not require a
production installation change.

The --check operation requires a prepared release/
directory containing the expected release files
and SHA256 manifest.

The --status operation reports component presence,
service state and comparison of the installed
worker and library with the local release.

It does not verify the entire installation manifest
or independently validate the installed engine.

Investigate reported failures before proceeding.

Do not bypass installer validation to force an
incompatible installation.

## 6. Installation paths

The production installation uses:

    /usr/local/lib/ft105/

The installed components include the modified
libfprint library, matching worker and selected engine.

The installation manifest is located at:

    /usr/local/lib/ft105/installation.manifest

The production systemd units are:

    ft105-worker.socket
    ft105-worker@.service

The fprintd configuration drop-in is:

    /etc/systemd/system/fprintd.service.d/zz-ft105.conf

The distribution-provided libfprint library must
remain intact.

Do not manually replace the distribution library
with a project binary.

## 7. Configuration conflicts

Inspect the effective fprintd configuration:

    systemctl cat fprintd.service

Inspect relevant service properties:

    systemctl show fprintd.service \
        -p FragmentPath \
        -p DropInPaths \
        -p Environment \
        -p Requires \
        -p After

An older fingerprint driver may provide a conflicting
library search path or service configuration.

FT105 and FT9201 were developed as separate projects.

Their independently installed replacement libfprint
libraries must not be activated simultaneously through
conflicting fprintd drop-ins.

Use the installer conflict checks to identify
configuration problems.

Do not automatically delete unfamiliar service files.

Preserve their contents and determine their ownership
before making configuration changes.

## 8. fprintd service diagnostics

Inspect service status:

    systemctl status fprintd.service --no-pager

Inspect relevant messages:

    journalctl -b -u fprintd.service \
        --no-pager -n 200

fprintd may terminate normally when idle and restart
through D-Bus activation.

An inactive service alone is not proof of failure.

Use a normal fingerprint operation to determine
whether activation succeeds.

Do not repeatedly restart fprintd while a biometric
operation is in progress.

## 9. Worker activation

Inspect the production socket:

    systemctl status ft105-worker.socket --no-pager

Inspect worker configuration:

    systemctl cat ft105-worker.socket
    systemctl cat ft105-worker@.service

List existing worker instances:

    systemctl list-units --all 'ft105-worker@*.service'

Inspect worker messages:

    journalctl -b -u 'ft105-worker@*.service' \
        --no-pager -n 200

Worker instances are created on demand.

The absence of a persistent worker process while
no authentication operation is active is expected.

A worker process must not be started manually as root.

## 10. Worker socket permissions

The production socket is:

    /run/ft105/worker.sock

Expected runtime directory:

    Owner: root
    Mode: 0700

Expected socket:

    Owner: root
    Mode: 0600

Inspect metadata:

    stat -c '%F %U:%G %a %n' /run/ft105

    stat -c '%F %U:%G %a %n' \
        /run/ft105/worker.sock

The runtime directory and socket may be absent
when the driver is disabled or uninstalled.

Do not solve permission problems using chmod 777.

Do not make the worker socket accessible to arbitrary
local users.

Use the supported installation management operations
to restore the expected configuration.

## 11. Engine integrity

List supported engine versions:

    bash scripts/fetch-engine.sh --list

Validate the engine in the project input directory:

    bash scripts/fetch-engine.sh --check

The project input directory is:

    blobs/

The installed production engine is:

    /usr/local/lib/ft105/engine.dll

The project input engine and installed engine may
legitimately be different supported versions.

The standard update transaction preserves the
installed engine.

A successful check of the project input engine does
not independently establish the integrity of the
installed engine.

Use installation status and the installed manifest
to investigate the production installation.

The --status operation alone does not establish
installed engine integrity.

Compare the installed engine size and SHA256
with the supported values in THIRD_PARTY.md.

Inspect the installed engine without changing it:

    stat -c '%s' /usr/local/lib/ft105/engine.dll
    sha256sum /usr/local/lib/ft105/engine.dll

Use elevated read-only access only if required.

Only explicitly supported size and SHA256
combinations are accepted.

Never bypass the engine allowlist merely because
an unknown DLL has the expected filename.

## 12. Engine acquisition failures

The downloadable engine is version 16.4.29.7.

Use:

    bash scripts/fetch-engine.sh --download

Alternatively import a legitimate local package:

    bash scripts/fetch-engine.sh --import /path/to/driver.zip

The acquisition script checks archive and DLL
integrity against pinned expected values.

A download failure may indicate:

- Manufacturer server unavailability.
- Network or DNS failure.
- Download timeout.
- Changed archive content.
- Unexpected file size.
- Unexpected SHA256 checksum.
- Existing invalid engine input.

Do not update expected checksums merely to accept
a changed manufacturer download.

A changed binary requires separate provenance,
compatibility and security validation.

Preserve existing validated engine copies.

## 13. PE loader failures

Relevant messages may include:

    [loader] MISSING shim
    [loader] Unsupported ordinal import
    [loader] reserve ... failed
    [loader] DllMain returned ...

Possible causes include:

- Unsupported engine version.
- Unexpected DLL imports.
- Preferred image address unavailable.
- Incompatible memory mapping behavior.
- Incorrect Windows API compatibility behavior.
- Failed DLL initialization.

First establish the exact engine version and integrity.

Inspect binaries using read-only tools:

    file blobs/MicroarrayFingerprintAdapter.dll

    objdump -p blobs/MicroarrayFingerprintAdapter.dll

Use a separate analysis copy for any operation
that may modify the binary.

Do not weaken the production systemd sandbox
as a routine loader troubleshooting measure.

See ENGINE.md for loader design and limitations.

## 14. Sensor initialization failures

Relevant diagnostic messages include:

    FT105 sensor not ready
    FT105 unexpected chip ID
    FT105 invalid calibration
    FT105 initialization short transfer
    FT105 initialization commit failed

Initialization requires:

- Successful ownership of USB interface 2.
- Complete command and response transfers.
- Expected chip identification.
- Valid calibration data.
- Successful sensor configuration.
- Valid decoded reference image.

A calibration failure must not be ignored.

Do not substitute calibration data copied from
an unrelated physical reader.

Do not modify persistent sensor calibration data.

Compare the implementation with PROTOCOL.md.

## 15. Capture failures

Relevant diagnostic messages include:

    FT105 short USB transfer
    FT105 capture timeout
    FT105 capture cancelled
    FT105 capture state not ready
    FT105 async recovery failed

Check whether the device initializes successfully.

Determine whether the failure occurs during:

- Command transmission.
- Response acquisition.
- Raw frame acquisition.
- Finger detection.
- Image processing.
- Finger removal detection.

Communication errors can invalidate the capture
context and trigger asynchronous recovery.

Do not bypass recovery or reuse old image buffers.

A valid processed image must be acquired for the
current biometric operation.

## 16. Finger placement problems

The driver requires stable finger placement.

A capture may fail because of:

- Poor finger contact.
- Movement during acquisition.
- Insufficient image contrast.
- Failure to confirm finger removal.
- Capture timeout.

Place the finger naturally on the sensor.

Lift it completely when requested.

Do not repeatedly press harder to compensate
for a suspected software problem.

A rejected sample is not automatically evidence
of defective USB communication.

Do not change detection thresholds without
separate testing.

## 17. Enrollment failures

The supported engine requires exactly 15 accepted
fingerprint samples.

Use the standard enrollment utility:

    fprintd-enroll -f right-index-finger

Choose a test finger that can be enrolled without
unintentionally replacing an important existing
registration.

Follow all placement and removal prompts.

Distinguish between:

- Sensor capture failure.
- Rejected image.
- Engine enrollment failure.
- Unexpected enrollment counter progression.
- Failed template commit.
- Persistent storage failure.

The final exported template size must be:

    518984 bytes

Do not manufacture enrollment completion or accept
an incomplete template.

## 18. Verification and identification failures

List enrolled finger names:

    fprintd-list "$USER"

Verify a selected registered finger:

    fprintd-verify -f right-index-finger

For identification testing, explicitly select any finger:

    fprintd-verify -f any

With fprintd 1.94.3, omitting -f may select a specific
enrolled finger instead of requesting identification.

Test both an enrolled finger and a finger that
is not enrolled.

Interpret results carefully:

    Match: an accepted biometric comparison.
    No match: a completed negative comparison.
    Error: a failed operation.

Normal biometric rejection may occur even when
the correct finger is presented.

An engine error must not be treated as an
authentication success.

Do not reduce authentication checks to obtain
a successful test result.

## 19. Existing fingerprints stop working

Possible causes include:

- Engine version change.
- Incompatible template representation.
- Modified image processing.
- Incorrect driver selection.
- Missing or inaccessible fprintd storage.
- Normal fingerprint recognition failure.

Standard fingerprint storage is:

    /var/lib/fprint

Do not print or upload the stored template files.

Before re-enrollment, determine whether the
existing templates can still be used with the
previous validated release.

The two supported engine versions passed a
cross-engine compatibility matrix using the
selected development test samples.

This does not guarantee compatibility with
arbitrary engine or template versions.

## 20. PAM and desktop authentication

First establish successful fingerprint verification
using fprintd.

If direct verification works but sudo or desktop
authentication fails, investigate the relevant
PAM or desktop integration.

The FT105 installer does not automatically
configure PAM.

Use the distribution's supported authentication
configuration tools.

Linux Mint Fingwit integration was included
in the project's validation.

Always preserve password authentication.

Do not manually replace PAM configuration files
without a recovery backup.

Do not leave an unvalidated authentication
configuration active.

## 21. Isolated PAM testing

The project includes:

    scripts/test-pam.sh

Supported release selections:

    --candidate
    --release

The script requires root privileges through sudo
from a normal user account.

It creates a temporary test environment and uses
isolated fingerprint storage.

Before running it:

- Review the current script.
- Verify the selected release and engine.
- Check for active biometric operations.
- Preserve the production configuration.
- Confirm that the user is ready for physical tests.

The isolated test is a system-modifying operation.

Run it only with explicit approval.

Verify that temporary services and configuration
have been removed afterwards.

The script is not a substitute for validating
the actual production authentication configuration.

## 22. Suspend and resume failures

Record the sleep mode:

    cat /sys/power/state
    cat /sys/power/mem_sleep

Inspect relevant system messages:

    journalctl -b -k --no-pager

Distinguish:

- Suspend-to-idle.
- Native suspend-to-RAM.
- Hibernation.
- USB runtime autosuspend.

The driver invalidates capture context during
suspend and resume.

Subsequent capture should rebuild invalidated
hardware state.

Check whether the reader remains visible through
lsusb after resume.

Then check fprintd activation and sensor recovery.

Do not automatically initiate system sleep or
hibernation from a diagnostic script.

USB runtime autosuspend is intentionally excluded
for FT105.

See TESTING.md for previously validated modes
and exact release limitations.

## 23. Build dependency failures

The project is based on libfprint 1.94.10.

The required upstream revision is:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

Verify the upstream tag:

    git -C libfprint rev-parse 'v1.94.10^{commit}'

Use the corrected portable build script.

Run from the project root:

    bash scripts/build.sh

The previous Git discovery isolation workaround is
no longer required by v1.0.2.

See section 34 for diagnosis of the historical defect.

Run the build as a regular user.

A missing development dependency must be resolved
before changing source code.

Do not switch to an arbitrary upstream revision
to avoid a patch application failure.

A libfprint upgrade requires a deliberate rebase
and regression validation.

## 24. OpenSSL compatibility failures

The worker requires system OpenSSL 3.

An older OpenSSL installation under /usr/local
previously caused header and runtime conflicts.

Inspect:

    pkg-config --modversion openssl

    pkg-config --variable=includedir openssl

    pkg-config --variable=libdir openssl

The portable build controls dependency discovery
and creates a system header overlay.

It checks that the OpenSSL headers and runtime
versions agree.

Do not remove these checks merely to complete
a compilation.

Investigate conflicting include and library
search paths instead.

## 25. Release candidate already exists

The portable build refuses to overwrite an existing
release-candidate directory.

This protects previous build evidence.

Preserve or move the existing candidate before
starting another build.

Never delete the only validated release to
make room for an experimental build.

Verify candidate integrity:

    (
        cd release-candidate &&
        sha256sum --strict -c SHA256SUMS
    )

A passing manifest check establishes agreement
with the recorded candidate files.

It does not replace functional or security
validation.

## 26. Regression test failures

The final portable build expects:

    29 of 29 driver and unit tests passing.

Additional checks cover the USB hardware database
and offline AppStream metadata.

Inspect the build directory's validation-logs
and Meson logs when a test fails.

The exact test count is tied to the pinned
upstream baseline and current build configuration.

A future rebase may change the expected test count.

Review the new test inventory before adjusting
the coverage requirement.

Do not remove failing tests simply to obtain
a successful release.

If all expected tests pass but FT105 is absent
from the compiled library, investigate the known
Git discovery defect described in section 34.

Passing the existing build checks is not sufficient
to establish functional inclusion of FT105.

## 27. ABI compatibility problems

A distribution update may change the installed
libfprint or fprintd environment.

Use:

    bash scripts/install-ft105.sh --check

The compatibility checks inspect the expected
library interface and dependencies.

Passing these checks does not guarantee complete
behavioral compatibility with a newer system.

A failed compatibility check requires investigation.

Do not force a new library into production by
bypassing the installer.

Build and validate a separate candidate first.

## 28. Installation management failures

The installer provides locking and transactional
management operations.

If another management operation is reported as
running, determine whether it is still active.

Do not blindly remove the management lock.

If an operation reports incomplete restoration,
inspect the service configuration and recovery
information before retrying.

Do not repeatedly run installation commands
against an unknown partial installation state.

The supported installer operations are:

    --install
    --enable
    --disable
    --update
    --uninstall
    --uninstall --purge
    --status
    --check
    --check-conflicts

Use the documented management operations rather
than manually copying replacement binaries.

## 29. Safe disable and recovery

To temporarily disable the installed FT105 driver:

    sudo bash scripts/install-ft105.sh --disable

To enable the validated installation again:

    sudo bash scripts/install-ft105.sh --enable

These operations modify the system configuration.

Obtain explicit approval before running them.

A normal uninstallation preserves enrolled
fingerprints:

    sudo bash scripts/install-ft105.sh --uninstall

Keep a recovery backup before changing the
installed release or selected engine.

Confirm password authentication and the expected
service configuration after recovery.

## 30. Fingerprint purge precautions

The purge option is intentionally destructive:

    --uninstall --purge

It removes FT105 fingerprint registrations for
all users of the computer.

It requires interactive confirmation.

It must not remove fingerprints belonging to
other drivers.

Unexpected storage layouts, links or mount
points can cause the operation to refuse execution.

Do not bypass these safety checks.

Do not use purge as a general troubleshooting
or rollback procedure.

File deletion is not equivalent to forensic
secure erasure.

## 31. Suspected authentication security failure

If an unregistered finger is unexpectedly accepted,
stop using the affected biometric configuration
until the behavior has been investigated.

Use password authentication instead.

Preserve the affected release and sanitized logs.

Establish:

- Which device was selected.
- Which library was active.
- Which engine version was installed.
- Whether the result was a genuine biometric match.
- Whether another authentication mechanism succeeded.
- Whether the operation was cancelled or failed.

Do not publish potentially sensitive authentication
bypass details before reviewing their impact.

Do not include biometric images or templates
in a security report.

See SECURITY.md for reporting guidance.

## 32. Reporting a problem

A useful diagnostic report contains:

    Distribution:
    Kernel:
    Architecture:
    libfprint version:
    fprintd version:
    FT105 release:
    Engine version:
    USB device identifier:
    Installation status:
    Operation:
    Expected behavior:
    Actual behavior:
    Reproduction steps:
    Sanitized diagnostic messages:

Include relevant binary checksums where appropriate.

Never include:

- Passwords or access tokens.
- Raw or processed fingerprint images.
- Biometric templates or their private identifiers.
- Biometric USB or IPC payloads.
- Authentication memory dumps.
- Unreviewed complete development directories.

Clearly distinguish confirmed observations from
suspected causes.

## 33. Maintenance checklist

Before approving a proposed fix:

- Preserve the validated baseline.
- Identify the actual failing subsystem.
- Review the relevant source code.
- Make the smallest justified change.
- Build an independent candidate.
- Run applicable automated tests.
- Perform positive and negative physical tests.
- Validate cancellation and recovery.
- Verify installation integrity.
- Update the relevant documentation.

Do not claim physical validation for tests
that used simulated data.

The objective is reliable and maintainable
authentication, not merely a successful test run.

## 34. Build succeeds but FT105 is missing

### Symptoms

The build script reports success and creates a
release candidate, but FT105 is missing from the
generated driver registration or compiled library.

The normal regression programs and hardware database
checks may still pass.

### Cause

Git can discover the enclosing project repository
when applying the consolidated patch to the extracted
upstream source.

The patch application may skip all eight intended
target files and still return success.

The defect was reproduced on Debian 13.8,
Linux Mint 22.3 and Mageia 10.

<a id="temporary-workaround"></a>

### Historical temporary workaround

The following workaround applies to affected historical
build versions, including v1.0.1.

Do not install the affected candidate.

Preserve it separately as diagnostic evidence.
The build script will not overwrite an existing
release-candidate directory.

From the project root, as a regular user:

    mkdir -p build
    GIT_CEILING_DIRECTORIES="$PWD/build" bash scripts/build.sh

This restricts Git repository discovery during
the build and prevents discovery of the enclosing
project repository from the extracted source tree.

### Acceptance

Independently verify:

- Actual application of the consolidated patch.
- FT105 registration in the generated configuration.
- Required FT105 compiled objects and symbols.
- Registration of USB identifier 3274:8002.
- Correct FT105 runtime autosuspend exclusion.

Do not rely only on a successful exit status,
the existing regression count or the candidate
checksum manifest.

The permanent correction is included in v1.0.2.

For the corrected release, use:

    bash scripts/build.sh

To verify the BUILD validation fixtures:

    bash scripts/test-build-validation.sh

Expected result:

    BUILD VALIDATION REGRESSION: 38/38 PASS

If a corrected build fails functional validation,
preserve its diagnostic evidence and investigate
the failure. Do not bypass the validation checks.

## 35. Installer purge-storage fixture portability

The original N-01 fixture depended on the existence
of the real /var/lib/fprint directory.

It could therefore report false failures when testing
redirected or unsafe fingerprint storage on systems
without that directory.

Version 1.0.1 corrects the test fixture by using
controlled temporary storage conditions.

The production installer and its ownership and
storage validation checks remain unchanged.

The corrected fixture can be executed as a regular
user:

    bash scripts/test-installer-purge-storage.sh

Expected result:

    PASS: 17/17
    FAIL: 0/17

Do not create, remove or change the real fingerprint
storage directory merely to satisfy the fixture.

The corrected fixture passed with real storage both
present and absent on all three reference systems.

See evidence/n01/README.md for validation evidence.
