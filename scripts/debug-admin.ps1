[CmdletBinding()]
param([int]$Port = 8081)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$adminPath = Join-Path $repoRoot 'admin_web'
$configPath = Join-Path $adminPath 'config/development.json'
$portableFlutter = Join-Path (Split-Path -Parent $repoRoot) 'xcross/flutter.cmd'
if (-not (Test-Path -LiteralPath $configPath)) {
    throw 'Configure admin_web/config/development.json from its example before launching.'
}
if (Test-Path -LiteralPath $portableFlutter) {
    $flutterLauncher = $portableFlutter
} else {
    $flutterLauncher = (Get-Command flutter -ErrorAction Stop).Source
}
Push-Location $adminPath
try {
    & $flutterLauncher run -d web-server --web-hostname=localhost "--web-port=$Port" --dart-define-from-file=config/development.json
    if ($LASTEXITCODE -ne 0) { throw "Flutter Web exited with code $LASTEXITCODE" }
} finally {
    Pop-Location
}
