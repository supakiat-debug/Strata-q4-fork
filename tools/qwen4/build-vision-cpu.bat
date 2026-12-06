@echo off
rem Build strata-vision.exe - Strata's own-tower CPU picture reader for
rem AVX1+F16C machines (no AVX2/FMA): the Xeon E5-2697 v2 origin host uses
rem it for Qwen4 vision.  Repo-relative: builds the repo's own
rem terminal\tools\vision tree.  Edit vcvars / VENV to your machine.
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 1
set VENV=C:\Llama\Strata-main\.venv\Scripts
for %%i in ("%~dp0..\..") do set "REPO=%%~fi"
set BLD=%REPO%\build-vision
"%VENV%\cmake.exe" -G Ninja -DCMAKE_MAKE_PROGRAM=%VENV%\ninja.exe -S "%REPO%\terminal\tools\vision" -B "%BLD%" -DCMAKE_BUILD_TYPE=Release -DSTRATA_VISION_CUDA=OFF -DSTRATA_PORTABLE=OFF -DSTRATA_ISA_FLOOR=avx_f16c
if errorlevel 1 exit /b 1
"%VENV%\cmake.exe" --build "%BLD%" --target strata-vision -j 12
if errorlevel 1 exit /b 1
echo VISION-BUILD-OK
