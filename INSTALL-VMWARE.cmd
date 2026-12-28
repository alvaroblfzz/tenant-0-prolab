@echo off
title Tenant 0 - install (VMware) - keep this window open
rem Double-click me to build the lab on VMware Workstation Pro instead of VirtualBox
rem (for VirtualBox use INSTALL.cmd). Installs what is missing, builds the lab, checks it
rem and shows how to play. Safe to run again: it continues where it left off.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0lab.ps1" install vmware
echo.
pause
