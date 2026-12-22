# Builds the production Android APK (APP_ENV=production).
#
# The API base URL is pinned to the production Render backend by the app
# itself when APP_ENV=production, so this APK can never target a local or
# test server. The API_BASE_URL define is still passed for completeness.
#
# Usage:
#   .\scripts\deployment\build-production-apk.ps1

$ErrorActionPreference = "Stop"

Set-Location (Join-Path $PSScriptRoot "..\..\mobile")

Write-Host "Building production APK (APP_ENV=production) ..."
flutter build apk --release `
    --dart-define=APP_ENV=production `
    --dart-define=API_BASE_URL=https://farmate-ai-api.onrender.com

Write-Host "APK written to build/app/outputs/flutter-apk/app-release.apk"
