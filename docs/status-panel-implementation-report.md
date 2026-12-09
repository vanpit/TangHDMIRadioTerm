# Status panel refactoring report

## Scope and status

The refactoring keeps 16 independent text objects, the 74.250 MHz pixel
constraint and the shared 11-cycle video pipeline. One Gowin post-route run
meets its reported setup and hold checks, but the pixel margin is only
0.414 ns. Multi-seed post-route evidence is not available: the independent
nextpnr flow cannot find a legal placement. This is not evidence of robust
timing closure. Do not treat an existing `build/radio_callsign.fs` as the
validated build or flash it.

## Old critical paths and resources

The actual branch base is `60a0fef61c7ee508b71e6af511eb7e34b0535a3d`,
built separately. In the initially failed panel build, the worst path starts
at `picture/timing/x_5_s0`, passes through next-X logic and the 16-object
selection chain, and ends at `picture/status_panel/glyph_row_2_s1`. It has
21 logic levels and -12.437 ns slack. Of its 25.870 ns data-path delay,
routing accounts for 17.042 ns (65.875%), cells 8.596 ns (33.228%), and
clock-to-Q 0.232 ns (0.897%).

The synthesis hierarchy attributes 4442 LUT and 3103 registers to the old
parser and 2879 LUT and 73 registers to the old renderer: both contributed
independently. The additional BSRAM is a third single-port `SP` block in
`picture`, not a panel text RAM. The readable routed netlist packs the
panel's 24-bit color delay with existing shared color-delay buffers; two
blocks include `status_panel_color_d[10]`, and the third block stores its
upper color bits alongside `slot_color[23:6]`. The baseline has two such
blocks. The final implementation uses 44 BSRAM, as does the baseline.

## Architecture and functional corrections

The UART parser uses record and offset counters instead of division/modulo
by 27. It checks version, type, COBS completion, exact decoded length, CRC,
IDs, flags, scales, coordinates, text lengths and printable text. Visible
nonempty text rectangles must be disjoint; after validation, sequential
pairwise checks reject overlaps and an X-sorted object index is prepared.
This intentionally restricts overlapping layouts; the full rule and glyph
limitations are in `status-panel-uart-protocol.md`.

Two explicitly owned banks use distributed `RAM16SDP4` for descriptors,
256 text bytes per bank and sorted indices; text memory is not reset.
UART writes only an available inactive bank. A synchronized request crosses
to the pixel domain, which changes bank and snapshots metadata only in
VBlank. A synchronized acknowledgement protects the former active bank
until it is safe to reuse. A late request on the final VBlank line is held
for the next VBlank so that line zero is not prepared from the old bank.
Frames during validation or ACK wait are dropped; there is no wire ACK.
Bad frames and unrelated types cannot publish or corrupt pending data.

At HBlank the renderer scans the sorted descriptors, filters objects visible
on the next line, computes the font row and prefetches the first character
into a 16-entry distributed-RAM line buffer. The pixel path draws one object
using counters, character prefetch, font lookup and clipping; it does not
search 16 objects per pixel. The only hardware HDMI timing configured in
`top.v` is 1280x720 with 1650 clocks per line: HBlank provides 370 pixel
clocks. Preparation uses four clocks per object plus a few setup/load
clocks, comfortably below that budget even for 16 objects. Other video
layout states are not different HDMI timings. The renderer is aligned to the
existing 11-cycle pipeline. Layout-derived clipping excludes the large central
logo, corner logo and alerts. Visibility flags, full text height, equal X on
different rows, line resets, character positioning and clipping are covered
by the new tests.

## Post-route comparison

The baseline, initial failure and refactored builds are separate Gowin
implementation runs; all figures below are final routed results, not
placement estimates. Register counts include I/O registers.

| Metric | Baseline | Failed panel | Refactored |
|---|---:|---:|---:|
| LUT | 6782 | 13830 | 8221 |
| ALU | 1326 | 1371 | 1694 |
| Registers | 6775 | 10965 | 7444 |
| BSRAM | 44/46 | 45/46 | 44/46 |
| SSRAM | 57 | 54 | 180 |
| CLS | 7191 | 9716 | 8451 |
| Pixel Fmax, required 74.250 MHz | 87.270 MHz | 38.602 MHz | 76.604 MHz |
| Serial Fmax, required 27 MHz | 77.284 MHz | 35.563 MHz | 62.977 MHz |
| Memory Fmax, required 27 MHz | 126.266 MHz | 95.282 MHz | 132.162 MHz |
| Worst pixel setup slack | +2.009 ns | -12.437 ns | +0.414 ns |
| Setup TNS | 0 ns | -468.807 ns | 0 ns |

The refactored run reports worst hold slack +0.074 ns, zero hold TNS and no
violated setup or hold endpoints. Compared with the failed build, LUTs fell
by 5609 and registers by 3521. An intermediate inferred line buffer used
two extra BSRAM; explicit distributed RAM brought the total back to 44.
The refactored worst pixel path is existing waterfall layout logic, from
`picture/waterfall.center_20_s0` to
`picture/waterfall.overlay_layout/center_pixels_32_s0`: 17 logic levels,
5.899 ns routing (45.308% of data-path delay). The preferred 85 MHz goal
was not achieved.

## Verification and limitations

The complete `simulate.ps1` run passed, including the existing regression
suite, panel protocol and bank tests, video integration and three Python
producer tests. The independent A/B renderer model checked 401,760 pixels.
The renderer checks all six scales, all glyph rows,
spacing, boundaries, clipping, visibility, colors, different lengths, equal
X on different rows and up to 16 objects. Protocol tests exercise invalid
CRC, type, length, COBS, IDs, flags, scale and coordinates, overlap, busy
frames and removal. Integration checks actual UART-to-video data, no update
before VBlank, pixel alignment, removal and the audio spectrum and RF
waterfall modes. Failures use nonzero simulator exit status.

Seeds 1, 2 and 3 were attempted using Yosys 0.71+140 and
nextpnr-himbaechel 0.11.1-133 at 74.25 MHz. The original CST's paired HDMI
pin syntax initially left the negative outputs unconstrained in nextpnr.
An isolated compatibility CST expresses each positive and negative pin
separately, without changing their physical locations. With the original
Yosys I/O netlist this passes differential-I/O packing, but all three seeds
fail to find a legal placement; the heap placer reports the design is
probably at the utilization limit. A seed 3 simulated-annealing attempt
crashed during initial placement. No attempt reached routing, so no
multi-seed Fmax or worst-seed result is claimed. This is a separate Yosys
netlist, not the routed Gowin netlist in the comparison above.

The Gowin log also warns that `clk_d` uses generic clock routing. Reported
zero TNS covers analyzed paths only: PLL-generated/no-path clocks, OSER10
fast clock, SDRAM external I/O and asynchronous CDC are not all established
by these timing numbers. The 74.250 MHz constraint was not weakened. Further
clock/CDC review and a supported multi-seed place-and-route flow are needed
before hardware-readiness can be claimed.
