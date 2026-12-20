@echo off
setlocal DisableDelayedExpansion
set "ERRORLEVEL="
rem Runs the PowerShell implementation from cmd. All arguments, including -Verify, are forwarded.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0create-junctions.ps1" %*
exit /b %ERRORLEVEL%
