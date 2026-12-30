@echo off
rem M17 v3e (null-audio fire-cutscene test) PC Vulkan proxy gameplay launcher (pad route + Toy Pad prompt sidecar). Args: android-opt-nullaudio ^| android-opt-sdldummy ^| dryrun ^<arm^>
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RUN-VK3e.ps1" %*
exit /b %ERRORLEVEL%
