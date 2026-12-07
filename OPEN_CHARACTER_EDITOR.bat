@echo off
setlocal
cd /d "%~dp0"
where py >nul 2>&1
if not errorlevel 1 (
 py -3 tools\character_editor\editor.py
) else (
 python tools\character_editor\editor.py
)
if errorlevel 1 (
 echo Python 3 is required. Install Python 3 and enable PATH.
 pause
)
