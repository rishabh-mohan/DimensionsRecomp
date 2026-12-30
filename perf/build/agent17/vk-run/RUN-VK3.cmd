@echo off
rem M17 phase 3 v3 PC Vulkan proxy gameplay launcher (pad route + Toy Pad prompt sidecar). Args: default ^| android-b ^| android-opt ^| dryrun ^<arm^>
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK3.ps1" %*
exit /b %ERRORLEVEL%
