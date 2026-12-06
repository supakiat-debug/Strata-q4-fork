@echo off
rem Build Strata engine 0.1.73 for Qwen4-35B-A3B (geometry q4_lite), AVX1 floor, CUDA sm_75+sm_86
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 1
set VENV=C:\Llama\Strata-main\.venv\Scripts
set SRC=C:\Llama\Strata-q4\Strata-main\engine
set BLD=C:\Llama\Strata-q4\build
"%VENV%\cmake.exe" -G Ninja -DCMAKE_MAKE_PROGRAM=C:\Llama\Strata-main\.venv\Scripts\ninja.exe -S "%SRC%" -B "%BLD%" -DCMAKE_BUILD_TYPE=Release -DSTRATA_ENABLE_CUDA=ON -DSTRATA_BUILD_TESTS=OFF "-DCMAKE_CUDA_ARCHITECTURES=75;86" "-DCMAKE_CUDA_COMPILER=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v13.0\bin\nvcc.EXE" "-DCUDAToolkit_ROOT=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v13.0" -DSTRATA_GEOMETRY=q4_lite -DSTRATA_ISA_FLOOR=avx || exit /b 1
"%VENV%\cmake.exe" --build "%BLD%" --target strata -j 24 || exit /b 1
echo BUILD-OK
exit /b 0
