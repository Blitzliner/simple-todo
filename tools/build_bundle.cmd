@echo off
rem Startet tools\build_bundle.ps1 ohne Aenderung der PowerShell-Ausfuehrungsrichtlinie.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_bundle.ps1" %*
echo.
pause
