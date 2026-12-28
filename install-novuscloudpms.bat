@echo off
setlocal EnableExtensions

:: ============================================================================
:: Novus CloudPMS - Windows Host Service & LAN Installer
:: Place this file in your project root alongside:
::   .\tools\nssm.exe
::   .\backend\server.js
:: Right-click -> "Run as administrator"
:: ============================================================================

:: 1. Require Administrator privileges
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [ERROR] Please right-click this file and select "Run as administrator".
    pause
    exit /b 1
)

:: 2. Dynamic paths & settings (no hardcoded Desktop or username paths)
set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"
set "BACKEND_DIR=%ROOT_DIR%\backend"
set "LOG_DIR=%BACKEND_DIR%\logs"
set "NSSM=%ROOT_DIR%\tools\nssm.exe"
set "SERVICE_NAME=novuscloudpms"
set "DISPLAY_NAME=Novus CloudPMS Backend"
set "APP_PORT=3000"

echo ============================================================================
echo   Installing %DISPLAY_NAME% from: %ROOT_DIR%
echo ============================================================================
echo.

:: 3. Verify required files exist
if not exist "%NSSM%" (
    echo [ERROR] Missing "%NSSM%".
    pause
    exit /b 1
)
if not exist "%BACKEND_DIR%\server.js" (
    echo [ERROR] Missing "%BACKEND_DIR%\server.js".
    pause
    exit /b 1
)

:: 4. Detect Node.js automatically
set "NODE_EXE="
for /f "delims=" %%i in ('where node 2^>nul') do (
    if not defined NODE_EXE set "NODE_EXE=%%i"
)
if not defined NODE_EXE (
    if exist "C:\Program Files\nodejs\node.exe" set "NODE_EXE=C:\Program Files\nodejs\node.exe"
)
if not defined NODE_EXE (
    echo [ERROR] Node.js was not found. Install Node.js first, then re-run this script.
    pause
    exit /b 1
)
echo [OK] Node.js found at: %NODE_EXE%

:: 5. Ensure logs folder exists
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"

:: 6. Remove any previous service instance cleanly so re-running is safe
sc query "%SERVICE_NAME%" >nul 2>&1
if %errorlevel% equ 0 (
    echo [INFO] Removing existing "%SERVICE_NAME%" service...
    "%NSSM%" stop "%SERVICE_NAME%" >nul 2>&1
    "%NSSM%" remove "%SERVICE_NAME%" confirm >nul 2>&1
    timeout /t 2 /nobreak >nul
)

:: 7. Install and configure the NSSM service
echo [INFO] Installing "%SERVICE_NAME%" via NSSM...
"%NSSM%" install "%SERVICE_NAME%" "%NODE_EXE%" server.js
"%NSSM%" set "%SERVICE_NAME%" DisplayName "%DISPLAY_NAME%"
"%NSSM%" set "%SERVICE_NAME%" Description "Novus CloudPMS Node.js API and static server"
"%NSSM%" set "%SERVICE_NAME%" AppDirectory "%BACKEND_DIR%"
"%NSSM%" set "%SERVICE_NAME%" AppParameters "server.js"
"%NSSM%" set "%SERVICE_NAME%" Start SERVICE_AUTO_START
"%NSSM%" set "%SERVICE_NAME%" AppStdout "%LOG_DIR%\out.log"
"%NSSM%" set "%SERVICE_NAME%" AppStderr "%LOG_DIR%\err.log"
"%NSSM%" set "%SERVICE_NAME%" AppRotateFiles 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateOnline 1
"%NSSM%" set "%SERVICE_NAME%" AppRotateBytes 10485760
"%NSSM%" set "%SERVICE_NAME%" AppRestartDelay 5000
"%NSSM%" set "%SERVICE_NAME%" AppExit Default Restart

:: 8. Configure MongoDB dependency & startup order (if MongoDB service is installed)
sc query MongoDB >nul 2>&1
if %errorlevel% equ 0 (
    echo [INFO] Configuring MongoDB dependency, startup order, and recovery...
    "%NSSM%" set "%SERVICE_NAME%" DependOnService MongoDB
    sc config MongoDB start= auto >nul
    sc failure MongoDB reset= 86400 actions= restart/10000/restart/10000/restart/10000 >nul
) else (
    echo [WARN] MongoDB Windows service not found. Skipping DependOnService.
)

:: 9. Configure delayed auto-start, crash recovery, and HDD boot timeout (180s)
sc config "%SERVICE_NAME%" start= delayed-auto >nul
sc failure "%SERVICE_NAME%" reset= 86400 actions= restart/10000/restart/10000/restart/10000 >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control" /v ServicesPipeTimeout /t REG_DWORD /d 180000 /f >nul

:: 10. Add Windows Firewall rule for LAN access (remove old duplicate first)
echo [INFO] Allowing TCP port %APP_PORT% on Private networks...
netsh advfirewall firewall delete rule name="Novus CloudPMS Port %APP_PORT%" >nul 2>&1
netsh advfirewall firewall add rule name="Novus CloudPMS Port %APP_PORT%" dir=in action=allow protocol=TCP localport=%APP_PORT% profile=private >nul

:: 11. Start MongoDB (if stopped) and start Novus CloudPMS
sc query MongoDB >nul 2>&1
if %errorlevel% equ 0 (
    net start MongoDB >nul 2>&1
)
echo [INFO] Starting "%SERVICE_NAME%"...
"%NSSM%" start "%SERVICE_NAME%"
timeout /t 3 /nobreak >nul
"%NSSM%" status "%SERVICE_NAME%"

echo.
echo ============================================================================
echo   Setup complete!
echo   Local URL : http://127.0.0.1:%APP_PORT%
echo   Logs      : %LOG_DIR%
echo.
echo   This host PC's IPv4 address(es) for LAN devices:
ipconfig | findstr /i "IPv4"
echo ============================================================================
pause
endlocal