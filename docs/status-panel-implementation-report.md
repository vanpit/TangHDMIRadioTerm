# Status panel refactoring report

## Scope and status

The refactoring keeps 16 independent text objects, the 74.250 MHz pixel
constraint and the shared 11-cycle video pipeline. A local Gowin timing
optimization raised routed pixel Fmax from 76.604 to 86.485 MHz. Gowin
reports no setup or hold violations on analyzed endpoints, but not every
clock or external interface is covered by the existing constraints.
Multi-seed post-route evidence is unavailable: the independent nextpnr
flow cannot find a legal placement. The subsequent EX3791 cleanup achieves
83.544 MHz after routing; see the comparison below. A hardware-test image
must be identified by its source commit rather than an unlabelled old file.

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

## Local Gowin timing optimization

The first local optimization pipelines waterfall overlay geometry into
scaled-coordinate, origin-addition and clipping stages. The visibility bits
and graph bounds travel with the corresponding geometry; the public outputs
remain registered only in VBlank. Waterfall configuration is captured before
the final VBlank line and the display mode is committed after its 48-cycle
text copy, leaving time for this three-cycle preparation. No video pixel
pipeline or clock constraint was changed. The overlay simulation checks
changes during VBlank, aligned visibility and geometry, clipping, and
stability during active video.

The pre-optimization worst path from `picture/waterfall.center_20_s0` to
`picture/waterfall.overlay_layout/center_pixels_32_s0` had 17 logic levels,
5.899 ns routing (45.308% of data-path delay) and +0.414 ns slack. A separate
near-critical path from `picture/timing/x_6_s0` through the spectrum text
start selector and RAM address mux to
`picture/spectrum_text_store/read_data_3_s0` had +0.471 ns slack.

After routing the optimized design, the worst path instead runs from
`status_panel_memory/descriptor_29_s0` to
`picture/status_panel/line_memory[1].memory/WRE`, through per-line object
visibility checks. It has 11 logic levels, +1.905 ns slack, and 6.546 ns
routing (56.785% of its data-path delay). The target above 85 MHz was
achieved in the first iteration, so no additional speculative changes were
made.

## Post-route comparison

The baseline, initial failure and refactored builds are separate Gowin
implementation runs; all figures below are final routed results, not
placement estimates. Register counts include I/O registers.

| Metric | Baseline | Failed panel | Banked panel | Optimized `1af2728` | EX3791 cleanup |
|---|---:|---:|---:|---:|---:|
| LUT | 6782 | 13830 | 8221 | 8252 | 8316 |
| ALU | 1326 | 1371 | 1694 | 1718 | 1719 |
| Registers | 6775 | 10965 | 7444 | 7530 | 7530 |
| BSRAM | 44/46 | 45/46 | 44/46 | 44/46 | 44/46 |
| SSRAM | 57 | 54 | 180 | 180 | 180 |
| CLS | 7191 | 9716 | 8451 | 8483 | 8554 |
| Pixel Fmax, required 74.250 MHz | 87.270 MHz | 38.602 MHz | 76.604 MHz | 86.485 MHz | 83.544 MHz |
| `clk` Fmax, required 27 MHz | 77.284 MHz | 35.563 MHz | 62.977 MHz | 64.613 MHz | 65.170 MHz |
| Memory Fmax, required 27 MHz | 126.266 MHz | 95.282 MHz | 132.162 MHz | 121.392 MHz | 114.509 MHz |
| Worst pixel setup slack | +2.009 ns | -12.437 ns | +0.414 ns | +1.905 ns | +1.498 ns |
| Setup TNS | 0 ns | -468.807 ns | 0 ns | 0 ns | 0 ns |

The optimized run reports worst hold slack +0.074 ns, zero hold TNS and no
violated setup or hold endpoints. An intermediate inferred line buffer used
two extra BSRAM; explicit distributed RAM brought the total back to 44.

For the optimized RTL, a separate Gowin build added only `report_timing`
queries to an isolated copy of the SDC; it did not alter clock or pin
constraints. The following WNS values are directly reported for paths within
each clock domain, not derived from rounded Fmax values:

| Domain | Required | Setup WNS | Hold WNS | Setup / hold TNS |
|---|---:|---:|---:|---:|
| `clk` | 27 MHz | +21.560 ns | +0.191 ns | 0 / 0 ns |
| `pixel_clk` | 74.250 MHz | +1.905 ns | +0.074 ns | 0 / 0 ns |
| `memory_clk` | 27 MHz | +28.799 ns | +0.202 ns | 0 / 0 ns |

The reported `clk` to `memory_clk` setup/hold WNS is +24.559/+2.751 ns;
the reverse direction is +19.575/+17.234 ns. This does not turn asynchronous
CDC or unconstrained I/O into verified timing paths. The PLL-generated
371.250 MHz `serial_clk` drives the OSER10 fast clock and CLKDIV, but Gowin
reports no paths from which to calculate its Fmax or setup/hold WNS. Other
automatic PLL clocks likewise report no paths. External SDRAM I/O timing is
not fully constrained. Therefore the report cannot establish that *all*
hardware timing requirements are met, despite the passing analyzed paths.

## EX3791 width cleanup

The 36 new warnings in `1af2728` were intentional low-bit truncations,
not observed functional errors. The following edits make the intended width
explicit without widening registers, disabling warnings or changing pipeline
latency:

| Occurrences | Expression | Range and correction |
|---:|---|---|
| 32 | Text RAM write address | Two banks and 16 generated slots share the same subtraction. Writes occur only at offsets 11 through 26, giving addresses 0 through 15. Subtracting the low four offset bits modulo 16 gives the same four-bit result. |
| 1 | Expected payload length | At most 16 records of 27 bytes plus the four-byte header fit in a valid payload (436 bytes). The constant is explicitly 16-bit. |
| 1 | Next overlap-check pair index | The assignment occurs only when `pair_i + 2 < pending_count <= 16`, so the result is at most 15. The constant is explicitly five-bit. |
| 1 | Next sorted-object read address | The assignment is used only when another object remains; a valid panel has at most 16 objects, so the next address is at most 15. The low four bits are incremented explicitly. |
| 1 | Right clipping boundary | The zero branch is explicitly 12-bit and subtraction is guarded against zero. The logo position and output are 12-bit; the guarded result fits. |

The fresh routed Gowin build reports no EX3791 warning for these panel or
layout expressions. Four unrelated pre-existing EX3791 warnings remain.
Compared with `1af2728`, LUT increased by 64 and ALU by one, with unchanged
registers and RAM; pixel Fmax decreased by 2.941 MHz. It remains above the
mandatory 74.250 MHz but below the preferred 85 MHz target. The worst setup
and hold slacks across *all analyzed paths* are +1.498 ns and +0.074 ns,
respectively, so every analyzed domain has positive WNS. `clk`, `pixel_clk`
and `memory_clk` each report zero setup and hold TNS and zero violated
endpoints. These are final routed results, not estimates.

## Verification and limitations

The complete final `simulate.ps1` run passed, including the existing regression
suite, panel protocol and bank tests, video integration and three Python
producer tests. The independent A/B renderer model checked 401,760 pixels.
The bank test also reads the first and last characters of full-length text
in both banks, including the last object slot.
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
by these timing numbers. These limitations were also present in the baseline.
The 74.250 MHz constraint was not weakened. The commit-labelled image is
intended for controlled hardware tests, not full timing certification.
