[CmdletBinding()]
param([int]$Port = 8000)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$backendPath = Join-Path $repoRoot 'backend'
$pythonLauncher = Join-Path $backendPath '.venv/Scripts/python.exe'
if (-not (Test-Path -LiteralPath $pythonLauncher)) {
    throw 'Create backend/.venv and install backend dependencies before launching.'
}
Push-Location $backendPath
try {
    # Fail before starting a server that cannot validate real Supabase sessions.
    & $pythonLauncher -c "from app.core.settings import Settings; import urllib.request; origin=Settings().supabase_url; assert origin, 'SUPABASE_URL is missing'; response=urllib.request.urlopen(origin+'/auth/v1/.well-known/jwks.json', timeout=8); print('Supabase JWKS reachable:', response.status)"
    if ($LASTEXITCODE -ne 0) {
        throw 'Backend needs outbound access to Supabase Auth/Postgres. Resolve the network restriction before retrying.'
    }
    & $pythonLauncher -m uvicorn app.main:app --host 127.0.0.1 --port $Port --reload
    if ($LASTEXITCODE -ne 0) { throw "Backend exited with code $LASTEXITCODE" }
} finally {
    Pop-Location
}
