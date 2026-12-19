[CmdletBinding()]
param(
    [string]$DeviceId = '127.0.0.1:5555',
    [string]$AndroidSdk = 'E:\DATN\android-sdk',
    [string]$JavaRoot = 'E:\DATN\android-tools\jdk-21.0.13.1+2',
    [string]$Route = '/start',
    [string]$ConfigPath = 'config\production.json',
    [string]$DebugUrl,
    [switch]$Attach,
    [switch]$SoftwareRendering
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$mobileRoot = Join-Path $projectRoot 'mobile'
# environment.cmd in flutter.cmd changes cwd to E: for C: worktrees.
# The portable environment below is already loaded; invoke its SDK directly.
$flutterLauncher = 'E:\DATN\xcross\tools\flutter\bin\flutter.bat'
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
$env:ANDROID_AVD_HOME = 'E:\DATN\android-avd'
$env:PATH = "$JavaRoot\bin;$AndroidSdk\platform-tools;$env:PATH"
# Gradle's Windows wrapper echoes every argument when DEBUG is set by the host.
# Flutter's debug mode is selected explicitly below; keep wrapper logging quiet.
$env:DEBUG = $null
# Kotlin incremental caches cannot relativize SDK/plugin paths across Windows drives.
# Apply only to this launcher process when a C: worktree uses the portable E: SDK.
if ([System.IO.Path]::GetPathRoot($mobileRoot) -ne [System.IO.Path]::GetPathRoot($AndroidSdk)) {
    $env:GRADLE_OPTS = "$env:GRADLE_OPTS -Dorg.gradle.project.kotlin.incremental=false -Dorg.gradle.project.kotlin.compiler.execution.strategy=in-process"
}

Push-Location $mobileRoot
try {
    $configPath = if ([System.IO.Path]::IsPathRooted($ConfigPath)) {
        $ConfigPath
    } else {
        Join-Path $mobileRoot $ConfigPath
    }
    if (!(Test-Path -LiteralPath $configPath)) {
        throw 'Create mobile/config/production.json from its example, or pass -ConfigPath config/development.json explicitly.'
    }
    if ($DeviceId -match '^127\.0\.0\.1:\d+$') {
        & $adbPath connect $DeviceId
        if ($LASTEXITCODE -ne 0) { throw 'Cannot connect to the selected Android device.' }
    }
    $publicConfig = Get-Content -Raw -LiteralPath $configPath | ConvertFrom-Json
    $apiUri = $null
    if (![Uri]::TryCreate([string]$publicConfig.API_BASE_URL, [UriKind]::Absolute, [ref]$apiUri) -or
        !$apiUri.Host -or $apiUri.UserInfo -or $apiUri.Query -or $apiUri.Fragment -or
        (!$apiUri.IsLoopback -and $apiUri.Scheme -ne 'https') -or
        ($apiUri.IsLoopback -and $apiUri.Scheme -notin @('http', 'https'))) {
        throw 'API_BASE_URL must be explicit HTTPS, or an explicit loopback HTTP development endpoint, without credentials/query/fragment.'
    }
    if ($apiUri.IsLoopback) {
        # Emulator localhost is its own device; forward only local development APIs.
        & $adbPath -s $DeviceId reverse "tcp:$($apiUri.Port)" "tcp:$($apiUri.Port)"
        if ($LASTEXITCODE -ne 0) { throw 'Cannot forward the local API port to Android.' }
    }
    if ($Attach) {
        $attachArguments = @('attach', '-d', $DeviceId, '--app-id=click.hwungg.iterprep', "--dart-define-from-file=$configPath")
        if ($DebugUrl) { $attachArguments += @('--debug-url', $DebugUrl) }
        & $flutterLauncher @attachArguments
    }
    else {
        $flutterArguments = @('run', '--debug', '-d', $DeviceId, "--route=$Route", '--no-pub', "--dart-define-from-file=$configPath")
        if ($SoftwareRendering) { $flutterArguments += '--enable-software-rendering' }
        & $flutterLauncher @flutterArguments
    }
    $debugExitCode = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $debugExitCode
