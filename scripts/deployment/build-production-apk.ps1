# Builds and validates the production Android APK (APP_ENV=production).
#
# Production builds explicitly select the production Render backend. The app
# pins this HTTPS endpoint whenever APP_ENV=production; release builds fail
# validation if APP_ENV is missing or is not "production".
#
# Usage:
#   .\scripts\deployment\build-production-apk.ps1
#   .\scripts\deployment\build-production-apk.ps1 -SkipClean

param(
    [switch]$SkipClean
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$mobileDir = Join-Path $repoRoot "mobile"
$productionAppEnv = "production"
$productionApiBaseUrl = "https://farmate-ai-api.onrender.com"
$forbiddenAotUrls = @(
    "http://10.0.2.2:8000",
    "http://127.0.0.1:8000",
    "http://localhost:8000"
)

Push-Location $mobileDir
try {
    if (-not $SkipClean) {
        Write-Host "Cleaning stale Flutter build artifacts ..."
        & flutter clean
        if ($LASTEXITCODE -ne 0) { throw "flutter clean failed with exit code $LASTEXITCODE" }
    }

    & flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed with exit code $LASTEXITCODE" }

    Write-Host "Building production APK (APP_ENV=$productionAppEnv, API_BASE_URL=$productionApiBaseUrl) ..."
    & flutter build apk --release `
        --target-platform android-arm64 `
        --android-project-arg=disable-abi-filtering=true `
        --dart-define=APP_ENV=$productionAppEnv `
        --dart-define=API_BASE_URL=$productionApiBaseUrl
    if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed with exit code $LASTEXITCODE" }

    $builtApk = Join-Path $mobileDir "build\app\outputs\flutter-apk\app-release.apk"
    if (-not (Test-Path -LiteralPath $builtApk)) {
        throw "Built APK not found: $builtApk"
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($builtApk)
    try {
        $appEntry = $zip.GetEntry("lib/arm64-v8a/libapp.so")
        if ($null -eq $appEntry) {
            throw "ARM64 AOT library lib/arm64-v8a/libapp.so is missing from $builtApk"
        }
        $stream = $appEntry.Open()
        $memory = New-Object System.IO.MemoryStream
        try {
            $stream.CopyTo($memory)
        } finally {
            $stream.Dispose()
        }
        $aotText = [System.Text.Encoding]::ASCII.GetString($memory.ToArray())
        $memory.Dispose()

        $nonArm64Libs = @(
            $zip.Entries |
                Where-Object {
                    $_.FullName.StartsWith("lib/") -and
                    -not $_.FullName.StartsWith("lib/arm64-v8a/")
                } |
                ForEach-Object { $_.FullName }
        )
        if ($nonArm64Libs.Count -gt 0) {
            throw "APK contains non-ARM64 native libraries: $($nonArm64Libs -join ', ')"
        }
    } finally {
        $zip.Dispose()
    }

    if (-not $aotText.Contains($productionApiBaseUrl)) {
        throw "Compiled AOT snapshot does not contain the production API URL: $productionApiBaseUrl"
    }
    Write-Host "AOT production URL present: $productionApiBaseUrl"

    foreach ($forbiddenUrl in $forbiddenAotUrls) {
        $occurrences = ([regex]::Matches($aotText, [regex]::Escape($forbiddenUrl))).Count
        Write-Host "AOT development URL count ($forbiddenUrl): $occurrences"
        if ($occurrences -gt 0) {
            throw "Compiled AOT snapshot contains development API URL: $forbiddenUrl"
        }
    }

    $pubspec = Get-Content -LiteralPath (Join-Path $mobileDir "pubspec.yaml") -Raw
    if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$') {
        throw "Could not parse versionName+versionCode from mobile/pubspec.yaml"
    }
    $versionName = $Matches[1]
    $versionCode = $Matches[2]

    $outputDir = Join-Path $mobileDir ".local-testing"
    New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
    $releaseApk = Join-Path $outputDir "FarmMate-AI-$versionName-$versionCode-PRODUCTION.apk"
    Copy-Item -LiteralPath $builtApk -Destination $releaseApk -Force

    $sha256 = (Get-FileHash -LiteralPath $releaseApk -Algorithm SHA256).Hash
    Write-Host "Validated production APK: $releaseApk"
    Write-Host "SHA-256: $sha256"
} finally {
    Pop-Location
}
