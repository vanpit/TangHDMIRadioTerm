param([string]$OssCadSuite = $env:OSS_CAD_SUITE)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

if ($OssCadSuite) {
    $env:PATH = "$OssCadSuite\bin;$OssCadSuite\lib;$env:PATH"
}
foreach ($tool in @('yosys', 'nextpnr-himbaechel', 'gowin_pack')) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Missing $tool. Set OSS_CAD_SUITE or use -OssCadSuite."
    }
}
foreach ($asset in @('logo.mem', 'logo_size.vh', 'palette.mem')) {
    if (-not (Test-Path $asset)) {
        throw "Missing $asset. Run generate_logo.py first."
    }
}

New-Item -ItemType Directory -Force build | Out-Null
$ErrorActionPreference = 'Continue'
& yosys -p 'read_verilog top.v video.v video_timing.v video_layout.v text_renderer.v box_renderer.v logo_renderer.v tmds.v uart_rx.v uart_tx.v device_id_response.v uart_activity_led.v callsign_protocol.v; synth_gowin -top top -family gw2a -json build\synth.json'
if ($LASTEXITCODE -ne 0) { throw 'Yosys failed' }
& nextpnr-himbaechel --json build\synth.json --write build\pnr.json --device 'GW2AR-LV18QN88C8/I7' --vopt family=GW2A-18C --vopt cst=tangnano20k.cst --freq 74.25 --seed 1
if ($LASTEXITCODE -ne 0) { throw 'nextpnr failed' }
& gowin_pack -d GW2A-18C -o build\radio_callsign.fs build\pnr.json
if ($LASTEXITCODE -ne 0) { throw 'gowin_pack failed' }
