@echo off
setlocal
cd /d "%~dp0"
if not exist "project.godot" (
 echo Extract this ZIP into the HVM project folder containing project.godot.
 pause
 exit /b 1
)
if not exist "tools\character_editor\editor.py" exit /b 1
 echo Character Editor installed. Existing game files were not modified.
call "%~dp0OPEN_CHARACTER_EDITOR.bat"
