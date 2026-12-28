@echo off
cd /d "%~dp0"
python -c "import bsdiff4" 2>nul
if errorlevel 1 (
    python -m pip install --only-binary=:all: bsdiff4==1.4.4
    if errorlevel 1 exit /b 1
)
python release.py
pause
