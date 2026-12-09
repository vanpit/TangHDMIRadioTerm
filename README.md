# SQ8MSX callsign display for Tang Nano 20K

This FPGA design reads a callsign frame from the board's onboard USB-UART
bridge at 3000000 baud and displays the callsign centered on the HDMI output.
The output is fixed at 1280x720, 60 Hz (16:9); the display must support this
mode. EDID-based mode selection is not used.

![Radio station with the SQ8MSX logo displayed on an HDMI screen](assets/radio-station-20261130.jpg)

The supplied logo is shown at 150x150 pixels at the top-right while a callsign
is set; in the cleared state it is centered at 600x600 pixels, preserving its
aspect ratio. The center and corner logos are stored separately at their
displayed 600x600 and 150x150 sizes. Callsigns use a 200% font scale when the
full text fits, and automatically return to 100% for long callsigns. The
frequency is shown below the callsign frame in blue by default (or a selected
color) at half the callsign's font
size, with a gap of half the frequency font's height below the frame.
An optional alert is centered above the frame with the same font size and gap;
its RGB color and half-second blinking can be configured independently, and
the alert can be cleared without removing the callsign or frequency.

LED0 (FPGA pin 15) indicates UART reception: it lights for 100 ms after each
valid UART byte and remains lit while bytes arrive less than 100 ms apart. It
does not indicate whether a complete protocol frame was accepted.

The lower panel can alternatively display an SDR waterfall backed by SDRAM.
The default remains the audio spectrum. The waterfall build is experimental:
its SDRAM pin timing is not fully constrained and this implementation has not
been verified on hardware. See
[`docs/waterfall-uart-protocol.md`](docs/waterfall-uart-protocol.md) and
[`docs/sdram-integration.md`](docs/sdram-integration.md).

## Renderer architecture

The HDMI renderer is split into dedicated modules composed by `video.v`:

- `video_timing.v` — pixel/line counters and raw sync decoding.
- `video_layout.v` — layout engine: computes every coordinate, size and font
  scale in a short registered pipeline outside the per-pixel path, and commits
  the results only during vertical blanking (or reset), so a frame never mixes
  two layouts. Layout changes therefore take effect at the next vblank, while
  text content and colors flow through the pixel pipeline live.
- `text_renderer.v` — glyph renderer used for the callsign, frequency and
  alert. Character index, glyph column and pixel phase are tracked
  with counters that start at the registered left edge, so the per-pixel path
  contains no division or modulo; only the addressed 8-bit character and color
  are fetched from the 128-bit buses, which are never carried through the
  pipeline.
- `spectrum_text_renderer.v` — one counter-based renderer and glyph decoder
  shared by the spectrum scale labels, filter names, filter values and SDRAM
  status.
  It selects one narrow character per pixel and keeps the existing two-cycle
  pixel classification latency.
- `spectrum_renderer.v` — spectrum and filter overlays. CONTOUR uses bright
  teal stripes; NOTCH, the spectrum trace and passband edges remain above it.
- `box_renderer.v` — the rounded callsign frame, from per-line vertical
  decode and mirrored horizontal counters.
- `logo_renderer.v` — the RLE logo decoder with double line buffering and the
  palette, unchanged in operation.
- `tmds.v` — two-stage TMDS encoder: the transition-minimized word and its
  disparity are registered before the disparity decision, removing the
  design's critical path. All lanes are delayed equally, so the output is
  only shifted by one pixel clock.

`video.v` carries a `PIPELINE_DELAY` parameter (default and minimum 11) that
sets the total latency from the x/y counters to the registered
hsync/vsync/active/rgb outputs; all branch delay lines derive from it.

## Build

Use the installed Gowin Designer V1.9.11.03 or newer and run:

```powershell
.\build.ps1
```

The script uses `gw_sh.exe` from
`C:\Gowin\Gowin_V1.9.11.03_Education_x64`. A different Gowin IDE location can
be selected with `.\build.ps1 -GowinIde 'C:\path\to\Gowin_V1.9...'`.

The bitstream is written to `build\radio_callsign.fs`. The project includes
pre-generated `logo.mem`, `logo_size.vh` and `palette.mem`; regenerate both logo
sizes and their shared 64-color palette from the PNG with Pillow if needed:

```powershell
python .\generate_logo.py 'C:\path\to\SQ8MSX_round_logo_QRZ.png'
```

The build and simulation scripts use Python to derive ROM bank files in
`build` from `logo.mem`; run `python .\prepare_logo_rom.py` first when building
the Gowin project or invoking simulations directly. Logos larger than 36864
words use the original single-ROM implementation.

With Pillow installed, test the logo generator using:

```powershell
python -m unittest test_generate_logo
```

## SRAM programming

Connect the Tang Nano 20K over its JTAG USB connection. With openFPGALoader and
its compatible USB driver available on `PATH`:

```powershell
.\program-sram.ps1
```

The script uses `--write-sram` only. The bitstream is lost when the board is
powered off; flash is not written. The onboard UART serial port is separate
from the JTAG programming interface.

If openFPGALoader is unavailable, the installed Gowin programmer can be used
with its SRAM-only operation (index 2). First scan for the board's cable and
location, then pass both explicitly:

```powershell
& 'C:\path\to\programmer_cli.exe' --scan-cables F
.\program-sram.ps1 -ProgrammerCli 'C:\path\to\programmer_cli.exe' `
  -CableIndex 4 -Location 12345
```

## Flash programming

Flash programming replaces the existing FPGA image. With openFPGALoader:

```powershell
openFPGALoader -b tangnano20k --write-flash build\radio_callsign.fs
```

Alternatively, after scanning for the board's cable and location as above, use
Gowin Programmer's external flash erase, program and verify operation:

```powershell
& 'C:\path\to\programmer_cli.exe' --cable-index 4 --location 12345 `
  --device GW2AR-18C --operation_index 9 --fsFile build\radio_callsign.fs
```

The programmed image is retained across power cycles.

The board UART RX is FPGA pin 70 and TX is pin 69 (through the onboard bridge).
Use the serial port exposed by the board, configure 3000000 baud, 8 data bits,
no parity, 1 stop bit, no flow control, and exchange protocol frames described in
[`docs/protocol.md`](docs/protocol.md).

The firmware baud rate is controlled by the `UART_BAUD` parameter in `top.v`;
set it to `115200` to build a legacy-speed image.

## Spectrum test tool

Install pyserial if needed, then select one independent hardware test:

```powershell
python -m pip install pyserial
python .\tools\spectrum_test.py COM12 --test A
python .\tools\spectrum_test.py COM12 --test B --duration 10
python .\tools\spectrum_test.py COM12 --test C
python .\tools\spectrum_test.py COM12 --test D --mode single
python .\tools\spectrum_test.py COM12 --test E --mode moving --fps 30 --duration 10
python .\tools\spectrum_test.py COM12 --test F --duration 12
```

The script uses 3000000 baud, 8N1, no flow control, prepares the required
screen state, and reports transmitted ASCII frames and binary packet counts.
Test definitions and protocol details are in [`docs/protocol.md`](docs/protocol.md).

## Simulation

With Icarus Verilog installed:

```powershell
.\simulate.ps1
```

The final implementation audit and Gowin/STA results are documented in
[`docs/final-architecture-audit.md`](docs/final-architecture-audit.md),
[`docs/clock-cdc-audit.md`](docs/clock-cdc-audit.md), and
[`docs/video-pipeline-refactoring.md`](docs/video-pipeline-refactoring.md).
