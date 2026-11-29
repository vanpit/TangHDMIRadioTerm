# SQ8MSX callsign display for Tang Nano 20K

This FPGA design reads a callsign frame from the board's onboard USB-UART
bridge at 115200 baud and displays the callsign centered on the HDMI output.
The supplied logo is shown small at the top-right while a callsign is set; in
the cleared state it is centered at 480x480 pixels, preserving its aspect
ratio. Callsigns use a 200% font scale
when the full text fits, and automatically return to the original scale for
long callsigns. The frequency is shown in blue below the callsign frame at half
the callsign's font size. The existing EDID-based display mode selection is
retained.

## Build

Install OSS CAD Suite and make it available on `PATH`, or pass its installation
directory to the script:

```powershell
.\build.ps1 -OssCadSuite 'C:\path\to\oss-cad-suite'
```

The bitstream is written to `build\radio_callsign.fs`. The project includes
pre-generated `logo.mem` and `palette.mem`; regenerate them from the attached
PNG with Pillow if needed:

```powershell
python .\generate_logo.py 'C:\path\to\SQ8MSX_round_logo_QRZ.png'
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

Do not select operations that erase or program flash.

The board UART RX is FPGA pin 70 (UART COM TX from the host to the FPGA).
Use the serial port exposed by the board, configure 115200 baud, 8 data bits,
no parity, 1 stop bit, and send protocol frames described in
[`docs/protocol.md`](docs/protocol.md).

## Simulation

With Icarus Verilog installed:

```powershell
.\simulate.ps1
```
