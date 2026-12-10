# UART protocol

The SDR waterfall extension and host implementation are documented in
[waterfall-uart-protocol.md](waterfall-uart-protocol.md).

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
| Command | 1 byte | `0x01` = set callsign; `0x02` = set frequency; `0x03` = clear entries; `0x04` = get device ID; `0x05` = set callsign colors; `0x06` = set frequency color; `0x07` = set alert; `0x08` = set alert style; `0x09` = clear alert; `0x14` = CLEAR_ALL; `0x84` = device ID response |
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
- **`0x14` — CLEAR_ALL:** length must be `0`. Restores the empty startup
  screen, retaining the logo and background. It clears callsign, frequency,
  alert, status-panel objects including headings, audio spectrum, RF
  waterfall history, and dynamic scales and markers. Display settings return
  to their startup defaults. The operation is idempotent and uses vertical
  blanking and the existing internal domain acknowledgements; it is not
  instantaneous. A panel update already being validated or awaiting
  publication cannot restore the panel after the clear finishes. Panel frames
  received while the clear is in progress are discarded. No UART ACK is sent.
  To populate the screen again, send new settings and data after allowing
  time for the clear to complete.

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

## Spectrum binary extension

Spectrum support is disabled at startup. It uses the existing UART at
3000000 baud and the existing ASCII frame format remains unchanged.

### Binary framing

Binary packets use `0x00` delimiters and COBS:

```text
0x00 COBS(encoded_packet) 0x00
```

An empty or extra delimiter is ignored. A zero byte starts binary mode only
when the ASCII parser is idle; zero bytes inside an active A5 command are
treated as payload or CRC data. The firmware returns to ASCII mode after the
closing delimiter. An incomplete ASCII or binary frame is discarded after
100 ms without another received byte.

The packet before COBS encoding is:

| Field | Size | Byte order |
|---|---:|---|
| Version | 1 | 0x01 |
| Type | 1 | 0x01 for spectrum |
| Payload length | 2 | little-endian |
| Sequence | 2 | little-endian |
| Payload | 1024 | amplitude 0..255 |
| CRC16 | 2 | little-endian |

The CRC is CRC-16/CCITT-FALSE (`0x1021`, initial `0xFFFF`, no reflection,
final XOR 0) over Version through Payload. `"123456789"` yields `0x29B1`.
Unknown versions, packet types, lengths and CRC failures are ignored.

The 1024 amplitudes are in ascending frequency order. A 0 value is the lower
edge of the graph and 255 is the upper edge.

### Spectrum ASCII commands

Spectrum commands use the existing A5/CRC-8 command framing. Commands are:

| Command | Length | Payload |
|---|---:|---|
| 0x0A spectrum enable | 1 | 0 disabled, 1 enabled |
| 0x0B frequency range | 4 | low uint16 LE, high uint16 LE |
| 0x0C passband | 5 | enabled; left uint16 LE; right uint16 LE |
| 0x0D notch | 5 | enabled; position uint16 LE; width/right uint16 LE |
| 0x0E contour | 5 | enabled; position uint16 LE; width uint16 LE |
| 0x0F filter text | 68 | four blocks: `[length][16 chars]` for WIDTH, SHIFT, NOTCH and CONTOUR |

Payload lengths are exact. Invalid or out-of-range text is safely padded.
Spectrum parameters are committed by the next vertical blanking layout
refresh. The recommended update sequence is range, passband, notch, contour,
filter text, then spectrum-enable command. Spectrum visibility is committed
only in normal radio mode (a non-empty callsign); it is forced off on the
logo screen regardless of the requested spectrum-enable state. It is disabled
after FPGA reset until a valid `0x0A` command enables it.
The frequency axis is currently fixed at **0–4000 Hz**; command `0x0B` is
accepted for protocol compatibility but does not change the rendered scale.

## Hardware test script

The test script opens the selected COM port at fixed 3000000 baud, 8N1, with
no flow control. Each test prepares the state it needs and can be run without
FTX1Control. The script logs ASCII frame bytes, successful binary packet
counts, and UART write errors.

From the repository root in PowerShell, run one test at a time:

```powershell
python .\tools\spectrum_test.py COM12 --test A
python .\tools\spectrum_test.py COM12 --test B --duration 10
python .\tools\spectrum_test.py COM12 --test C
python .\tools\spectrum_test.py COM12 --test D --mode single
python .\tools\spectrum_test.py COM12 --test E --mode moving --fps 30 --duration 10
python .\tools\spectrum_test.py COM12 --test F --duration 12
```

- **A:** Sends the existing callsign, frequency and alert ASCII commands only.
- **B:** Shows the normal radio screen and repeatedly toggles spectrum
  visibility; sends no binary packets. When enabled with no spectrum packet,
  the graph background/grid, frequency scale and filter labels should be
  visible.
- **C:** Sends passband, NOTCH, CONTOUR and filter text settings over ASCII
  only, then leaves the normal screen and spectrum section enabled.
- **D:** Configures the normal screen and sends exactly one valid binary
  spectrum packet.
- **E:** Streams animated frames (30 FPS by default) and updates frequency
  and alert text about once per second. `--fps` and `--duration` can change
  the stream rate and run time.
- **F:** Checks normal/logo modes with spectrum requested on and off. No
  spectrum section should appear on either logo phase.

`--mode` chooses a distinctive payload shape (`single`, `peaks`, `moving`,
`ssb`, `notch`, or `zero`) for tests D and E. These commands exercise the
UART path; visual correctness still requires checking the physical display.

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

Clear all dynamic display content:

```text
A5 01 14 00 68
```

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
