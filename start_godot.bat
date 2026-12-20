@echo off
chcp 65001 >nul
rem 3DBP Stage —— Godot 实时舞台（97 盏灯实时照明 + 体积雾 + 27 机位 + 自动导播）
rem 需要 Godot 4.8；若未在 PATH 中，可设置环境变量 GODOT 指向 Godot_v4.8-stable_win64.exe
cd /d "%~dp0"
if not defined GODOT set "GODOT=Godot_v4.8-stable_win64.exe"
if exist "%~dp0tools\godot\Godot_v4.8-stable_win64.exe" set "GODOT=%~dp0tools\godot\Godot_v4.8-stable_win64.exe"
start "" "%GODOT%" --path "%~dp0godot"
