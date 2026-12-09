@echo off
rem Install launcher: Strata + StaffDeck offline kit (target machine)
rem Pure ASCII on purpose - BOM or non-ASCII chars break cmd.exe parsing.
rem install-offline.ps1 has an ASCII filename, so call it directly.

setlocal
cd /d "%~dp0"

if not exist "%~dp0install-offline.ps1" (
    echo [ERROR] install-offline.ps1 not found next to this .bat
    echo [ERROR] The offline kit folder is incomplete. Re-copy it.
    pause
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-offline.ps1" -NoPause
if errorlevel 1 (
    echo.
    echo [FAILED] Install script exited with an error. See messages above.
) else (
    echo.
    echo [DONE] Install finished. Check the report files in this folder.
)
pause