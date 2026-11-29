<#
  Applies the dev R2 bucket CORS policies from backend/cloudflare_workers/r2-cors.

  The local wrangler binary is used (no npx download). Flag verified with:
    wrangler r2 bucket cors set --help
  -> r2 bucket cors set <bucket> --file <json> [-y|--force]

  Usage:
    powershell -File scripts/apply_r2_cors.ps1          # prompts per bucket
    powershell -File scripts/apply_r2_cors.ps1 -Force   # non-interactive
#>
[CmdletBinding()]
param([switch]$Force)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$workerDir = Join-Path $repoRoot 'backend/cloudflare_workers'
$configDir = Join-Path $workerDir 'r2-cors'

$binaryName = if ($IsWindows -or $env:OS -eq 'Windows_NT') { 'wrangler.cmd' } else { 'wrangler' }
$wrangler = Join-Path $workerDir "node_modules/.bin/$binaryName"
if (-not (Test-Path $wrangler)) {
  throw "Local wrangler binary not found: $wrangler (run npm install in backend/cloudflare_workers)."
}

# Names must match wrangler.toml [vars] / r2_buckets bindings and src/security/r2.ts.
$buckets = @(
  @{ Bucket = 'uniqalbi-public-assets-dev'; File = 'uniqalbi-public-assets-dev.json' },
  @{ Bucket = 'uniqalbi-private-assets-dev'; File = 'uniqalbi-private-assets-dev.json' },
  @{ Bucket = 'uniqalbi-community-media-dev'; File = 'uniqalbi-community-media-dev.json' },
  @{ Bucket = 'uniqalbi-ephemeral-media-dev'; File = 'uniqalbi-ephemeral-media-dev.json' }
)

Push-Location $workerDir
try {
  foreach ($entry in $buckets) {
    $json = Join-Path $configDir $entry.File
    if (-not (Test-Path $json)) {
      throw "CORS config not found: $json"
    }
    $wranglerArgs = @('r2', 'bucket', 'cors', 'set', $entry.Bucket, '--file', $json)
    if ($Force) { $wranglerArgs += '--force' }
    Write-Host "Applying CORS to $($entry.Bucket) from $($entry.File)..."
    & $wrangler @wranglerArgs
    if ($LASTEXITCODE -ne 0) {
      throw "wrangler failed for $($entry.Bucket) with exit code $LASTEXITCODE."
    }
  }
} finally {
  Pop-Location
}

Write-Host 'Dev R2 CORS policies applied.'
