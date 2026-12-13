# Timing-closure baseline: 2026-12-13 post SDRAM read-window change

This is a read-only reference snapshot for future timing work. It was captured
after commit `9f85d8543fceb8004ae9de4cbdb9b722e3f773f3`; no RTL, constraints,
project settings, build, or commit were changed/created for this archive.

## Snapshot identity

- Captured: 2026-12-13 21:02 CET
- Repository: `vanpit/TangHDMIRadioTerm`
- Branch: `diagnostic-waterfall`
- HEAD: `9f85d8543fceb8004ae9de4cbdb9b722e3f773f3`
- Upstream: `origin/diagnostic-waterfall`; ahead/behind `0/0`
- Working tree before creating this archive: clean, no staged, unstaged, or
  untracked changes. This archive itself is intentionally untracked; no commit
  was made.
- Report timestamp: 2026-12-13 20:09:05
- Gowin EDA: `V1.9.11.03 Education`, as stated in the PnR report; executable
  path used by the build script:
  `C:\Gowin\Gowin_V1.9.11.03_Education_x64\IDE\bin\gw_sh.exe`
- Device: `GW2AR-LV18QN88C8/I7` (`GW2AR-18`)
- Bitstream: archived as `bitstream\radio_callsign.fs`
- SHA-256:
  `ADC2717359F347730BD70A1584DCBCBC2902F2AC8804FFA5302ACFD132F7C680`
  The original `build\radio_callsign.fs` and `impl\pnr\TangHDMIRadioTerm.fs`
  had matching hashes at capture time.

The report and bitstream were generated before the commit timestamp and do not
embed a source commit hash. This archive pairs them with the current HEAD as a
baseline, but cannot independently prove source-to-bitstream provenance.

## Synthesis and P&R settings

- Synthesis tool: GowinSyn
- Place option: `2`
- Route option: `2`
- Timing-driven routing: enabled
- Correct hold violations: enabled
- Incremental placement/routing: disabled
- `build.ps1` invokes `gw_sh.exe` with `set_option -place_option 2` and
  `set_option -route_option 2`.
- `pixel_clk` constraint remains 74.250 MHz (period 13.468 ns).
- No P&R seed is recorded in the project configuration or build script.

The exact project/configuration snapshots are in `config\`; the Gowin
synthesis and PnR reports, logs, timing-path export, and PnR command script are
in `synthesis\` and `pnr\`. `SHA256SUMS.txt` contains hashes for every archived
file except itself.

## Current timing and resources

| Clock | Constraint | Fmax | WNS | TNS | WHS | THS |
|---|---:|---:|---:|---:|---:|---:|
| `clk` | 27.000 MHz | 61.032 MHz | Not directly reported; Fmax-derived headroom ≈20.652 ns | 0.000 ns | 0.191 ns | 0.000 ns |
| `pixel_clk` | 74.250 MHz | 80.033 MHz | 0.973 ns | 0.000 ns | 0.074 ns | 0.000 ns |
| `memory_clk` | 27.000 MHz | 130.571 MHz | Not directly reported; Fmax-derived headroom ≈29.378 ns | 0.000 ns | 0.074 ns | 0.000 ns |

WNS for `pixel_clk` is the minimum path slack in the saved setup report. The
other two WNS headrooms above are calculations from rounded Fmax values, not
direct WNS fields. The report's all-path setup list is limited to 25 paths and
contains only `pixel_clk` paths; cross-clock tables separately report minimum
setup slacks of 26.340 ns (`clk` rising to `memory_clk` rising) and 19.967 ns
(`memory_clk` falling to `clk` rising).

The report labels its setup/hold summary column `Endpoints TNS`; all reported
domains have 0.000 ns and zero violated endpoints. `THS` is not a separate
report field; 0.000 ns here means total negative hold slack is zero, not a sum
of positive hold slack. Seven generated PLL clocks have no paths for Fmax
calculation; their reported setup/hold TNS values are also zero.

PnR resource summary: Logic 10,976/20,736; LUT 8,156; ALU 1,740; RAM16 180;
FF 7,574 (7,525 logic FF + 49 I/O FF); BSRAM 44/46; CLS 8,480/10,368.
Synthesis reports LUT 8,163, ALU 1,494, RAM16 180, FF 7,574, and BSRAM
44/46. The total Logic figures in both reports exceed their listed component
sums by 900; this report inconsistency is retained rather than reconciled.

## Critical path group A: waterfall mode to RF text store

The worst path is:

`picture/waterfall.mode_pixel_s0/Q`
→ `picture/waterfall.rf_text_store/read_data_4_s0/D`

- Slack 0.973 ns; data delay 12.460 ns; 12 logic levels; clock skew 0.000 ns.
- Cell delay 4.791 ns (38.452%), route delay 7.437 ns (59.686%), tC2Q
  0.232 ns.
- Related top-ten endpoints are `read_data_7`, `read_data_6`, `read_data_1`,
  `read_data_5`, and `read_data_3`; their slacks range from 1.053 to 1.155 ns.
- The source register output fan-out is 57. The pixel clock net
  `divider/CLKOUT` has fan-out 2,494.
- The endpoints are in the pixel video/rendering hierarchy, not the SDRAM
  controller. `rf_text_store` is instantiated in `video.v`.

## Critical path group B: y coordinate to callsign enables

The related paths start at `picture/timing/y_7_s0/Q` and end at:

- `picture/callsign_pixel_26_s0/CE`, slack 0.998 ns
- `picture/callsign_colors_pixel_56_s0/CE`, slack 1.018 ns
- `picture/callsign_pixel_84_s0/CE`, slack 1.120 ns
- `picture/callsign_pixel_92_s0/CE`, slack 1.120 ns

These are five-level paths with 0.000 ns clock skew. Cell delay is 2.039 ns,
route delay is 10.042–10.164 ns (about 81.6–81.7% of data delay), and tC2Q is
0.232 ns. The path report shows a logic node `picture/n10897_s3/F` with fan-out
576. These paths also belong to the pixel renderer/callsign logic, not the
SDRAM read controller.

## Comparison limitation

No routed timing/resource report from the last known-good build before the
sampling-window change was present in the workspace. The retained
`build\diagnostic` synthesis report is for a diagnostic top-level and is not a
valid production P&R baseline. Therefore the pre-change critical endpoints,
per-clock WNS/WHS, path-delay split, fan-out, skew, and resource deltas are
unknown. The reported earlier value of about 88 MHz is not independently
verified by a retained report.
