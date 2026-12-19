@echo off
rem Rescue button: resets screen, image and Fortnite graphics to normal, then shows the result.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0TryhardSwitch.ps1" -Reset