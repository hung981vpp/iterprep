[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$CliArguments
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$nativeCommand = Get-Command supabase.exe -ErrorAction SilentlyContinue
$cliPath = if ($nativeCommand) { $nativeCommand.Source } else { $null }

# The global npm shim currently cannot resolve its installed Windows binary.
# Reuse that binary rather than downloading another CLI or editing the global installation.
if (!$cliPath) {
    $pnpmPackages = 'E:\DevTools\pnpm\global\5\.pnpm'
    $packages = Get-ChildItem -LiteralPath $pnpmPackages -Directory `
        -Filter '@supabase+cli-windows-x64@*' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending
    foreach ($package in $packages) {
        $candidate = Join-Path $package.FullName 'node_modules\@supabase\cli-windows-x64\bin\supabase.exe'
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $cliPath = $candidate
            break
        }
    }
}
if (!$cliPath) { throw 'Supabase CLI Windows binary not found. Install the official CLI first.' }

$previousDoNotTrack = $env:DO_NOT_TRACK
Push-Location $projectRoot
try {
    $env:DO_NOT_TRACK = '1'
    & $cliPath @CliArguments
    $cliExitCode = $LASTEXITCODE
}
finally {
    Pop-Location
    if ($null -eq $previousDoNotTrack) {
        Remove-Item Env:DO_NOT_TRACK -ErrorAction SilentlyContinue
    }
    else {
        $env:DO_NOT_TRACK = $previousDoNotTrack
    }
}
exit $cliExitCode
