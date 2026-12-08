[CmdletBinding()]
param(
    [string]$DeviceUdid,
    [string]$Route
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$mobileRoot = Join-Path $projectRoot 'mobile'
$xcrossLauncher = 'E:\DATN\xcross\xcross.cmd'
$configPath = Join-Path $mobileRoot 'config\development.json'
if (!(Test-Path -LiteralPath $xcrossLauncher)) { throw 'Missing portable xcross launcher.' }
if (!(Test-Path -LiteralPath $configPath)) { throw 'Create mobile/config/development.json first.' }

# Dart plugin registration for xcross hot restart is handled by
# mobile/lib/app/ios_debug_plugins.dart, limited to iOS debug isolates.
$runArguments = @(
    'flutter', 'run', '--debug', '--usb', '--no-pub',
    "--dart-define-from-file=$configPath"
)
if ($DeviceUdid) { $runArguments += @('--udid', $DeviceUdid) }
if ($Route) { $runArguments += @('--route', $Route) }

Push-Location $mobileRoot
try {
    & $xcrossLauncher @runArguments
    $debugExitCode = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $debugExitCode
