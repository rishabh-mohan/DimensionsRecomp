@echo off
rem M17 phase 3 v3b PC Vulkan proxy gameplay launcher (pad route + Toy Pad prompt sidecar). Args: default ^| android-b ^| android-opt ^| dryrun ^<arm^>
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK3b.ps1" %*
exit /b %ERRORLEVEL%
