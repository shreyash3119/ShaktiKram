@echo off
setlocal
title ShaktiKram Backend Startup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0backend\scripts\Start-Backend.ps1"
set "result=%errorlevel%"
echo.
pause
exit /b %result%
