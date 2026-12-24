[CmdletBinding()]
param(
    [ValidateSet('local', 'production')]
    [string]$Target = 'local'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$adminPath = Join-Path $repoRoot 'admin_web'
$configName = if ($Target -eq 'local') { 'development' } else { 'production' }
$configPath = Join-Path $adminPath "config/$configName.json"
$outputPath = "build/web-$Target"
if (!(Test-Path -LiteralPath $configPath)) {
    throw "Configure admin_web/config/$configName.json from its example before building."
}
$config = Get-Content -Raw -LiteralPath $configPath | ConvertFrom-Json
$api = $null
if (![Uri]::TryCreate([string]$config.API_BASE_URL, [UriKind]::Absolute, [ref]$api) -or
    $api.UserInfo -or $api.Query -or $api.Fragment) {
    throw 'API_BASE_URL must be an explicit URL without credentials/query/fragment.'
}
if ($Target -eq 'local' -and (!$api.IsLoopback -or $api.Scheme -notin @('http', 'https'))) {
    throw 'The local build requires a loopback backend URL in development.json.'
}
if ($Target -eq 'production' -and ($api.IsLoopback -or $api.Scheme -ne 'https')) {
    throw 'The production build requires a non-loopback HTTPS backend URL in production.json.'
}

$portableEnvironment = Join-Path (Split-Path -Parent $repoRoot) 'xcross/portable-env.ps1'
if (Test-Path -LiteralPath $portableEnvironment) { . $portableEnvironment }
$flutterLauncher = (Get-Command flutter -ErrorAction Stop).Source
Push-Location $adminPath
try {
    & $flutterLauncher build web --release --no-pub --no-web-resources-cdn --no-wasm-dry-run "--dart-define-from-file=$configPath" "--output=$outputPath"
    if ($LASTEXITCODE -ne 0) { throw "Admin $Target build failed with code $LASTEXITCODE" }
    Write-Output "Admin $Target build: admin_web/$outputPath"
} finally {
    Pop-Location
}
