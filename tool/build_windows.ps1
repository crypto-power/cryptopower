param([switch]$Release)

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

Push-Location $appDir
try {
    $mode = if ($Release) { 'Release' } else { 'Debug' }
    flutter build windows "--$($mode.ToLowerInvariant())"
    if ($LASTEXITCODE -ne 0) {
        throw 'Flutter Windows build failed.'
    }

    $bridgeDir = Join-Path $appDir "build\windows\x64\runner\$mode\backend"
    New-Item -ItemType Directory -Force -Path $bridgeDir | Out-Null
    $bridgePath = Join-Path $bridgeDir 'cryptopower-flutter-bridge.exe'
    $flags = @()
    if ($Release) { $flags = @('-trimpath', '-ldflags=-s -w') }
    go -C backend build @flags -o $bridgePath .\cmd\cryptopower-flutter-bridge
    if ($LASTEXITCODE -ne 0) {
        throw 'Go Windows bridge build failed.'
    }
} finally {
    Pop-Location
}
