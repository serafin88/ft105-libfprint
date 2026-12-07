# FT105 Public Validation Evidence

Prepared: December 7, 2026.

## Source identity

Public validation baseline:

    10243c066ce98f9b8e11be083776e197fb141b7d

See [VALIDATION_SUMMARY.json](../VALIDATION_SUMMARY.json)
for production source hashes, release artifact identities
and the overall validation scope.

These reports contain historical maintainer validation
results. They are not independent audit test results.

No tests were rerun when preparing this directory.

## Published reports

| Report | Result | Publication format |
|--------|--------|--------------------|
| installer-fixtures.json | 157/157 PASS | Original |
| synthetic-image.json | 54/54 PASS | Original |
| meson-regression.json | 29/29 PASS | Sanitized |

The three validation categories are separate and must
not be aggregated into a single test count.

## Original report identities

Original installer fixture report SHA256:

    66bb35f841c568e5ee973d2d4e00eb4e7bca2951ef259a56842dd13326dcf8ae

Original synthetic image report SHA256:

    0965d8a7861a749a1d711f55bbab7c0dfb4991a9188e0c1444b63557edd69918

Original Meson JSON Lines report SHA256:

    044dea2ce96c66dc2427332b5178ab99bd0ec06cf80e8e7427f2b3053ad7506f

## Sanitization policy

The installer and synthetic image reports are preserved
byte-for-byte, subject to final publication review.

The public Meson report is derived from the original
JSON Lines report using an explicit field allowlist.

Retained per-test fields:

- Test name.
- Result.
- Return code.
- Duration in seconds.

Excluded fields:

- Command lines and local paths.
- Environment variables.
- Start times.
- Standard output.
- Standard error.

The original Meson report remains in private storage.

The public derivative has its own SHA256 identity.
It is not a byte-identical copy of the original report.

## Verification

From this directory:

    sha256sum --strict -c SHA256SUMS

The manifest identifies the public evidence files,
including this README, but excludes itself.

Checksums establish file integrity against the
manifest. They do not prove successful test execution
or authenticate the publisher.

## Limitations

These reports do not establish:

- Independent runtime verification.
- Statistical biometric accuracy.
- Comprehensive security assurance.
- Clean-system build reproducibility.
- Support for untested hardware or distributions.

Raw diagnostic logs and original installer input-run
reports are not included in this directory.

See [TESTING.md](../TESTING.md),
[PHYSICAL_VALIDATION.md](../PHYSICAL_VALIDATION.md)
and [AUDIT_RESOLUTION.md](../AUDIT_RESOLUTION.md)
for additional evidence and limitations.
