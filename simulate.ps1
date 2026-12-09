$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
foreach ($tool in @('iverilog', 'vvp')) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Missing $tool. Install Icarus Verilog or use OSS CAD Suite."
    }
}
$IverilogCommand = Get-Command 'iverilog.exe' -ErrorAction Stop
$IverilogBin = Split-Path -Parent $IverilogCommand.Source
$IverilogLib = Join-Path (Split-Path -Parent $IverilogBin) 'lib'
$env:PATH = "$IverilogBin;$IverilogLib;$env:PATH"
New-Item -ItemType Directory -Force build | Out-Null
& python .\prepare_logo_rom.py
if ($LASTEXITCODE -ne 0) { throw 'Logo ROM preparation failed' }

$simulations = @(
    @{ Top = 'logo_rom_equivalence_sim'; Files = @('logo_rom_equivalence_sim.v', 'logo_renderer.v') },
    @{ Top = 'logo_full_equivalence_sim'; Files = @('logo_full_equivalence_sim.v', 'logo_renderer.v') },
    @{ Top = 'uart_rx_sim'; Files = @('uart_rx_sim.v', 'uart_rx.v') },
    @{ Top = 'uart_rx_115200_sim'; Files = @('uart_rx_115200_sim.v', 'uart_rx_sim.v', 'uart_rx.v') },
    @{ Top = 'uart_activity_led_sim'; Files = @('uart_activity_led_sim.v', 'uart_activity_led.v') },
    @{ Top = 'callsign_protocol_sim'; Files = @('callsign_protocol_sim.v', 'callsign_protocol.v', 'uart_rx.v') },
    @{ Top = 'device_id_response_sim'; Files = @('device_id_response_sim.v', 'callsign_protocol.v', 'device_id_response.v', 'uart_rx.v', 'uart_tx.v') },
    @{ Top = 'video_sim'; Files = @('video_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') },
    @{ Top = 'spectrum_config_sim'; Files = @('spectrum_config_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') },
    @{ Top = 'spectrum_text_renderer_sim'; Files = @('spectrum_text_renderer_sim.v', 'spectrum_text_renderer.v', 'text_renderer.v') },
    @{ Top = 'spectrum_sim'; Files = @('spectrum_sim.v', 'spectrum_protocol.v', 'spectrum_payload_memory.v', 'spectrum_buffer.v', 'spectrum_renderer.v', 'gowin_ram16_sim_model.v') },
    @{ Top = 'top_sim'; Files = @('top_sim.v', 'top.v', 'sdram_manager.v', 'sdram_selftest.v', 'third_party\sdram-tang-nano-20k\sdram.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'spectrum_payload_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v', 'spectrum_buffer.v', 'spectrum_protocol.v', 'tmds.v', 'uart_rx.v', 'uart_tx.v', 'device_id_response.v', 'uart_activity_led.v', 'callsign_protocol.v') },
    @{ Top = 'sdram_manager_sim'; Files = @('sdram_manager_sim.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v') },
    @{ Top = 'sdram_selftest_sim'; Files = @('sdram_selftest_sim.v', 'sdram_selftest.v') },
    @{ Top = 'edid_reader_sim'; Files = @('edid_reader_sim.v', 'edid_reader.v') },
    @{ Top = 'main_config_cdc_sim'; Files = @('main_config_cdc_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') }
)
foreach ($simulation in $simulations) {
    $output = "build\$($simulation.Top).vvp"
    & iverilog -g2012 -s $simulation.Top -o $output $simulation.Files
    if ($LASTEXITCODE -ne 0) { throw "Icarus compilation failed: $($simulation.Top)" }
    & vvp $output
    if ($LASTEXITCODE -ne 0) { throw "Simulation failed: $($simulation.Top)" }
}
