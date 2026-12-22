# Starts the FastAPI backend in the local test environment (APP_ENV=test).
#
# The test environment configuration is loaded from backend/.env.test
# automatically by the app when APP_ENV=test. Real environment variables
# always win over the dotenv files.
#
# Usage:
#   .\scripts\development\start-backend-test.ps1
#   .\scripts\development\start-backend-test.ps1 -LanOrigin "http://192.168.1.10:3000"
#
# -LanOrigin optionally adds a LAN browser origin to the CORS allow-list
# (needed when the Flutter Web app runs on another device on the network).

param(
    [string]$LanOrigin = ""
)

$ErrorActionPreference = "Stop"

Set-Location (Join-Path $PSScriptRoot "..\..\backend")

$env:APP_ENV = "test"

if ($LanOrigin) {
    $env:ALLOWED_ORIGINS = $LanOrigin
}

Write-Host "Starting backend in test environment (APP_ENV=test) on http://localhost:8000 ..."
uv run uvicorn app.main:app --reload --port 8000
