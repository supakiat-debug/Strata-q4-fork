@echo off
title Strata Qwen4-35B-A3B Q8 LAYER SPLIT on 3060+2060, port 8083
rem EXPERIMENT FILE - Phase A of the multi-GPU plan:
rem C:\Users\Supk\dsh\qwen4-bench\PLAN-multi-gpu-qwen4.md
rem
rem Config: C:\Llama\Strata-q4\strata-qwen4-q8-split.json
rem   gpu = [1, 0]  CUDA1 2060 is the first stage, CUDA0 3060 is the last
rem   layer_split = auto, port 8083, log strata-qwen4-q8-split.log
rem   No conversation-cache flags in this first smoke test on purpose.
rem
rem BEFORE RUNNING:
rem   1. The 2060 must be ENABLED in Windows - it is currently disabled,
rem      error code 22. From an admin PowerShell:
rem        pwsh -File C:\Users\Supk\dsh\nvu\2060-test\2060switch.ps1 -Mode on -Force
rem      Check with: nvidia-smi -L   - it must show TWO GPUs.
rem   2. This file closes whatever listens on port 8080 - the chat backend
rem      drops when that happens. Run it from your own console window.
rem   3. Never toggle the 2060 PnP state while a strata server is running.
setlocal

rem --- step 1: both cards must be visible BEFORE anything is closed ---
set "NGPU=0"
for /f "usebackq tokens=1,* delims=:" %%a in (`nvidia-smi -L`) do set /a NGPU+=1
if %NGPU% LSS 2 goto nocards

rem --- step 2: port guard for 8083 ---
set "SPORT=8083"
set "PROBE=%TEMP%\splitprobe.txt"
del "%PROBE%" >nul 2>&1
curl.exe -s -m 4 -o "%PROBE%" http://127.0.0.1:%SPORT%/
set "SZ=0"
if not exist "%PROBE%" goto free
for %%A in ("%PROBE%") do set "SZ=%%~zA"
if %SZ% LSS 5 goto free
findstr /i /c:"<title>Strata" "%PROBE%" >nul 2>&1
if not errorlevel 1 goto strataup
goto free
:strataup
echo A Strata server already answers on %SPORT% - the split experiment may already be up.
echo Open http://127.0.0.1:%SPORT%/ in the browser instead of starting twice.
pause
exit /b 1

:free
rem --- step 3: confirm, then free port 8080 ---
echo.
echo === Q8 LAYER SPLIT smoke test - port 8083 ===
echo About to close port 8080 - this chat will drop. Press any key to continue.
pause >nul
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":8080 " ^| findstr "LISTENING"') do taskkill /F /T /PID %%p >nul 2>&1

rem --- step 4: model file warnings, same checks as the 2060 bat ---
if not exist "C:\Llama\Strata-q4\build\strata-vision.exe" echo WARNING: strata-vision.exe missing - pictures stay off.
if not exist "C:\Llama\Strata-data\models\mmproj-Qwen4-35B-A3B-F16.gguf" echo WARNING: mmproj missing - pictures stay off.
if not exist "C:\Llama\Strata-data\packs\qwen4-35b-a3b-ud-q8_k_xl\index.txt" echo WARNING: Q8 pack index.txt missing - the pack is not ready.

rem --- step 5: wait for free RAM - the split wants to pin the expert arena ---
set "RAMWAIT=0"
:ramcheck
set "FREEGB=0"
for /f %%k in ('powershell -NoProfile -Command "[math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB,0)"') do set "FREEGB=%%k"
echo Free RAM: %FREEGB% GB - the split wants at least 60 GB free.
if %FREEGB% GEQ 60 goto ramok
set /a RAMWAIT+=10
if %RAMWAIT% GEQ 180 goto ramslow
timeout /t 10 /nobreak >nul
goto ramcheck
:ramslow
echo WARNING: RAM stayed below 60 GB for 180 s - continuing anyway.
:ramok

del "%PROBE%" >nul 2>&1
echo.
echo Starting the layer-split server on port 8083...
echo Log: C:\Llama\Strata-q4\strata-qwen4-q8-split.log
echo In the log watch for: the split line with the chosen K, the expert cache
echo slots per stage, and the pinned GiB per card - that number decides it all.
echo.
cd /d "C:\Llama\Strata-q4\Strata-main"
"C:\Llama\Strata-main\.venv\Scripts\python.exe" "C:\Llama\Strata-q4\Strata-main\terminal\serve\server.py" --engine strata --config "C:\Llama\Strata-q4\strata-qwen4-q8-split.json" --port %SPORT% --open
if errorlevel 1 pause
exit /b 0

:nocards
echo.
echo ERROR: nvidia-smi sees only %NGPU% GPU - the split needs both cards.
echo The 2060 is probably still disabled. Enable it first, admin PowerShell:
echo   pwsh -File C:\Users\Supk\dsh\nvu\2060-test\2060switch.ps1 -Mode on -Force
echo Then run this file again. Nothing was closed.
pause
exit /b 1