# Final architecture audit

Date: 2026-12-06
Branch: `refactor/fpga-architecture`
Audited merge base: `main` at merge-base `0ede800`

## Recommendation

**MERGE READY WITH LIMITATIONS**

No confirmed blocker or required RTL correction was found. The merge remains
subject to the documented limitations of Gowin STA/CDC constraints and to
final hardware testing with FTX1Control.

## Scope and repository state

The branch modifies 23 files compared with `main` and adds no RTL replacement
outside the intended display/spectrum refactor. Key additions are
`main_text_memory.v`, `gowin_ram16_sim_model.v`, `main_config_cdc_sim.v`,
`spectrum_payload_memory.v`, `spectrum_text_memory.v`,
`spectrum_text_renderer.v`, and `spectrum_text_renderer_sim.v`.

The worktree was clean at the start and remained clean after simulation and
build. `git diff --check main...HEAD` passed. No merge or push was performed.

## Protocol compatibility

UART remains 3000000 baud, 8N1. Existing A5/CRC-8 main-screen commands and
the documented spectrum binary extension remain unchanged. Spectrum uses
COBS in `0x00` delimiters, payload length 1024, sequence and CRC16 little-endian
fields. Invalid lengths, CRC, characters and versions are rejected. Simultaneous
ASCII and FFT input is handled by the existing parser mode; the 100 ms receive
timeout resets incomplete binary/ASCII state. The internal toggle/ACK signals
are distinct from the A5 and COBS application protocol.

## Main-screen CDC

The 27 MHz side publishes a stable snapshot of the complete main-screen state
and holds it while waiting for ACK. The pixel side detects a synchronized
toggle, snapshots all wide fields, waits for stabilization, and copies text
and character colors to RAM16 during vblank. Layout geometry and text
length/visibility commit with the vblank state machine. The existing
`main_config_cdc_sim` reset test verifies recovery after pixel reset.

The independent reset publication logic in `top.v` is retained. It marks
the configuration pending whenever PLL LOCK is lost and republishes the
latest system-domain snapshot after LOCK returns.

## Spectrum CDC and FFT banks

Spectrum configuration uses separate working/snapshot state and toggle/ACK
handshake. ASCII application is excluded from publication. The 64-character
spectrum text copy is performed in vblank and acknowledged only after the
complete copy. Packet-ready handling and ping-pong FFT banks preserve the
writer/reader owner separation. Fast consecutive packets and simultaneous
configuration updates are covered by the spectrum test benches.

## Reset and clocking

The 27 MHz logic is reset by normal RTL initialization. Pixel logic uses
the LOCK-derived reset with synchronized release. Hardware CLKDIV and OSER10
retain direct reset behavior. No generated logic clock was found.

Remaining verification limitation: Gowin SDC does not fully describe
`serial_clk`, CLKDIV generated-clock behavior, bundled-data CDC, or
all bundled endpoint relationships. This is a toolchain/constraint limitation,
not a claim of complete formal STA or CDC verification.

## RTL and test benches

No confirmed latch, multiple clock-domain, RGB/sync misalignment, or
active-frame geometry mixing defect was found. Test benches pass all
declared cases, including protocol rejection, both toggle values, RAM
copy, vblank commit, spectrum late updates and reset recovery.

The final audit did not create or require an RTL patch.

## Regression and build

All tests PASS:

| Test | Result |
|---|---|
| uart_rx_sim | PASS |
| uart_activity_led_sim | PASS |
| callsign_protocol_sim | PASS |
| device_id_response_sim | PASS |
| video_sim | PASS |
| spectrum_config_sim | PASS |
| spectrum_text_renderer_sim | PASS |
| spectrum_sim | PASS |
| top_sim | PASS |
| edid_reader_sim | PASS |
| main_config_cdc_sim | PASS |

Gowin P&R completed and generated `impl/pnr/TangHDMIRadioTerm.fs`.
The build script copied it to `build/radio_callsign.fs`.

## Resources

| Resource | Usage |
|---|---:|
| LUT | 7023 |
| ALU | 661 |
| Logic FF | 5167 |
| RAM16 | 39 |
| BSRAM | 46/46 |
| CLS | 6406/10368 |

Clock resources: PRIMARY 4/8, LW 8/8, CLKDIV 1/8, rPLL 1/2.

## STA

Pixel clock: 74.250 MHz, 13.468 ns period. Final build uses Gowin
`place_option=2` and `route_option=2`.

| Metric | Result |
|---|---:|
| Actual Fmax | 83.768 MHz |
| Setup slack | 1.530 ns |
| Hold slack | 0.074 ns |
| Setup TNS | 0 |
| Hold TNS | 0 |

Worst setup path ends at `picture/spectrum_text_store/read_data_5_s0`;
reported arrival is 14.174 ns and required is 15.704 ns. Worst hold path
ends at `spectrum_bram/memory_memory_0_0_s/DI[4]`.

## Remaining warnings and risks

- Gowin warning PR1014 for generic routing of `clk_d`.
- Gowin warning EX3041 for shift count wider than/equal to value width.
- Gowin warning EX3073 for 6 unconnected ports.
- Gowin warning EX2565 for 768 undriven `text[]` bits.
- SDC lacks a generated clock for CLKDIV and a complete serial-clock model.
- SDC lacks formal bundled-data CDC constraints and a complete constrained/
  unconstrained endpoint report.
- Fmax in the Gowin report is not a substitute for formal CDC verification.

No random false paths or clock groups were added.

## Merge recommendation

Merge is appropriate if the owner accepts the explicit STA/CDC limitations.
The main remaining hardware verification is FTX1Control compatibility,
transmission of consecutive FFT frames, PLL LOCK loss/recovery, first active
frame after power-on, and video stability over extended operation.
