@echo off
rem ============================================================
rem electron-build.bat  [run|pack]      (HTML/JS projects only)
rem   run  : wrap the web files in Electron and launch (default)
rem   pack : build a Windows installer/portable exe with electron-builder
rem   Creates electron\ (main.js, package.json) on first run. Existing files are never overwritten.
rem   Web root: WEB_ROOT below (the folder containing index.html).
rem   Requires Node.js / npm.
rem ============================================================
setlocal EnableExtensions
pushd "%~dp0..\.."

set "MODE=%~1"
if "%MODE%"=="" set "MODE=run"
set "WEB_ROOT=."

where npm >nul 2>&1 || (echo [electron-build] Node.js / npm not found. & popd & exit /b 2)
if not exist "%WEB_ROOT%\index.html" (echo [electron-build] %WEB_ROOT%\index.html not found. Edit WEB_ROOT. & popd & exit /b 2)

if not exist electron mkdir electron
rem Not a parenthesized block: a ")" in an echoed line would close it.
if exist electron\main.js goto :main_done
> electron\main.js echo const { app, BrowserWindow } = require('electron');
>> electron\main.js echo const path = require('path');
>> electron\main.js echo function createWindow() {
>> electron\main.js echo   const win = new BrowserWindow({ width: 1280, height: 800, minWidth: 960, minHeight: 600, webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true } });
>> electron\main.js echo   const base = app.isPackaged ? 'web' : '..';
>> electron\main.js echo   win.loadFile(path.join(__dirname, base, process.env.WEB_ROOT ^|^| '%WEB_ROOT%', 'index.html'));
>> electron\main.js echo }
>> electron\main.js echo app.whenReady().then(createWindow);
>> electron\main.js echo app.on('window-all-closed', () =^> app.quit());
:main_done
if not exist electron\package.json (
  > electron\package.json echo {
  >> electron\package.json echo   "name": "app-electron", "version": "1.0.0", "main": "main.js",
  >> electron\package.json echo   "build": { "appId": "local.app", "directories": { "output": "dist-electron" }, "files": ["main.js", { "from": "../", "to": "web", "filter": ["**/*", "!electron/**", "!node_modules/**", "!.git/**", "!.claude*/**", "!**/.env*", "!**/*secret*", "!**/*.{pem,key,pfx,p12}"] }], "win": { "target": ["nsis", "portable"] } }
  >> electron\package.json echo }
)

pushd electron
rem Keep the prompt outside a parenthesized block, or %ANS% expands before input.
if exist node_modules goto :launch
set "ANS="
set /p ANS=Install electron and electron-builder with npm? This changes devDependencies. [y/N]:
if /i not "%ANS%"=="y" (echo Cancelled.& popd & popd & exit /b 1)
call npm install --save-dev electron electron-builder || (popd & popd & exit /b 1)

:launch
if /i "%MODE%"=="pack" (
  call npx electron-builder --win || (popd & popd & exit /b 1)
) else (
  call npx electron .
)
popd & popd
