@echo off
rem Build the Strata engine for Qwen4-35B-A3B - ONE engine serves BOTH
rem quantizations (UD-Q4_K_M and UD-Q8_K_XL): q4_lite is the model shape,
rem not a quant name.  Repo-relative: this builds the repo's own engine/ tree.
rem Machine-specific lines to edit: vcvars path, VENV, CUDA.  BLD defaults to
rem <repo>\build-q4lite - point it at your own build dir to reuse one.
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 1
set VENV=C:\Llama\Strata-main\.venv\Scripts
for %%i in ("%~dp0..\..") do set "REPO=%%~fi"
set SRC=%REPO%\engine
set BLD=%REPO%\build-q4lite
set CUDA=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v13.0
"%VENV%\cmake.exe" -G Ninja -DCMAKE_MAKE_PROGRAM=%VENV%\ninja.exe -S "%SRC%" -B "%BLD%" -DCMAKE_BUILD_TYPE=Release -DSTRATA_ENABLE_CUDA=ON -DSTRATA_BUILD_TESTS=OFF "-DCMAKE_CUDA_ARCHITECTURES=75;86" "-DCMAKE_CUDA_COMPILER=%CUDA%\bin\nvcc.EXE" "-DCUDAToolkit_ROOT=%CUDA%" -DSTRATA_GEOMETRY=q4_lite -DSTRATA_ISA_FLOOR=avx || exit /b 1
"%VENV%\cmake.exe" --build "%BLD%" --target strata -j 24 || exit /b 1
echo BUILD-OK
exit /b 0
