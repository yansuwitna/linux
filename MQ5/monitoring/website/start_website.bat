@echo off
setlocal
cd /d "%~dp0"

if not exist node_modules (
  echo Memasang dependensi, mohon tunggu...
  call npm install
  if errorlevel 1 (
    echo Gagal npm install.
    pause
    exit /b 1
  )
)

echo Menjalankan website di http://localhost:3000
call npm run dev

pause
