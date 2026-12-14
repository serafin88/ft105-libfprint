# FT105 IPC compatibility and upstream maintenance

Status: maintenance policy, December 7, 2026.
Release applicability updated: December 14, 2026.
Applicable source release: FT105 v1.0.2.

This document describes the existing FT105 1.0.0 wire contract and
rules for future changes. It does not introduce a new protocol or
change the validated production binaries.

The v1.0.1 and v1.0.2 maintenance releases preserve the existing
v1.0.0 wire contract, command semantics, worker
interface and production installation contract.

No IPC protocol version increment is required
for the N-01 fixture or P1 BUILD corrections.

Explicit version negotiation, negative IPC regression
coverage and PE loader hardening remain outstanding
engineering tasks.

## 1. Existing IPC contract

Authoritative sources: `src/ma_client.c`, `src/ma_engine_worker.c`,
`src/ma_engine.h` and `src/ft105.c`. See also ARCHITECTURE.md and
ENGINE.md for the implementation and isolation model.

The existing unversioned contract is called **legacy IPC** below.
This is a documentation label, not a version number transmitted on
the wire. The `H` command checks readiness after engine initialization;
it does not negotiate versions, capabilities or template formats.

Production uses `/run/ft105/worker.sock`, with root-owned directory
0700 and socket 0600. The client checks the socket metadata and the
server peer UID. The worker refuses to execute as root. The non-root
development path can use a subprocess and a Unix socket pair; production
must not fall back to that path on a connection failure.

Commands are single ASCII bytes. Each reply begins with a four-byte
little-endian integer. Requests and replies are sequential; there is
no general message length field, request ID or multiplexing.

| Command | Request payload after command | Successful result | Additional reply |
|---------|-------------------------------|-------------------|------------------|
| H | None | 0 (ready) | None |
| B | None | 0 (begin enrollment) | None |
| A | 7744-byte image | 1 (more samples) or 0 (complete) | None |
| F | None | 0 (finish enrollment) | 518984-byte template |
| C | None | 0 (cancel enrollment) | None |
| V | 7744-byte image followed by 518984-byte template | 1 (match) or 0 (no match) | None |
| Q | None | 0 (quit) | None; worker proceeds to cleanup |

The value -1 (wire value `ff ff ff ff`) is an operation error, not a
negative biometric comparison. It is accepted as an error reply for
B/A/F/C/V. H and Q require zero. The client rejects other unexpected
result values and invalidates the connection. In particular, zero
means no match for V, not successful authentication.

Images are processed 88 x 88 grayscale samples. Enrollment uses 15
accepted samples. On F the client checks the exact template length
and the leading little-endian sample count of 15. The remaining
opaque template format is not a general interchange format.

The client uses a monotonic 15-second deadline per command (including
payload and reply); socket connection and H share a deadline. The
backlog retry interval is 10 ms. Failed or cancelled transfers
invalidate the connection. Unknown commands and truncated request
payloads cause worker protocol errors. EOF at a command boundary is
handled as termination, not a successful biometric result.

Keep diagnostic text on stderr and binary replies on the designated
protocol stream. Never log image or template contents. Buffer clearing
in the existing implementation is not proof of guaranteed secure erasure.

## 2. Compatibility rules for the current release

- Treat the native library and worker as one release unit, including
  their shared constants, command semantics and installation contract.
- Verify both artifacts against the same approved release manifest;
  use the managed installer for update and rollback. Never update only
  one of the two binaries as a normal deployment procedure.
- Do not infer wire compatibility from an H reply, a DLL version,
  a matching filename or a successful ABI symbol check.
- Keep the existing approved engine allowlist and recorded hashes.
  Cross-engine template compatibility was tested only for the two
  documented FT105 engines and the recorded test samples.
- Do not change image geometry, payload sizes, result meanings, or
  enrollment state transitions without an explicit compatibility review.
- Preserve the installed engine and enrolled templates during routine
  updates. A format change requires a documented migration or explicit
  re-enrollment policy. Never silently delete or reinterpret templates.

## 3. Future version negotiation (proposed, not implemented)

Before independent client/worker upgrades or a shared FT105/FT9201
worker are supported, define a new explicit wire contract. The exact
wire encoding and version numbers are intentionally not assigned here.

The specification should define:

- A recognizable protocol identifier, major/minor revision and bounded
  capability negotiation before any biometric payload is sent.
- Explicit device/engine profile, image geometry, template format and
  payload limits; do not assume FT9201 uses FT105 dimensions or lengths.
- Byte order, framing, command-specific response codes, state transitions,
  cancellation, timeouts, EOF, and handling of unknown fields or commands.
- Major revisions for incompatible wire or semantic changes; minor
  revisions only for explicitly negotiated backward-compatible additions.
- A separate template compatibility policy: wire revision and stored
  biometric format are different compatibility dimensions.
- Fail-closed behavior on unsupported revisions, malformed messages,
  unexpected results and incompatible profiles. No implicit downgrade.
- A deployment plan that prevents incompatible old/new pairings.
  A distinct endpoint or another deliberately designed discriminator
  may be needed because the legacy H command cannot negotiate safely.

Before implementation, add synthetic client/worker tests for supported
pairs, incompatible pairs, malformed/truncated data, invalid result
codes, boundary sizes, timeouts, cancellation and connection loss.
Include negative-authentication checks and prove that failures never
become matches. Validate installer transitions, rollback, preserved
templates, isolation and real hardware before promotion. Mixed-version
support must be explicitly tested, not inferred.

## 4. Pinned upstream baseline

The validated baseline remains libfprint 1.94.10, commit:

    0c97a47d8ef405cd577b87058c1e89cae9d242e7

Consolidated patch:

    patches/libfprint-1.94.10-ft105.patch

Patch SHA256:

    2aef9810c40b860826fe5930070a535051f13ec167e0f6151ee99419c22c507d

`scripts/build.sh` checks the pinned tag/commit, creates a clean
source snapshot, applies the patch, copies the canonical sources and
builds a separate `release-candidate/`. It does not install a release.
See BUILD_ENVIRONMENT.md and DEVELOPMENT.md for the build requirements.

## 5. Rebase procedure for a future upstream revision

1. Preserve the known-good source, release, installer, documentation
   and private recovery material. Record their identifiers and hashes.
   Do not include proprietary binaries or biometric data in public backups.
2. Select an explicit upstream tag and commit from the official libfprint
   repository. Record the reason for updating and review changes since
   the pinned baseline, especially driver APIs, USB and power management.
3. Work in a separate clean checkout/branch, never the active production
   installation. Check the original patch with `git apply --check`.
   Resolve conflicts by reviewing semantics, not by forcing patch hunks.
4. Review the five general core changes individually against the new
   upstream implementation (see section 6). Remove obsolete changes
   only after confirming equivalent upstream behavior and tests.
5. Reapply the device-specific integration, including driver selection,
   USB registration, generated hardware database, metadata, open/close,
   cancellation, suspend and resume behavior. Keep the canonical driver
   sources synchronized with the integration patch and build tooling.
6. Update the pinned commit, patch filename/hash, build instructions and
   source package manifest together. Record compiler, dependencies and
   environment. Review the expected upstream test inventory; do not simply
   change the old expected count of 29 to make a failing run pass.
7. Build and validate an isolated candidate: upstream driver/unit tests,
   local image and installer regressions, dependencies and distribution
   ABI, metadata, hardware database, IPC and worker isolation. Record
   exact artifact hashes, test counts, skipped cases and failures.
8. Test the candidate on the secondary computer first. Cover enrollment,
   positive/negative verification and identification, both approved
   engines and existing-template compatibility, PAM and password fallback,
   hotplug, power states supported by the host, update, uninstall and
   purge in an authorized test environment. Keep the primary installation
   untouched until candidate acceptance. Record specimen count and any
   untested combinations rather than claiming universal compatibility.
9. Review all failures, security implications and migration/rollback
   behavior. Promote only an accepted candidate via the documented
   release procedure. Preserve the previous working release; do not
   bypass installer checks or overwrite distribution-owned libraries.
10. Update TESTING.md, PHYSICAL_VALIDATION.md, CHANGELOG.md, the build
    environment and release metadata. Keep historical results separate
    from results obtained with the new exact binaries.

## 6. General core changes and upstream submission

The five existing general changes must remain separable from FT105:

- Release the GUsb device after a failed OPEN.
- Roll back OPEN on cancellation before successful completion delivery.
- Correct deferred suspend completion and suspended-state tracking.
- Reject opening a removed device.
- Provide opt-in idle resume without changing default driver behavior.

Before submission, check the current upstream implementation and existing
issues/merge requests. Develop minimal independent changes and targeted
regression tests for the still-needed fixes. Review effects on unrelated
drivers. Follow current upstream contribution requirements at that time.
Do not submit proprietary engines, captured biometric material, local
configuration or an unrelated combined FT105/FT9201 implementation.

The planned order remains independent FT9201 completion and validation,
combined driver integration and validation, then upstream review of the
general changes. A shared loader or IPC layer is a separate engineering
change requiring its own compatibility and security review.

## 7. Scope and unresolved work

No version negotiation or upstream rebase was implemented or executed
for this document. The next upstream revision has not been selected.
The current security review targets, including PE bounds validation,
TLS initialization order and sensitive-memory cleanup, remain open.
The legacy IPC is not claimed to authenticate an arbitrary peer through
its H reply, and successful hardware tests are not a security audit.
