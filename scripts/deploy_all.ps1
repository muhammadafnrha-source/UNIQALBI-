param(
  [string]$ApiBaseUrl = 'https://uniqalbi-api.uniqalbi.workers.dev',
  [string]$FirebaseProject = 'uniqalbi-dev',
  [switch]$SkipWorker,
  [switch]$SkipRules,
  [switch]$SkipWeb,
  [switch]$SkipApk,
  [switch]$SkipHosting
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$flutterCmd = (Get-Command flutter -ErrorAction SilentlyContinue).Source
if (-not $flutterCmd) { $flutterCmd = 'C:\flutter\bin\flutter.bat' }
if (-not (Test-Path $flutterCmd)) { throw "Flutter executable not found at $flutterCmd" }

function Invoke-Step([string]$name, [scriptblock]$action) {
  Write-Host "`n== $name ==" -ForegroundColor Cyan
  & $action
  if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) {
    throw "$name failed with exit code $LASTEXITCODE"
  }
}

if (-not $SkipWorker) {
  Invoke-Step 'Deploy Cloudflare Worker' {
    Set-Location (Join-Path $root 'backend/cloudflare_workers')
    # Use the project-local wrangler: npx's copy is missing the Windows workerd
    # optional binary on this machine.
    $localWrangler = Join-Path (Get-Location) 'node_modules/.bin/wrangler.cmd'
    if (Test-Path $localWrangler) { & $localWrangler deploy } else { npx --yes wrangler@3.80.0 deploy }
  }
}

if (-not $SkipRules) {
  Invoke-Step 'Deploy Firestore rules and indexes' {
    $env:FIREBASE_HOSTING_UPLOAD_CONCURRENCY = '1'
    Set-Location (Join-Path $root 'firebase')
    npx --yes firebase-tools@13.35.1 deploy --only firestore:rules,firestore:indexes --project $FirebaseProject --non-interactive
  }
}

$defines = @(
  '--dart-define=API_BASE_URL=' + $ApiBaseUrl,
  '--dart-define=APP_ENV=production'
)

if (-not $SkipWeb) {
  foreach ($app in @('student_app', 'admin_dashboard', 'provider_dashboard')) {
    Invoke-Step "Build web: $app" {
      Set-Location (Join-Path $root "apps/$app")
      & $flutterCmd build web --release @defines
    }
  }

  Invoke-Step 'Prepare Firebase Hosting copies' {
    $hosting = Join-Path $root 'firebase/hosting'
    foreach ($pair in @(@('student_app', 'student'), @('admin_dashboard', 'admin'), @('provider_dashboard', 'provider'))) {
      $source = Join-Path $root "apps/$($pair[0])/build/web"
      $target = Join-Path $hosting $pair[1]
      if (Test-Path $target) { Remove-Item -Recurse -Force $target }
      New-Item -ItemType Directory -Force -Path $target | Out-Null
      Copy-Item -Path (Join-Path $source '*') -Destination $target -Recurse -Force
    }
  }
}

if (-not $SkipApk) {
  Invoke-Step 'Build student APK' {
    Set-Location (Join-Path $root 'apps/student_app')
    & $flutterCmd build apk --release @defines
  }
}

if (-not $SkipHosting) {
  Invoke-Step 'Deploy Firebase Hosting targets' {
    $env:FIREBASE_HOSTING_UPLOAD_CONCURRENCY = '1'
    Set-Location (Join-Path $root 'firebase')
    npx --yes firebase-tools@13.35.1 deploy --only hosting:student,hosting:admin,hosting:provider --project $FirebaseProject --non-interactive
  }
}

Write-Host "`nDeployment complete." -ForegroundColor Green
