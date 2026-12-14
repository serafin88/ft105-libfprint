# FT105 final-release physical validation

Date: 2026-12-07

<a id="applicability-to-source-release-v101"></a>

## Applicability to source releases v1.0.1 and v1.0.2

This document retains the historical physical
validation of the original v1.0.0 production
binaries.

The v1.0.1 maintenance release modifies an installer
test fixture, documentation and validation evidence,
not the production implementation.

The v1.0.2 maintenance release additionally corrects
BUILD infrastructure without changing production sources.

No additional physical biometric, PAM or production
installation validation was performed for either
maintenance release.

The December 14 P1 campaign concerns software and
build validation only. See evidence/p1/README.md.

The December 9 multidistribution results concern
isolated laboratory validation and are documented
separately in TESTING.md.

The original test date, tested component identities,
results, incidents and acceptance boundaries below
remain unchanged.

## Scope and tested configuration

One physical Microarray FT105 reader (USB `3274:8002`) was tested on two computers. Both ran Linux Mint 22.3 (Zena), Linux 7.0.0-44-generic, x86_64, and glibc 2.39. The primary computer used an xHCI controller; the secondary computer was a Gigabyte GA-945GCM-S2L system with UHCI/EHCI controllers. This is cross-host testing, not independent validation of multiple reader specimens.

The runtime release was FT105 1.0.0, with engine 16.4.29.7. The following SHA-256 values identify the tested components:

| Component | SHA-256 |
|---|---|
| `libfprint-2.so.2.0.0` | `cbb828970e74a492b86fbbf3800caa61bd26fe1cfb0bbbcd987cf3aedbe5a1c0` |
| `ma_engine_worker` | `b50747fc32d1d50d5b26bef108e7c1c7c02667465e6d189d59144e903b2f0fc9` |
| Engine DLL | `309447451e7f6a7a020f11af9c2fa5fd6f88f6b0015e370d09af5c10f0f8a9cb` |

The release was transferred privately to the secondary host over SSH. Transfer checksums, release checksums, dependency checks and the distribution libfprint ABI symbol check passed. The installed library and worker matched the release on both hosts. No production driver code was modified during this validation series.

## Results matrix

PASS means the specified functional check met its expected outcome; it does not imply absence of warnings or intermittent failures. Operator-reported GUI and PAM results are distinguished from recorded command output below.

| Check | Primary host | Secondary host |
|---|---|---|
| Final binary integrity | PASS | PASS |
| Clean installation | Not repeated in this series | PASS |
| Fresh enrollment | Existing templates retained | PASS on retry; see incident 2 |
| Explicit single-finger verification | PASS, 4/4 | PASS, 2/2 |
| Multi-template identification | PASS on repeat, 5/5 including negative case | PASS, 3/3 including negative case |
| USB disconnect/reconnect | PASS | PASS directly connected; failed initial KVM run |
| Local sudo fingerprint authentication | PASS | Operator-reported PASS after Fingwit activation |
| Cinnamon screen unlock | Operator-reported PASS after S3 and S4 | Operator-reported PASS, separate from sleep tests |
| Suspend-to-idle | Not tested | PASS |
| ACPI S3 (deep) | PASS | Not available in selected system configuration |
| ACPI S4 (platform hibernation) | PASS | PASS |
| Standard uninstall preserving templates | Not repeated | PASS |
| Reinstall and use preserved templates | Not repeated | PASS, 3/3 |
| Uninstall with purge | Not repeated | PASS |
| Distribution package verification after purge | Not applicable | PASS, no discrepancies reported by `dpkg -V` |
| Restore inactive fingerprint PAM configuration | Not applicable | PASS, fingerprint module entries absent |
| Reader returned to primary host | PASS, positive identification | Not applicable |

## Primary host

Four previously enrolled right-hand fingers (index, little, ring and middle) were retained throughout the series.

- DOC19a: release and installed binary integrity, reader detection and initial configuration checked.
- DOC19b: explicit verification of each of the four enrolled fingers succeeded; an unenrolled left index finger was rejected against the right index template (5/5 expected outcomes).
- DOC19c: local `sudo` authentication returned `root` without a password using the right ring finger. A CLI test assumption was corrected: omitting `-f` from `fprintd-verify` selected an individual enrolled finger on the tested fprintd version, not multi-template identification. Use `fprintd-verify -f any` for identification.
- DOC19d/d2: initial multi-template identification 3/5; immediate repeat 5/5. See incident 1.
- DOC19e: USB removal detected, no devices available while disconnected, new USB device number after reconnection; all four enrolled fingers listed, positive and negative identification correct.
- DOC19f: kernel confirmed `PM: suspend entry (deep)`, ACPI S3 entry/wake and `PM: suspend exit`. Journal interval 19:43:28–19:44:23 local time (55 seconds). Original boot identity retained. Screen unlock reported successful, positive and negative identification passed.
- DOC19g: kernel confirmed hibernation entry, ACPI S4 entry/wake and hibernation exit. Journal interval 19:51:44–19:54:14 (150 seconds, including transition overhead). Original boot identity retained. USB re-enumerated; all four fingers remained listed; screen unlock reported successful and both identification outcomes passed.
- DOC19h: installed library and worker still matched the verified release; four registered fingers remained listed. FT105 HID interface 0 was identified as the source of the non-blocking kernel suspend warning (incident 4).
- Final return smoke test: reader detected after transfer back from the secondary host, all four enrolled fingers listed, and positive `-f any` identification succeeded.

## Secondary host

The initial system had no installed FT105 library, worker, engine, or fprintd drop-in. The USB reader was visible but unsupported by the distribution driver. Following installation, privileged listing confirmed no existing FT105 enrollments for the test account.

- DOC19j–l: verified private transfer, dependency and ABI checks, no configuration conflicts, successful clean installation, manifest and ownership checks, socket activation, standard fingerprint storage and installed binary matches.
- DOC19m: right index enrollment completed 15/15.
- DOC19n/n3: right middle enrollment initially failed, then completed 15/15 without manual restart or physical reconnect (incident 2).
- DOC19o: explicit verification of each enrolled finger, identification of each enrolled finger, and rejection of the unenrolled left index all met expectations (5/5).
- DOC19p–p5: initial hotplug through KVM failed USB re-detection; subsequent USB enumeration and identification succeeded. A direct USB hotplug comparison passed (incident 3).
- DOC19q: kernel confirmed `PM: suspend entry (s2idle)` and `PM: suspend exit`, 20:27:15–20:28:11 (56 seconds). Direct USB connection; both fingers retained, positive and negative identification passed.
- DOC19r: kernel confirmed hibernation entry, ACPI S4 entry/wake and hibernation exit, 20:30:07–20:32:10 (123 seconds including transition overhead). Both fingers retained, positive and negative identification passed.
- DOC19s: transfer checksums remained valid, installed library and worker matched the release, installed engine hash matched the expected version.
- DOC19t/u: initially local sudo requested a password. Both fingerprint PAM modules were installed but inactive. After activation using Fingwit, the operator reported successful local sudo fingerprint authentication and Cinnamon unlock. The GUI unlock was a separate test, not a post-resume GUI test. No PolicyKit policy was relaxed; SSH biometric CLI testing used `sudo` with the explicit test-account name because normal SSH authorization was denied.
- DOC19v: standard uninstall succeeded; installation files and FT105 configuration removed, templates reported preserved.
- DOC19w/w2: clean reinstall found both previous enrollments without new enrollment. Identification accepted both enrolled fingers and rejected the unenrolled finger (3/3).
- DOC19x: purge preflight counted two FT105 templates. The operator explicitly entered `PURGE`. Driver uninstall, offline storage revalidation, template purge and service restoration succeeded.
- DOC19y: independent post-purge checks returned zero FT105 template files, empty fprintd `Environment` and `DropInPaths`, no output from `dpkg -V libfprint-2-2 fprintd`, no supported fingerprint devices, and no `/run/ft105` directory.
- DOC19z: fingerprint PAM profiles disabled using `pam-auth-update`; subsequent grep reported no active `pam_fingwit` or `pam_fprintd` entries. Test staging files and uninstall backups were retained. This restores the observed driver and PAM configuration, not a bit-for-bit system snapshot.

## Observed incidents and limitations

### 1. Primary host: initial identification false rejections

During the initial identification test, the right middle and little fingers returned no-match results. Incorrect finger placement was identified by the operator as the most likely cause. The operator also reported that finger positioning during the original enrollment was not carefully optimized, which may have contributed to occasional false rejections.

An immediate repeat under unchanged software and hardware conditions passed all five test cases (5/5), including rejection of an unenrolled finger. No driver modification, manual service restart or re-enrollment was performed between the two runs. A reproducible identification defect was not established. The initial result remains recorded as 3/5, and the proposed cause is not proven.

### 2. Secondary host: enrollment USB error

The first right middle enrollment terminated with `enroll-unknown-error`. The client displayed three successful stage messages; the journal excerpt records engine progress through 2/15 before closure. These observations are retained without assuming a one-to-one mapping between client progress messages and engine enrollment counters. The journal reports `endpoint stalled or request not supported`. The worker reported `Close: SUCCESS` and exited normally. Kernel logs also showed SATA link/reset problems around the same time, but no causal relationship was established.

The next enrollment completed all 15 stages without manual service restart or physical reconnection. Subsequent verification and identification passed. Recovery on a subsequent request was demonstrated; the precise cause of the USB error and whether the same fprintd process handled the retry were not established. No driver change was made.

### 3. Secondary host: KVM hotplug failure

The initial hotplug test was performed through a KVM switch containing a Prolific `067b:2586` USB hub. USB removal was recorded at 20:18:17; the expected immediate reconnect was not detected by `lsusb` or fprintd. A later enumeration was recorded at 20:20:24, followed by successful positive and negative identification with both enrollments retained. The 127-second interval is not a measured enumeration latency because physical disconnection duration was not recorded.

A subsequent test with the reader directly connected to the computer passed removal, reconnect, listing and positive/negative identification. The KVM/hub path is suspected, but its precise role is unproven. Do not describe the initial hotplug failure as a successful test or as a confirmed driver defect.

### 4. HID suspend warning

`usbhid ...:1.0: suspend error -5` occurred during primary-host S3/S4 and secondary-host s2idle/S4. On the primary host, sysfs and USB topology confirmed the affected interface belonged to FT105 (`3274:8002`). The secondary-host warning was on the direct USB path used for power tests. FT105 biometric transfers use vendor-specific interface 2, while interfaces 0 and 1 are handled by the system HID driver. No failed sleep cycle or post-resume biometric failure was observed in this series. The precise warning cause remains unresolved; no HID unbinding or kernel workaround was applied.

### 5. PAM configuration and remote authorization

The installer deliberately does not enable fingerprint PAM authentication. On Mint, configure supported local authentication using Fingwit after installation. Disable fingerprint authentication before removing the driver when possible: Fingwit reported no reader after uninstall and did not expose the configuration controls. In this test, `sudo pam-auth-update --disable fingwit fprintd` was used to restore inactive fingerprint profiles after purge. Administrators should check their existing PAM configuration before changing profiles; other fingerprint readers may also depend on them. Ordinary SSH sessions may be denied access by PolicyKit. Do not weaken PolicyKit to work around a test-session restriction.

## Evidence and acceptance boundaries

Primary-host records include `verification.log`, `identification-pam.log`, `identification-any.log`, `identification-any-repeat.log`, `hotplug.log`, `s3-before.log`, `s3-resume.log`, `s3-journal.log`, `s4-resume.log`, `s4-journal.log` and `final-state.txt`. Secondary-host records include installation status, enrollment error and kernel diagnostic logs, with additional interactive SSH transcripts and operator reports in the validation session. Not every secondary-host command was saved as a standalone log. This document consolidates the observed outcomes; it is not an independently replayed or complete machine-generated transcript. Keep raw records private; do not publish account names, hostnames, boot identifiers, private paths or biometric templates.

This series demonstrates final-release operation on two hosts using one reader, clean installation and reinstall/purge on the secondary host, and recovery after the observed intermittent failures. It does not establish a biometric false acceptance/rejection rate, universal hardware compatibility, exhaustive suspend behavior, absence of USB/HID defects, secure erasure of storage, or independent security acceptance. A live upgrade from a different installed release was not repeated in this series; earlier update evidence and automated installer tests remain separate. No other-driver template preservation test was performed in this physical purge run. No additional reader specimen was available.
