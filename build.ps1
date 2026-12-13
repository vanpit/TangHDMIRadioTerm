param([string]$GowinIde = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$GwSh = Join-Path $GowinIde 'IDE\bin\gw_sh.exe'
if (-not (Test-Path $GwSh)) {
    throw "Missing Gowin gw_sh.exe. Pass -GowinIde to the Gowin IDE installation directory."
}
foreach ($asset in @('logo.mem', 'logo_size.vh', 'palette.mem')) {
    if (-not (Test-Path $asset)) {
        throw "Missing $asset. Run generate_logo.py first."
    }
}

New-Item -ItemType Directory -Force build | Out-Null
& python .\prepare_logo_rom.py
if ($LASTEXITCODE -ne 0) { throw 'Logo ROM preparation failed' }
$ProjectPath = (Resolve-Path 'TangHDMIRadioTerm.gprj').Path.Replace('\', '/')
$Command = "open_project $ProjectPath; set_option -place_option 2; set_option -route_option 2; set_option -gen_verilog_sim_netlist 1; run all"
$Command | & $GwSh
if ($LASTEXITCODE -ne 0) { throw 'Gowin implementation failed' }

$GeneratedFs = 'impl\pnr\TangHDMIRadioTerm.fs'
if (-not (Test-Path $GeneratedFs)) {
    throw "Gowin did not generate $GeneratedFs"
}
Copy-Item $GeneratedFs 'build\radio_callsign.fs' -Force
