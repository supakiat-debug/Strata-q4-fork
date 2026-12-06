@echo off
title Qwen4-35B on the 3060 + DSH Web
rem =====================================================================
rem  run-qwen4-3060.bat - Qwen4-35B-A3B UD-Q4_K_M, 128k context, alone on
rem  the 3060 (2060 OFF), serving port 8080 - the port DSH talks to, so
rem  DSH Web starts on top of Qwen4 with no config change.  DSH asks for
rem  the qwen3.8 model name; the Strata server answers whatever name it
rem  is asked for, so the switch is seamless.  Qwen3.8 must be CLOSED:
rem  one 12 GB card holds one engine.
rem
rem  The 2060 has to be OFF while strata.exe page-locks its experts -
rem  with the 2060 present the driver refuses the lock and strata runs
rem  pinned 0.00.  To bring Qwen3.8 back: close the Qwen4 window, then
rem  start.bat option 1.  Details: C:\Llama\Strata-q4\README-Q4.md
rem =====================================================================

setlocal
set "SW=C:\Users\Supk\dsh\nvu\2060-test\2060switch.ps1"
set "Q4CFG=C:\Llama\Strata-q4\strata-qwen4-q4km-3060.json"
set "Q4SRV=C:\Llama\Strata-q4\Strata-main\terminal\serve\server.py"
set "PYV=C:\Llama\Strata-main\.venv\Scripts\python.exe"
set "SPORT=8080"
set "T0=%time%"

curl.exe -s http://127.0.0.1:%SPORT%/v1/models >nul 2>&1
if not errorlevel 1 goto busy
goto leftover
:busy
echo Something already answers on %SPORT% - a Strata engine is running.
echo Close its window first - Qwen4 needs the 3060 to itself.  To run both
echo engines at once use start.bat option 3 instead.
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
powershell -NoProfile -ExecutionPolicy Bypass -File "%SW%" -Mode off
nvidia-smi -pl 145 -i 0 >nul 2>&1
cd /d "C:\Llama\Strata-q4\Strata-main"
start "Qwen4 Server" cmd /k ""%PYV%" "%Q4SRV%" --engine strata --config "%Q4CFG%" --port %SPORT%"
echo waiting for Qwen4 on %SPORT% ...
set /a Q4WAIT=0
:wait4
timeout /t 2 /nobreak >nul
set /a Q4WAIT+=2
curl.exe -s http://127.0.0.1:%SPORT%/v1/models >nul 2>&1
if not errorlevel 1 goto ready
if %Q4WAIT% LSS 600 goto wait4
echo Qwen4 did not answer within 10 min - read the Qwen4 window, then close
echo this one and start over if needed.
pause
exit /b 1
:ready
echo Qwen4 is ready on %SPORT%.
goto dsh

:dsh
start "DSH Web" cmd /k "set TOOLSCODE_STATS_FILE=C:\Users\Supk\dsh\research\toolcode\assembly-stats.jsonl&& set TOOLSCODE_STATS_RAW=1&& dsh web --trusted-host dsh.bkv.co.th"
start "DSH Web U2" cmd /k "set DSH_HOME=C:\Users\Supk\dsh-homes\u2&& dsh web --port 3081 --trusted-host dsh2.bkv.co.th"
start "DSH Web U3" cmd /k "set DSH_HOME=C:\Users\Supk\dsh-homes\u3&& dsh web --port 3082 --trusted-host dsh3.bkv.co.th"
set /a DSHWAIT=0
:waitdsh
timeout /t 2 /nobreak >nul
set /a DSHWAIT+=2
curl.exe -s http://127.0.0.1:3080 >nul 2>&1
if not errorlevel 1 goto openbrowser
if %DSHWAIT% LSS 40 goto waitdsh
:openbrowser
start http://127.0.0.1:3080
echo started %T0:~0,5%, Qwen4 and DSH up at %time:~0,5% - DSH now runs on QWEN4.
exit

