# SDRAM controller provenance

`sdram.v` is based on the Tang Nano 20K controller by nand2mario from
<https://github.com/nand2mario/sdram-tang-nano-20k>, commit
`918ae4143eed676d29b706df6ec7ebcb61e257c1`. It is distributed under the
Apache License 2.0; see `LICENSE`. Local changes add optional eight-word
sequential read bursts with single-location writes, and reset `data_ready`.
For eight-word reads, the `data_ready` window is advanced one clock relative
to the original single-read timing. This follows the observed burst corruption
and is pending physical verification; the SDRAM CAS setting is unchanged.
The original single-read mode remains the default. The example project requires the exact
top-level `O_sdram_*` and `IO_sdram_dq` port names and a phase-shifted clock.
