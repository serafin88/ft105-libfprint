# FT105 Security Architecture

Production implementation baseline: FT105 v1.0.0.
Applicable source release: FT105 v1.0.2.
Release applicability updated: December 14, 2026.

The N-01 correction affects only an installer
regression fixture. It does not change production
authentication, storage validation, privilege
boundaries or worker isolation.

Successful fixture regression is not equivalent to
independent security assurance.

Version 1.0.2 corrects the separate Git discovery
build defect and adds functional build validation.

A build candidate must not be installed until functional
inclusion of FT105 is verified.

The correction does not change production authentication
or worker isolation and is not comprehensive security
validation of the IPC or PE loader.

See BUILD_ENVIRONMENT.md and AUDIT_RESOLUTION.md
for the build acceptance requirements.

## 1. Security status

The FT105 driver implements multiple security controls
intended to reduce the risks associated with executing a
proprietary fingerprint matching engine on Linux.

The project has not undergone an independent security audit.

The implemented controls must not be interpreted as a
guarantee of complete system security.

## 2. Trust boundaries

The production architecture separates privileged device
management from fingerprint matching:

    PAM / desktop authentication
                |
             fprintd
                |
        Native libfprint driver
                |
       Restricted Unix socket
                |
      Unprivileged isolated worker
                |
     Proprietary Microarray engine

The native driver handles USB communication, biometric
operation management and communication with the worker.

The proprietary Windows fingerprint engine is loaded
inside the isolated worker rather than directly inside
the privileged fprintd process.

The fingerprint engine remains part of the trusted
authentication system.

Isolation cannot prevent a malicious or defective engine
from returning an incorrect biometric result.

## 3. USB device access

The FT105 uses USB ID 3274:8002.

The driver communicates exclusively with the vendor-specific
USB interface.

Existing HID interfaces are not detached by the driver.

The driver does not intentionally reset the entire
USB device or modify persistent sensor calibration data.

USB runtime autosuspend is intentionally excluded from
the generated FT105 hardware database configuration.

## 4. Worker isolation

Production workers are launched through systemd
socket activation.

Each accepted connection receives a separate worker
service instance.

The production service configuration includes:

- DynamicUser=yes
- NoNewPrivileges=yes
- PrivateDevices=yes
- PrivateNetwork=yes
- PrivateTmp=yes
- ProtectHome=yes
- ProtectSystem=strict
- ProtectKernelTunables=yes
- ProtectKernelModules=yes
- ProtectControlGroups=yes
- ProtectKernelLogs=yes
- ProtectClock=yes
- ProtectHostname=yes
- RestrictNamespaces=yes
- RestrictRealtime=yes
- RestrictSUIDSGID=yes
- RestrictAddressFamilies=AF_UNIX
- SystemCallArchitectures=native
- LockPersonality=yes
- MemoryDenyWriteExecute=yes
- Empty capability bounding set
- Restricted socket-related system calls
- Inaccessible fingerprint storage directories
- Restricted access to user runtime directories
- UMask=0077
- LimitCORE=0
- RuntimeMaxSec=300
- TimeoutStopSec=3s

The worker also refuses to execute with effective UID 0.

The worker does not require direct access to the physical
fingerprint reader or persistent fingerprint storage.

These controls reduce the available attack surface but
do not establish a formally verified security boundary.

The effective sandbox depends on the systemd version,
kernel capabilities and actual service configuration.

## 5. Production IPC

The production socket is located at:

    /run/ft105/worker.sock

The runtime directory is owned by root and has mode 0700.

The socket is owned by root and has mode 0600.

The systemd socket accepts a maximum of four simultaneous
connections.

The privileged client validates the socket location,
ownership, permissions and peer credentials.

Production root execution does not fall back to a
user-controlled local worker process.

The IPC implementation uses:

- Explicit command and response handling.
- Fixed-size biometric payloads.
- Bounded communication deadlines.
- Cancellation support.
- Response validation.
- Connection invalidation following communication errors.
- Protection against unexpected SIGPIPE termination.

The IPC protocol is not cryptographically authenticated
and does not currently implement protocol negotiation.

Its production access controls rely on the local operating
system and trusted service configuration.

## 6. Authentication policy

The driver follows a fail-closed authentication policy.

Only an explicitly valid fingerprint match may be accepted
as a successful biometric authentication result.

The following conditions must not be treated as matches:

- Invalid biometric templates.
- Invalid worker responses.
- Unknown result values.
- Communication failures.
- Worker termination.
- Incomplete responses.
- Operation timeouts.
- Cancelled operations.

Enrollment requires 15 accepted fingerprint samples.

The statistical accuracy of the proprietary matcher
has not been independently established.

Fingerprint authentication must not be represented as
proof of resistance to spoofing or presentation attacks.

Password authentication should remain available as a
fallback.

## 7. Installation security

Production files are installed in dedicated root-owned
locations.

The distribution-provided libfprint binary is not
overwritten.

The installer performs checks covering:

- Platform and dependency compatibility.
- Distribution library ABI symbols.
- Release SHA256 checksums.
- Supported engine sizes and pinned SHA256 checksums.
- Engine verification before and after installation staging.
- File ownership and permissions.
- Expected library symbolic link.
- Existing fprintd configuration conflicts.
- Installation manifest integrity.
- Exclusive management locking.

Installation, update and configuration operations
include recovery and rollback mechanisms.

Rollback mechanisms have been tested using simulated
failure scenarios and successful physical installation
management operations.

Recovery from every possible interruption or hardware
failure has not been established.

SHA256 manifests detect changes relative to the expected
files. They do not authenticate the publisher or provide
digital signature verification.

A release manifest must therefore be obtained from a
trusted source.

The installer must never be executed from an untrusted
or unexpectedly modified project directory.

## 8. Fingerprint storage and privacy

Production fingerprint storage uses the standard
fprintd directory:

    /var/lib/fprint

The driver does not require a separate production
fingerprint database.

The proprietary worker is prevented from directly
accessing persistent fingerprint storage.

Biometric data is passed to the worker through the
restricted IPC transport.

Fingerprint images and templates are sensitive personal
information.

Never publish or transfer:

- Raw fingerprint images.
- Processed fingerprint images.
- Fingerprint templates.
- Biometric capture files.
- IPC dumps containing biometric payloads.
- Memory dumps containing authentication data.

Development logs and test directories must be reviewed
before publication.

Protection against forensic memory extraction and
complete sensitive-memory erasure has not been
independently verified.

## 9. Fingerprint removal

Normal uninstallation preserves enrolled fingerprints.

The optional purge operation removes FT105 fingerprint
files from standard fprintd storage for all users.

It requires explicit interactive confirmation.

The purge implementation validates storage locations,
ownership, file types and mount point conditions.

It coordinates fingerprint removal with the fprintd
service to prevent ordinary concurrent access.

Files belonging to other fingerprint drivers are
preserved.

File deletion is not equivalent to forensic secure
erasure.

Existing backups, filesystem snapshots and swap data
may retain sensitive information.

## 10. Proprietary fingerprint engine

The original Microarray Windows fingerprint engine
is executed using a custom PE loader and compatibility
functions.

The loader and compatibility functions have not undergone
an independent security audit.

The proprietary engine must be obtained from a legitimate
and trusted driver package.

Untrusted, modified or unidentified DLLs must not be used
for authentication.

The downloader and installer explicitly allow only the two
validated engine versions, identified by size and SHA256.

The automatic downloader uses the manufacturer's HTTP server.
It does not rely on HTTP transport for file authenticity.

The expected archive size, archive SHA256 and extracted DLL
SHA256 are pinned in the trusted project source.

Unexpected or modified downloads are rejected before use.

The downloader does not follow redirects and applies connection,
transfer and file-size limits. Local archive imports are bounded
and do not extract arbitrary archive paths into the filesystem.

Existing valid engines are not silently replaced.

Windows Authenticode validation was performed on the
downloadable engine and its accompanying driver catalog.
This is historical validation evidence, not an Authenticode
verification performed by the Linux installer.

A valid vendor signature or matching checksum does not
establish that proprietary code is free of vulnerabilities.

The PE loader implements only the Windows API behavior required
by the supported engines. FLS support is limited to the
single-threaded worker model and is not a general implementation
of Windows fibers or thread-exit callback semantics.

The worker sandbox reduces the risks of executing the
engine but cannot guarantee containment of every possible
vulnerability.

Redistribution rights for the proprietary engine must
be established separately.

## 11. Known security limitations

Neither the original production validation nor
the historical v1.0.1 maintenance campaign established:

- Independent security certification.
- Formal verification of the worker sandbox.
- Statistical biometric accuracy.
- Resistance to fingerprint spoofing.
- Complete sensitive-memory erasure.
- Cryptographic release signatures.
- Compatibility with every system security policy.
- Recovery from every possible concurrent or interrupted
  management operation.

Physical access, compromised root privileges and
malicious system configuration remain outside the
protection provided by this driver.

## 12. Reporting security issues

Security-related reports should include:

- Affected release and binary checksums.
- Linux distribution and kernel version.
- libfprint and fprintd versions.
- Relevant service configuration.
- A minimal reproduction procedure.
- Sanitized diagnostic logs.

Do not include fingerprint images, templates, passwords,
private keys or other sensitive information.

GitHub private vulnerability reporting is enabled
for this project.

Report potential security vulnerabilities privately:

https://github.com/serafin88/ft105-libfprint/security/advisories/new

Do not disclose potential authentication bypasses
through public issues.

Potential authentication bypasses should be handled
privately until their impact and remediation have been
assessed.

## v1.0.2 security applicability

The P1 BUILD correction prevents the reproduced
false-success build condition.

The original production trust boundaries remain unchanged.

Negative IPC and loader regression testing and PE loader
hardening remain outstanding security engineering tasks.

The software validation campaign does not constitute
independent security certification.
