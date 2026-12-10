# Status panel UART protocol

## Transport and packet

- UART: 3,000,000 baud, 8N1.
- Framing: `0x00 COBS(packet) 0x00`.
- CRC-16/CCITT-FALSE: polynomial `0x1021`, initial value `0xffff`; CRC bytes
  are little-endian. The CRC covers the decoded packet except the CRC itself.

| Offset | Bytes | Field |
|---:|---:|---|
| 0 | 1 | Protocol version `0x01` |
| 1 | 1 | Message type `0x20` |
| 2 | 2 | Payload length, little-endian |
| 4 | 2 | Sequence, little-endian |
| 6 | payload length | Panel payload |
| 6 + payload length | 2 | CRC16, little-endian |

The sequence is transported but is not used for ordering or acknowledgement.
The payload is exactly `4 + 27 * object_count` bytes, at most 436 bytes.
Invalid COBS termination, extra or missing decoded bytes, an invalid CRC or a
wrong version or type reject the frame.

## Payload

| Offset | Bytes | Field |
|---:|---:|---|
| 0 | 1 | Panel format version `0x01` |
| 1 | 1 | Global visibility, `0` or `1` |
| 2 | 1 | Object count, `0..16` |
| 3 | 1 | Reserved, must be `0` |
| 4 | 27 per object | Object records |

| Record offset | Bytes | Field |
|---:|---:|---|
| 0 | 1 | Unique object ID, `0..15` |
| 1 | 2 | X, little-endian, `0..1279` |
| 3 | 2 | Y, little-endian, `0..719` |
| 5 | 1 | Scale: `1`, `2`, `3`, `4`, `6`, or `8` |
| 6 | 3 | Red, green, blue |
| 9 | 1 | Flags: bit 0 is visible; all other bits must be zero |
| 10 | 1 | Text length, `0..16` |
| 11 | 16 | Text bytes, padded to 16 bytes |

Only the first `text length` bytes are displayed and must be printable ASCII
`0x20..0x7e`; padding is ignored. The 5x7 font defines uppercase A-Z,
digits, space and `/ - . , + : %`. Other printable characters, including
lowercase letters, are accepted but render as blank glyphs. Each character
occupies six columns, including a one-column space, and seven rows, scaled
by the object's scale.

Objects may be sent in any order. The receiver sorts them by X. Rectangles of
visible, nonempty objects must not overlap: each rectangle is
`[x, x + 6*scale*length) x [y, y + 7*scale)`, including inter-character
spacing. Touching edges are allowed, as are equal X coordinates on disjoint
rows. A configuration with overlapping rectangles is rejected. This rule
also applies when global visibility is off.

## Publication and pacing

Each accepted frame replaces the entire panel; objects omitted from a later
frame disappear. Zero objects clears the panel. The receiver writes only the
inactive bank, verifies the complete frame and checks overlap before requesting
publication. The pixel domain switches banks at vertical blank, then
acknowledges the switch internally. A request arriving too late to prepare
line zero is deferred to the next vertical blank. Invalid frames and other
message types cannot alter the active or pending bank.

Frames starting while validation/sorting or the internal acknowledgement is
pending are discarded, not queued. There is no UART acknowledgement or retry
protocol. Producers must pace updates conservatively and, if delivery matters,
periodically resend the latest full configuration. In particular, do not
assume that every frame in a burst was displayed.

The ASCII `CLEAR_ALL` command (`A5 01 14 00 68`) also clears the panel,
including headings. It is retained during validation and while a previous
bank switch awaits vertical blank. The clear is published after any outstanding
bank acknowledgement; panel frames arriving until it completes are discarded.

The registered layout clips the panel to the safe upper-left area, excluding
the central or corner logo and text alerts. Clipped characters retain their
original positions. See `tools/status_panel_test.py` for a frame producer and
the implementation report for validation and remaining timing limitations.
The test script first sets the callsign to `TEST` in every mode, including
panel clearing; this also resets the callsign character colors to white.
