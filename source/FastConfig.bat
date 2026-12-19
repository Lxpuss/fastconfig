@echo off
rem Launches Tryhard Switch without a console window.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0TryhardSwitch.ps1"