@echo off
title MT5 Non-Auto Executor
cd /d "%~dp0"

if exist "%~dp0.venv\Scripts\python.exe" (
    "%~dp0.venv\Scripts\python.exe" "%~dp0python_executor\main.py"
) else (
    python "%~dp0python_executor\main.py"
)

if errorlevel 1 (
    echo.
    echo Gagal menjalankan aplikasi. Pastikan dependensi terpasang: pip install -r requirements.txt
    pause
)
