@echo off
setlocal
cd /d "%~dp0"
set "GODOT_EXE=D:\CodeGameAndroid\Godot_v4.6.1-stable_win64.exe"
if exist "%GODOT_EXE%" goto run
set "GODOT_EXE="
where godot.exe >nul 2>&1 && set "GODOT_EXE=godot.exe"
if not defined GODOT_EXE set /p "GODOT_EXE=Enter full path to Godot 4.6 exe: "
set "GODOT_EXE=%GODOT_EXE:"=%"
if not defined GODOT_EXE exit /b 1
:run
"%GODOT_EXE%" --path "%~dp0." --rendering-method gl_compatibility
pause
