@echo off
setlocal EnableExtensions

:: ============================================================================
:: Novus CloudPMS - Windows Host Service & Firewall Uninstaller
:: Place this file in your project root alongside:
::   .\tools\nssm.exe
:: Right-click -> "Run as administrator"
:: ============================================================================

:: 1. Require Administrator privileges
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [ERROR] Please right-click this file and select "Run as administrator".
    pause
    exit /b 1
)

:: 2. Dynamic paths & settings (must match install-novuscloudpms.bat)
set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"
set "NSSM=%ROOT_DIR%\tools\nssm.exe"
set "SERVICE_NAME=novuscloudpms"
set "APP_PORT=3000"
set "FIREWALL_RULE=Novus CloudPMS Port %APP_PORT%"
set "BACKUP_TASK=NovusCloudPMS Daily Backup"

echo ============================================================================
echo   Uninstalling %SERVICE_NAME% service and firewall rule...
echo ============================================================================
echo.

:: 3. Stop and remove the Windows service
sc query "%SERVICE_NAME%" >nul 2>&1
if %errorlevel% equ 0 (
    echo [INFO] Stopping "%SERVICE_NAME%"...
    if exist "%NSSM%" (
        "%NSSM%" stop "%SERVICE_NAME%" >nul 2>&1
        timeout /t 2 /nobreak >nul
        echo [INFO] Removing "%SERVICE_NAME%" via NSSM...
        "%NSSM%" remove "%SERVICE_NAME%" confirm
    ) else (
        echo [WARN] "%NSSM%" not found; falling back to sc stop/delete.
        sc stop "%SERVICE_NAME%" >nul 2>&1
        timeout /t 2 /nobreak >nul
        sc delete "%SERVICE_NAME%"
    )
) else (
    echo [OK] Service "%SERVICE_NAME%" is not installed.
)

:: 4. Remove the Windows Firewall rule
netsh advfirewall firewall show rule name="%FIREWALL_RULE%" >nul 2>&1
if %errorlevel% equ 0 (
    echo [INFO] Removing firewall rule "%FIREWALL_RULE%"...
    netsh advfirewall firewall delete rule name="%FIREWALL_RULE%" >nul
    echo [OK] Firewall rule removed.
) else (
    echo [OK] Firewall rule "%FIREWALL_RULE%" not found.
)

:: 5. Remove the optional scheduled daily backup task if it exists
schtasks /query /tn "%BACKUP_TASK%" >nul 2>&1
if %errorlevel% equ 0 (
    echo [INFO] Removing scheduled task "%BACKUP_TASK%"...
    schtasks /delete /tn "%BACKUP_TASK%" /f >nul
    echo [OK] Scheduled backup task removed.
)

echo.
echo ============================================================================
echo   Uninstall complete!
echo   NOTE: Your MongoDB database, project files, and backups were NOT deleted.
echo ============================================================================
pause
endlocal