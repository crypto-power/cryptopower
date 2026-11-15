$ErrorActionPreference = 'Stop'

$appDir = Resolve-Path (Join-Path $PSScriptRoot '..')
$repoDir = Resolve-Path (Join-Path $appDir '..')
$appDir = $appDir.Path
$repoDir = $repoDir.Path

Push-Location $appDir
try {
    flutter build windows --debug
    if ($LASTEXITCODE -ne 0) {
        throw 'Flutter Windows build failed.'
    }

    $bridgePath = Join-Path $appDir 'build\windows\x64\runner\Debug\cryptopower-flutter-bridge.exe'
    Push-Location $repoDir
    try {
        go build -o $bridgePath .\cmd\cryptopower-flutter-bridge
        if ($LASTEXITCODE -ne 0) {
            throw 'Go Windows bridge build failed.'
        }
    } finally {
        Pop-Location
    }
} finally {
    Pop-Location
}
