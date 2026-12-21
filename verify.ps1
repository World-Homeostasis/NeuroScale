param([switch]$BuildApk, [string]$EmulatorId)
$ErrorActionPreference = 'Stop'
$env:Path += ';' + [Environment]::GetEnvironmentVariable('Path','User')
Push-Location $PSScriptRoot
try {
    flutter pub get
    if ($LASTEXITCODE) { throw "pub get failed" }
    dart analyze
    if ($LASTEXITCODE) { throw "analysis failed" }
    flutter test --no-pub -r expanded
    if ($LASTEXITCODE) { throw "tests failed" }
    if ($BuildApk -or $EmulatorId) {
        flutter build apk --release --target-platform android-arm64 --no-pub
        if ($LASTEXITCODE) { throw "build failed" }
        $apk = Join-Path $PSScriptRoot 'build/app/outputs/flutter-apk/app-release.apk'
        Get-FileHash $apk
        if ($EmulatorId) {
            if ($EmulatorId -notmatch '^emulator-[0-9]+$') { throw "Use a dedicated test emulator" }
            if ((adb -s $EmulatorId shell getprop ro.product.cpu.abilist) -notmatch 'arm64-v8a') { throw "ARM64 support required" }
            adb -s $EmulatorId shell getprop ro.build.version.sdk
            adb -s $EmulatorId install -r $apk
            if ($LASTEXITCODE) { throw "install failed" }
            adb -s $EmulatorId shell am start -W -n org.neuroscale.neuroscale/.MainActivity
            if ($LASTEXITCODE) { throw "launch failed" }
        }
    }
} finally {
    Pop-Location
}
