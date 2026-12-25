@echo off
setlocal
python "%~dp0scripts\bio_forge.py" %*
exit /b %errorlevel%
