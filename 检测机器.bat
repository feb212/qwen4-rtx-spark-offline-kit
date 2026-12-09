@echo off
rem Machine-check launcher (target machine, before installing)
rem Pure ASCII on purpose. The PowerShell checker is located by the for-loop
rem below: the kit root contains exactly two .ps1 files; install-offline.ps1
rem is excluded, so the remaining one is the checker.

setlocal
cd /d "%~dp0"

set "PS1="
for %%f in ("%~dp0*.ps1") do (
    if /i not "%%~nxf"=="install-offline.ps1" set "PS1=%%~f"
)

if not defined PS1 (
    echo [ERROR] Checker script not found next to this .bat
    echo [ERROR] The offline kit folder is incomplete. Re-copy it.
    pause
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" -NoPause
pause