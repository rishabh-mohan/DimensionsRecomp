@echo off
rem E17.4: OPT out-of-tree xenos+Vulkan build (game native GPU OFF) against sdk-src-opt (memory cuts, see patches\).
rem The SDK CMakeLists.txt:258-260 writes libs/dlls to ${REXGLUE_ROOT}/out, so REXSDK_DIR is a separate copy (sdk-src-opt).
rem Builds legodimensions AND rexgpu-xenos (the plugin is not a dependency of the game target).
setlocal
set ROOT=<workspace>
set TC=%ROOT%/toolchain/llvm-23.1.6/bin
set BLD=%ROOT%/build/agent17/vk-build-opt
set VSC=C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake
set CMAKE=%VSC%\CMake\bin\cmake.exe
set JOBS=%1
if "%JOBS%"=="" set JOBS=6
set PATH=%VSC%\Ninja;%PATH%
echo [%date% %time%] configure
"%CMAKE%" -S "%ROOT%/DimensionsRecomp/rexlego" -B "%BLD%" -G Ninja ^
  -DCMAKE_MAKE_PROGRAM="%VSC%/Ninja/ninja.exe" ^
  -DCMAKE_BUILD_TYPE=Release ^
  -DCMAKE_C_COMPILER="%TC%/clang.exe" -DCMAKE_CXX_COMPILER="%TC%/clang++.exe" ^
  -DCMAKE_RC_COMPILER="C:/Program Files (x86)/Windows Kits/10/bin/10.0.22621.0/x64/rc.exe" ^
  -DREXSDK_DIR="%ROOT%/build/agent17/sdk-src-opt" ^
  -DLEGODIMENSIONS_NATIVE_GPU=OFF -DREXGLUE_USE_VULKAN=ON -DREXGLUE_USE_D3D12=ON || exit /b 3
echo [%date% %time%] build -j%JOBS%
"%CMAKE%" --build "%BLD%" --target legodimensions rexgpu-xenos -- -k 0 -j%JOBS% || exit /b 4
echo [%date% %time%] BUILD OK
exit /b 0
