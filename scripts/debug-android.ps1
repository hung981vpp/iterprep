[CmdletBinding()]
param(
    [string]$DeviceId = '127.0.0.1:5555',
    [string]$AndroidSdk = 'E:\DATN\android-sdk',
    [string]$JavaRoot = 'E:\DATN\android-tools\jdk-21.0.13.1+2',
    [switch]$Attach,
    [switch]$SoftwareRendering
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$mobileRoot = Join-Path $projectRoot 'mobile'
$flutterLauncher = 'E:\DATN\xcross\flutter.cmd'
$portableEnvironment = 'E:\DATN\xcross\portable-env.ps1'
$adbPath = Join-Path $AndroidSdk 'platform-tools\adb.exe'

foreach ($requiredPath in @($flutterLauncher, $portableEnvironment, $adbPath, (Join-Path $JavaRoot 'bin\java.exe'))) {
    if (!(Test-Path -LiteralPath $requiredPath)) {
        throw "Missing Android debug prerequisite: $requiredPath"
    }
}

. $portableEnvironment
$env:JAVA_HOME = $JavaRoot
$env:ANDROID_HOME = $AndroidSdk
$env:ANDROID_SDK_ROOT = $AndroidSdk
$env:ANDROID_USER_HOME = 'E:\DATN\xcross\data\profile\.android'
$env:PATH = "$JavaRoot\bin;$AndroidSdk\platform-tools;$env:PATH"
# Gradle's Windows wrapper echoes every argument when DEBUG is set by the host.
# Flutter's debug mode is selected explicitly below; keep wrapper logging quiet.
$env:DEBUG = $null

Push-Location $mobileRoot
try {
    if ($DeviceId -match '^127\.0\.0\.1:\d+$') {
        & $adbPath connect $DeviceId
        if ($LASTEXITCODE -ne 0) { throw 'Cannot connect to the selected Android device.' }
    }
    if ($Attach) {
        & $flutterLauncher attach -d $DeviceId
    }
    else {
        $configPath = Join-Path $mobileRoot 'config\development.json'
        if (!(Test-Path -LiteralPath $configPath)) { throw 'Create mobile/config/development.json first.' }
        $flutterArguments = @('run', '--debug', '-d', $DeviceId, '--route=/login', '--no-pub', "--dart-define-from-file=$configPath")
        if ($SoftwareRendering) { $flutterArguments += '--enable-software-rendering' }
        & $flutterLauncher @flutterArguments
    }
    $debugExitCode = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $debugExitCode
