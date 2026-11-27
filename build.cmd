@echo off
rem Builds Ultra-W Tiling for Windows: windows\dist\UltraWTiling.exe
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows\build.ps1" %*
exit /b %errorlevel%
