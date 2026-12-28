@echo off
rem ============================================================
rem dev-open.bat  [port]
rem   Developer helper: start the local dev server and open it in the browser.
rem   Edit DEV_CMD / DEV_PATH for the project. Run from anywhere (cd to project root).
rem   Default: package.json "dev" script if present (port 5173 = Vite default, DEV_PATH empty),
rem            else serve-screens.py (source/ and styles/ only; hides dotfiles and .env*) on port 8125.
rem   For npm, the port is passed as --port (Vite style; edit DEV_CMD for other servers).
rem   If the port is already in use (e.g. Claude Code's server), skip starting and only open the browser.
rem ============================================================
setlocal EnableExtensions
pushd "%~dp0..\.."

set "PORT=%~1"
set "DEV_PATH=/styles/layouts/common-layout/demo/common-parts.html"
if not exist "styles\layouts\common-layout\demo\common-parts.html" set "DEV_PATH=/styles/layouts/common-layout/templates/base.html"
set "DEV_CMD="

if exist package.json (
  powershell -NoProfile -Command "if ((Get-Content -Raw package.json | ConvertFrom-Json).scripts.dev) { exit 0 } else { exit 1 }" >nul 2>&1 && (
    set "DEV_CMD=npm run dev"
    set "DEV_PATH="
  )
)
if not defined DEV_CMD if not defined PORT set "PORT=8125"
if not defined DEV_CMD set "DEV_CMD=python -I -B tools\dev\serve-screens.py %PORT%"
if "%PORT%"=="" set "PORT=5173"
if "%DEV_CMD%"=="npm run dev" set "DEV_CMD=npm run dev -- --port %PORT%"

rem skip start when the port is already listening
netstat -ano | findstr /R /C:":%PORT% .*LISTENING" >nul 2>&1
if not errorlevel 1 (
  echo port %PORT% is already in use. Skip starting the server and open the browser.
  goto :open
)

start "dev-server" cmd /k %DEV_CMD%
rem wait for the server to come up, then open the browser
powershell -NoProfile -Command "Start-Sleep -Seconds 3"

:open
start "" "http://localhost:%PORT%%DEV_PATH%"
popd
