@echo off
rem M17 phase 2 PC Vulkan proxy launcher. Args: default ^| android ^| dryrun default ^| dryrun android
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK.ps1" %*
exit /b %ERRORLEVEL%
