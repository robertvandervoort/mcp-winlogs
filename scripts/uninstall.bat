@echo off
setlocal

set SERVICE_NAME=WinLog-MCP-STDIO
set NSSM_EXE=C:\nssm\nssm.exe

if not exist "%NSSM_EXE%" (
  echo [ERROR] NSSM not found at %NSSM_EXE%.
  exit /b 1
)

"%NSSM_EXE%" stop %SERVICE_NAME%
"%NSSM_EXE%" remove %SERVICE_NAME% confirm

echo Removed service %SERVICE_NAME%.

endlocal


