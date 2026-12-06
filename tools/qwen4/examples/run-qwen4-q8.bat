@echo off
title Qwen4-35B UD-Q8_K_XL on the 3060 (port 8080)
rem =====================================================================
rem  run-qwen4-q8.bat - Qwen4-35B-A3B UD-Q8_K_XL, alone on the 3060
rem  (2060 OFF), serving port 8080 - the port DSH talks to, so DSH Web
rem  follows once this is up.  The SAME engine build serves UD-Q4_K_M:
rem  q4_lite is the model shape, not a quant name.  Needs the Q8 pack
rem  built first: iq_pack.py --compat-bf16, then
rem  tools\qwen4\add_split_rows_q8.py, then the native_experts.txt
rem  line-40 cut.  Close the Q4 engine before this: one 12 GB card
rem  holds one engine.  The 2060 must be OFF while strata.exe page-locks
rem  its experts.  Origin paths - edit to your machine.  Full manual:
rem  docs\QWEN4-FORK.md
rem =====================================================================
setlocal
set "SW=C:\Users\Supk\dsh\nvu\2060-test\2060switch.ps1"
set "Q8CFG=C:\Llama\Strata-q4\strata-qwen4-q8.json"
set "Q8SRV=C:\Llama\Strata-q4\Strata-main\terminal\serve\server.py"
set "PYV=C:\Llama\Strata-main\.venv\Scripts\python.exe"
set "SPORT=8080"

curl.exe -s http://127.0.0.1:%SPORT%/v1/models >nul 2>&1
if not errorlevel 1 goto busy
goto leftover
:busy
echo Something already answers on %SPORT% - a Strata or llama.cpp server.
echo Close its window first - the Q8 run needs the 3060 to itself.
pause
exit /b 1

rem --- a strata.exe that outlived its window holds its locked memory and
rem     makes the next page-lock 2-4x slower: wait up to 90 s for it ---
:leftover
set /a LEFTOVER=0
tasklist /FI "IMAGENAME eq strata.exe" /NH | find /i "strata.exe" >nul
if errorlevel 1 goto boot
echo A strata.exe from a previous window is still holding its expert memory.
echo Close that window and let it finish releasing - waiting up to 90 s.
:waitgone
timeout /t 2 /nobreak >nul
set /a LEFTOVER+=2
tasklist /FI "IMAGENAME eq strata.exe" /NH | find /i "strata.exe" >nul
if errorlevel 1 goto released
if %LEFTOVER% LSS 90 goto waitgone
echo Still running after 90 s - starting anyway, expect a slow page-lock.
:released

:boot
rem --- vision on the CPU: the reader and the mmproj must exist for pictures ---
if not exist "C:\Llama\Strata-q4\build\strata-vision.exe" echo WARNING: strata-vision.exe missing - pictures stay off. Rebuild it with tools\qwen4\build-vision-cpu.bat
if not exist "C:\Llama\Strata-data\models\mmproj-Qwen4-35B-A3B-F16.gguf" echo WARNING: mmproj-Qwen4-35B-A3B-F16.gguf missing - pictures stay off.
if not exist "C:\Llama\Strata-data\packs\qwen4-35b-a3b-ud-q8_k_xl\index.txt" echo WARNING: the Q8 pack is not built yet - run iq_pack.py + add_split_rows_q8.py first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%SW%" -Mode off
nvidia-smi -pl 145 -i 0 >nul 2>&1
cd /d "C:\Llama\Strata-q4\Strata-main"
"%PYV%" "%Q8SRV%" --engine strata --config "%Q8CFG%" --port %SPORT% --open
if errorlevel 1 pause
