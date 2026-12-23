@echo off
setlocal
set "ACT=%~1"
if "%ACT%"=="" set "ACT=help"
shift
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\dev.ps1" "%ACT%" %*
exit /b %errorlevel%
