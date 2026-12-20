@echo off
chcp 65001 >nul
setlocal
rem 3DBP Studio 一键启动：编译 + 打开程序（需要 .NET 10 SDK）
where dotnet >nul 2>nul || (
    echo [3DBP] 未找到 dotnet，请安装 .NET 10 SDK: https://dotnet.microsoft.com/download
    pause
    exit /b 1
)

echo [1/2] 编译 3DBP Studio...
dotnet build "%~dp0app\ThreeDbpStudio.csproj" -c Release -v q --nologo
if errorlevel 1 (
    echo.
    echo 编译失败。
    pause
    exit /b 1
)

echo [2/2] 启动...
start "" "%~dp0app\bin\Release\net10.0-windows\ThreeDbpStudio.exe"
endlocal
