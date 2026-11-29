# UART protocol

## Serial settings and wiring

- Baud rate: **115200**
- Format: **8 data bits, no parity, 1 stop bit (8N1)**
- Logic: 3.3 V TTL via the Tang Nano 20K onboard USB-UART bridge
- Host opens the board's UART COM port; its TX signal reaches FPGA pin 70
- On the connected board in this setup, the UART endpoint is **COM12**
- Do not use the JTAG interface as the data UART

## Frame format

All multibyte fields are sent in the order shown. One UART byte carries each
field:

| Field | Size | Value |
|---|---:|---|
| SOF | 1 byte | `0xA5` |
| Version | 1 byte | `0x01` |
| Command | 1 byte | `0x01` = set callsign; `0x02` = set frequency; `0x03` = clear entries |
| Length | 1 byte | Payload size: 1 through 16 for set commands; 0 for clear |
| Payload | Length bytes | Command-specific ASCII string, without a NUL terminator; absent for clear |
| CRC-8 | 1 byte | CRC over Version through the last payload byte |

The receiver ignores unsupported versions/commands, invalid lengths,
invalid characters, and frames with an invalid CRC. A valid update replaces
only the value for its command; callsign and frequency can be sent separately.
The clear command removes both values. On startup, both values are empty.
Strings are right-padded with spaces in their internal display buffers.

### Commands

- **`0x01` — set callsign:** 1-16 uppercase ASCII characters from `A-Z`,
  `0-9`, `/`, and `-`. The callsign is rendered in the centered rounded frame.
- **`0x02` — set frequency:** 1-16 ASCII characters from `A-Z`, `a-z`,
  `0-9`, `.`, `,`, `+`, `-`, `/`, and space. The frequency is rendered in blue,
  centered below the callsign frame, without a separate frame. Its font is
  half the callsign font size (including when a long callsign uses the smaller
  fit-to-screen size).
- **`0x03` — clear entries:** length must be `0`; no payload is sent. A valid
  command clears both callsign and frequency. While the entries are empty,
  the 240x240 source logo is displayed at 480x480 pixels, centered on the
  screen instead of in the top-right corner. This is four times the corner
  rendering size and preserves the logo's aspect ratio. The application starts
  in this empty state.

Use the conventional decimal point and unit text directly in the payload, for
example `144.300 MHz`. The display has glyphs for digits, letters, and common
frequency punctuation.

### CRC definition

- Width: 8 bits
- Polynomial: `0x07` (`x^8 + x^2 + x + 1`)
- Initial value: `0x00`
- Input and output reflection: disabled
- Final XOR: `0x00`
- Process each byte most-significant bit first

The SOF byte is not included in the CRC. Version, command, length, and payload
are included.

## Example

This frame sets the callsign to `SQ8MSX`:

```text
A5 01 01 06 53 51 38 4D 53 58 47
```

`1F` is the CRC-8 for `01 01 06 53 51 38 4D 53 58`.

The framing reserves the version and command fields so that new commands can
be added without changing UART transport or callsign message handling.

This frame sets the frequency to `144.300 MHz` without changing the callsign:

```text
A5 01 02 0B 31 34 34 2E 33 30 30 20 4D 68 7A 29
```

`29` is the CRC-8 for `01 02 0B 31 34 34 2E 33 30 30 20 4D 68 7A`.

This frame clears both entries and returns the display to the centered-logo
state:

```text
A5 01 03 00 54
```

`54` is the CRC-8 for `01 03 00`.
