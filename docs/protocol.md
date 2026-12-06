# UART protocol

## Serial settings and wiring

- Baud rate: **3000000**
- Format: **8 data bits, no parity, 1 stop bit (8N1)**
- Flow control: **none**
- Logic: 3.3 V TTL via the Tang Nano 20K onboard USB-UART bridge
- Host opens the board's UART COM port; its TX signal reaches FPGA pin 70
- FPGA TX on pin 69 reaches the host's RX through the same USB-UART bridge
- On the connected board in this setup, the UART endpoint is **COM12**
- Do not use the JTAG interface as the data UART

## Frame format

All multibyte fields are sent in the order shown. One UART byte carries each
field:

| Field | Size | Value |
|---|---:|---|
| SOF | 1 byte | `0xA5` |
| Version | 1 byte | `0x01` |
| Command | 1 byte | `0x01` = set callsign; `0x02` = set frequency; `0x03` = clear entries; `0x04` = get device ID; `0x05` = set callsign colors; `0x06` = set frequency color; `0x07` = set alert; `0x08` = set alert style; `0x09` = clear alert; `0x84` = device ID response |
| Length | 1 byte | 1 through 16 for callsign, frequency, alert and callsign colors; 3 for frequency color; 4 for alert style; 0 for clear, clear alert and get device ID; 20 for the device ID response |
| Payload | Length bytes | Command-specific data: ASCII text for callsign, frequency, alert and device ID; binary bytes for color and style commands; absent for clear, clear alert and get device ID |
| CRC-8 | 1 byte | CRC over Version through the last payload byte |

The receiver ignores unsupported versions/commands, invalid lengths,
invalid characters, and frames with an invalid CRC. A valid update replaces
only the value for its command; callsign, frequency and alert can be sent separately.
The clear command removes all three values. On startup, all three values are empty.
Strings are right-padded with spaces in their internal display buffers.

### Commands

- **`0x01` — set callsign:** 1-16 uppercase ASCII characters from `A-Z`,
  `0-9`, `/`, and `-`. The callsign is rendered in the centered rounded frame.
  Every accepted callsign command resets all callsign character colors to white,
  even if the callsign is unchanged.
- **`0x02` — set frequency:** 1-16 ASCII characters from `A-Z`, `a-z`,
  `0-9`, `.`, `,`, `+`, `-`, `/`, and space. The frequency is rendered in its
  selected color (blue by default),
  centered below the callsign frame, without a separate frame. Its font is
  half the callsign font size (including when a long callsign uses the smaller
  fit-to-screen size).
- **`0x03` — clear entries:** length must be `0`; no payload is sent. A valid
  command clears callsign, frequency and alert. While the callsign is empty,
  the 600x600 logo is displayed at its native size, centered on the
  screen instead of in the top-right corner. This is four times the corner
  rendering size and preserves the logo's aspect ratio. The application starts
  in this empty state.
- **`0x04` — get device ID:** length must be `0`. A valid request produces
  one response with command `0x84` and the 20-byte ASCII payload
  `TANG-HDMI-RADIO-TERM` (no NUL). This identifies this project, not an
  individual physical board; it is not an authentication mechanism.
  The FPGA sends no reply to invalid requests or to the other commands.
  The host must wait for the complete response before sending another
  identification request. Requests received while a response is being sent
  are ignored, not queued. The host should use a timeout and retry if needed.
  Other commands can still be received while the response is being transmitted.
- **`0x05` — set callsign colors:** send after the callsign. The payload
  contains one binary color byte per displayed callsign character, in order,
  including `/` and `-`. Its length must exactly equal the current callsign
  length (1-16); a frame received without a callsign or with a different
  length is ignored completely. A bad CRC also leaves all colors unchanged.
  Every byte is an RGB332 color code: bits 7-5 red, 4-2 green, 1-0 blue.
  The components are expanded to 8 bits by repeating their bits (red/green:
  `abcabcab`, blue: `abababab`). Examples: `FF` white, `E0` red, `1C` green,
  `03` blue, `00` black. All 256 byte values are valid, including `A5`.
  Initial and cleared colors are white. Updating the frequency does not alter
  callsign colors, and this command does not change the frequency color.
- **`0x06` — set frequency color:** length must be exactly `3`. The payload
  contains three binary bytes, `R G B`, with 8 bits per component (RGB888).
  One color applies to the entire frequency text. Any byte value is valid,
  including `A5`. A wrong length, version, or CRC leaves the color unchanged.
  The default is `40 80 FF`, the original blue. This command can be sent before
  or after the frequency; setting a frequency or callsign does not reset its
  color. Clearing entries resets the frequency color to the default. This
  command does not affect the callsign or its colors.
- **`0x07` — set alert:** 1-16 ASCII characters using the same character set
  and glyphs as the frequency. The text is centered above the callsign frame
  at the same font size and gap as the frequency below it. The default color
  is red (`FF 00 00`), with blinking disabled. Updating the text preserves the
  alert style and restarts the visible phase.
- **`0x08` — set alert style:** exactly four binary bytes `R G B blink`.
  The first three are RGB888; `blink` must be `00` (steady) or `01` (blinking).
  Other values, incorrect lengths and bad CRCs leave both settings unchanged.
  The style can be set before or after the text. When blinking, the alert
  starts visible, then alternates 0.5 seconds visible and 0.5 seconds hidden;
  visibility changes are applied during vertical blanking. Setting the style
  restarts the visible phase. Clearing all entries restores the default style.
- **`0x09` — clear alert:** length must be `0`. Clears only the alert text,
  leaving its style, callsign, frequency and their colors unchanged.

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
A5 01 01 06 53 51 38 4D 53 58 1F
```

`1F` is the CRC-8 for `01 01 06 53 51 38 4D 53 58`.

The framing reserves the version and command fields so that new commands can
be added without changing UART transport or callsign message handling.

This frame sets the frequency to `144.300 MHz` without changing the callsign:

```text
A5 01 02 0B 31 34 34 2E 33 30 30 20 4D 68 7A 29
```

`29` is the CRC-8 for `01 02 0B 31 34 34 2E 33 30 30 20 4D 68 7A`.

This frame sets the entire frequency text to red (`FF 00 00`):

```text
A5 01 06 03 FF 00 00 73
```

`73` is the CRC-8 for `01 06 03 FF 00 00`.

After setting `SQ8MSX`, this frame gives its six characters red, green, blue,
white, RGB332 `A5`, and black, respectively:

```text
A5 01 05 06 E0 1C 03 FF A5 00 A7
```

`A7` is the CRC-8 for `01 05 06 E0 1C 03 FF A5 00`.

Set a blinking red alert and then clear only its text:

```text
A5 01 07 05 41 4C 45 52 54 9F
A5 01 08 04 FF 00 00 01 C9
A5 01 09 00 D6
```

This frame clears all entries and returns the display to the centered-logo
state:

```text
A5 01 03 00 54
```

`54` is the CRC-8 for `01 03 00`.

Request the device ID:

```text
A5 01 04 00 3F
```

The FPGA responds:

```text
A5 01 84 14 54 41 4E 47 2D 48 44 4D 49 2D 52 41 44 49 4F 2D 54 45 52 4D D0
```

The host should validate SOF, version, response command, length, CRC, and
the exact payload before accepting the device. `3F` and `D0` are the CRCs of
the request and response respectively.
