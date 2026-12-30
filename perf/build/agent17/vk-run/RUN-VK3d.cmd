@echo off
rem M17 phase 3 v3d PC Vulkan proxy gameplay launcher (pad route + Toy Pad prompt sidecar). Args: default ^| android-b ^| android-opt ^| xd3d12 ^| android-opt-rbn ^| xd3d12-rb0 ^| dryrun ^<arm^>
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK3d.ps1" %*
exit /b %ERRORLEVEL%
