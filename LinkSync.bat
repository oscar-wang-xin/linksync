@echo off
chcp 65001 >nul
setlocal

set "SCRIPT_FILE=%~dp0LinkSync.ps1"

if not exist "%SCRIPT_FILE%" (
    echo [错误] 找不到 LinkSync.ps1
    echo 当前目录：%~dp0
    pause
    exit /b 1
)

:: 无参数双击直接显示帮助
if "%~1"=="" (
    echo LinkSync - Junction 目录同步工具
    echo.
    powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_FILE%" -Help
    echo.
    pause
    exit /b 0
)

:: 转发所有参数
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_FILE%" %*
exit /b %errorlevel%
