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
  # Native tools (flutter, wrangler, firebase) legitimately write warnings to
  # stderr. Do not let PowerShell's Stop preference turn those into exceptions;
  # rely on the native exit code instead.
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $action 2>&1 | ForEach-Object { Write-Host $_ }
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previous
  }
  if ($code -ne 0 -and $null -ne $code) {
    throw "$name failed with exit code $code"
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

# Parenthesise each element: in PowerShell the comma binds tighter than `+`,
# so the unparenthesised form collapsed into one argument and injected the
# second define into API_BASE_URL itself.
$defines = @(
  ('--dart-define=API_BASE_URL=' + $ApiBaseUrl),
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
  Set-Location (Join-Path $root 'firebase')
  $env:FIREBASE_HOSTING_UPLOAD_CONCURRENCY = '1'
  # Release each target separately: a failed upload in a multi-target deploy can
  # leave successfully uploaded targets unreleased, silently serving stale code.
  foreach ($target in @('student', 'admin', 'provider')) {
    $released = $false
    for ($attempt = 1; $attempt -le 3 -and -not $released; $attempt++) {
      Write-Host "`n== Deploy hosting:$target (attempt $attempt) ==" -ForegroundColor Cyan
      $previous = $ErrorActionPreference
      $ErrorActionPreference = 'Continue'
      try {
        npx --yes firebase-tools@13.35.1 deploy --only "hosting:$target" --project $FirebaseProject --non-interactive 2>&1 | ForEach-Object { Write-Host $_ }
        $released = ($LASTEXITCODE -eq 0)
      } finally {
        $ErrorActionPreference = $previous
      }
    }
    if (-not $released) { throw "hosting:$target failed after 3 attempts" }
  }
}

Write-Host "`nDeployment complete." -ForegroundColor Green
