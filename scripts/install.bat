@echo off
setlocal

REM Configuration
set SERVICE_NAME=WinLog-MCP-STDIO
set NSSM_EXE=C:\nssm\nssm.exe

cd /d %~dp0..
set APP_DIR=%cd%
set PYTHON_EXE=%APP_DIR%\.venv\Scripts\python.exe
set SCRIPT_PATH=%APP_DIR%\src\winlog_stdio.py

if not exist "%NSSM_EXE%" (
  echo [ERROR] NSSM not found at %NSSM_EXE%. Install NSSM and update this path.
  exit /b 1
)
if not exist "%PYTHON_EXE%" (
  echo [ERROR] Python venv not found at %PYTHON_EXE%. Create venv and install requirements.
  exit /b 1
)
if not exist "%SCRIPT_PATH%" (
  echo [ERROR] Script not found at %SCRIPT_PATH%.
  exit /b 1
)

"%NSSM_EXE%" install %SERVICE_NAME% "%PYTHON_EXE%" "%SCRIPT_PATH%"
"%NSSM_EXE%" set %SERVICE_NAME% AppDirectory "%APP_DIR%"
"%NSSM_EXE%" set %SERVICE_NAME% Start SERVICE_AUTO_START
"%NSSM_EXE%" set %SERVICE_NAME% AppStopMethodSkip 6
"%NSSM_EXE%" set %SERVICE_NAME% AppEnvironmentExtra WINLOG_PS=pwsh;PYTHONUNBUFFERED=1

"%NSSM_EXE%" start %SERVICE_NAME%

echo Installed and started service %SERVICE_NAME%.

endlocal
