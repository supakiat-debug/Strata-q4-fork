@echo off
title Q8-on-2060 clean bench - closes 8080 to free RAM
setlocal

set "BENCH=C:\Users\Supk\dsh\qwen4-bench\bench-qwen4-q8-2060.ps1"
set "RUN2060=C:\Llama\Strata-q4\run-qwen4-q8-2060.bat"
set "RUN3060=C:\Llama\Strata-q4\run-qwen4-q8.bat"
set "RES=C:\Users\Supk\dsh\qwen4-bench\results"

echo =====================================================================
echo  Q8-on-2060 CLEAN BENCH
echo.
echo  This CLOSES the 3060 server on port 8080 - THIS CHAT WILL DROP.
echo  That is expected. Its ~52 GiB of page-locked expert RAM is what
echo  starved the 2060 server, forcing SSD reads on every prompt chunk.
echo  With 8080 closed the 2060 server keeps experts in RAM = fast bench.
echo =====================================================================
echo.
echo Press any key to continue - or close this window to cancel.
pause >nul

echo.
echo === STEP 1/6  closing the 3060 server on port 8080 ===
call :killport 8080
echo === STEP 2/6  closing the 2060 server on port 8082 ===
call :killport 8082
taskkill /F /IM strata.exe >nul 2>&1

echo.
echo === STEP 3/6  waiting for RAM to be released ===
set /a WAITED=0
:waitram
powershell -NoProfile -Command "if ((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB -ge 40) { exit 0 } else { exit 1 }" >nul 2>&1
if not errorlevel 1 goto ramok
set /a WAITED+=5
if %WAITED% GEQ 90 goto ramwarn
echo     free RAM still below 40 GB - waiting 5s ...
timeout /t 5 /nobreak >nul
goto waitram
:ramwarn
echo     WARNING - RAM did not reach 40 GB free in 90s - continuing anyway
:ramok
powershell -NoProfile -Command "'    free RAM now: ' + [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB,1) + ' GB'"

echo.
echo === STEP 4/6  restarting the 2060 server on port 8082 ===
start "Q8-2060-server" cmd /k "%RUN2060%"

echo === STEP 5/6  waiting for 8082 to answer - up to 6 min ===
set /a UP=0
:waitup
timeout /t 10 /nobreak >nul
set /a UP+=10
curl.exe -s -m 5 -o nul http://127.0.0.1:8082/ >nul 2>&1
if not errorlevel 1 goto up
if %UP% LSS 360 goto waitup
echo.
echo ERROR - 8082 did not answer within 6 min. Bench NOT run.
echo Check the Q8-2060-server window for the startup error, then retry.
pause
exit /b 1
:up
echo     8082 is up after %UP% s

echo.
echo === STEP 6/6  running the bench - watch the numbers below ===
echo.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%BENCH%"

echo.
echo =====================================================================
echo  BENCH DONE - results in %RES%
echo    bench-q8-2060-*.csv   gpu-samples-q8-2060.csv   quality-samples-q8-2060.md
echo.
echo  TO BRING THIS CHAT BACK - restart the 3060 server manually:
echo    %RUN3060%
echo  It turns the 2060 OFF and page-locks the 3060 in the correct boot
echo  order - do not skip that. Reopen this chat once 8080 answers.
echo =====================================================================
pause
exit /b 0

:killport
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":%1 " ^| findstr "LISTENING"') do (
  echo     killing PID %%p on port %1
  taskkill /F /T /PID %%p >nul 2>&1
)
goto :eof