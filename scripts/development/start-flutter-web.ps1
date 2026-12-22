# Runs the Flutter app in Chrome on the fixed port 3000 in the local
# test environment (APP_ENV=test).
#
# Usage:
#   .\scripts\development\start-flutter-web.ps1                       # local backend at 127.0.0.1:8000
#   .\scripts\development\start-flutter-web.ps1 -ApiBaseUrl "http://192.168.1.10:8000"  # LAN backend
#
# -ApiBaseUrl is the host WITHOUT a path; /api/v1 is appended by the app.
# For physical devices on your network, pass the LAN IP of the machine
# running the backend (same value as scripts/development/start-backend-test.ps1).

param(
    [string]$ApiBaseUrl = ""
)

$ErrorActionPreference = "Stop"

Set-Location (Join-Path $PSScriptRoot "..\..\mobile")

$defines = @("--dart-define=APP_ENV=test")

if ($ApiBaseUrl) {
    $defines += "--dart-define=API_BASE_URL=$ApiBaseUrl"
}

Write-Host "Starting Flutter Web in test environment on http://localhost:3000 ..."
flutter run -d chrome --web-port 3000 @defines
