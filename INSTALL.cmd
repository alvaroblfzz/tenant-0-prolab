@echo off
title Tenant 0 - install - keep this window open
rem Double-click me. Installs VirtualBox + Vagrant if needed, builds the lab,
rem checks it and shows how to play. Safe to run again: it continues where it left off.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0lab.ps1" install
echo.
pause
