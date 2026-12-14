# FT105 USB Protocol and Image Processing

Production implementation baseline: FT105 v1.0.0
Applicable source release: FT105 v1.0.2
Documented: December 7, 2026
Release applicability updated: December 14, 2026

The v1.0.1 and v1.0.2 source maintenance releases do not
modify the FT105 USB protocol, sensor initialization,
calibration, capture or image processing.

The documented production behavior remains that
of the validated v1.0.0 implementation.

## 1. Scope

This document describes the USB protocol and image
processing implemented by the production FT105 driver.

It records the behavior of the validated implementation,
not a complete official Microarray protocol specification.

Unknown command semantics must not be presented as
manufacturer-confirmed information.

Primary implementation references:

    src/ft105.c
    src/ma_context.c
    src/ma_image.c
    src/ma_sensor.h
    src/ma_capture.h
    src/ma_image.h

## 2. USB transport

| Property | Value |
|----------|-------|
| Vendor ID | 0x3274 |
| Product ID | 0x8002 |
| Fingerprint interface | 2 |
| Bulk OUT endpoint | 0x03 |
| Bulk IN endpoint | 0x83 |
| Normal transfer timeout | 1000 ms |
| Calibration read timeout | 2000 ms |
| Image read timeout | 2000 ms |

Interfaces 0 and 1 belong to HID functions.

Only interface 2 is claimed by the fingerprint driver.

The production implementation uses asynchronous
libfprint USB transfers.

The driver must not detach the HID interfaces or
perform an unnecessary whole-device USB reset.

## 3. Standard command format

Most sensor commands use a nine-byte packet:

    00 00 02 00 00 00 02 CC AA

CC is the command byte.
AA is the argument byte.

The normal response length is two bytes.

The complete meaning of every header and response
field has not been established.

All packet examples in this document use hexadecimal
notation unless explicitly stated otherwise.

The implementation requires complete USB transfers.

A partial response must not be processed as a valid
command response or sensor image.

## 4. Initialization state machine

The initialization state machine consists of:

    INITIALIZE_PREPARE
    INITIALIZE_SEND
    INITIALIZE_READ
    INITIALIZE_PROCESS

Each initialization step prepares a packet, performs
the necessary USB transfers and processes the response.

The following sequence is authoritative for the
v1.0.0 production implementation.

| Step | Operation | Command | Argument |
|------|-----------|---------|----------|
| 1 | Initialization command | 8c | 00 |
| 2 | Wait until ready | 00 | 00 |
| 3 | Check chip ID | 04 | 00 |
| 4 | Read calibration | Special packet | - |
| 5 | Initialization command | 8c | 00 |
| 6 | Wait until ready | 00 | 00 |
| 7 | Check chip ID | 04 | 00 |
| 8 | Initialization command | 88 | 00 |
| 9 | Wait until ready | 00 | 00 |
| 10 | Sensor configuration | 10 | f0 |
| 11 | Set gain | 14 | calibration[1] |
| 12 | Upload configuration table | Special packet | - |
| 13 | Sensor configuration | 20 | 10 |
| 14 | Sensor configuration | 28 | 3f |
| 15 | Calibration parameter | 18 | calibration[3] |
| 16 | Sensor configuration | 30 | 00 |
| 17 | Sensor configuration | 38 | 01 |
| 18 | Sensor configuration | 34 | 59 |
| 19 | Commit software context | No USB transfer | - |

The operation descriptions reflect their use in the
driver. They do not establish the complete internal
meaning of the corresponding hardware registers.

### Ready polling

The first byte of the two-byte response must be:

    0x41 or 0x45

The driver inserts a 1 ms delay before each ready poll.

A maximum of 20 attempts is permitted per polling step.

The total elapsed time also depends on USB transfer
duration and event-loop scheduling.

### Chip identification

The first response byte must be:

    0x58

An unexpected chip ID causes initialization failure.

The USB product ID alone is not sufficient justification
for accepting an incompatible sensor.

## 5. Calibration acquisition

The calibration request is a special five-byte packet:

    02 00 00 26 a8

Expected response size:

    9896 bytes (0x26a8)

Known fields used by the production implementation:

| Offset | Size | Meaning |
|--------|------|---------|
| 0 | 1 | Expected chip marker 0x58 |
| 1 | 1 | Capture gain |
| 3 | 1 | Argument for command 0x18 |
| 4 | 88 | Sensor configuration table |
| 100 | 9790 | Packed reference pixels |
| 9892 | 4 | Stored calibration checksum |

Other fields are not fully documented.

Calibration must be validated before its parameters
or reference pixels are accepted.

### Calibration checksum

The implementation calculates an eight-bit CRC using:

    Initial value: 0
    Reflected polynomial: 0x8c
    Input range: bytes 0 through 9891

For every input byte:

    crc ^= byte

    repeat eight times:
        if crc & 1:
            crc = (crc >> 1) ^ 0x8c
        else:
            crc >>= 1

The final four calibration bytes are interpreted as
one unsigned little-endian 32-bit value.

The calculated CRC must equal this stored value.

The comparison must not be reduced to checking only
the lowest stored byte.

Invalid length, chip marker or CRC causes failure.

## 6. Sensor configuration table

The configuration table is transmitted as a 97-byte
bulk OUT packet.

The first eight bytes are:

    00 00 5a 00 00 00 00 78

They are followed by 88 bytes copied from calibration
offsets 4 through 91.

The final byte, at offset 96, is:

    ff

The production implementation does not read a response
for this packet.

This operation is part of normal sensor initialization.

It must not be confused with rewriting persistent
factory calibration data.

The complete hardware semantics of this packet have
not been independently established.

## 7. Reference image decoding

The calibration response contains a packed reference
image with the following geometry:

    Width: 88 pixels
    Height: 89 pixels
    Pixel count: 7832

Reference decoding begins at byte offset 100.

The decoder processes five-byte groups until offset
9890, exclusive.

Each group contains four ten-bit reference values:

    Input: a, b, c, d, e

    p0 = a | ((e & 0x03) << 8)
    p1 = b | ((e & 0x0c) << 6)
    p2 = c | ((e & 0x30) << 4)
    p3 = d | ((e & 0xc0) << 2)

The decoded reference must contain exactly 7832 pixels.

Every reference value must be within 0..1023 before
the capture context is committed.

The reference image is calibration material, not an
enrolled fingerprint template.

## 8. Frame acquisition sequence

Every frame acquisition executes this sequence:

| Step | Operation | Value |
|------|-----------|-------|
| 1 | Set capture gain | Command 14, calibrated gain |
| 2 | Read response | 2 bytes |
| 3 | Configure capture | Command 28, argument 3f |
| 4 | Read response | 2 bytes |
| 5 | Trigger capture | Command 50, argument 00 |
| 6 | Read response | 2 bytes |
| 7 | Wait | 100 ms |
| 8 | Request image | Special nine-byte packet |
| 9 | Read image | 12690 bytes |
| 10 | Decode and process | Software operation |

The image request packet is:

    00 00 02 00 00 31 92 74 00

Expected image response size:

    12690 bytes (0x3192)

The driver repeats frame acquisition while waiting
for stable finger placement or removal.

## 9. Raw image layout

The raw frame contains packed sensor pixels and
additional bytes not used by the production decoder.

    Raw frame size: 12690 bytes
    Decoded width: 88 pixels
    Decoded height: 89 pixels
    Row stride: 141 bytes
    First decoded row offset: 147 bytes

For row y:

    start = 147 + y * 141

Each row contains 44 groups of three bytes.

Each group produces two twelve-bit pixels:

    Input: a, b, c

    p0 = (a << 4) | (c >> 4)
    p1 = (b << 4) | (c & 0x0f)

Only 132 bytes of each row are decoded as pixels.

The decoder must produce exactly 7832 values.

The valid decoded sensor range is 0..4095.

The complete meaning of the ignored frame bytes
has not been established.

## 10. Finger detection

Finger detection compares the decoded current frame
against the calibration reference.

The first row contains 88 pixels and is used to
calculate an adaptive threshold:

    total = sum(current[i] - reference[i])
            for i = 0..87

    limit = total / 88 + 64

Division follows the integer behavior of the C
implementation.

The remaining 7744 pixels are examined.

A pixel contributes to the detection count when:

    current[i] - reference[i] > limit

The production detection criterion is:

    count * 100 >= 201344

This corresponds to at least 2014 pixels, approximately
26 percent of the evaluated image area.

This is a finger-presence threshold, not a biometric
matching or authentication threshold.

### Stable detection

Finger placement requires three consecutive frames
with finger presence detected.

Finger removal requires two consecutive frames
without finger presence.

An unexpected detection result resets the consecutive
frame counter.

The driver inserts a 50 ms delay before the next
frame acquisition when additional detection frames
are required.

The capture phase has a 30-second monotonic deadline.

When confirmed finger removal transitions to waiting
for placement, a new 30-second deadline is established.

## 11. Image processing

The engine receives an eight-bit grayscale image:

    Width: 88 pixels
    Height: 88 pixels
    Size: 7744 bytes

The production processing pipeline is:

    Decoded current frame and reference
                    |
          Skip first sensor row
                    |
         Nonlinear transformation
                    |
          Column stripe removal
                    |
          Block statistics and mask
                    |
        Local contrast range selection
                    |
          Normalize to 0..255
                    |
             Engine image

### Nonlinear transformation

For each processed pixel:

    a = 1024 - current
    b = 1024 - reference

If either value is nonpositive, the intermediate
output is zero.

Otherwise the implementation calculates:

    numerator = wrap32((b - a) * 2097152)
    value = numerator / (a * b)

Positive values above 32767 are clamped.

The result is converted with explicit signed 16-bit
wrapping behavior.

### Column stripe removal

The implementation computes the sum of each column.

Column sums are smoothed using three iterations.

Interior columns use weights 1, 2, 1 divided by 4.

Boundary columns use the average of two neighbors.

The stripe correction for each column is:

    correction = (original_sum - smoothed_sum) / 88

This correction is subtracted from the corresponding
intermediate pixels.

The exact signed arithmetic is significant.

### Block statistics

The 88 x 88 image is divided into 121 blocks,
arranged as an 11 x 11 grid.

Each block contains 8 x 8 pixels.

For each block the implementation computes:

- Mean intermediate pixel value.
- Scaled absolute deviation.
- A mask derived from current/reference differences.

The block mean uses floor division by 64.

The deviation is the sum of absolute differences
from the block mean, using floor division by 32.

The mask is set when:

    difference <= threshold * 64

Important compatibility detail:

The nonlinear transformation skips the first sensor row,
but the block mask uses the original current/reference
indices without adding an 88-pixel offset.

Do not silently change this indexing behavior.

Any proposed correction requires separate image
compatibility and physical biometric validation.

### Contrast range

The implementation examines block coordinates
1 through 7 on both axes.

A candidate block is used only when its complete
3 x 3 neighborhood is unmasked.

The global normalization bounds are derived from
the selected block means and deviations.

If the resulting upper bound is not greater than
the lower bound, the output is set to zero.

### Final normalization

The implementation uses signed fixed-width arithmetic
to normalize intermediate values to the range 0..255.

The relevant constants are 65536 and 256.

Exact wrapping, division order and floor-division
behavior must be preserved during refactoring.

The C implementation in ma_image.c is authoritative.

A uniform output image is rejected by ma_context.c
as MA_CAPTURE_BAD_IMAGE.

## 12. Cancellation and transaction boundaries

The production initialization and capture USB transfers
are submitted with bounded timeouts and without direct
per-transfer cancellables.

Cancellation is checked at defined transaction or
frame boundaries.

The capture state machine checks cancellation before
starting a frame and before processing its result.

Completion callbacks also check the operation's
cancellation state.

A failed or cancelled capture must not deliver a
successful fingerprint image.

Do not introduce mid-transaction cancellation without
considering the sensor's command/response state.

## 13. Recovery and lifecycle

A USB communication error or short transfer invalidates
the capture context.

The context's current frame is cleared on invalidation.

Before another capture operation, the driver can close
the old software contexts and run asynchronous
initialization again.

Suspend and resume also invalidate capture state.

USB runtime autosuspend is intentionally disabled
for this driver through its hardware database exclusion.

See ARCHITECTURE.md for the higher-level lifecycle.

## 14. Maintenance rules

Preserve the following unless separate experiments
justify a change:

- USB interface ownership.
- Initialization command order.
- Calibration validation.
- Exact transfer lengths.
- Reference and raw frame packing.
- Image processing arithmetic.
- Block mask indexing.
- Stable finger placement and removal detection.
- Transaction-boundary cancellation.
- Recovery after communication failure.

Image processing changes may affect compatibility with
existing enrollment templates even when the USB
transport remains fully functional.

Do not interpret the successful decoding of an image
as proof of successful or reliable biometric matching.

## 15. Remaining uncertainties

The production implementation does not establish:

- Complete manufacturer-defined command semantics.
- Meaning of every calibration field.
- Meaning of all ignored raw frame bytes.
- Behavior of undocumented commands.
- Compatibility with other Microarray sensors.
- Compatibility with untested hardware revisions.

Further protocol experiments must use a separate
development environment and preserve the validated
production baseline.

## 16. Privacy and validation

Raw frames, reference captures and processed fingerprint
images must not be included in public diagnostic logs.

Never publish enrolled fingerprint templates or
biometric USB and IPC captures.

Use synthetic or explicitly non-sensitive test data
for public regression fixtures.

Physical validation results and limitations are
documented in TESTING.md.

The proprietary matching engine is documented
separately in ENGINE.md.
