@echo off
rem M17 phase 2 v2 PC Vulkan proxy launcher (scripted pad route). Args: default ^| android ^| dryrun default ^| dryrun android
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK2.ps1" %*
exit /b %ERRORLEVEL%
