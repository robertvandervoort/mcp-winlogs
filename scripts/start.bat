@echo off
setlocal

cd /d %~dp0..
if not exist .venv\Scripts\python.exe (
  echo [ERROR] Virtual environment not found at .venv. Create it and install requirements first.
  exit /b 1
)

call .venv\Scripts\activate.bat
python src\winlog_stdio.py

endlocal


