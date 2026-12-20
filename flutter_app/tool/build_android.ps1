$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$repoDir = (Resolve-Path (Join-Path $appDir '..')).Path
$sdkDir = if ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } else { Join-Path $env:LOCALAPPDATA 'Android\sdk' }
$ndkDir = if ($env:ANDROID_NDK_HOME) {
    $env:ANDROID_NDK_HOME
} else {
    (Get-ChildItem (Join-Path $sdkDir 'ndk') -Directory | Sort-Object Name -Descending | Select-Object -First 1).FullName
}
if (-not $ndkDir) {
    throw 'Android NDK not found. Set ANDROID_NDK_HOME.'
}

$env:ANDROID_HOME = $sdkDir
$env:ANDROID_SDK_ROOT = $sdkDir
$env:ANDROID_NDK_HOME = $ndkDir
$env:ANDROID_NDK_ROOT = $ndkDir
$aarPath = Join-Path $appDir 'android\app\generated\cryptopower.aar'
New-Item -ItemType Directory -Force (Split-Path $aarPath) | Out-Null
$go126 = Get-Command go1.26.0 -ErrorAction SilentlyContinue
if (-not $go126) {
    throw 'Install the Go 1.26.0 selector (go1.26.0) before building the Android Go binding.'
}

Push-Location $repoDir
try {
    $tools = Join-Path $appDir 'build\tools'
    New-Item -ItemType Directory -Force $tools | Out-Null
    & $go126.Source build -o (Join-Path $tools 'gobind.exe') golang.org/x/mobile/cmd/gobind
    if ($LASTEXITCODE -ne 0) { throw 'gobind build failed.' }
    $env:PATH = "$tools;$env:PATH"
    & $go126.Source tool gomobile bind -target=android -androidapi 23 -o $aarPath .\flutterbridge
    if ($LASTEXITCODE -ne 0) {
        throw 'gomobile Android binding build failed.'
    }
} finally {
    Pop-Location
}

Push-Location $appDir
try {
    flutter build apk --debug
    if ($LASTEXITCODE -ne 0) {
        throw 'Flutter Android APK build failed.'
    }
} finally {
    Pop-Location
}
