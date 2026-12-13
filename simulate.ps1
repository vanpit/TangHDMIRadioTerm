param([string]$GowinIde = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64')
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
$GowinSimLib = Join-Path $GowinIde 'IDE\simlib\gw2a\prim_sim.v'
if (-not (Test-Path -LiteralPath $GowinSimLib)) {
    throw "Missing official Gowin simulation library: $GowinSimLib"
}
New-Item -ItemType Directory -Force build | Out-Null
$GowinSdpbModel = 'build\gowin_sdpb_sim.v'
$GowinText = [System.IO.File]::ReadAllText($GowinSimLib)
$SdpbMatch = [regex]::Match($GowinText, '(?ms)^module SDPB\s*\(.*?^endmodule // SDPB[^\r\n]*')
if (-not $SdpbMatch.Success) { throw 'Official Gowin SDPB module not found' }
[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot $GowinSdpbModel), $SdpbMatch.Value)
& python .\prepare_logo_rom.py
if ($LASTEXITCODE -ne 0) { throw 'Logo ROM preparation failed' }

$simulations = @(
    @{ Top = 'logo_rom_equivalence_sim'; Files = @('logo_rom_equivalence_sim.v', 'logo_renderer.v') },
    @{ Top = 'logo_full_equivalence_sim'; Files = @('logo_full_equivalence_sim.v', 'logo_renderer.v') },
    @{ Top = 'uart_rx_sim'; Files = @('uart_rx_sim.v', 'uart_rx.v') },
    @{ Top = 'uart_rx_115200_sim'; Files = @('uart_rx_115200_sim.v', 'uart_rx_sim.v', 'uart_rx.v') },
    @{ Top = 'uart_activity_led_sim'; Files = @('uart_activity_led_sim.v', 'uart_activity_led.v') },
    @{ Top = 'callsign_protocol_sim'; Files = @('callsign_protocol_sim.v', 'callsign_protocol.v', 'uart_rx.v') },
    @{ Top = 'uart_ascii_gate_sim'; Files = @('uart_ascii_gate_sim.v', 'uart_ascii_gate.v', 'callsign_protocol.v') },
    @{ Top = 'device_id_response_sim'; Files = @('device_id_response_sim.v', 'callsign_protocol.v', 'device_id_response.v', 'uart_rx.v', 'uart_tx.v') },
    @{ Top = 'video_sim'; Files = @('video_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') },
    @{ Top = 'spectrum_config_sim'; Files = @('spectrum_config_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') },
    @{ Top = 'spectrum_text_renderer_sim'; Files = @('spectrum_text_renderer_sim.v', 'spectrum_text_renderer.v', 'text_renderer.v') },
    @{ Top = 'spectrum_sim'; Files = @('spectrum_sim.v', 'spectrum_protocol.v', 'spectrum_payload_memory.v', 'spectrum_buffer.v', 'spectrum_renderer.v', 'gowin_ram16_sim_model.v') },
    @{ Top = 'top_sim'; Files = @('top_sim.v', 'top.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v', 'waterfall_protocol.v', 'waterfall_config_protocol.v', 'waterfall_buffers.v', 'waterfall_history.v', 'waterfall_memory.v', 'waterfall_memory_bridge.v', 'waterfall_pixel_fetch.v', 'waterfall_renderer.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'spectrum_payload_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v', 'spectrum_buffer.v', 'spectrum_protocol.v', 'tmds.v', 'uart_rx.v', 'uart_ascii_gate.v', 'uart_tx.v', 'device_id_response.v', 'uart_activity_led.v', 'callsign_protocol.v') },
    @{ Top = 'sdram_manager_sim'; Files = @('sdram_manager_sim.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v') },
    @{ Top = 'sdram_burst_sim'; Files = @('sdram_burst_sim.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v') },
    @{ Top = 'sdram_burst_sim'; Files = @('sdram_burst_sim.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v'); Args = @('+legacy_model') },
    @{ Top = 'waterfall_history_sim'; Files = @('waterfall_history_sim.v', 'waterfall_history.v') },
    @{ Top = 'waterfall_protocol_sim'; Files = @('waterfall_protocol_sim.v', 'waterfall_protocol.v') },
    @{ Top = 'waterfall_config_protocol_sim'; Files = @('waterfall_config_protocol_sim.v', 'waterfall_config_protocol.v', 'spectrum_payload_memory.v', 'gowin_ram16_sim_model.v') },
    @{ Top = 'waterfall_memory_sim'; Files = @('waterfall_memory_sim.v', 'waterfall_memory.v', 'waterfall_history.v') },
    @{ Top = 'waterfall_buffers_sim'; Files = @('waterfall_buffers_sim.v', 'waterfall_buffers.v') },
    @{ Top = 'waterfall_renderer_sim'; Files = @('waterfall_renderer_sim.v', 'waterfall_renderer.v') },
    @{ Top = 'waterfall_overlay_layout_sim'; Files = @('waterfall_overlay_layout_sim.v', 'video_layout.v') },
    @{ Top = 'waterfall_pixel_fetch_sim'; Files = @('waterfall_pixel_fetch_sim.v', 'waterfall_pixel_fetch.v') },
    @{ Top = 'waterfall_video_sim'; Files = @('waterfall_video_sim.v', 'waterfall_buffers.v', 'video.v', 'video_timing.v', 'video_layout.v', 'waterfall_renderer.v', 'waterfall_pixel_fetch.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') },
    @{ Top = 'waterfall_sdram_deadline_sim'; Files = @('waterfall_sdram_deadline_sim.v', 'waterfall_memory.v', 'waterfall_history.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v') },
    @{ Top = 'waterfall_integration_sim'; Files = @('waterfall_integration_sim.v', 'top_sim.v', 'top.v', 'sdram_manager.v', 'third_party\sdram-tang-nano-20k\sdram.v', 'waterfall_protocol.v', 'waterfall_config_protocol.v', 'waterfall_buffers.v', 'waterfall_history.v', 'waterfall_memory.v', 'waterfall_memory_bridge.v', 'waterfall_pixel_fetch.v', 'waterfall_renderer.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'spectrum_payload_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v', 'spectrum_buffer.v', 'spectrum_protocol.v', 'tmds.v', 'uart_rx.v', 'uart_ascii_gate.v', 'uart_tx.v', 'device_id_response.v', 'uart_activity_led.v', 'callsign_protocol.v') },
    @{ Top = 'sdram_selftest_sim'; Files = @('sdram_selftest_sim.v', 'sdram_selftest.v') },
    @{ Top = 'edid_reader_sim'; Files = @('edid_reader_sim.v', 'edid_reader.v') },
    @{ Top = 'main_config_cdc_sim'; Files = @('main_config_cdc_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v') },
    @{ Top = 'status_panel_banked_sim'; Files = @('status_panel_banked_sim.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'gowin_ram16_sim_model.v', 'uart_ascii_gate.v', 'callsign_protocol.v') },
    @{ Top = 'status_panel_line_renderer_sim'; Files = @('status_panel_line_renderer_sim.v', 'status_panel_line_renderer.v', 'gowin_ram16_sim_model.v') },
    @{ Top = 'status_panel_video_sim'; Files = @('status_panel_video_sim.v', 'video.v', 'video_timing.v', 'video_layout.v', 'waterfall_renderer.v', 'waterfall_pixel_fetch.v', 'text_renderer.v', 'status_panel_line_renderer.v', 'status_panel_banked_protocol.v', 'status_panel_banked_memory.v', 'main_text_memory.v', 'spectrum_text_renderer.v', 'spectrum_text_memory.v', 'gowin_ram16_sim_model.v', 'box_renderer.v', 'logo_renderer.v', 'spectrum_renderer.v', 'uart_ascii_gate.v', 'callsign_protocol.v') }
)
foreach ($simulation in $simulations) {
    $output = "build\$($simulation.Top).vvp"
    $files = $simulation.Files
    if ($files -contains 'waterfall_buffers.v') { $files += $GowinSdpbModel }
    & iverilog -g2012 -s $simulation.Top -o $output $files
    if ($LASTEXITCODE -ne 0) { throw "Icarus compilation failed: $($simulation.Top)" }
    & vvp $output $simulation.Args
    if ($LASTEXITCODE -ne 0) { throw "Simulation failed: $($simulation.Top)" }
}
& python -m unittest tools.test_status_panel_frame
if ($LASTEXITCODE -ne 0) { throw 'Status panel frame tests failed' }
