@echo off
setlocal
set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"
set "NSSM=%ROOT_DIR%\tools\nssm.exe"
set "BACKEND_DIR=%ROOT_DIR%\backend"

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [ERROR] Right-click and "Run as administrator".
    pause & exit /b 1
)

echo [1/4] Stopping novuscloudpms...
"%NSSM%" stop novuscloudpms

echo [2/4] Pulling latest code...
cd /d "%ROOT_DIR%"
git pull

echo [3/4] Updating dependencies (if package.json changed)...
cd /d "%BACKEND_DIR%"
call npm install --omit=dev

echo [4/4] Starting novuscloudpms...
"%NSSM%" start novuscloudpms
"%NSSM%" status novuscloudpms
pause
endlocal