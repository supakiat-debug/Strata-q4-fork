@echo off
title Strata Qwen4-35B-A3B UD-Q4_K_M (2060 on CUDA 1)
rem Runs on CUDA index 1 = RTX 2060 (set in strata-qwen4-q4km.json, gpu=1).
rem The 3060 on index 0 keeps its own backend; free RAM still needs the old backend closed.
rem If the 2060 does not answer as index 1, follow the RUNBOOK first.
cd /d "C:\Llama\Strata-q4\Strata-main"
"C:\Llama\Strata-main\.venv\Scripts\python.exe" "C:\Llama\Strata-q4\Strata-main\terminal\serve\server.py" --engine strata --config "C:\Llama\Strata-q4\strata-qwen4-q4km.json" --port 8081 --open
if errorlevel 1 pause
