param(
    [string]$OssCadSuite = $env:OSS_CAD_SUITE,
    [string]$UsbSerial = '',
    [string]$ProgrammerCli = '',
    [int]$CableIndex = 4,
    [int]$Location = 0
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if ($OssCadSuite) {
    $env:PATH = "$OssCadSuite\bin;$OssCadSuite\lib;$env:PATH"
}
if (-not (Test-Path 'build\radio_callsign.fs')) {
    throw 'Build the project first.'
}
$bitstream = (Resolve-Path 'build\radio_callsign.fs').Path

if (Get-Command openFPGALoader -ErrorAction SilentlyContinue) {
    $loaderArgs = @('-b', 'tangnano20k', '--write-sram')
    if ($UsbSerial) { $loaderArgs += @('--usb-serial-num', $UsbSerial) }
    $loaderArgs += $bitstream
    $ErrorActionPreference = 'Continue'
    & openFPGALoader @loaderArgs
    if ($LASTEXITCODE -ne 0) { throw 'SRAM programming failed; flash was not requested.' }
} else {
    if (-not $ProgrammerCli -or -not (Test-Path $ProgrammerCli)) {
        throw 'openFPGALoader or a valid -ProgrammerCli path is required.'
    }
    if ($Location -eq 0) {
        throw 'Scan JTAG cables with programmer_cli --scan-cables F and pass the board location with -Location.'
    }
    $programmerArgs = @(
        '--cable-index', $CableIndex,
        '--location', $Location,
        '--device', 'GW2AR-18C',
        '--operation_index', '2',
        '--fsFile', $bitstream
    )
    $ErrorActionPreference = 'Continue'
    & $ProgrammerCli @programmerArgs
    if ($LASTEXITCODE -ne 0) { throw 'SRAM programming failed; flash was not requested.' }
}
