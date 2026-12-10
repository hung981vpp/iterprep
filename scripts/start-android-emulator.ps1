[CmdletBinding()]
param(
    [string]$Name = 'IterPrep_Pixel5_API33',
    [string]$AndroidSdk = 'E:\DATN\android-sdk',
    [string]$AvdRoot = 'E:\DATN\android-avd'
)

$ErrorActionPreference = 'Stop'
. 'E:\DATN\xcross\portable-env.ps1'
$env:ANDROID_HOME = $AndroidSdk
$env:ANDROID_SDK_ROOT = $AndroidSdk
$env:ANDROID_USER_HOME = 'E:\DATN\xcross\data\profile\.android'
$env:ANDROID_AVD_HOME = $AvdRoot
$emulatorPath = Join-Path $AndroidSdk 'emulator\emulator.exe'
if (!(Test-Path -LiteralPath $emulatorPath)) { throw 'Android Emulator is not installed.' }
if (!(Test-Path -LiteralPath (Join-Path $AvdRoot "$Name.avd\config.ini"))) {
    throw "Missing AVD: $Name under $AvdRoot"
}

# Keep this console open; the emulator window is interactive for UI development.
& $emulatorPath -avd $Name -gpu auto -no-boot-anim
exit $LASTEXITCODE
