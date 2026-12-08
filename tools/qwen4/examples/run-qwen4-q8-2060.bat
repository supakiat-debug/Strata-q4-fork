@echo off
title Strata Qwen4-35B-A3B UD-Q8_K_XL experiment on RTX 2060, CUDA index 1
rem EXPERIMENT FILE: Q8_K_XL on the 2060, port 8082. The 3060 on index 0 keeps
rem serving Q8 on port 8080 - this file never touches it. Config:
rem strata-qwen4-q8-2060.json with gpu=1, port=8082, log strata-qwen4-q8-2060.log
rem If the 2060 does not answer as CUDA index 1, follow the RUNBOOK first:
rem C:\Users\Supk\dsh\nvu\RUNBOOK-unlock-3060-2060.md
rem
rem PORT GUARD: if 8082 already answers, say WHAT answers there - a leftover
rem llama.cpp page often squats on test ports from earlier experiments.
setlocal
set "SPORT=8082"
set "PROBE=%TEMP%\q8probe2060.txt"
del "%PROBE%" >nul 2>&1
curl.exe -s -m 4 -o "%PROBE%" http://127.0.0.1:%SPORT%/
set "SZ=0"
if not exist "%PROBE%" goto free
for %%A in ("%PROBE%") do set "SZ=%%~zA"
if %SZ% LSS 5 goto free
findstr /i /c:"<title>Strata" "%PROBE%" >nul 2>&1
if not errorlevel 1 goto strataup
findstr /i /c:"<title>" "%PROBE%" >nul 2>&1
if not errorlevel 1 goto otherweb
goto unknown
:strataup
echo A Strata server already answers on %SPORT% - Q8 on the 2060 is probably up.
echo Open http://127.0.0.1:%SPORT%/ in the browser instead of starting twice.
pause
exit /b 1
:otherweb
echo Port %SPORT% is taken by some OTHER web page - it is not Strata.
echo Close that window first, then start this again.
pause
exit /b 1
:unknown
echo Something non-HTML listens on port %SPORT% - close it before starting.
pause
exit /b 1
:free
rem --- vision on the CPU: the reader and the mmproj must exist for pictures ---
if not exist "C:\Llama\Strata-q4\build\strata-vision.exe" echo WARNING: strata-vision.exe missing - pictures stay off. Rebuild it with build-vision-cpu.bat
if not exist "C:\Llama\Strata-data\models\mmproj-Qwen4-35B-A3B-F16.gguf" echo WARNING: mmproj-Qwen4-35B-A3B-F16.gguf missing - pictures stay off.
if not exist "C:\Llama\Strata-data\packs\qwen4-35b-a3b-ud-q8_k_xl\index.txt" echo WARNING: Q8 pack index.txt missing - the Q8 pack is not ready on this machine.

del "%PROBE%" >nul 2>&1
cd /d "C:\Llama\Strata-q4\Strata-main"
"C:\Llama\Strata-main\.venv\Scripts\python.exe" "C:\Llama\Strata-q4\Strata-main\terminal\serve\server.py" --engine strata --config "C:\Llama\Strata-q4\strata-qwen4-q8-2060.json" --port %SPORT% --open
if errorlevel 1 pause