@echo off
rem M17 phase 3 v3b PC Vulkan proxy gameplay launcher (pad route + Toy Pad prompt sidecar). Args: default ^| android-b ^| android-opt ^| xd3d12 ^| dryrun ^<arm^>
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK3c.ps1" %*
exit /b %ERRORLEVEL%
