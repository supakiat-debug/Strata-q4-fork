@echo off
title Strata Qwen4-35B-A3B UD-Q4_K_M (2060 on CUDA 1)
rem Runs on CUDA index 1 = RTX 2060 (set in strata-qwen4-q4km.json, gpu=1).
rem The 3060 on index 0 keeps its own backend; free RAM still needs the old backend closed.
rem If the 2060 does not answer as index 1, follow the RUNBOOK first.
rem
rem PORT GUARD: if 8081 already answers, say WHAT answers there. A llama.cpp
rem llama-server / llama-ui page often squats on 8081 from earlier tests - its
rem page title is llama-ui, Strata's own page title is Strata.
setlocal
set "SPORT=8081"
set "PROBE=%TEMP%\q4probe.txt"
del "%PROBE%" >nul 2>&1
curl.exe -s -m 4 -o "%PROBE%" http://127.0.0.1:%SPORT%/
set "SZ=0"
for %%A in ("%PROBE%") do set "SZ=%%~zA"
if %SZ% LSS 5 goto free
findstr /i /c:"<title>Strata" "%PROBE%" >nul 2>&1
if not errorlevel 1 goto strataup
findstr /i /c:"<title>" "%PROBE%" >nul 2>&1
if not errorlevel 1 goto otherweb
goto unknown
:strataup
echo A Strata server already answers on %SPORT% - Qwen4 is probably up already.
echo Open http://127.0.0.1:%SPORT%/ in the browser instead of starting twice.
pause
exit /b 1
:otherweb
echo Port %SPORT% is taken by some OTHER web page - it is not Strata.
echo Most likely a llama.cpp llama-server / llama-ui from an earlier test is
echo still running there. Close that window first, then start this again.
echo The page title tells them apart: Strata says Strata, llama.cpp says llama-ui.
pause
exit /b 1
:unknown
echo Something non-HTML listens on port %SPORT% - close it before starting Qwen4.
pause
exit /b 1
:free
del "%PROBE%" >nul 2>&1
cd /d "C:\Llama\Strata-q4\Strata-main"
"C:\Llama\Strata-main\.venv\Scripts\python.exe" "C:\Llama\Strata-q4\Strata-main\terminal\serve\server.py" --engine strata --config "C:\Llama\Strata-q4\strata-qwen4-q4km.json" --port %SPORT% --open
if errorlevel 1 pause
