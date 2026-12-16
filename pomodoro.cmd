@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0pomodoro.ps1" %*
exit /b %errorlevel%
