@echo off
rem Tenant 0 for Windows: runs lab.ps1 even where PowerShell blocks scripts
rem (the default on a new PC). Same commands:  lab setup / lab up / lab info ...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0lab.ps1" %*
exit /b %ERRORLEVEL%
